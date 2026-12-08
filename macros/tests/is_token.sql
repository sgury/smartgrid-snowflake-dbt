{#  Zero-leakage key check: value must be a localmask token like ~[METER_38DF8E2A]~, never a raw id.
    Snowflake REGEXP_LIKE matches the whole string. #}
{% test is_token(model, column_name, prefix) %}
select {{ column_name }}
from {{ model }}
where {{ column_name }} is not null
  and not regexp_like({{ column_name }}, '~\\[{{ prefix }}_[0-9A-F]+\\]~')
{% endtest %}
