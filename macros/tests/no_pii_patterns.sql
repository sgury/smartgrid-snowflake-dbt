{#
    Model-level leakage audit: discovers EVERY string column at run time and searches it for raw PII
    shapes – email, Israeli mobile, IBAN, 9-digit national id, IPv4. One failing row per hit.
    If a future column slips through un-tokenized, CI fails before anyone queries it.
#}
{% test no_pii_patterns(model) %}
{%- set patterns = {
    'email':          '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\\\.[A-Za-z]{2,}',
    'il_mobile':      '(\\\\+972|0)5[0-9]-?[0-9]{7}',
    'iban':           '[A-Z]{2}[0-9]{2}[A-Z0-9]{11,30}',
    'national_id_9d': '(^|[^0-9])[0-9]{9}([^0-9]|$)',
    'ipv4':           '([0-9]{1,3}\\\\.){3}[0-9]{1,3}'
} -%}
{%- set cols = [] -%}
{%- if execute -%}
    {%- for c in adapter.get_columns_in_relation(model) -%}
        {%- if c.is_string() -%}{%- do cols.append(c.name) -%}{%- endif -%}
    {%- endfor -%}
{%- endif -%}
{%- if cols | length == 0 %}
select null as column_name where false
{%- else -%}
{%- for col in cols %}
{%- for name, rx in patterns.items() %}
select '{{ col }}' as column_name, '{{ name }}' as pattern, "{{ col }}"::varchar as sample_value
from {{ model }}
where regexp_instr("{{ col }}", '{{ rx }}') > 0
{% if not loop.last %}union all{% endif %}
{%- endfor %}
{% if not loop.last %}union all{% endif %}
{%- endfor %}
{%- endif %}
{% endtest %}
