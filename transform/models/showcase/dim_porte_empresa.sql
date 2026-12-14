{{
    config(
        materialized="table",
        description="Dimensão de porte da empresa por competência, a partir do seed de domínio."
    )
}}

/*
    Grão: uma linha por (competência, código de porte).
    Mesma política de membro desconhecido da dimensão de natureza jurídica.
*/

{% set codigo_nulo = "(nulo)" %}

with competencias as (

    select distinct competencia from {{ ref('int_cnpj__empresas') }}

),

dominio as (

    select
        c.competencia,
        p.porte_codigo,
        p.porte_descricao,
        p.porte_ordem,
        'seed_layout_receita' as origem_codigo
    from competencias c
    cross join {{ ref('porte_empresa') }} p

),

observado as (

    select distinct competencia, porte_codigo
    from {{ ref('int_cnpj__empresas') }}
    where linha_valida
      and porte_codigo is not null

),

orfaos as (

    select
        o.competencia,
        o.porte_codigo,
        'Código ' || o.porte_codigo || ' fora do layout publicado' as porte_descricao,
        98 as porte_ordem,
        'observado_fora_do_layout' as origem_codigo
    from observado o
    left join dominio d
        on  d.competencia = o.competencia
        and d.porte_codigo = o.porte_codigo
    where d.porte_codigo is null

),

membro_nulo as (

    select
        competencia,
        '{{ codigo_nulo }}'        as porte_codigo,
        'Não preenchido na origem' as porte_descricao,
        100                        as porte_ordem,
        'membro_desconhecido'      as origem_codigo
    from competencias

)

select * from dominio
union all
select * from orfaos
union all
select * from membro_nulo
