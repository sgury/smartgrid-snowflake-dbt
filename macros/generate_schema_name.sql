{#
    prod:      models land in clean schemas  →  ANALYTICS.CORE, ANALYTICS.RISK ...
    dev / ci:  everything is prefixed with the personal / PR schema  →  ANALYTICS.DBT_SHAY_CORE
#}
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- set default_schema = target.schema -%}
    {%- if custom_schema_name is none -%}
        {{ default_schema }}
    {%- elif target.name == 'prod' -%}
        {{ custom_schema_name | trim }}
    {%- else -%}
        {{ default_schema }}_{{ custom_schema_name | trim }}
    {%- endif -%}
{%- endmacro %}
