-- =============================================================================
-- Load the TOKENIZED SmartGrid CSVs (output of localmask_edge) into SMARTGRID_RAW.GRID.
-- From the repo root:   snow sql -f setup/02_load_raw.sql
-- (No Snowflake CLI? Snowsight → Data → Add data → Load files into a stage → @landing, then run from §3.)
-- =============================================================================
use role sg_loader;
use warehouse sg_load_wh;
use schema smartgrid_raw.grid;

create file format if not exists csv_ff
  type = csv skip_header = 1 field_optionally_enclosed_by = '"'
  null_if = ('', 'NULL') empty_field_as_null = true;
create stage if not exists landing file_format = csv_ff;

-- ---------------------------------------------------------------- 1. raw tables
create table if not exists meter_telemetry_15min (
  event_timestamp_utc timestamp_ntz, meter_id varchar, site_id varchar,
  load_kw float, solar_gen_kw float, voltage_v float, meter_status varchar,
  _loaded_at timestamp_ltz, _source_file varchar
);
create table if not exists customers_meters (
  customer_id varchar, meter_id varchar, site_id varchar, region varchar, tariff_plan varchar,
  has_solar_pv boolean, full_name varchar, national_id varchar, email varchar, phone varchar,
  billing_iban varchar, street_address varchar,
  _loaded_at timestamp_ltz, _source_file varchar
);
create table if not exists sites_substations (
  site_id varchar, substation_name varchar, region varchar, scada_ip varchar,
  gps_lat float, gps_lon float, grid_capacity_mw float,
  _loaded_at timestamp_ltz, _source_file varchar
);
create table if not exists battery_assets (
  battery_id varchar, site_id varchar, region varchar, controller_ip varchar,
  capacity_mwh float, max_charge_mw float, max_discharge_mw float, round_trip_efficiency float,
  min_soc_pct float, max_soc_pct float, initial_soc_pct float, degradation_cost_usd_per_mwh float,
  _loaded_at timestamp_ltz, _source_file varchar
);
create table if not exists market_prices_hourly (
  price_timestamp_utc timestamp_ntz, price_date date, hour_of_day int, is_weekend int,
  lmp_price_usd_mwh float, solar_irradiance_factor float,
  _loaded_at timestamp_ltz, _source_file varchar
);

-- ---------------------------------------------------------------- 2. upload
put file://data/*.csv @landing auto_compress = true overwrite = true;

-- ---------------------------------------------------------------- 3. copy (with audit columns)
copy into meter_telemetry_15min from (
  select $1,$2,$3,$4,$5,$6,$7, current_timestamp(), metadata$filename
  from @landing/meter_telemetry_15min.csv.gz);

copy into customers_meters from (
  select $1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12, current_timestamp(), metadata$filename
  from @landing/customers_meters.csv.gz);

copy into sites_substations from (
  select $1,$2,$3,$4,$5,$6,$7, current_timestamp(), metadata$filename
  from @landing/sites_substations.csv.gz);

copy into battery_assets from (
  select $1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12, current_timestamp(), metadata$filename
  from @landing/battery_assets.csv.gz);

copy into market_prices_hourly from (
  select $1,$2,$3,$4,$5,$6, current_timestamp(), metadata$filename
  from @landing/market_prices_hourly.csv.gz);

select 'meter_telemetry_15min' t, count(*) n from meter_telemetry_15min union all
select 'customers_meters', count(*) from customers_meters union all
select 'sites_substations', count(*) from sites_substations union all
select 'battery_assets', count(*) from battery_assets union all
select 'market_prices_hourly', count(*) from market_prices_hourly;
-- expected: 53,760 / 40 / 6 / 10 / 336
