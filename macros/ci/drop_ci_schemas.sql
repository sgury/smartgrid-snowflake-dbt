{#
    Drop every schema created by a PR run (prefix match), e.g. on PR close:
      dbt run-operation drop_ci_schemas --args '{prefix: ci_pr_42}' --target ci
#}
{% macro drop_ci_schemas(prefix) %}
    {% if not prefix.lower().startswith('ci_') %}
        {{ exceptions.raise_compiler_error("Refusing to drop schemas not starting with 'ci_'") }}
    {% endif %}
    {% set schemas = run_query(
        "select schema_name from " ~ target.database ~ ".information_schema.schemata "
        ~ "where schema_name ilike '" ~ prefix ~ "%'"
    ) %}
    {% for row in schemas %}
        {% do log("dropping schema " ~ row[0], info=true) %}
        {% do run_query("drop schema if exists " ~ target.database ~ "." ~ row[0] ~ " cascade") %}
    {% endfor %}
{% endmacro %}
