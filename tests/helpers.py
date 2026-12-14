"""Caminhos e constantes compartilhados pelos testes."""

from __future__ import annotations

from pathlib import Path

RAIZ = Path(__file__).resolve().parents[1]
FIXTURES = RAIZ / "tests" / "fixtures"
DIR_DBT = RAIZ / "transform"
SCRIPT_BAIXAR = RAIZ / "scripts" / "baixar.sh"

COMPETENCIA = "2026-10"
