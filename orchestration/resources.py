"""Recursos compartilhados pelos assets."""

import os
from pathlib import Path

from dagster_dbt import DbtCliResource, DbtProject

RAIZ = Path(__file__).resolve().parents[1]
DIR_DBT = RAIZ / "transform"

# DbtProject cuida do manifesto: em desenvolvimento ele regenera quando os
# modelos mudam; em produção (imagem Docker) o manifesto já vem compilado no
# build, então o Dagster sobe sem precisar rodar `dbt parse` no boot.
projeto_dbt = DbtProject(
    project_dir=DIR_DBT,
    profiles_dir=DIR_DBT,
    target=os.environ.get("DBT_TARGET", "dev"),
)
projeto_dbt.prepare_if_dev()

if not projeto_dbt.manifest_path.exists():
    # O manifesto é gerado no build da imagem (`dbt parse`) e regenerado
    # automaticamente sob `dagster dev`. Este fallback cobre a primeira
    # execução num clone limpo, onde target/ ainda não existe: sem ele o
    # Dagster nem carrega, e a mensagem de erro não diz o que fazer.
    DbtCliResource(project_dir=projeto_dbt).cli(["parse", "--quiet"], target_path=Path("target")).wait()
