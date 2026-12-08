{#
    The headline business number: how much more an optimal schedule earns than the rule of thumb,
    per battery per day – and whether the rule of thumb was even physically executable
    (chronology: charge before discharge; state of charge: room to absorb the planned energy).
    On this dataset the baseline is never SoC-feasible from a 50% start, so part of its "profit" is
    energy the battery could not have stored – the LP number is the honest one.
#}
with base as (
    select
        battery_id, site_id, price_date,
        sum(cashflow_usd)                                                   as baseline_usd,
        sum(discharge_mwh)                                                  as baseline_discharged_mwh,
        coalesce(max(iff(action = 'CHARGE', hour_ts, null))
                 < min(iff(action = 'DISCHARGE', hour_ts, null)), true)     as baseline_sequence_feasible
    from {{ ref('fct_battery_dispatch_baseline') }}
    group by 1, 2, 3
),

opt as (
    select
        battery_id, price_date,
        sum(cashflow_usd)                   as optimal_usd,
        sum(discharge_mwh)                  as optimal_discharged_mwh,
        count_if(action <> 'IDLE')          as optimal_active_hours,
        max(solver_status)                  as solver_status
    from {{ ref('fct_battery_dispatch_optimal') }}
    group by 1, 2
)

select
    b.battery_id,
    b.site_id,
    d.region,
    b.price_date,
    round(b.baseline_usd, 2)                                    as baseline_usd,
    round(o.optimal_usd, 2)                                     as optimal_usd,
    round(o.optimal_usd - b.baseline_usd, 2)                    as uplift_usd,
    round(div0(o.optimal_usd - b.baseline_usd, abs(b.baseline_usd)) * 100, 1) as uplift_pct,
    round(b.baseline_discharged_mwh, 3)                         as baseline_discharged_mwh,
    round(o.optimal_discharged_mwh, 3)                          as optimal_discharged_mwh,
    o.optimal_active_hours,
    b.baseline_sequence_feasible,
    -- can the battery even absorb a full usable-band charge from its starting SoC?
    d.initial_soc_pct + d.usable_mwh * sqrt(d.round_trip_efficiency) / d.capacity_mwh
        <= d.max_soc_pct + 0.0001                               as baseline_soc_feasible,
    o.solver_status
from base as b
inner join opt as o on b.battery_id = o.battery_id and b.price_date = o.price_date
left join {{ ref('dim_battery') }} as d on b.battery_id = d.battery_id
