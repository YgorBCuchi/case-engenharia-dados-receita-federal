/*
    Arquivo truncado é a falha silenciosa mais comum numa extração por HTTP:
    o download corta no meio, o zip abre, e a base publica um terço das
    empresas sem ninguém notar.

    O mínimo é configurável porque a amostra do modo demo tem ~5 mil linhas
    e o arquivo real da Receita tem milhões:
        dbt build --vars '{minimo_linhas: 1000000}'
*/

select
    _competencia                      as competencia,
    count(*)                          as linhas,
    {{ var('minimo_linhas') }}        as minimo_esperado
from {{ ref('stg_cnpj__empresas') }}
group by 1
having count(*) < {{ var('minimo_linhas') }}
