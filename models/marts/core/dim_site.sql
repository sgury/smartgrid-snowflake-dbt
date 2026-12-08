with sites as (select * from {{ ref('stg_grid__sites') }}),

meters as (
    select site_id, count(*) as meter_count, sum(cast(has_solar_pv as int)) as solar_meter_count
    from {{ ref('stg_grid__meters') }}
    group by site_id
),

batteries as (
    select site_id, count(*) as battery_count, sum(capacity_mwh) as battery_capacity_mwh
    from {{ ref('stg_grid__batteries') }}
    group by site_id
)

select
    s.site_id,
    s.substation_token,
    s.region,
    s.grid_capacity_mw,
    s.gps_lat,
    s.gps_lon,
    coalesce(m.meter_count, 0)            as meter_count,
    coalesce(m.solar_meter_count, 0)      as solar_meter_count,
    coalesce(b.battery_count, 0)          as battery_count,
    coalesce(b.battery_capacity_mwh, 0)   as battery_capacity_mwh
from sites as s
left join meters as m on s.site_id = m.site_id
left join batteries as b on s.site_id = b.site_id
