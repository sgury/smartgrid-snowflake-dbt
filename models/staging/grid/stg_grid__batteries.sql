-- controller_ip excluded (operational secret)
select
    battery_id,
    site_id,
    region,
    capacity_mwh,
    max_charge_mw,
    max_discharge_mw,
    round_trip_efficiency,
    min_soc_pct,
    max_soc_pct,
    initial_soc_pct,
    degradation_cost_usd_per_mwh,
    capacity_mwh * (max_soc_pct - min_soc_pct)     as usable_mwh
from {{ source('grid', 'battery_assets') }}
qualify row_number() over (partition by battery_id order by _loaded_at desc) = 1
