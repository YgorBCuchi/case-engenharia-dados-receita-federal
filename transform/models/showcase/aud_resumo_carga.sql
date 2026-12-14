{{
    config(
        materialized="table",
        description="Uma linha por competência: o que entrou, o que foi rejeitado e quais lacunas restaram."
    )
}}

/*
    O relatório que alguém olha depois que o pipeline roda. Se a taxa de
    rejeição saltar de 0,1% para 3% no mês que vem, aparece aqui — e o teste
    `assert_rejeicao_dentro_do_limite` derruba a execução antes disso virar
    um número errado numa apresentação.
*/

with base as (

    select * from {{ ref('int_cnpj__empresas') }}

),

agregado as (

    select
        competencia,
        count(*)                                                     as linhas_origem,
        count(*) filter (where linha_valida)                         as linhas_publicadas,
        count(*) filter (where not linha_valida)                     as linhas_rejeitadas,
        count(*) filter (where list_contains(motivos_rejeicao, 'cnpj_basico_duplicado'))        as rej_cnpj_duplicado,
        count(*) filter (where list_contains(motivos_rejeicao, 'cnpj_basico_ausente'))          as rej_cnpj_ausente,
        count(*) filter (where list_contains(motivos_rejeicao, 'cnpj_basico_formato_invalido')) as rej_cnpj_formato,
        count(*) filter (where list_contains(motivos_rejeicao, 'capital_social_ilegivel'))      as rej_capital_ilegivel,
        count(*) filter (where linha_valida and list_contains(alertas, 'razao_social_ausente'))      as alerta_razao_social,
        count(*) filter (where linha_valida and list_contains(alertas, 'capital_social_ausente'))    as alerta_capital_ausente,
        count(*) filter (where linha_valida and list_contains(alertas, 'capital_social_negativo'))   as alerta_capital_negativo,
        count(*) filter (where linha_valida and list_contains(alertas, 'natureza_juridica_ausente')) as alerta_natureza_ausente,
        count(*) filter (where linha_valida and cnpj_basico_alfanumerico)                            as empresas_cnpj_alfanumerico,
        sum(capital_social) filter (where linha_valida)              as capital_social_total,
        max(_ingerido_em)                                            as ingerido_em
    from base
    group by competencia

)

select
    *,
    round(100.0 * linhas_rejeitadas / nullif(linhas_origem, 0), 4) as pct_rejeicao
from agregado
