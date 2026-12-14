#!/usr/bin/env python3
"""Executa um arquivo .sql contra o warehouse e imprime cada resultado.

Existe porque o pacote Python do DuckDB não traz o binário `duckdb`, e
queríamos que `make perguntas` funcionasse num clone limpo sem instalar nada
além do que já está na imagem.

Uso: python scripts/consultar.py analytics/perguntas_de_negocio.sql
"""

from __future__ import annotations

import os
import sys
from pathlib import Path

import duckdb


def _comandos(sql: str) -> list[str]:
    """Separa por ';' ignorando linhas de comentário."""
    sem_comentarios = "\n".join(linha for linha in sql.splitlines() if not linha.strip().startswith("--"))
    return [c.strip() for c in sem_comentarios.split(";") if c.strip()]


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print(__doc__)
        return 2

    arquivo = Path(argv[1])
    if not arquivo.exists():
        print(f"Arquivo não encontrado: {arquivo}", file=sys.stderr)
        return 1

    caminho_db = os.environ.get("CNPJ_DUCKDB_PATH", "data/warehouse/cnpj.duckdb")
    if not Path(caminho_db).exists():
        print(f"Warehouse ainda não existe em {caminho_db}. Rode o pipeline antes.", file=sys.stderr)
        return 1

    con = duckdb.connect(caminho_db, read_only=True)
    for i, comando in enumerate(_comandos(arquivo.read_text(encoding="utf-8")), start=1):
        print(f"\n{'=' * 78}\n-- consulta {i}\n{'=' * 78}")
        con.sql(comando).show(max_rows=25)
    con.close()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
