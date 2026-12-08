{#
    Telemetry data-quality scorecard per meter per day: completeness (96 readings expected),
    status warnings and voltage out of the ±10% band around nominal 230 V.
#}
{%- set lo = ((var('nominal_voltage_v') | float) * (1 - (var('voltage_tolerance_pct') | float) / 100)) | round(1) -%}
{%- set hi = ((var('nominal_voltage_v') | float) * (1 + (var('voltage_tolerance_pct') | float) / 100)) | round(1) -%}

with r as (select * from {{ ref('stg_grid__telemetry_15min') }})

select
    meter_id,
    max(site_id)                                                       as site_id,
    event_date,
    count(*)                                                           as readings,
    round(count(*) / 96.0, 3)                                          as completeness_ratio,
    count_if(not is_status_ok)                                         as status_warnings,
    count_if(voltage_v < {{ lo }} or voltage_v > {{ hi }})             as voltage_out_of_band,
    round(min(voltage_v), 1)                                           as min_voltage_v,
    round(max(voltage_v), 1)                                           as max_voltage_v,
    case
        when count(*) < 96 * 0.9 or count_if(voltage_v < {{ lo }} or voltage_v > {{ hi }}) > 4 then 'RED'
        when count(*) < 96 or count_if(not is_status_ok) > 0                                     then 'AMBER'
        else 'GREEN'
    end                                                                as dq_status
from r
group by meter_id, event_date
