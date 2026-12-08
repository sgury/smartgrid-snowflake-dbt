{{ config(post_hook=["{{ apply_column_tags() }}", "{{ apply_row_access_policy('region') }}"]) }}

{#
    Grain: site × hour. Regional analysts only see their region (row access policy, post-hook).
    Windows: 24h rolling average with a time-based RANGE frame – missing hours don't shift the window.
#}

with site_hours as (
    select
        site_id,
        hour_ts,
        hour_date,
        sum(load_kwh)           as load_kwh,
        sum(solar_kwh)          as solar_kwh,
        sum(net_kwh)            as net_kwh,
        sum(net_cost_usd)       as net_cost_usd,
        round(avg(avg_voltage_v), 2) as avg_voltage_v,
        sum(readings)           as readings,
        sum(warn_readings)      as warn_readings,
        count(*)                as reporting_meters
    from {{ ref('fct_meter_hourly') }}
    group by site_id, hour_ts, hour_date
)

select
    sh.site_id::varchar                                         as site_id,
    s.region::varchar                                           as region,
    sh.hour_ts::timestamp_ntz                                   as hour_ts,
    sh.hour_date::date                                          as hour_date,
    round(sh.load_kwh, 3)::float                                as load_kwh,
    round(sh.solar_kwh, 3)::float                               as solar_kwh,
    round(sh.net_kwh, 3)::float                                 as net_kwh,
    round(sh.net_cost_usd, 4)::float                            as net_cost_usd,
    sh.avg_voltage_v::float                                     as avg_voltage_v,
    sh.readings::int                                            as readings,
    sh.warn_readings::int                                       as warn_readings,
    sh.reporting_meters::int                                    as reporting_meters,
    round(avg(sh.net_kwh) over (
        partition by sh.site_id order by sh.hour_ts
        range between interval '23 hours' preceding and current row), 3)::float  as net_kwh_rolling_24h_avg,
    lag(sh.net_kwh) over (partition by sh.site_id, hour(sh.hour_ts) order by sh.hour_date)::float
                                                                as net_kwh_same_hour_prev_day
from site_hours as sh
left join {{ ref('dim_site') }} as s on sh.site_id = s.site_id
