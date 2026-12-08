{#
    Prices every 15-min reading with the market price in force at that moment.
    Snowflake ASOF JOIN: "latest price at or before the reading" – robust to missing price hours,
    no date spine or forward-fill needed.
#}
with readings as (
    select meter_id, site_id, event_ts, event_date, hour_ts, load_kw, solar_gen_kw, net_load_kw,
           voltage_v, is_status_ok, loaded_at
    from {{ ref('stg_grid__telemetry_15min') }}
),

prices as (
    select hour_ts as price_hour_ts, price_usd_mwh from {{ ref('stg_market__prices_hourly') }}
)

select
    r.*,
    p.price_hour_ts,
    p.price_usd_mwh,
    -- kW for 15 min → kWh = × 0.25 ; kWh → MWh = / 1000
    round(r.net_load_kw * 0.25 / 1000 * p.price_usd_mwh, 6)  as net_cost_usd
from readings as r
asof join prices as p
    match_condition (r.event_ts >= p.price_hour_ts)
