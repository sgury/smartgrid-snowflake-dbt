{#
    Metadata-driven governance: for every column with `meta: {pii_level: ...}` in the model YAML,
    set the Snowflake tag SMARTGRID.GOVERNANCE.PII_LEVEL. The tag carries the masking policy
    (setup/01_platform.sql), so tagging IS masking – no per-column policy wiring in dbt.
#}
{% macro apply_column_tags() %}
    {%- if target.name not in var('governance_targets') -%}
        select 1 /* governance skipped on target {{ target.name }} */
    {%- else -%}
        {%- set stmts = [] -%}
        {%- for col_name, col in model.columns.items() -%}
            {%- set lvl = (col.get('meta') or {}).get('pii_level')
                  or ((col.get('config') or {}).get('meta') or {}).get('pii_level') -%}
            {%- if lvl -%}
                {%- do stmts.append("alter table " ~ this ~ " modify column " ~ col_name
                                    ~ " set tag smartgrid.governance.pii_level = '" ~ lvl ~ "'") -%}
            {%- endif -%}
        {%- endfor -%}
        {%- if stmts | length == 0 -%}
            select 1 /* no tagged columns */
        {%- else -%}
            {{ stmts | join(';\n') }}
        {%- endif -%}
    {%- endif -%}
{% endmacro %}
