#!/usr/bin/env bash
# Deixa o Codespace pronto para uso em um comando só: roda o pipeline inteiro
# com a amostra sintética, sem depender de rede nem do arquivo de 200 MB.
set -euo pipefail

echo "Preparando o ambiente…"
dbt parse --project-dir /app/transform --profiles-dir /app/transform >/dev/null

echo "Rodando o pipeline com a amostra (modo demo)…"
CNPJ_MODO_DEMO=1 CNPJ_MINIMO_LINHAS=100 /app/scripts/rodar_pipeline.sh

cat <<'FIM'

Pronto.
  - UI do Dagster:  porta 3000 (aba Ports)
  - Consultas:      analytics/perguntas_de_negocio.sql
  - Dados reais:    ./scripts/rodar_pipeline.sh   (sem CNPJ_MODO_DEMO)
FIM
