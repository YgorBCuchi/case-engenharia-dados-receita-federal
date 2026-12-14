{{
    config(
        materialized="incremental",
        unique_key="_competencia",
        incremental_strategy="delete+insert",
        description="Cópia fiel da tabela de domínio de natureza jurídica."
    )
}}

/*
    STAGING da tabela de domínio.

    Fonte opcional: se a Receita não publicar Naturezas.zip, a extração
    grava um CSV com uma linha de código vazio só para o glob continuar
    casando. O filtro no fim descarta essa linha, e o resultado é uma
    dimensão sem descrição — não um pipeline quebrado.
*/

-- depends_on: {{ source('receita', 'arquivos') }}
-- (dependência declarada: os arquivos precisam existir antes desta leitura)

with origem as (

    select *
    from read_csv(
        '{{ glob_csv("NATJUCSV") }}',
        delim       = ';',
        quote       = '"',
        header      = false,
        encoding    = 'latin-1',
        filename    = true,
        columns     = {'codigo': 'VARCHAR', 'descricao': 'VARCHAR'}
    )

)

select
    codigo,
    descricao,
    {{ competencia_do_csv('filename') }} as _competencia,
    regexp_extract(filename, '[^/]+$')   as _arquivo_origem,
    current_timestamp                    as _ingerido_em
from origem
where nullif(trim(codigo), '') is not null
