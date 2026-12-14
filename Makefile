# Atalhos do projeto. Tudo roda em container: nada precisa ser instalado
# na máquina além de Docker.
#
#   make demo   -> pipeline completo com a amostra versionada, sem rede
#   make run    -> pipeline completo com os dados reais da Receita
#   make up     -> sobe a UI do Dagster em http://localhost:3000
#
# Para outra competência:  make run COMPETENCIA=2026-11
#
# No Windows não há make: o README traz os `docker compose` equivalentes.

SHELL := /bin/bash
COMPOSE := docker compose
COMPETENCIA ?= 2026-10
EXEC = $(COMPOSE) run --rm -e CNPJ_COMPETENCIA=$(COMPETENCIA)
DEMO = -e CNPJ_MODO_DEMO=1 -e CNPJ_MINIMO_LINHAS=100

.DEFAULT_GOAL := ajuda
.PHONY: ajuda help build demo run extrair transformar up down logs teste lint sql perguntas resumo docs amostra reprocessar limpar

ajuda: ## Lista os comandos disponíveis
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) \
		| awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-14s\033[0m %s\n", $$1, $$2}'

help: ajuda

build: ## Constrói a imagem
	$(COMPOSE) build

demo: build ## Pipeline completo com a amostra sintética (sem rede, ~1 min)
	$(EXEC) $(DEMO) pipeline

run: build ## Pipeline completo com os dados reais da Receita
	$(EXEC) pipeline

extrair: build ## Só a extração (shell): baixa e descompacta a competência
	$(EXEC) pipeline ./scripts/baixar.sh $(COMPETENCIA)

transformar: build ## Só a transformação (dbt): staging, integration, showcase
	$(EXEC) pipeline dbt build --project-dir transform --profiles-dir transform \
		--vars '{competencia: $(COMPETENCIA)}'

up: build ## Sobe a UI do Dagster em http://localhost:3000
	$(COMPOSE) up -d dagster
	@echo "Dagster em http://localhost:$${PORTA_DAGSTER:-3000}"

down: ## Derruba os containers
	$(COMPOSE) down

logs: ## Acompanha os logs do Dagster
	$(COMPOSE) logs -f dagster

teste: build ## Testes do shell (pytest) e de dados (dbt)
	$(EXEC) $(DEMO) pipeline pytest -q

lint: build ## Checagem estática do Python e do shell
	$(EXEC) pipeline ruff check orchestration tests scripts
	$(EXEC) pipeline bash -n scripts/baixar.sh scripts/rodar_pipeline.sh

perguntas: ## Responde as duas perguntas de negócio a partir da base entregue
	$(EXEC) pipeline python scripts/consultar.py analytics/perguntas_de_negocio.sql

resumo: ## Mostra o resumo de carga por competência
	$(EXEC) pipeline python scripts/consultar.py analytics/resumo_carga.sql

sql: ## Abre um shell Python com o warehouse já conectado (read-only)
	$(EXEC) pipeline python -i -c "import duckdb,os;con=duckdb.connect(os.environ['CNPJ_DUCKDB_PATH'],read_only=True);print('con pronto: con.sql(...)')"

docs: build ## Gera e serve a documentação do dbt em http://localhost:8080
	$(COMPOSE) run --rm -p 8080:8080 pipeline \
		bash -lc "dbt docs generate --project-dir transform --profiles-dir transform && \
		          dbt docs serve --project-dir transform --profiles-dir transform --port 8080 --host 0.0.0.0"

amostra: ## Regenera a amostra sintética versionada no repositório
	$(EXEC) pipeline python scripts/gera_amostra.py

reprocessar: ## Reexecuta uma competência do zero (ex.: make reprocessar COMPETENCIA=2026-10)
	$(EXEC) pipeline bash -lc "\
		./scripts/baixar.sh $(COMPETENCIA) && \
		dbt build --project-dir transform --profiles-dir transform --full-refresh \
		          --vars '{competencia: $(COMPETENCIA)}'"

limpar: ## Apaga dados baixados, warehouse e artefatos do dbt
	rm -rf data/raw/* data/warehouse/* transform/target transform/logs logs
	@touch data/raw/.gitkeep data/warehouse/.gitkeep
	@echo "Limpo. O repositório voltou ao estado de clone."
