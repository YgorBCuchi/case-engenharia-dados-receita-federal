{{
    config(
        materialized="incremental",
        unique_key="_competencia",
        incremental_strategy="delete+insert",
        description="Cópia fiel do arquivo de Empresas da Receita, tudo em texto, com proveniência."
    )
}}

/*
    STAGING — a cópia fiel da origem.

    Lê o CSV direto do disco com read_csv. Não existe etapa de carga em
    Python: o próprio dbt é quem traz o dado para dentro do banco.

    Regras desta camada:
      - toda coluna é VARCHAR. Nenhuma conversão, nenhum descarte.
      - nenhum filtro de qualidade. Julgar é trabalho da integration.
      - cada linha carrega de onde veio: competência, arquivo, hash do zip
        de origem e um hash da própria linha.

    Carga por competência: delete+insert em _competencia. Reprocessar
    outubro apaga outubro inteiro e reinsere; setembro fica intacto.
*/

-- depends_on: {{ source('receita', 'arquivos') }}
-- (dependência declarada: os arquivos precisam existir antes desta leitura)

with origem as (

    select *
    from read_csv(
        '{{ glob_csv("EMPRECSV") }}',
        delim         = ';',
        quote         = '"',
        escape        = '"',
        header        = false,
        -- A Receita publica em ISO-8859-1. Ler como UTF-8 encheria a base
        -- de "Ã§" e o problema só apareceria na apresentação.
        encoding      = 'latin-1',
        ignore_errors = false,
        filename      = true,
        -- Os arquivos não têm cabeçalho: esta estrutura É o contrato com a
        -- fonte. Usamos `columns` e não `names` de propósito: com `names` o
        -- DuckDB aceita em silêncio uma coluna a mais na origem; com
        -- `columns` ele falha na leitura. Se a Receita mudar o layout, o
        -- pipeline para aqui, e não três camadas adiante com dado torto.
        columns       = {
            'cnpj_basico':                 'VARCHAR',
            'razao_social':                'VARCHAR',
            'natureza_juridica':           'VARCHAR',
            'qualificacao_responsavel':    'VARCHAR',
            'capital_social':              'VARCHAR',
            'porte_empresa':               'VARCHAR',
            'ente_federativo_responsavel': 'VARCHAR'
        }
    )

),

-- O manifesto gravado pela extração (sha256sum do zip). Amarra cada linha
-- publicada ao arquivo exato que a originou.
manifesto as (

    select
        -- o caminho é .../<competência>/Empresas0.zip.sha256
        regexp_extract(filename, '([0-9]{4}-[0-9]{2})/[^/]+$', 1) as _competencia,
        -- o conteúdo é "<hash>  <arquivo>"
        split_part(trim(content), ' ', 1)                         as _sha256_origem
    from read_text(
        {%- if is_incremental() %}
        '{{ dir_raw() }}/{{ var("competencia") }}/Empresas0.zip.sha256'
        {%- else %}
        '{{ dir_raw() }}/*/Empresas0.zip.sha256'
        {%- endif %}
    )

)

select
    o.cnpj_basico,
    o.razao_social,
    o.natureza_juridica,
    o.qualificacao_responsavel,
    o.capital_social,
    o.porte_empresa,
    o.ente_federativo_responsavel,

    {{ competencia_do_csv('o.filename') }}  as _competencia,
    regexp_extract(o.filename, '[^/]+$')    as _arquivo_origem,
    m._sha256_origem,
    current_timestamp                       as _ingerido_em,
    md5(concat_ws('|',
        coalesce(o.cnpj_basico, ''),
        coalesce(o.razao_social, ''),
        coalesce(o.natureza_juridica, ''),
        coalesce(o.qualificacao_responsavel, ''),
        coalesce(o.capital_social, ''),
        coalesce(o.porte_empresa, ''),
        coalesce(o.ente_federativo_responsavel, '')
    ))                                      as _hash_linha

from origem o
left join manifesto m
    on m._competencia = {{ competencia_do_csv('o.filename') }}
