-- Streamlit in Snowflake dashboard (dashboard/). Run once as ACCOUNTADMIN, then:
--   cd dashboard && snow streamlit deploy --replace --role sg_transformer
use role accountadmin;
create schema if not exists smartgrid.apps;
grant usage on schema smartgrid.apps to role sg_transformer;
grant create streamlit, create stage on schema smartgrid.apps to role sg_transformer;
grant usage on warehouse sg_bi_wh to role sg_transformer;
-- viewers: the app runs with owner's rights, but only SG_REPORTER can open it
grant usage on schema smartgrid.apps to role sg_reporter;

-- after the first deploy, let BI users open it:
-- grant usage on streamlit smartgrid.apps.smartgrid_dashboard to role sg_reporter;
