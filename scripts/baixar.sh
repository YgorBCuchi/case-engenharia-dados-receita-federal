#!/usr/bin/env bash
#
# Extração dos Dados Públicos do CNPJ.
#
# Este é o único passo do pipeline que não é SQL, e existe por um motivo
# técnico: o DuckDB lê CSV comprimido em gzip e zstd, mas não em zip — com
# zip ele responde "compression type not supported". Alguém precisa buscar o
# arquivo e abrir. Depois daqui, tudo é SQL.
#
# O que o script garante para a camada staging:
#   data/raw/<competência>/Empresas0.zip          arquivo original
#   data/raw/<competência>/Empresas0.zip.sha256   hash, para rastreabilidade
#   data/raw/<competência>/csv/*EMPRECSV          CSV pronto para o read_csv
#
# Uso:
#   scripts/baixar.sh                 competência padrão (2026-10)
#   scripts/baixar.sh 2026-11         outra competência
#   CNPJ_MODO_DEMO=1 scripts/baixar.sh   usa a amostra do repositório

set -euo pipefail

COMPETENCIA="${1:-${CNPJ_COMPETENCIA:-2026-10}}"
DIR_RAW="${CNPJ_DIR_RAW:-data/raw}"
# Dez/2026: a Receita migrou para o SERPRO+ (Nextcloud) e o caminho antigo
# /dados/cnpj/dados_abertos_cnpj passou a devolver 404. O sufixo
# /<competência>/<arquivo> não mudou, só a base.
URL_BASE="${CNPJ_URL_BASE:-https://arquivos.receitafederal.gov.br/public.php/dav/files/YggdBLfdninEJX9}"
MODO_DEMO="${CNPJ_MODO_DEMO:-0}"
RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ ! "$COMPETENCIA" =~ ^[0-9]{4}-(0[1-9]|1[0-2])$ ]]; then
    echo "ERRO: competência inválida '$COMPETENCIA'. Use AAAA-MM, ex.: 2026-10." >&2
    exit 2
fi

DESTINO="$DIR_RAW/$COMPETENCIA"
mkdir -p "$DESTINO/csv"

log() { printf '%s | %s\n' "$(date +%H:%M:%S)" "$*"; }

# ---------------------------------------------------------------------------
# obtem <arquivo-zip> <obrigatoria:0|1>
#
# Idempotente: se o zip já está em disco e confere com o .sha256 gravado,
# não baixa de novo. Reexecutar o pipeline não custa 200 MB de rede.
# ---------------------------------------------------------------------------
obtem() {
    local arquivo="$1" obrigatoria="$2"
    local zip="$DESTINO/$arquivo"
    local hash="$zip.sha256"

    # O manifesto guarda o nome relativo do arquivo, então a verificação
    # precisa rodar de dentro da pasta da competência.
    if [[ -f "$zip" && -f "$hash" ]] \
       && ( cd "$DESTINO" && sha256sum --status -c "$arquivo.sha256" ) 2>/dev/null; then
        log "$arquivo já presente e íntegro; pulando download."
    elif [[ "$MODO_DEMO" == "1" ]]; then
        local amostra="$RAIZ/tests/fixtures/$arquivo"
        if [[ ! -f "$amostra" ]]; then
            echo "ERRO: modo demo ligado mas a amostra $amostra não existe." >&2
            return 1
        fi
        log "modo demo: copiando a amostra $arquivo."
        cp "$amostra" "$zip"
        ( cd "$DESTINO" && sha256sum "$arquivo" > "$arquivo.sha256" )
    else
        log "baixando $arquivo da competência $COMPETENCIA."
        # --retry cobre falha de rede; --fail transforma 404 em erro de saída,
        # para a competência não publicada não virar um zip de 0 byte.
        if ! curl --fail --location --silent --show-error \
                  --retry 3 --retry-delay 5 --retry-connrefused \
                  --output "$zip.part" "$URL_BASE/$COMPETENCIA/$arquivo"; then
            rm -f "$zip.part"
            return 1
        fi
        mv "$zip.part" "$zip"   # escrita atômica: nada de zip truncado
        ( cd "$DESTINO" && sha256sum "$arquivo" > "$arquivo.sha256" )
    fi

    log "descompactando $arquivo."
    unzip -o -q "$zip" -d "$DESTINO/csv"
    return 0
}

# --- Empresas: fonte obrigatória -------------------------------------------
if ! obtem "Empresas0.zip" 1; then
    echo "ERRO: não foi possível obter Empresas0.zip da competência $COMPETENCIA." >&2
    echo "      Confira se a competência já foi publicada pela Receita." >&2
    exit 1
fi

# --- Naturezas: tabela de domínio, fonte opcional ---------------------------
# Se a Receita não publicar, o pipeline segue e a dimensão fica sem descrição,
# em vez de derrubar a base inteira. Gravamos um CSV vazio para o glob da
# camada staging continuar casando — sem isso o read_csv falharia por não
# encontrar arquivo nenhum.
if ! obtem "Naturezas.zip" 0; then
    log "AVISO: tabela de domínio indisponível; seguindo sem descrição de natureza jurídica."
    # Uma linha com código vazio: o glob da staging casa, e o modelo descarta
    # a linha porque filtra código nulo. Resultado: dimensão sem descrição,
    # pipeline de pé.
    printf '"";""\r\n' > "$DESTINO/csv/VAZIO.NATJUCSV"
fi

log "pronto. Arquivos em $DESTINO"
ls -la "$DESTINO/csv"
