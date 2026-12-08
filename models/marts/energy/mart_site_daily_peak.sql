{#
    Daily peak load per site vs. substation capacity (15-min resolution – hourly averages hide peaks).
#}
with interval_load as (
    select site_id, event_ts, event_date, sum(net_load_kw) as site_net_kw
    from {{ ref('stg_grid__telemetry_15min') }}
    group by site_id, event_ts, event_date
),

daily as (
    select
        site_id,
        event_date,
        max(site_net_kw)                                            as peak_net_kw,
        max_by(event_ts, site_net_kw)                               as peak_at,
        min(site_net_kw)                                            as min_net_kw,
        count_if(site_net_kw < 0)                                   as export_intervals  -- solar > load
    from interval_load
    group by site_id, event_date
)

select
    d.site_id,
    s.region,
    d.event_date,
    round(d.peak_net_kw, 2)                                         as peak_net_kw,
    d.peak_at,
    hour(d.peak_at)                                                 as peak_hour,
    round(d.min_net_kw, 2)                                          as min_net_kw,
    d.export_intervals,
    s.grid_capacity_mw,
    round(d.peak_net_kw / 1000 / s.grid_capacity_mw * 100, 3)       as peak_utilization_pct,
    s.battery_capacity_mwh
from daily as d
left join {{ ref('dim_site') }} as s on d.site_id = s.site_id
