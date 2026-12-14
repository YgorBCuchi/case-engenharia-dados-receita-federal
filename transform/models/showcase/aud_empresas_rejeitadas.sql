{{
    config(
        materialized="incremental",
        unique_key="competencia",
        incremental_strategy="delete+insert",
        description="Quarentena: linhas que não entraram no fato, com o motivo e o dado cru."
    )
}}

/*
    Dado ruim não vira silêncio: vira linha nesta tabela.

    Mantemos o valor como veio da origem (inclusive o capital social em
    texto), porque o objetivo aqui é permitir que alguém abra o registro,
    entenda o defeito e, se for o caso, reclame com a fonte.
*/

with rejeitadas as (

    select * from {{ ref('int_cnpj__empresas') }}
    where not linha_valida

    {% if is_incremental() %}
        and competencia = '{{ var("competencia") }}'
    {% endif %}

)

select
    competencia,
    _hash_linha,
    motivos_rejeicao,
    len(motivos_rejeicao)                        as qtd_motivos,
    array_to_string(motivos_rejeicao, ', ')      as motivos_texto,

    -- dado cru, do jeito que chegou
    cnpj_basico,
    razao_social,
    natureza_juridica_codigo,
    qualificacao_responsavel_codigo,
    capital_social_bruto,
    porte_codigo,
    ente_federativo_responsavel,

    _arquivo_origem,
    _sha256_origem,
    _ingerido_em

from rejeitadas
