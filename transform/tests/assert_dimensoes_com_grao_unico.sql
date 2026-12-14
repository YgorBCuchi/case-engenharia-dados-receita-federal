/*
    Dimensão com chave duplicada multiplica linha de fato no join e infla
    silenciosamente qualquer soma de capital social.
*/

with natureza as (

    select competencia, 'natureza_juridica' as dimensao, natureza_juridica_codigo as codigo, count(*) as n
    from {{ ref('dim_natureza_juridica') }}
    group by 1, 2, 3
    having count(*) > 1

),

porte as (

    select competencia, 'porte' as dimensao, porte_codigo as codigo, count(*) as n
    from {{ ref('dim_porte_empresa') }}
    group by 1, 2, 3
    having count(*) > 1

)

select * from natureza
union all
select * from porte
