"""Teste de ponta a ponta: extrai, transforma e consulta.

É o teste que prova que a entrega cumpre o que o case pede — que as duas
perguntas de negócio sejam simples de responder a partir da base — e que os
defeitos plantados na amostra caem onde deveriam cair.
"""

from __future__ import annotations

import subprocess

import duckdb
import pytest
from helpers import COMPETENCIA, DIR_DBT, SCRIPT_BAIXAR


@pytest.fixture
def warehouse(ambiente: dict[str, str], tmp_path) -> duckdb.DuckDBPyConnection:
    extracao = subprocess.run(
        ["bash", str(SCRIPT_BAIXAR), COMPETENCIA], env=ambiente, capture_output=True, text=True
    )
    assert extracao.returncode == 0, extracao.stderr

    build = subprocess.run(
        [
            "dbt", "build",
            "--project-dir", str(DIR_DBT),
            "--target-path", str(tmp_path / "dbt_target"),
            "--vars", f"{{competencia: {COMPETENCIA}, minimo_linhas: 100}}",
        ],
        env=ambiente,
        capture_output=True,
        text=True,
    )
    if build.returncode != 0:
        pytest.fail(f"dbt build falhou:\n{build.stdout[-4000:]}")

    con = duckdb.connect(ambiente["CNPJ_DUCKDB_PATH"], read_only=True)
    yield con
    con.close()


def _um(con: duckdb.DuckDBPyConnection, sql: str):
    return con.execute(sql).fetchall()[0][0]


def test_nenhuma_linha_se_perde_entre_staging_e_consumo(warehouse) -> None:
    staging = _um(warehouse, "select count(*) from staging.stg_cnpj__empresas")
    publicadas = _um(warehouse, "select count(*) from showcase.fct_empresas")
    rejeitadas = _um(warehouse, "select count(*) from showcase.aud_empresas_rejeitadas")

    assert publicadas + rejeitadas == staging


def test_acentos_sobrevivem_ao_latin1(warehouse) -> None:
    """O erro clássico dessa base: ler como UTF-8 e encher a base de 'Ã§'."""
    # A amostra é toda em caixa alta, então procuramos os acentos em maiúscula.
    com_acento = _um(
        warehouse,
        "select count(*) from showcase.fct_empresas "
        "where razao_social like '%Ç%' or razao_social like '%Õ%'",
    )
    # Mojibake é sempre uma sequência de dois caracteres: 'Ç' lido como UTF-8
    # vira 'Ã‡', 'ç' vira 'Ã§'. Procurar só por 'Ã' daria falso positivo,
    # porque 'Ã' é letra legítima do português ("ALIMENTAÇÃO").
    mojibake = _um(
        warehouse,
        "select count(*) from showcase.fct_empresas "
        "where razao_social like '%Ã§%' "
        "   or razao_social like '%Ã‡%' "
        "   or razao_social like '%Ãµ%' "
        "   or razao_social like '%Ã£%'",
    )

    assert com_acento > 0, "a amostra tem acentos; se zerou, o encoding está errado"
    assert mojibake == 0, "apareceu mojibake: o arquivo foi lido como UTF-8"


def test_proveniencia_chega_ate_o_showcase(warehouse) -> None:
    """Qualquer número do fato tem de ser rastreável até o zip que o originou."""
    arquivo, sha = warehouse.execute(
        "select _arquivo_origem, _sha256_origem from showcase.fct_empresas limit 1"
    ).fetchall()[0]

    assert arquivo.endswith("EMPRECSV")
    assert len(sha) == 64


def test_defeitos_plantados_caem_na_quarentena(warehouse) -> None:
    motivos = {
        linha[0]: linha[1]
        for linha in warehouse.execute(
            "select motivos_texto, count(*) from showcase.aud_empresas_rejeitadas group by 1"
        ).fetchall()
    }

    assert motivos["cnpj_basico_ausente"] == 1
    assert motivos["cnpj_basico_formato_invalido"] == 2   # raiz curta e raiz com hífen
    assert motivos["cnpj_basico_duplicado"] == 1
    assert motivos["capital_social_ilegivel"] == 1


def test_cnpj_alfanumerico_e_publicado_e_nao_rejeitado(warehouse) -> None:
    """Regressão da decisão central de modelagem: raiz com letra é válida."""
    assert _um(
        warehouse, "select count(*) from showcase.fct_empresas where cnpj_basico_alfanumerico"
    ) == 2

    assert _um(
        warehouse,
        "select count(*) from showcase.aud_empresas_rejeitadas "
        "where regexp_matches(coalesce(cnpj_basico, ''), '[A-Z]')",
    ) == 0


def test_lacunas_viram_alerta_e_nao_rejeicao(warehouse) -> None:
    sem_razao = _um(
        warehouse,
        "select count(*) from showcase.fct_empresas "
        "where list_contains(alertas, 'razao_social_ausente')",
    )
    sem_capital = _um(
        warehouse, "select count(*) from showcase.fct_empresas where capital_social_nao_informado"
    )
    assert sem_razao == 1
    assert sem_capital == 1


def test_toda_empresa_resolve_para_uma_dimensao(warehouse) -> None:
    """Inner join com as dimensões não pode perder nenhuma linha do fato."""
    fato = _um(warehouse, "select count(*) from showcase.fct_empresas")
    com_dimensoes = _um(
        warehouse,
        """
        select count(*)
        from showcase.fct_empresas f
        join showcase.dim_natureza_juridica n
          on n.competencia = f.competencia
         and n.natureza_juridica_codigo = f.natureza_juridica_codigo
        join showcase.dim_porte_empresa p
          on p.competencia = f.competencia and p.porte_codigo = f.porte_codigo
        """,
    )
    assert com_dimensoes == fato


def test_codigos_sem_descricao_aparecem_rotulados(warehouse) -> None:
    """A amostra tem uma natureza jurídica e um porte fora das tabelas publicadas."""
    assert _um(
        warehouse,
        "select count(*) from showcase.dim_natureza_juridica "
        "where origem_codigo = 'observado_sem_descricao'",
    ) == 1
    assert _um(
        warehouse,
        "select count(*) from showcase.dim_porte_empresa "
        "where origem_codigo = 'observado_fora_do_layout'",
    ) == 1


def test_pergunta_1_natureza_juridica(warehouse) -> None:
    """Quais naturezas concentram mais empresas, com capital total e médio."""
    linhas = warehouse.execute(
        """
        select d.natureza_juridica_descricao,
               count(*) as empresas,
               sum(f.capital_social) as total,
               avg(f.capital_social) as medio
        from showcase.fct_empresas f
        join showcase.dim_natureza_juridica d
          on d.competencia = f.competencia
         and d.natureza_juridica_codigo = f.natureza_juridica_codigo
        group by 1
        order by empresas desc
        """
    ).fetchall()

    assert len(linhas) >= 5
    assert linhas == sorted(linhas, key=lambda linha: -linha[1])
    # Soma das contagens por natureza = total do fato: nenhuma empresa
    # duplicada pelo join nem perdida pelo agrupamento.
    assert sum(linha[1] for linha in linhas) == _um(
        warehouse, "select count(*) from showcase.fct_empresas"
    )


def test_pergunta_2_capital_por_porte(warehouse) -> None:
    """Distribuição por porte e maior capital social de cada porte."""
    maiores = warehouse.execute(
        """
        with ranqueado as (
            select p.porte_descricao, f.razao_social, f.capital_social,
                   row_number() over (partition by f.porte_codigo
                                      order by f.capital_social desc nulls last) as posicao
            from showcase.fct_empresas f
            join showcase.dim_porte_empresa p
              on p.competencia = f.competencia and p.porte_codigo = f.porte_codigo
        )
        select porte_descricao, razao_social, capital_social
        from ranqueado where posicao = 1
        """
    ).fetchall()

    portes = {linha[0] for linha in maiores}
    assert {"Microempresa", "Empresa de pequeno porte", "Demais"} <= portes
    assert all(linha[2] is not None for linha in maiores)


def test_resumo_de_carga_reporta_a_competencia(warehouse) -> None:
    origem, publicadas, rejeitadas, pct = warehouse.execute(
        "select linhas_origem, linhas_publicadas, linhas_rejeitadas, pct_rejeicao "
        "from showcase.aud_resumo_carga where competencia = ?", [COMPETENCIA]
    ).fetchall()[0]

    assert origem == publicadas + rejeitadas
    assert 0 < pct < 1.0
