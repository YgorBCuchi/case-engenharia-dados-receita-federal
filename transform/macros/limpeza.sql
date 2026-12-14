{#
  Macros de limpeza. Centralizar as regras aqui faz com que "o que é um valor
  vazio" ou "como se lê um decimal da Receita" tenha uma definição só no
  projeto inteiro, testável por unit test do dbt.
#}

{% macro texto_limpo(coluna) -%}
    nullif(trim({{ coluna }}), '')
{%- endmacro %}


{% macro codigo_padronizado(coluna, tamanho) -%}
    {#- Códigos de domínio vêm como texto e às vezes sem o zero à esquerda. -#}
    case
        when nullif(trim({{ coluna }}), '') is null then null
        else lpad(trim({{ coluna }}), {{ tamanho }}, '0')
    end
{%- endmacro %}


{% macro regra(condicao, rotulo) -%}
    {#-
      Devolve ['rotulo'] quando a condição é verdadeira e [] caso contrário.
      Concatenando várias chamadas monta-se a lista de motivos/alertas de uma
      linha sem lambda e sem depender da versão do engine.
    -#}
    (case when {{ condicao }} then ['{{ rotulo }}'] else []::varchar[] end)
{%- endmacro %}
