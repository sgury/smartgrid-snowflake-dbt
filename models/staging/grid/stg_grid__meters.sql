-- Redacted PII placeholders (name, national_id, email, phone, IBAN, address) are dropped on purpose.
select
    meter_id,
    customer_id,
    site_id,
    region,
    tariff_plan,
    has_solar_pv,
    _loaded_at as loaded_at
from {{ source('grid', 'customers_meters') }}
qualify row_number() over (partition by meter_id order by _loaded_at desc) = 1
