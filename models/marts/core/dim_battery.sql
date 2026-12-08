select
    battery_id,
    site_id,
    region,
    capacity_mwh,
    usable_mwh,
    max_charge_mw,
    max_discharge_mw,
    round_trip_efficiency,
    min_soc_pct,
    max_soc_pct,
    initial_soc_pct,
    degradation_cost_usd_per_mwh,
    -- hours needed to fill the usable band at full power (C-rate view)
    round(usable_mwh / max_charge_mw, 2)  as hours_to_full
from {{ ref('stg_grid__batteries') }}
