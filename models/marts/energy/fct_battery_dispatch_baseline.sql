{#
    Rule-based baseline dispatch – what the LP optimizer (fct_battery_dispatch_optimal) must beat.
    Per battery-day: k = ceil(usable_mwh / max_charge_mw) (max 12). CHARGE in the k cheapest hours,
    DISCHARGE in the k most expensive, IDLE otherwise. Ignores chronology on purpose – see
    mart_battery_optimization_value.baseline_sequence_feasible.
#}
with batteries as (
    select battery_id, site_id, usable_mwh, round_trip_efficiency, degradation_cost_usd_per_mwh,
           least(ceil(usable_mwh / max_charge_mw), 12)::int as k_hours
    from {{ ref('dim_battery') }}
),

ranked as (
    select
        b.*, p.hour_ts, p.price_date, p.hour_of_day, p.price_usd_mwh,
        row_number() over (partition by b.battery_id, p.price_date order by p.price_usd_mwh asc,  p.hour_ts asc) as cheap_rank,
        row_number() over (partition by b.battery_id, p.price_date order by p.price_usd_mwh desc, p.hour_ts asc) as dear_rank
    from batteries as b
    cross join {{ ref('stg_market__prices_hourly') }} as p
),

actions as (
    select *,
        case
            when cheap_rank <= k_hours and dear_rank > k_hours then 'CHARGE'
            when dear_rank <= k_hours and cheap_rank > k_hours then 'DISCHARGE'
            else 'IDLE'
        end as action
    from ranked
)

select
    battery_id, site_id, hour_ts, price_date, hour_of_day, price_usd_mwh, action,
    iff(action = 'CHARGE', round(usable_mwh / k_hours, 4), 0)                                as charge_mwh,
    iff(action = 'DISCHARGE', round(usable_mwh * round_trip_efficiency / k_hours, 4), 0)    as discharge_mwh,
    round(case action
            when 'CHARGE'    then -(usable_mwh / k_hours) * price_usd_mwh
            when 'DISCHARGE' then (usable_mwh * round_trip_efficiency / k_hours)
                                  * (price_usd_mwh - degradation_cost_usd_per_mwh)
            else 0 end, 2)                                                                  as cashflow_usd
from actions
