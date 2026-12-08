-- Raw is append-only (corrections = newer rows). Keep the latest version of each reading.
with src as (
    select * from {{ source('grid', 'meter_telemetry_15min') }}
)

select
    meter_id,
    site_id,
    event_timestamp_utc                                   as event_ts,
    event_timestamp_utc::date                             as event_date,
    date_trunc('hour', event_timestamp_utc)               as hour_ts,
    load_kw,
    solar_gen_kw,
    round(load_kw - solar_gen_kw, 3)                      as net_load_kw,
    voltage_v,
    upper(meter_status)                                   as meter_status,
    upper(meter_status) = 'OK'                            as is_status_ok,
    _loaded_at                                            as loaded_at,
    _source_file                                          as source_file
from src
where event_timestamp_utc is not null and load_kw >= 0
qualify row_number() over (partition by meter_id, event_timestamp_utc order by _loaded_at desc) = 1
