"""Fixtures compartilhadas.

Todo teste roda em diretório temporário, nunca sobre o warehouse de
desenvolvimento.
"""

from __future__ import annotations

import os
from pathlib import Path

import pytest
from helpers import DIR_DBT, FIXTURES


@pytest.fixture(autouse=True)
def _amostra_disponivel() -> None:
    if not (FIXTURES / "Empresas0.zip").exists():
        pytest.skip("amostra ausente: rode `python scripts/gera_amostra.py`")


@pytest.fixture
def dir_raw(tmp_path: Path) -> Path:
    destino = tmp_path / "raw"
    destino.mkdir(parents=True)
    return destino


@pytest.fixture
def ambiente(dir_raw: Path, tmp_path: Path) -> dict[str, str]:
    """Ambiente isolado: dados e warehouse em tmp_path, modo demo ligado."""
    return {
        **os.environ,
        "CNPJ_DIR_RAW": str(dir_raw),
        "CNPJ_DUCKDB_PATH": str(tmp_path / "cnpj.duckdb"),
        "CNPJ_MODO_DEMO": "1",
        "DBT_PROFILES_DIR": str(DIR_DBT),
        "DO_NOT_TRACK": "1",
    }
