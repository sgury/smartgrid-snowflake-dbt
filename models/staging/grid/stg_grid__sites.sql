-- scada_ip never leaves staging's source (operational secret, even tokenized)
select
    site_id,
    substation_name     as substation_token,
    region,
    grid_capacity_mw,
    gps_lat,
    gps_lon
from {{ source('grid', 'sites_substations') }}
qualify row_number() over (partition by site_id order by _loaded_at desc) = 1
