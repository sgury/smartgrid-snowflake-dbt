-- =============================================================================
-- SmartGrid on Snowflake – platform setup. Run once in Snowsight as ACCOUNTADMIN.
-- Idempotent. Creates RBAC, warehouses, databases, and the governance layer:
--   * tag-based masking  (any column tagged PII_LEVEL gets masked automatically)
--   * row access policy  (regional analysts see only their grid region)
-- Masking/row-access policies need Enterprise edition – Snowflake trials are Enterprise.
-- =============================================================================
use role accountadmin;

-- ---------------------------------------------------------------- 1. roles
create role if not exists sg_loader       comment = 'Loads tokenized CSVs into SMARTGRID_RAW';
create role if not exists sg_transformer  comment = 'dbt: reads RAW, owns SMARTGRID';
create role if not exists sg_reporter     comment = 'BI: read-only, sees all regions';
create role if not exists sg_pii_reader   comment = 'Sees customer pseudonyms unmasked';
create role if not exists sg_analyst_north  comment = 'Row access: North_Grid only';
create role if not exists sg_analyst_center comment = 'Row access: Center_Grid only';

grant role sg_loader, sg_transformer, sg_reporter, sg_pii_reader to role sysadmin;
grant role sg_reporter to role sg_analyst_north;
grant role sg_reporter to role sg_analyst_center;
grant role sg_analyst_north, sg_analyst_center to role sysadmin;

set me = '"' || current_user() || '"';   -- quoted: user names can be lower-case
grant role sg_loader, sg_transformer, sg_reporter, sg_analyst_north, sg_analyst_center
  to user identifier($me);

-- ---------------------------------------------------------------- 2. warehouses
create warehouse if not exists sg_load_wh
  warehouse_size = xsmall auto_suspend = 60 auto_resume = true initially_suspended = true;
create warehouse if not exists sg_transform_wh
  warehouse_size = xsmall auto_suspend = 60 auto_resume = true initially_suspended = true;
create warehouse if not exists sg_bi_wh
  warehouse_size = xsmall auto_suspend = 60 auto_resume = true initially_suspended = true;

grant usage on warehouse sg_load_wh      to role sg_loader;
grant usage on warehouse sg_transform_wh to role sg_transformer;
grant usage on warehouse sg_bi_wh        to role sg_reporter;

-- cost guardrail for the trial
create or replace resource monitor sg_trial_monitor with credit_quota = 20
  triggers on 80 percent do notify on 100 percent do suspend;
alter warehouse sg_transform_wh set resource_monitor = sg_trial_monitor;
alter warehouse sg_load_wh      set resource_monitor = sg_trial_monitor;
alter warehouse sg_bi_wh        set resource_monitor = sg_trial_monitor;

-- ---------------------------------------------------------------- 3. databases
create database if not exists smartgrid_raw comment = 'Tokenized landing zone (output of localmask_edge)';
create database if not exists smartgrid     comment = 'dbt-managed models';
create schema   if not exists smartgrid_raw.grid;
create schema   if not exists smartgrid.governance;

grant usage on database smartgrid_raw to role sg_loader;
grant usage, create table, create stage, create file format on schema smartgrid_raw.grid to role sg_loader;

grant usage on database smartgrid_raw to role sg_transformer;
grant usage on schema smartgrid_raw.grid to role sg_transformer;
grant select on all tables    in schema smartgrid_raw.grid to role sg_transformer;
grant select on future tables in schema smartgrid_raw.grid to role sg_transformer;
grant usage, create schema on database smartgrid to role sg_transformer;
grant usage on schema smartgrid.governance to role sg_transformer;

grant usage on database smartgrid to role sg_reporter;
grant usage on future schemas in database smartgrid to role sg_reporter;

-- dbt Python models run on Snowpark – allow Anaconda packages (scipy) in this account
-- (if this fails: Admin → Billing & Terms → Anaconda → Acknowledge & Continue)

-- ---------------------------------------------------------------- 4. governance
-- 4a. tag-based masking: the TAG carries the policy, dbt only tags columns (metadata-driven)
create tag if not exists smartgrid.governance.pii_level
  allowed_values 'pseudonymous', 'direct'
  comment = 'Set by dbt from column meta.pii_level';

create masking policy if not exists smartgrid.governance.mask_pii_string
  as (val string) returns string ->
  case
    when val is null then null
    when is_role_in_session('SG_PII_READER') then val
    else '~[MASKED]~'
  end
  comment = 'Attached to tag PII_LEVEL – masks every tagged string column';

alter tag smartgrid.governance.pii_level set masking policy smartgrid.governance.mask_pii_string;

grant apply on tag smartgrid.governance.pii_level to role sg_transformer;

-- 4b. row access by region: mapping table + policy
create table if not exists smartgrid.governance.region_access (role_name string, region string);
merge into smartgrid.governance.region_access t
using (select * from values ('SG_ANALYST_NORTH', 'North_Grid'),
                            ('SG_ANALYST_CENTER', 'Center_Grid') v(role_name, region)) s
  on t.role_name = s.role_name and t.region = s.region
when not matched then insert values (s.role_name, s.region);

create row access policy if not exists smartgrid.governance.rap_region
  as (row_region string) returns boolean ->
  is_role_in_session('SG_TRANSFORMER')
  or current_role() in ('SG_REPORTER', 'ACCOUNTADMIN', 'SYSADMIN')
  or exists (
      select 1 from smartgrid.governance.region_access m
      where m.role_name = current_role() and m.region = row_region
  );

grant apply on row access policy smartgrid.governance.rap_region to role sg_transformer;
grant select on table smartgrid.governance.region_access to role sg_transformer;

-- CI service user: see setup/04_ci_service_user.sql
