"""Lint-only stand-ins for dbt_utils macros, so sqlfluff's jinja templater can render models
without a warehouse connection. Never used by dbt itself."""


def generate_surrogate_key(field_list):
    return "md5(concat_ws('-', " + ", ".join(field_list) + "))"


def date_spine(datepart, start_date, end_date):
    return "select dateadd(day, seq4(), current_date()) as date_day from table(generator(rowcount => 10))"
