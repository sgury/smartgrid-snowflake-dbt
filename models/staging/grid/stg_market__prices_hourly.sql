select
    price_timestamp_utc          as hour_ts,
    price_date,
    hour_of_day,
    is_weekend = 1               as is_weekend,
    lmp_price_usd_mwh            as price_usd_mwh,
    solar_irradiance_factor
from {{ source('grid', 'market_prices_hourly') }}
qualify row_number() over (partition by price_timestamp_utc order by _loaded_at desc) = 1
