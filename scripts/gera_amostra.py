#!/usr/bin/env python3
"""Gera a amostra sintética usada pelo modo demo, pelos testes e pela CI.

Por que amostra sintética e não um recorte do arquivo real:
- o repositório não carrega 200 MB nem dados que a Receita pode republicar;
- conseguimos plantar defeitos de propósito (CNPJ torto, duplicata, capital
  ilegível, acento em latin-1, CNPJ alfanumérico) e testar se o pipeline os
  detecta — com um recorte real isso dependeria de sorte.

Uso: python scripts/gera_amostra.py
"""

from __future__ import annotations

import random
import zipfile
from pathlib import Path

RAIZ = Path(__file__).resolve().parents[1]
DESTINO = RAIZ / "tests" / "fixtures"

SEED = 20261011
LINHAS_LIMPAS = 5_000

NATUREZAS = [
    ("1015", "Órgão Público do Poder Executivo Federal"),
    ("2011", "Empresa Pública"),
    ("2054", "Sociedade Anônima Fechada"),
    ("2062", "Sociedade Empresária Limitada"),
    ("2135", "Empresário (Individual)"),
    ("2240", "Sociedade Simples Limitada"),
    ("3999", "Associação Privada"),
    ("4120", "Produtor Rural (Pessoa Física)"),
]

PORTES = ["00", "01", "03", "05"]

PALAVRAS = [
    "COMÉRCIO",
    "SERVIÇOS",
    "INDÚSTRIA",
    "TRANSPORTES",
    "CONSTRUÇÕES",
    "ALIMENTAÇÃO",
    "TECNOLOGIA",
    "PARTICIPAÇÕES",
    "AGROPECUÁRIA",
    "LOGÍSTICA",
]
SUFIXOS = ["LTDA", "S.A.", "ME", "EIRELI", "EPP"]


def _razao_social(rng: random.Random) -> str:
    return f"{rng.choice(PALAVRAS)} {rng.choice(PALAVRAS)} {rng.choice(SUFIXOS)}"


def _capital(rng: random.Random) -> str:
    # Distribuição de cauda longa, como a real: muita empresa pequena e
    # poucas gigantes. Vírgula decimal, sem separador de milhar.
    valor = round(rng.lognormvariate(10.5, 2.2), 2)
    return f"{valor:.2f}".replace(".", ",")


def _csv_empresas(rng: random.Random) -> list[str]:
    linhas: list[str] = []
    usados: set[str] = set()

    for _ in range(LINHAS_LIMPAS):
        cnpj = f"{rng.randrange(10_000_000, 99_999_999)}"
        if cnpj in usados:
            continue
        usados.add(cnpj)
        natureza = rng.choice(NATUREZAS)[0]
        linhas.append(
            ";".join(
                f'"{c}"'
                for c in (
                    cnpj,
                    _razao_social(rng),
                    natureza,
                    f"{rng.choice([5, 10, 16, 49, 65]):02d}",
                    _capital(rng),
                    rng.choices(PORTES, weights=[2, 55, 18, 25])[0],
                    "",
                )
            )
        )

    # --- defeitos plantados de propósito ---------------------------------
    duplicado = sorted(usados)[0]
    defeitos = [
        # CNPJ alfanumérico (válido desde 31/07/2026): deve ser PUBLICADO
        ("12ABC345", "NOVA ERA TECNOLOGIA LTDA", "2062", "49", "50000,00", "01", ""),
        ("9Z8Y7X6W", "ALFANUMÉRICA PARTICIPAÇÕES S.A.", "2054", "10", "1250000,00", "05", ""),
        # CNPJ vazio: rejeitado
        ("", "EMPRESA SEM RAIZ LTDA", "2062", "49", "1000,00", "01", ""),
        # CNPJ curto: rejeitado
        ("123", "RAIZ CURTA ME", "2135", "16", "500,00", "01", ""),
        # CNPJ com caractere inválido: rejeitado
        ("4127-595", "RAIZ COM HÍFEN LTDA", "2062", "49", "500,00", "01", ""),
        # duplicata exata da raiz: a segunda ocorrência é rejeitada
        (duplicado, "DUPLICATA DA BASE LTDA", "2062", "49", "999,00", "03", ""),
        # capital social ilegível: rejeitado, e o texto cru vai para a quarentena
        ("41273598", "CAPITAL ILEGÍVEL LTDA", "2062", "49", "R$ 10.000", "01", ""),
        # lacunas que NÃO impedem publicação: viram alerta
        ("41273597", "", "2062", "49", "2000,00", "01", ""),
        ("41273596", "SEM NATUREZA LTDA", "", "49", "3000,00", "", ""),
        ("41273595", "SEM CAPITAL LTDA", "2240", "49", "", "03", ""),
        # natureza jurídica que não existe na tabela de domínio publicada
        ("41273594", "NATUREZA ÓRFÃ LTDA", "9999", "49", "4000,00", "01", ""),
        # porte fora do layout publicado
        ("41273593", "PORTE DESCONHECIDO LTDA", "2062", "49", "5000,00", "07", ""),
        # ente federativo preenchido (caso de órgão público)
        ("41273592", "ÓRGÃO PÚBLICO EXEMPLO", "1015", "05", "0,00", "05", "UNIÃO"),
    ]
    linhas.extend(";".join(f'"{c}"' for c in d) for d in defeitos)
    return linhas


def _csv_naturezas() -> list[str]:
    return [f'"{codigo}";"{descricao}"' for codigo, descricao in NATUREZAS]


def _grava_zip(destino: Path, nome_interno: str, linhas: list[str]) -> None:
    # A Receita publica CSV em latin-1, sem cabeçalho, delimitado por ';'.
    conteudo = ("\r\n".join(linhas) + "\r\n").encode("latin-1")
    destino.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(destino, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        zf.writestr(nome_interno, conteudo)
    print(f"{destino.relative_to(RAIZ)}: {len(linhas)} linhas, {destino.stat().st_size / 1024:.0f} KB")


def main() -> None:
    rng = random.Random(SEED)
    _grava_zip(DESTINO / "Empresas0.zip", "K3241.K03200Y0.D51011.EMPRECSV", _csv_empresas(rng))
    _grava_zip(DESTINO / "Naturezas.zip", "F.K03200$Z.D51011.NATJUCSV", _csv_naturezas())


if __name__ == "__main__":
    main()
