{#
  Por padrão o dbt prefixa o schema do modelo com o schema do target
  (main_marts, main_staging...). Aqui queremos que o warehouse se leia como a
  arquitetura: bronze, staging, intermediate, marts, auditoria.
#}
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}
        {{ target.schema }}
    {%- else -%}
        {{ custom_schema_name | trim }}
    {%- endif -%}
{%- endmacro %}
