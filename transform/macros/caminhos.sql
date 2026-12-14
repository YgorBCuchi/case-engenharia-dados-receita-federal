{#
  Localização dos arquivos que a camada staging lê.

  A extração deixa os arquivos em:
      <CNPJ_DIR_RAW>/<competência>/Empresas0.zip.sha256
      <CNPJ_DIR_RAW>/<competência>/csv/*EMPRECSV

  O nome do CSV dentro do zip muda a cada competência
  (K3241.K03200Y0.D51011.EMPRECSV), então nunca o escrevemos: usamos glob
  pelo sufixo, que é a parte estável do nome.
#}

{% macro dir_raw() -%}
    {{ env_var('CNPJ_DIR_RAW', '/app/data/raw') }}
{%- endmacro %}


{% macro glob_csv(sufixo) -%}
    {#-
      Execução incremental: lê só a competência do run.
      Full refresh: lê todas as competências presentes em disco, para
      reconstruir o histórico sem baixar nada de novo.
    -#}
    {%- if is_incremental() -%}
        {{ dir_raw() }}/{{ var('competencia') }}/csv/*{{ sufixo }}
    {%- else -%}
        {{ dir_raw() }}/*/csv/*{{ sufixo }}
    {%- endif -%}
{%- endmacro %}


{% macro competencia_do_csv(coluna) -%}
    {#- O caminho é .../<competência>/csv/<arquivo> -#}
    regexp_extract({{ coluna }}, '([0-9]{4}-[0-9]{2})/csv/[^/]+$', 1)
{%- endmacro %}
