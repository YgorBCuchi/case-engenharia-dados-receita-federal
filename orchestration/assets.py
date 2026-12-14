# Sem `from __future__ import annotations`: o Dagster valida o tipo do
# parâmetro `context` em tempo de decoração e não resolve anotações adiadas.
"""Assets do pipeline, particionados por competência.

Por que partição mensal: a Receita republica a base inteira todo mês. Com a
partição, "reprocessar outubro" é clicar numa célula na UI, não rodar um
script com uma flag diferente. O histórico por mês fica visível, e uma falha
em novembro não exige mexer em outubro.

O pipeline tem duas etapas só:

    receita/arquivos   -> baixa e descompacta (shell)
    modelos dbt        -> staging, integration, showcase (SQL)

A ligação entre as duas é declarada no próprio dbt, pelo comentário
`-- depends_on: {{ source('receita','arquivos') }}` nos modelos de staging.
Assim a dependência vive junto do SQL que depende dela, e não num arquivo de
orquestração que alguém esquece de atualizar.
"""

import json
import os
import subprocess
from collections.abc import Iterator
from pathlib import Path

from dagster import (
    AssetExecutionContext,
    MetadataValue,
    MonthlyPartitionsDefinition,
    Output,
    asset,
)
from dagster_dbt import DbtCliResource, dbt_assets

from .resources import RAIZ, projeto_dbt

# A primeira competência do case. Partições novas aparecem a cada mês.
PARTICOES_MENSAIS = MonthlyPartitionsDefinition(start_date="2026-10", fmt="%Y-%m")

SCRIPT_BAIXAR = RAIZ / "scripts" / "baixar.sh"


@asset(
    key=["receita", "arquivos"],
    partitions_def=PARTICOES_MENSAIS,
    group_name="extracao",
    description=(
        "Baixa e descompacta os arquivos da competência. É o único passo que não é "
        "SQL: o DuckDB não lê zip, então alguém precisa buscar e abrir o arquivo."
    ),
    compute_kind="shell",
)
def arquivos_receita(context: AssetExecutionContext) -> Output[dict]:
    competencia = context.partition_key
    ambiente = {**os.environ, "CNPJ_COMPETENCIA": competencia}

    processo = subprocess.run(
        ["bash", str(SCRIPT_BAIXAR), competencia],
        env=ambiente,
        capture_output=True,
        text=True,
    )
    for linha in processo.stdout.splitlines():
        context.log.info(linha)
    if processo.returncode != 0:
        context.log.error(processo.stderr)
        raise RuntimeError(
            f"Extração da competência {competencia} falhou: {processo.stderr.strip()[:500]}"
        )

    dir_raw = Path(os.environ.get("CNPJ_DIR_RAW", RAIZ / "data" / "raw")) / competencia
    arquivos = sorted(p.name for p in (dir_raw / "csv").glob("*"))
    manifestos = {
        p.name: p.read_text(encoding="utf-8").split()[0]
        for p in sorted(dir_raw.glob("*.sha256"))
    }
    bytes_totais = sum(p.stat().st_size for p in (dir_raw / "csv").glob("*"))

    return Output(
        {"arquivos": arquivos, "sha256": manifestos},
        metadata={
            "competencia": MetadataValue.text(competencia),
            "arquivos": MetadataValue.json(arquivos),
            "sha256_dos_zips": MetadataValue.json(manifestos),
            "tamanho_csv_mb": MetadataValue.float(round(bytes_totais / 1e6, 2)),
            "modo_demo": MetadataValue.bool(os.environ.get("CNPJ_MODO_DEMO") == "1"),
        },
    )


@dbt_assets(
    manifest=projeto_dbt.manifest_path,
    project=projeto_dbt,
    partitions_def=PARTICOES_MENSAIS,
)
def modelos_dbt(context: AssetExecutionContext, dbt: DbtCliResource) -> Iterator:
    """Executa `dbt build` da competência: modelos, seed, testes e unit tests.

    `build` em vez de `run` + `test` de propósito: o dbt roda o teste logo
    depois do modelo que ele valida, então um modelo quebrado para a cadeia
    ali mesmo, em vez de contaminar os modelos de baixo.

    Os testes do dbt viram asset checks no Dagster automaticamente — é por
    isso que não existe nenhuma checagem escrita em Python aqui.
    """
    variaveis = json.dumps(
        {
            "competencia": context.partition_key,
            "minimo_linhas": int(os.environ.get("CNPJ_MINIMO_LINHAS", "1000")),
        }
    )
    yield from dbt.cli(["build", "--vars", variaveis], context=context).stream()
