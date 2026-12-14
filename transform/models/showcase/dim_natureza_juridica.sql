{{
    config(
        materialized="table",
        description="Dimensão de natureza jurídica por competência, com membro desconhecido garantido."
    )
}}

/*
    Grão: uma linha por (competência, código de natureza jurídica).

    Dimensão snapshot mensal, porque a própria tabela de domínio é
    republicada todo mês e descrições podem mudar. Um fato de outubro deve
    continuar lendo a descrição que valia em outubro.

    Toda dimensão aqui carrega membros desconhecidos. Sem isso, um código que
    a Receita usa no arquivo de Empresas mas esquece de publicar na tabela de
    domínio faria a empresa sumir num inner join, ou virar um grupo NULL na
    resposta da pergunta de negócio. Aqui ela aparece, rotulada.
*/

{% set codigo_nulo = "(nulo)" %}

-- A tabela de domínio já chega pequena e única, mas a origem é pública:
-- deduplicamos por garantia, mantendo a descrição mais recente de cada código.
with dominio as (

    select
        competencia,
        natureza_juridica_codigo,
        natureza_juridica_descricao,
        'tabela_receita' as origem_codigo
    from (
        select
            _competencia                           as competencia,
            {{ codigo_padronizado('codigo', 4) }}  as natureza_juridica_codigo,
            {{ texto_limpo('descricao') }}         as natureza_juridica_descricao,
            row_number() over (
                partition by _competencia, {{ codigo_padronizado('codigo', 4) }}
                order by _ingerido_em desc
            ) as ordem
        from {{ ref('stg_cnpj__naturezas_juridicas') }}
    )
    where ordem = 1
      and natureza_juridica_codigo is not null

),

observado as (

    select distinct competencia, natureza_juridica_codigo
    from {{ ref('int_cnpj__empresas') }}
    where linha_valida
      and natureza_juridica_codigo is not null

),

competencias as (

    select distinct competencia from {{ ref('int_cnpj__empresas') }}

),

-- Códigos que aparecem nas empresas e não existem na tabela de domínio.
orfaos as (

    select
        o.competencia,
        o.natureza_juridica_codigo,
        'Não informada (código ' || o.natureza_juridica_codigo || ' ausente da tabela da Receita)'
            as natureza_juridica_descricao,
        'observado_sem_descricao' as origem_codigo
    from observado o
    left join dominio d
        on  d.competencia = o.competencia
        and d.natureza_juridica_codigo = o.natureza_juridica_codigo
    where d.natureza_juridica_codigo is null

),

-- Membro desconhecido: empresas sem natureza jurídica preenchida.
membro_nulo as (

    select
        competencia,
        '{{ codigo_nulo }}'        as natureza_juridica_codigo,
        'Não preenchida na origem' as natureza_juridica_descricao,
        'membro_desconhecido'      as origem_codigo
    from competencias

)

select * from dominio
union all
select * from orfaos
union all
select * from membro_nulo
