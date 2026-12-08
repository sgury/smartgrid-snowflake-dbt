{{
    config(
        materialized='dynamic_table',
        snowflake_warehouse='sg_transform_wh',
        target_lag='30 minutes',
        refresh_mode='auto',
        on_configuration_change='apply'
    )
}}

{#
    Near-real-time view of site load at 15-min grain, maintained by Snowflake itself
    (Dynamic Table – declarative incremental refresh, no scheduler). Ops dashboards read this;
    the dbt batch facts stay the system of record.
#}

with latest as (
    -- raw is append-only: corrections are new rows, so keep the latest version per reading
    select *
    from {{ source('grid', 'meter_telemetry_15min') }}
    qualify row_number() over (partition by meter_id, event_timestamp_utc order by _loaded_at desc) = 1
)

select
    site_id,
    event_timestamp_utc                 as event_ts,
    sum(load_kw - solar_gen_kw)         as site_net_kw,
    sum(load_kw)                        as site_load_kw,
    sum(solar_gen_kw)                   as site_solar_kw,
    count(*)                            as reporting_meters,
    count_if(upper(meter_status) <> 'OK') as warn_meters
from latest
group by site_id, event_timestamp_utc
