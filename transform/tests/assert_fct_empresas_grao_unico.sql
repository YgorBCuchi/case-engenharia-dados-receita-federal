/*
    Grão declarado de fct_empresas: uma linha por (competência, cnpj_basico).
    Sem dbt_utils no projeto — o teste de chave composta é escrito à mão,
    o que também evita depender do hub do dbt em tempo de build.
*/

select
    competencia,
    cnpj_basico,
    count(*) as ocorrencias
from {{ ref('fct_empresas') }}
group by 1, 2
having count(*) > 1
