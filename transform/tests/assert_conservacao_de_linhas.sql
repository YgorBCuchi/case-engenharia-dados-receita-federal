/*
    Nenhuma linha pode evaporar entre a staging e as camadas de consumo.
    publicadas + rejeitadas tem de ser exatamente o que veio no arquivo.

    Esse é o teste que impede o erro mais caro desse tipo de pipeline:
    um filtro silencioso que some com registros e ninguém percebe.
*/

with staging as (

    select _competencia as competencia, count(*) as linhas
    from {{ ref('stg_cnpj__empresas') }}
    group by 1

),

consumo as (

    select
        competencia,
        count(*) filter (where linha_valida)     as publicadas,
        count(*) filter (where not linha_valida) as rejeitadas
    from {{ ref('int_cnpj__empresas') }}
    group by 1

)

select
    b.competencia,
    b.linhas                          as linhas_staging,
    c.publicadas + c.rejeitadas       as linhas_contabilizadas
from staging b
join consumo c using (competencia)
where b.linhas <> c.publicadas + c.rejeitadas
