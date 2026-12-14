/*
    Qualidade de dado de fonte pública oscila. O pipeline tolera ruído, mas
    não tolera degradação silenciosa: acima do limite configurado em
    `limite_rejeicao_pct`, a execução falha e alguém precisa olhar antes de
    o mart ser considerado publicável.
*/

select
    competencia,
    linhas_origem,
    linhas_rejeitadas,
    pct_rejeicao,
    {{ var('limite_rejeicao_pct') }} as limite_configurado
from {{ ref('aud_resumo_carga') }}
where pct_rejeicao > {{ var('limite_rejeicao_pct') }}
