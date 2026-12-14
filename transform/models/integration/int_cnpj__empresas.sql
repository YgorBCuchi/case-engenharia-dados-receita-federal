{{
    config(
        materialized="view",
        description="Empresas tipadas e com as regras de qualidade aplicadas. Nenhuma linha é descartada."
    )
}}

/*
    INTEGRATION — tipar e julgar, em três etapas.

    `tipado`   converte texto em dado: trim, string vazia vira NULL, decimal
               com vírgula vira DECIMAL, código ganha zero à esquerda.
    `ordenado` numera as ocorrências de cada raiz de CNPJ na competência,
               que é como a duplicidade é detectada.
    `avaliado` decide o que entra no showcase, anexando a cada linha os
               motivos de rejeição e os alertas.

    Nenhuma linha some aqui: `linha_valida` separa showcase de quarentena.
    O showcase consome as válidas, a auditoria consome as rejeitadas, e as
    duas somam o total da staging — há um teste garantindo isso.

    Motivo de rejeição = o registro não é utilizável como fato.
    Alerta = o registro é utilizável, mas tem lacuna.
*/

with tipado as (

    select
        _competencia                                             as competencia,
        upper({{ texto_limpo('cnpj_basico') }})                  as cnpj_basico,
        {{ texto_limpo('razao_social') }}                        as razao_social,
        {{ codigo_padronizado('natureza_juridica', 4) }}         as natureza_juridica_codigo,
        {{ codigo_padronizado('qualificacao_responsavel', 2) }}  as qualificacao_responsavel_codigo,
        {{ codigo_padronizado('porte_empresa', 2) }}             as porte_codigo,
        {{ texto_limpo('ente_federativo_responsavel') }}         as ente_federativo_responsavel,

        -- A Receita publica o capital social com vírgula decimal e sem
        -- separador de milhar: "1500000,00". try_cast devolve NULL em vez de
        -- quebrar a carga quando aparece lixo — o registro vai para a
        -- quarentena, não para o chão.
        try_cast(replace(nullif(trim(capital_social), ''), ',', '.') as decimal(18, 2))
            as capital_social,

        -- O texto cru do capital distingue "veio vazio" de "veio preenchido
        -- mas ilegível". Sem ele os dois viram NULL e a quarentena não sabe
        -- de quem reclamar.
        {{ texto_limpo('capital_social') }}                      as capital_social_bruto,

        -- Desde 31/07/2026 a Receita emite CNPJ alfanumérico. Marcar o
        -- registro é mais útil do que tentar "corrigi-lo": permite medir a
        -- adoção e provar que a base não assume CNPJ numérico.
        coalesce(regexp_matches(trim(cnpj_basico), '[A-Za-z]'), false)
            as cnpj_basico_alfanumerico,

        _arquivo_origem,
        _sha256_origem,
        _ingerido_em,
        _hash_linha

    from {{ ref('stg_cnpj__empresas') }}

),

ordenado as (

    select
        *,
        -- O case externo evita que todas as linhas sem CNPJ caiam no mesmo
        -- grupo do partition by e sejam marcadas como duplicadas umas das
        -- outras. Elas não são duplicadas: elas não têm chave.
        case
            when cnpj_basico is null then 1
            else row_number() over (
                partition by competencia, cnpj_basico
                order by _hash_linha
            )
        end as ocorrencia_cnpj
    from tipado

),

avaliado as (

    select
        *,

        -- Listas montadas por concatenação condicional: lê como uma lista de
        -- regras e funciona em qualquer versão do engine.
        {{ regra('cnpj_basico is null', 'cnpj_basico_ausente') }}
        -- 8 caracteres alfanuméricos. Não exigimos dígitos: ver a seção
        -- sobre CNPJ alfanumérico no README.
        || {{ regra("cnpj_basico is not null and not regexp_full_match(cnpj_basico, '[A-Z0-9]{8}')", 'cnpj_basico_formato_invalido') }}
        || {{ regra('ocorrencia_cnpj > 1', 'cnpj_basico_duplicado') }}
        -- Veio preenchido na origem mas não é um número: perder isso em
        -- silêncio distorceria a soma de capital social.
        || {{ regra('capital_social_bruto is not null and capital_social is null', 'capital_social_ilegivel') }}
            as motivos_rejeicao,

        {{ regra('razao_social is null', 'razao_social_ausente') }}
        || {{ regra('natureza_juridica_codigo is null', 'natureza_juridica_ausente') }}
        || {{ regra('porte_codigo is null', 'porte_ausente') }}
        || {{ regra('capital_social_bruto is null', 'capital_social_ausente') }}
        || {{ regra('capital_social < 0', 'capital_social_negativo') }}
            as alertas

    from ordenado

)

select
    *,
    len(motivos_rejeicao) = 0 as linha_valida
from avaliado
