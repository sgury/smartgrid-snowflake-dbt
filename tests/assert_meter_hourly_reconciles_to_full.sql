-- Incremental correctness: the MERGE-maintained fact must equal a full re-aggregation of staging.
-- Fails if the watermark/lookback logic misses late corrections.
with full_agg as (
    select meter_id, date_trunc('hour', event_ts) as hour_ts, round(sum(net_load_kw * 0.25), 3) as net_kwh
    from {{ ref('stg_grid__telemetry_15min') }}
    group by 1, 2
)
select f.meter_id, f.hour_ts, f.net_kwh as expected, m.net_kwh as actual
from full_agg as f
left join {{ ref('fct_meter_hourly') }} as m on f.meter_id = m.meter_id and f.hour_ts = m.hour_ts
where m.net_kwh is null or abs(f.net_kwh - m.net_kwh) > 0.002   -- float sum order can differ by one rounding unit
