/*
    Integridade referencial em chave composta: toda linha do fato precisa
    achar sua natureza jurídica e seu porte na dimensão da MESMA competência.
    Se este teste falhar, alguma empresa sumiria de um relatório com join.
*/

with orfas_natureza as (

    select
        f.competencia,
        'natureza_juridica' as dimensao,
        f.natureza_juridica_codigo as codigo_orfao
    from {{ ref('fct_empresas') }} f
    left join {{ ref('dim_natureza_juridica') }} d
        on  d.competencia = f.competencia
        and d.natureza_juridica_codigo = f.natureza_juridica_codigo
    where d.natureza_juridica_codigo is null

),

orfas_porte as (

    select
        f.competencia,
        'porte' as dimensao,
        f.porte_codigo as codigo_orfao
    from {{ ref('fct_empresas') }} f
    left join {{ ref('dim_porte_empresa') }} d
        on  d.competencia = f.competencia
        and d.porte_codigo = f.porte_codigo
    where d.porte_codigo is null

)

select * from orfas_natureza
union all
select * from orfas_porte
