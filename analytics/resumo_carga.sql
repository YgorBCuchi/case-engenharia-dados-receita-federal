-- Saúde da última carga. É a primeira consulta a rodar depois do pipeline.
select
    competencia,
    linhas_origem,
    linhas_publicadas,
    linhas_rejeitadas,
    pct_rejeicao,
    empresas_cnpj_alfanumerico,
    capital_social_total
from showcase.aud_resumo_carga
order by competencia desc;
