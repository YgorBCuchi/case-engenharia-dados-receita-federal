"""Definições do Dagster: assets, job e agendamento mensal."""

import os

from dagster import (
    AssetSelection,
    DefaultScheduleStatus,
    Definitions,
    ScheduleDefinition,
    define_asset_job,
)
from dagster_dbt import DbtCliResource

from . import assets as _assets
from .resources import DIR_DBT, projeto_dbt

job_competencia = define_asset_job(
    name="elt_cnpj_competencia",
    description="Pipeline completo de uma competência: baixa, transforma e testa.",
    selection=AssetSelection.all(),
    partitions_def=_assets.PARTICOES_MENSAIS,
)

# A Receita publica a base nova por volta do segundo domingo do mês. O
# schedule roda dia 15 para dar folga: se o arquivo ainda não estiver no ar,
# a extração falha com erro explícito e a execução pode ser reenfileirada sem
# efeito colateral — tudo é idempotente.
schedule_mensal = ScheduleDefinition(
    name="competencia_mensal",
    job=job_competencia,
    cron_schedule="0 6 15 * *",
    execution_timezone="America/Sao_Paulo",
    default_status=DefaultScheduleStatus.STOPPED,
)

defs = Definitions(
    assets=[_assets.arquivos_receita, _assets.modelos_dbt],
    jobs=[job_competencia],
    schedules=[schedule_mensal],
    resources={
        "dbt": DbtCliResource(
            project_dir=projeto_dbt,
            profiles_dir=str(DIR_DBT),
            target=os.environ.get("DBT_TARGET", "dev"),
        )
    },
)
