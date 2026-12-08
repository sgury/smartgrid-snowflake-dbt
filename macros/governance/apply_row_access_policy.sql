{#  Attach the regional row access policy (setup/01_platform.sql) to a model's region column.  #}
{% macro apply_row_access_policy(column='region') %}
    {%- if target.name in var('governance_targets') -%}
        alter table {{ this }} add row access policy smartgrid.governance.rap_region on ({{ column }})
    {%- else -%}
        select 1 /* row access skipped on target {{ target.name }} */
    {%- endif -%}
{% endmacro %}
