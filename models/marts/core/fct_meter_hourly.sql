{{
    config(
        materialized='incremental',
        incremental_strategy='merge',
        unique_key=['meter_id', 'hour_ts'],
        cluster_by=['hour_ts::date', 'site_id'],
        on_schema_change='append_new_columns'
    )
}}

{#
    Grain: meter × hour. Incremental MERGE driven by the raw _loaded_at watermark.
    Late corrections arrive as new raw rows → find every meter-hour touched since the watermark
    and re-aggregate the WHOLE hour (all 4 readings), so a corrected reading replaces – never adds to –
    the original. tests/assert_meter_hourly_reconciles_to_full.sql proves it.
#}

with readings as (
    select * from {{ ref('int_meter_interval_cost') }}
),

{% if is_incremental() %}
touched as (
    select distinct meter_id, hour_ts
    from readings
    where loaded_at > (
        select dateadd(hour, -{{ var('incremental_lookback_hours') }}, max(source_loaded_at)) from {{ this }}
    )
),
{% endif %}

scoped as (
    select r.*
    from readings as r
    {% if is_incremental() %}
    inner join touched as t on r.meter_id = t.meter_id and r.hour_ts = t.hour_ts
    {% endif %}
)

select
    s.meter_id,
    any_value(s.site_id)                          as site_id,
    s.hour_ts,
    s.hour_ts::date                               as hour_date,
    round(sum(s.load_kw * 0.25), 3)               as load_kwh,
    round(sum(s.solar_gen_kw * 0.25), 3)          as solar_kwh,
    round(sum(s.net_load_kw * 0.25), 3)           as net_kwh,
    max(s.net_load_kw)                            as peak_net_kw,
    round(avg(s.voltage_v), 2)                    as avg_voltage_v,
    count(*)                                      as readings,
    count_if(not s.is_status_ok)                  as warn_readings,
    round(sum(s.net_cost_usd), 4)                 as net_cost_usd,
    max(s.loaded_at)                              as source_loaded_at
from scoped as s
group by s.meter_id, s.hour_ts
