-- SCD2 meter-contract dimension from snap_meters (one row per version)
select
    {{ dbt_utils.generate_surrogate_key(['meter_id', 'dbt_valid_from']) }}   as meter_sk,
    meter_id,
    customer_id,
    site_id,
    region,
    tariff_plan,
    has_solar_pv,
    row_number() over (partition by meter_id order by dbt_valid_from)        as version_no,
    iff(version_no = 1, '1900-01-01'::timestamp_ntz, dbt_valid_from)        as valid_from,
    coalesce(dbt_valid_to, '9999-12-31'::timestamp_ntz)                      as valid_to,
    dbt_valid_to is null                                                      as is_current
from {{ ref('snap_meters') }}
