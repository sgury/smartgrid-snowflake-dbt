-- An LP optimum can't lose to a heuristic that satisfies the same physics.
-- Only days where the baseline is both chronologically and SoC-feasible are comparable.
select *
from {{ ref('mart_battery_optimization_value') }}
where baseline_sequence_feasible
  and baseline_soc_feasible
  and optimal_usd < baseline_usd - 0.01
