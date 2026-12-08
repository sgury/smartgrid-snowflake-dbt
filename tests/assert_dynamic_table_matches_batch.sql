{{ config(severity='warn') }}
-- The near-real-time Dynamic Table and the batch fact are two paths over the same data.
-- Hourly totals must agree (warn only: the DT may lag up to target_lag).
with dt as (
    select site_id, date_trunc('hour', event_ts) as hour_ts, round(sum(site_net_kw * 0.25), 3) as net_kwh
    from {{ ref('dt_site_load_live') }} group by 1, 2
)
select dt.site_id, dt.hour_ts, dt.net_kwh as dt_net_kwh, f.net_kwh as batch_net_kwh
from dt
left join {{ ref('fct_site_hourly') }} as f on dt.site_id = f.site_id and dt.hour_ts = f.hour_ts
where f.net_kwh is null or abs(dt.net_kwh - f.net_kwh) > 0.01
