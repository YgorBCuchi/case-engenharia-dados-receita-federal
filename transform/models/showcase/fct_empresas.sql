{{
    config(
        materialized="incremental",
        unique_key="competencia",
        incremental_strategy="delete+insert",
        description="Tabela de consumo: uma empresa (CNPJ básico) por competência."
    )
}}

/*
    SHOWCASE — o que o analista consulta.

    Grão: uma linha por (competência, cnpj_basico). Chave natural, sem
    surrogate key: o CNPJ básico já é estável, único e legível por quem
    escreve a query.

    Carga: delete+insert pela competência. Rodar outubro de novo apaga
    outubro inteiro e reinsere; linhas que sumiram da origem somem daqui
    também, e setembro fica intacto. É o comportamento certo para uma fonte
    que republica a base inteira todo mês em vez de mandar deltas.

    As chaves de dimensão já saem resolvidas para o membro desconhecido,
    então qualquer join com as dimensões é um inner join seguro.
*/

{% set codigo_nulo = "(nulo)" %}

with validas as (

    select * from {{ ref('int_cnpj__empresas') }}
    where linha_valida

    {% if is_incremental() %}
        and competencia = '{{ var("competencia") }}'
    {% endif %}

)

select
    -- chaves
    competencia,
    cnpj_basico,
    coalesce(natureza_juridica_codigo, '{{ codigo_nulo }}') as natureza_juridica_codigo,
    coalesce(porte_codigo, '{{ codigo_nulo }}')             as porte_codigo,
    qualificacao_responsavel_codigo,

    -- atributos
    razao_social,
    ente_federativo_responsavel,
    cnpj_basico_alfanumerico,

    -- métrica
    capital_social,
    capital_social is null as capital_social_nao_informado,

    -- lacunas conhecidas da linha, para quem quiser filtrar
    alertas,

    -- proveniência
    _arquivo_origem,
    _sha256_origem,
    _ingerido_em,
    _hash_linha

from validas
