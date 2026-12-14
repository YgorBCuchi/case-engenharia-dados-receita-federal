#!/usr/bin/env bash
# Executa o pipeline inteiro de uma competência, sem UI.
# É o que roda em `make run`, `make demo` e na CI.
set -euo pipefail

COMPETENCIA="${CNPJ_COMPETENCIA:-2026-10}"

# O DuckDB não cria o diretório do arquivo de banco, e o bind mount do
# compose esconde o mkdir feito na imagem. Barato garantir aqui.
mkdir -p "${CNPJ_DIR_RAW:-/app/data/raw}" "${CNPJ_DIR_WAREHOUSE:-/app/data/warehouse}"

echo "==> Competência: ${COMPETENCIA}  (modo demo: ${CNPJ_MODO_DEMO:-0})"
dagster asset materialize --select '*' --partition "${COMPETENCIA}" -m orchestration

echo
echo "==> Resumo da carga"
python scripts/consultar.py analytics/resumo_carga.sql
