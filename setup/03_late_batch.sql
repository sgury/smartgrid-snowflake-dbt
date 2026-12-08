-- =============================================================================
-- Simulate a late-arriving telemetry batch – same scenario as the Spark MERGE lesson:
--   * 200 corrections  (same meter + timestamp, load_kw + 1.0)
--   * 1 new day        (copy of the last day shifted +1 day)
--   * a tariff change on 3 meters (→ new SCD2 version in snap_meters)
-- Then:  dbt snapshot && dbt build --select fct_meter_hourly+
-- =============================================================================
use role sg_loader;
use warehouse sg_load_wh;
use schema smartgrid_raw.grid;

-- 1) corrections: newer row per key, newer _loaded_at (staging keeps the latest per key)
insert into meter_telemetry_15min
select event_timestamp_utc, meter_id, site_id, round(load_kw + 1.0, 3), solar_gen_kw, voltage_v,
       meter_status, current_timestamp(), 'late_batch_corrections'
from meter_telemetry_15min
where event_timestamp_utc::date = (select min(event_timestamp_utc)::date from meter_telemetry_15min)
qualify row_number() over (order by meter_id, event_timestamp_utc) <= 200;

-- 2) a whole new day
insert into meter_telemetry_15min
select dateadd(day, 1, event_timestamp_utc), meter_id, site_id, load_kw, solar_gen_kw, voltage_v,
       meter_status, current_timestamp(), 'late_batch_new_day'
from meter_telemetry_15min
where event_timestamp_utc::date = (select max(event_timestamp_utc)::date from meter_telemetry_15min)
  and _source_file not like 'late_batch%';

-- 2b) market prices for the new day (otherwise cost columns are null → warn test)
insert into market_prices_hourly
select dateadd(day, 1, price_timestamp_utc), dateadd(day, 1, price_date), hour_of_day, is_weekend,
       lmp_price_usd_mwh, solar_irradiance_factor, current_timestamp(), 'late_batch_new_day'
from market_prices_hourly
where price_date = (select max(price_date) from market_prices_hourly);

-- 3) contract changes → SCD2
update customers_meters
set tariff_plan = 'NetMetering_Solar', has_solar_pv = true, _loaded_at = current_timestamp()
where meter_id in (select meter_id from customers_meters where not has_solar_pv order by meter_id limit 3);
