# Imagem única para o projeto inteiro: orquestrador, dbt, CLI e testes.
# Uma imagem só evita "funciona no meu serviço, falha no outro" e deixa o
# `docker compose` com um build e um cache apenas.
FROM python:3.12-slim

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PIP_NO_CACHE_DIR=1 \
    # Sem telemetria: o projeto roda em rede restrita sem precisar de exceção.
    DO_NOT_TRACK=1 \
    DBT_SEND_ANONYMOUS_USAGE_STATS=false \
    # Caminhos dentro do container
    CNPJ_DIR_RAW=/app/data/raw \
    CNPJ_DIR_WAREHOUSE=/app/data/warehouse \
    CNPJ_DUCKDB_PATH=/app/data/warehouse/cnpj.duckdb \
    DBT_PROFILES_DIR=/app/transform \
    DAGSTER_HOME=/app/.dagster

WORKDIR /app

# curl e unzip são o pipeline de extração; ca-certificates é o que falta no
# slim para baixar da Receita por HTTPS.
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl unzip \
 && rm -rf /var/lib/apt/lists/*

# Dependências antes do código: trocar um modelo SQL não reinstala o Dagster.
COPY requirements.txt ./
RUN pip install -r requirements.txt

COPY pyproject.toml ./
COPY transform/ ./transform/
COPY orchestration/ ./orchestration/
COPY analytics/ ./analytics/
COPY scripts/ ./scripts/
COPY tests/ ./tests/
COPY .dagster/dagster.yaml ./.dagster/dagster.yaml

# Manifesto do dbt compilado no build: o Dagster sobe sem precisar parsear o
# projeto no boot, e o container fica imutável como se espera de uma imagem.
RUN dbt parse --project-dir transform --profiles-dir transform

RUN mkdir -p /app/data/raw /app/data/warehouse

EXPOSE 3000

CMD ["bash"]
