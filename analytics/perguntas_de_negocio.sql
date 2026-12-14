-- ===========================================================================
-- As duas perguntas do case, escritas contra a base entregue.
--
-- O case não pedia estas consultas — o objetivo era deixar o dado modelado
-- para que fossem simples de escrever. Elas estão aqui como prova disso e
-- como ponto de partida para quem for explorar a base.
--
-- Rodar:  make sql          (abre o DuckDB CLI no warehouse)
--         .read analytics/perguntas_de_negocio.sql
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- 1. Quais naturezas jurídicas concentram mais empresas, e qual o capital
--    social total e médio de cada uma?
--
--    Nota: a média ignora empresas sem capital informado (NULL), que é o
--    comportamento correto — zero e "não informado" não são a mesma coisa.
--    A coluna empresas_sem_capital_informado deixa isso explícito.
-- ---------------------------------------------------------------------------
select
    d.natureza_juridica_codigo,
    d.natureza_juridica_descricao,
    count(*)                                                   as empresas,
    sum(f.capital_social)                                      as capital_social_total,
    round(avg(f.capital_social), 2)                            as capital_social_medio,
    round(median(f.capital_social), 2)                         as capital_social_mediano,
    count(*) filter (where f.capital_social_nao_informado)      as empresas_sem_capital_informado
from showcase.fct_empresas f
join showcase.dim_natureza_juridica d
    on  d.competencia              = f.competencia
    and d.natureza_juridica_codigo = f.natureza_juridica_codigo
where f.competencia = '2026-10'
group by 1, 2
order by empresas desc;


-- ---------------------------------------------------------------------------
-- 2a. Como o capital social se distribui por porte da empresa?
--     Soma, média e quartis — a média sozinha engana numa distribuição de
--     cauda tão longa quanto a do capital social.
-- ---------------------------------------------------------------------------
select
    p.porte_codigo,
    p.porte_descricao,
    p.porte_ordem,
    count(*)                                              as empresas,
    sum(f.capital_social)                                 as capital_social_total,
    round(avg(f.capital_social), 2)                       as capital_social_medio,
    round(quantile_cont(f.capital_social, 0.25), 2)       as p25,
    round(median(f.capital_social), 2)                    as mediana,
    round(quantile_cont(f.capital_social, 0.75), 2)       as p75,
    max(f.capital_social)                                 as capital_social_maximo
from showcase.fct_empresas f
join showcase.dim_porte_empresa p
    on  p.competencia = f.competencia
    and p.porte_codigo = f.porte_codigo
where f.competencia = '2026-10'
group by 1, 2, 3
order by p.porte_ordem;


-- ---------------------------------------------------------------------------
-- 2b. Quais são as empresas de maior capital social em cada porte?
-- ---------------------------------------------------------------------------
with ranqueado as (
    select
        p.porte_descricao,
        p.porte_ordem,
        f.cnpj_basico,
        f.razao_social,
        f.capital_social,
        row_number() over (
            partition by f.porte_codigo
            order by f.capital_social desc nulls last, f.cnpj_basico
        ) as posicao
    from showcase.fct_empresas f
    join showcase.dim_porte_empresa p
        on  p.competencia = f.competencia
        and p.porte_codigo = f.porte_codigo
    where f.competencia = '2026-10'
)
select porte_descricao, posicao, cnpj_basico, razao_social, capital_social
from ranqueado
where posicao <= 10
order by porte_ordem, posicao;


-- ---------------------------------------------------------------------------
-- Extra: saúde da carga. É a primeira consulta a rodar depois do pipeline.
-- ---------------------------------------------------------------------------
select * from showcase.aud_resumo_carga order by competencia desc;

-- Extra: o que foi para a quarentena e por quê.
select motivos_texto, count(*) as linhas
from showcase.aud_empresas_rejeitadas
where competencia = '2026-10'
group by 1
order by linhas desc;

-- Extra: adoção do CNPJ alfanumérico, emitido pela Receita desde 31/07/2026.
select
    competencia,
    count(*) filter (where cnpj_basico_alfanumerico) as empresas_alfanumericas,
    count(*)                                         as empresas_total
from showcase.fct_empresas
group by 1
order by 1;
