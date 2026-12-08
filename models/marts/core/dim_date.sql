with spine as (
    {{ dbt_utils.date_spine(datepart="day", start_date="to_date('2026-01-01')",
                            end_date="dateadd(day, 1, current_date())") }}
)

select
    date_day::date                       as date_day,
    year(date_day)                       as year,
    month(date_day)                      as month,
    monthname(date_day)                  as month_name,
    dayname(date_day)                    as day_name,
    dayofweekiso(date_day) in (5, 6)     as is_weekend_il      -- Israel: Fri + Sat
from spine
