"""A extração em shell: idempotência, integridade e falha explícita.

É o único passo do pipeline que não é SQL, então é o único que precisa de
teste escrito em Python. Todo o resto é testado pelo dbt.
"""

from __future__ import annotations

import hashlib
import subprocess
from pathlib import Path

from helpers import COMPETENCIA, SCRIPT_BAIXAR


def _roda(ambiente: dict[str, str], competencia: str = COMPETENCIA) -> subprocess.CompletedProcess:
    return subprocess.run(
        ["bash", str(SCRIPT_BAIXAR), competencia],
        env=ambiente,
        capture_output=True,
        text=True,
    )


def test_extracao_produz_zip_manifesto_e_csv(ambiente, dir_raw: Path) -> None:
    assert _roda(ambiente).returncode == 0

    destino = dir_raw / COMPETENCIA
    zip_empresas = destino / "Empresas0.zip"
    manifesto = destino / "Empresas0.zip.sha256"

    assert zip_empresas.exists()
    assert manifesto.exists()
    assert list((destino / "csv").glob("*EMPRECSV")), "o CSV de empresas não foi descompactado"

    # O manifesto tem de bater com o arquivo em disco.
    esperado = hashlib.sha256(zip_empresas.read_bytes()).hexdigest()
    assert manifesto.read_text(encoding="utf-8").split()[0] == esperado


def test_segunda_execucao_nao_rebaixa(ambiente, dir_raw: Path) -> None:
    """Reexecutar o pipeline não pode custar o download de novo."""
    assert _roda(ambiente).returncode == 0
    zip_empresas = dir_raw / COMPETENCIA / "Empresas0.zip"
    assinatura = (zip_empresas.stat().st_mtime_ns, zip_empresas.stat().st_size)

    resultado = _roda(ambiente)

    assert resultado.returncode == 0
    assert "já presente e íntegro" in resultado.stdout
    assert (zip_empresas.stat().st_mtime_ns, zip_empresas.stat().st_size) == assinatura


def test_arquivo_corrompido_dispara_nova_copia(ambiente, dir_raw: Path) -> None:
    """Se o conteúdo em disco não bate com o manifesto, não dá para confiar nele."""
    assert _roda(ambiente).returncode == 0
    zip_empresas = dir_raw / COMPETENCIA / "Empresas0.zip"
    zip_empresas.write_bytes(b"conteudo truncado")

    assert _roda(ambiente).returncode == 0

    assert zip_empresas.stat().st_size > 1000
    manifesto = (dir_raw / COMPETENCIA / "Empresas0.zip.sha256").read_text(encoding="utf-8")
    assert manifesto.split()[0] == hashlib.sha256(zip_empresas.read_bytes()).hexdigest()


def test_competencia_invalida_falha_cedo(ambiente) -> None:
    """Melhor errar na validação do que num 404 dez minutos depois."""
    resultado = _roda(ambiente, "2026-13")

    assert resultado.returncode == 2
    assert "competência inválida" in resultado.stderr


def test_competencia_inexistente_nao_cria_zip_vazio(ambiente, dir_raw: Path) -> None:
    """404 tem de virar erro, não um zip de 0 byte que quebra lá na frente."""
    sem_demo = {**ambiente, "CNPJ_MODO_DEMO": "0", "CNPJ_URL_BASE": "https://localhost:9/nada"}
    resultado = subprocess.run(
        ["bash", str(SCRIPT_BAIXAR), "2026-11"], env=sem_demo, capture_output=True, text=True
    )

    assert resultado.returncode == 1
    assert not (dir_raw / "2026-11" / "Empresas0.zip").exists()
