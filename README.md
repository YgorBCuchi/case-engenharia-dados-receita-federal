# Dados Públicos do CNPJ — pipeline ELT

Case técnico de Engenharia de Dados — Komatsu Brasil.

Processo ELT sobre o `Empresas0.zip` da competência **2026-10**, da Receita
Federal, até uma base analítica pronta para consulta. Roda em containers.

Fora do escopo literal do case, uso também o `Naturezas.zip` — sem a tabela
de domínio, a pergunta sobre natureza jurídica responde em códigos de quatro
dígitos. Entra como fonte opcional: se não baixar, o pipeline segue.

---

## Como executar

Pré-requisito: Docker.

```bash
make demo       # pipeline completo com amostra sintética, sem rede (~1 min)
make perguntas  # responde as duas perguntas de negócio
make up         # interface do Dagster em http://localhost:3000
```

Com os dados reais da Receita (baixa ~545 MB):

```bash
make run                        # 2026-10
make run COMPETENCIA=2026-11    # outra competência
```

`make` sem argumento lista os comandos.

**Windows** não tem `make`. Use os equivalentes:

```powershell
docker compose build
docker compose run --rm -e CNPJ_MODO_DEMO=1 -e CNPJ_MINIMO_LINHAS=100 pipeline
docker compose run --rm pipeline python scripts/consultar.py analytics/perguntas_de_negocio.sql
```

**Codespaces:** o devcontainer roda o pipeline sozinho na criação e deixa a
interface do Dagster na aba Ports.

**Modo demo** (`CNPJ_MODO_DEMO=1`) troca o download por uma amostra sintética
de ~5 mil linhas em `tests/fixtures/`, gerada por `scripts/gera_amostra.py`.
Reproduz o formato real e tem defeitos plantados de propósito: CNPJ fora do
formato, raiz duplicada, capital ilegível, código de domínio órfão, CNPJ
alfanumérico. É o que a CI usa — o build não depende do site da Receita, que
cai com frequência.

---

## Arquitetura

```mermaid
flowchart LR
    Z["Empresas0.zip<br/>Naturezas.zip"] --> D["curl + unzip<br/>+ manifesto sha256"]
    D --> S[("staging<br/>cópia fiel do arquivo")]
    S --> I[("integration<br/>tipagem e regras")]
    I --> G[("showcase<br/>fato, dimensões, auditoria")]
    G --> C[/"consultas de negócio"/]
    G --> O[/"quarentena e resumo"/]
```

Extração em shell, transformação em dbt, engine DuckDB, orquestração Dagster
particionada por competência.

**Não há Python no caminho do dado.** A extração precisa existir fora do SQL
porque o DuckDB não lê zip — é um script de shell de cem linhas, metade
delas comentário, retry e verificação de integridade. Dali em diante a
staging é um `select ... from read_csv(...)`, e o próprio dbt traz o dado
para dentro do banco.

### Camadas

| Camada | Papel |
|---|---|
| `staging` | Lê o CSV do disco. Tudo `VARCHAR`, nada descartado. Cada linha carrega competência, arquivo de origem, hash do zip e hash da própria linha. |
| `integration` | Um modelo, três etapas: a CTE `tipado` converte texto em dado; `ordenado` numera as ocorrências de cada raiz de CNPJ na competência, que é como a duplicidade é detectada; `avaliado` aplica as regras de qualidade, anexando a cada linha os motivos de rejeição e os alertas. Nenhuma linha some aqui. |
| `showcase` | `fct_empresas`, as dimensões, a quarentena e o resumo por competência. |

É medallion com os nomes da convenção dbt que uso no dia a dia: `staging` é
bronze, `integration` é silver, `showcase` é gold. Separar tipar de julgar
mantém a regra de negócio que decide o que entra na base num arquivo só.

### Modelo

```mermaid
erDiagram
    FCT_EMPRESAS }o--|| DIM_NATUREZA_JURIDICA : "competencia + codigo"
    FCT_EMPRESAS }o--|| DIM_PORTE_EMPRESA : "competencia + codigo"
    FCT_EMPRESAS {
        varchar competencia PK
        varchar cnpj_basico PK
        decimal capital_social
        boolean cnpj_basico_alfanumerico
        varchar_arr alertas
    }
```

**Grão:** uma empresa (CNPJ básico) por competência. Chave natural, sem
surrogate key — o CNPJ básico já é estável, único e legível.

**Dimensões por competência.** A Receita republica as tabelas de domínio todo
mês e descrições mudam; um fato de outubro deve ler a descrição de outubro.

**Membro desconhecido em toda dimensão.** Código que aparece no arquivo de
Empresas mas não existe na tabela de domínio vira linha rotulada; empresa sem
código resolve para `(nulo)`. Assim todo join é inner join seguro: nenhuma
empresa some do relatório e nenhum agrupamento vira `NULL`. Há teste para isso.

As duas perguntas do case estão escritas em
[`analytics/perguntas_de_negocio.sql`](analytics/perguntas_de_negocio.sql),
não porque o case pedia, mas como prova de que a base as torna triviais.

---

## Operação

Cada competência é uma partição no Dagster. Processar novembro é materializar
a partição `2026-11`; reprocessar outubro é clicar em outubro. Não há script
diferente, e uma falha num mês não encosta no outro.

**Idempotência.** A extração confere o `sha256` contra o manifesto e só
rebaixa se precisar. Staging e showcase são incrementais com `delete+insert`
pela competência — rodar outubro de novo substitui outubro inteiro, inclusive
removendo linhas que sumiram da origem. É o comportamento correto para uma
fonte que republica a base inteira em vez de mandar deltas.

**Falhas.** O Dagster para a cadeia na etapa que falhou. Falha de rede tem
retry; 404 não tem, porque é determinístico — a competência ainda não foi
publicada. Os testes do dbt rodam logo após cada modelo, então um modelo
quebrado para ali em vez de contaminar os de baixo.

**Rastreabilidade.** Três lugares: o histórico por partição na interface do
Dagster, com os metadados de cada execução; a tabela `showcase.aud_resumo_carga`
(`make resumo`); e o manifesto em `data/raw/<competência>/*.sha256`, que amarra
cada número da base ao arquivo exato que o originou.

O histórico do Dagster fica num volume nomeado, compartilhado entre o serviço
que executa e o que serve a interface — assim uma execução disparada pela
linha de comando aparece na UI.

O schedule mensal está definido (dia 15, 6h) e nasce desligado, para não
disparar sozinho na máquina de quem clonar.

---

## Qualidade de dados

Dado ruim não é descartado em silêncio: vai para `showcase.aud_empresas_rejeitadas`
com o motivo e o valor cru, e é contabilizado no resumo.

**Rejeição** — a linha não é utilizável como fato: CNPJ ausente, fora do
formato de 8 caracteres alfanuméricos, raiz duplicada na competência, ou
capital social preenchido mas ilegível.

**Alerta** — a linha é publicada com a lacuna anotada na coluna `alertas`:
razão social, natureza jurídica, porte ou capital ausentes, capital negativo.

`capital_social NULL` significa "não informado", e é diferente de zero. A
coluna `capital_social_nao_informado` existe para que ninguém confunda os dois
numa média.

**Testes** (`make teste`): 41 no dbt — 40 testes de dados mais um unit test
que fixa a tipagem e as quatro regras de quarentena com entradas conhecidas —
e 16 no pytest, cobrindo a extração em shell e um teste ponta a ponta que
consulta o showcase. O `dbt build` reporta 50 nós porque conta também os oito
modelos e o seed.

O mais importante é o `assert_conservacao_de_linhas`: publicadas + rejeitadas
tem de ser exatamente o que veio no arquivo. É o que impede um filtro
silencioso de sumir com registros sem ninguém notar.

Acima de 1% de rejeição (`limite_rejeicao_pct`) a execução falha, em vez de
publicar uma base degradada.

---

## Decisões e trade-offs

**SQL em vez de Python no caminho do dado.** Toda a lógica vive num lugar só,
versionada e testável com `dbt test`, e legível por quem escreve SQL. *Se a
fonte exigisse paginação de API, autenticação ou formato binário, uma camada
de extração em Python se justificaria.*

**DuckDB em vez de Postgres ou MySQL.** O case pede execução com poucos
comandos e sem serviço pago: DuckDB é um arquivo, sem credencial nem container
de banco. É colunar, o que serve a uma carga de leitura e agregação, e o
`read_csv` dele — com glob, encoding e esquema estrito — é o que permitiu a
carga ser SQL. Uso tipo lista nativo para os motivos de rejeição, que MySQL
não tem. *O custo é um escritor por vez; com vários times escrevendo eu
trocaria por Postgres ou warehouse gerenciado, e a camada dbt migra quase sem
alteração.*

**Dagster em vez de Airflow ou cron.** A pergunta central do case é a base
nova todo mês, e partição por competência responde isso diretamente. Dagster
é orientado a dados e integra com dbt nativamente — cada modelo vira um asset
e cada teste vira uma checagem. *Airflow exigiria scheduler, webserver e banco
de metadados para orquestrar duas etapas; cron não dá histórico nem reprocesso
seletivo.*

**CNPJ é texto, nunca número.** Desde 31/07/2026 a Receita emite CNPJ
alfanumérico, com letras e números nos mesmos 14 caracteres, e a competência
2026-10 já pode conter esses registros. Tratar como inteiro rejeitaria
empresas válidas e perderia zeros à esquerda. A validação é `[A-Z0-9]{8}`, e
cada linha é marcada em `cnpj_basico_alfanumerico` para dar para acompanhar a
adoção do formato.

**`columns=` e não `names=` no `read_csv`.** Com `names`, o DuckDB aceita em
silêncio uma coluna a mais na origem; com `columns`, falha na leitura. Se a
Receita mudar o layout, o pipeline para na staging, e não três camadas adiante
com dado torto.

**Latin-1 explícito.** Os CSVs são ISO-8859-1. Ler como UTF-8 enche a base de
`Ã§` e o problema só aparece num relatório. Há teste de regressão.

**Porte como seed.** A Receita publica tabelas auxiliares para CNAE,
município, natureza jurídica e qualificação, mas não para porte — esses
códigos só existem no PDF de layout. Virou um CSV versionado, revisável em
pull request, em vez de um `CASE WHEN` escondido num modelo.

---

## Limitações conhecidas

- **Só `Empresas0.zip`**, uma das dez fatias do arquivo de empresas: os
  números não representam o universo de CNPJs do Brasil. Carregar as dez é
  ajustar o glob da staging; o modelo não muda.
- **Sem Estabelecimentos, Sócios e Simples/MEI** — são as fontes que
  permitiriam cruzar capital social com UF, CNAE e porte real.
- **Capital social é declaratório**, registrado na última alteração
  contratual; não é capital atual nem faturamento. Vale o mesmo para o porte.
  Comparações entre portes precisam ser lidas com isso em mente.
- **Dimensões snapshot, sem SCD2**: guardam a descrição vigente na
  competência, mas não registram quando uma descrição mudou.
- **O endereço da fonte mudou durante o desenvolvimento.** Em dezembro de 2026
  a Receita migrou os arquivos para o SERPRO+, um Nextcloud, e o caminho
  anterior passou a devolver 404. A base da URL é configurável por
  `CNPJ_URL_BASE` justamente por isso, mas o token do compartilhamento é um
  acoplamento que não controlo.
- **Extração em shell é menos defensiva** que um cliente HTTP: cobre retry,
  404 e integridade, mas não download retomável.
- **Sem alerta ativo.** A taxa de rejeição derruba a execução, mas ninguém é
  notificado fora da interface do Dagster.
- **Códigos de porte não verificados na fonte.** A Receita não publica tabela
  de domínio para porte; transcrevi do layout documentado e não consegui
  conferir contra o PDF da competência. Código fora do seed não é descartado:
  entra na dimensão como não mapeado.
- **A amostra do modo demo é sintética**: prova o comportamento do pipeline,
  não a distribuição real dos dados.

---

## Próximos passos

1. Carregar as dez fatias de `Empresas` e depois `Estabelecimentos`, o que
   abre análise por UF, município e CNAE.
2. Notificação de falha e de degradação de qualidade — o sinal existe, falta
   o canal.
3. SCD2 nas dimensões de domínio, para responder quando uma descrição mudou.
4. Comparação entre competências: quem entrou, saiu ou mudou de porte de um
   mês para o outro. A base já guarda o histórico; falta o modelo.

---

## Nota sobre uso de IA

Usei IA como par de programação: para levantar o layout da fonte, acelerar
boilerplate (Dockerfile, CI, estrutura de testes) e revisar decisões antes de
implementar. A arquitetura, as camadas, as regras de qualidade e os trade-offs
são decisões minhas, e cada uma tem o porquê registrado aqui ou em comentário
no código.

## Fontes

- [Dados Públicos CNPJ — Receita Federal](https://www.gov.br/receitafederal/pt-br/assuntos/orientacao-tributaria/cadastros/consultas/dados-publicos-cnpj)
- [Arquivos por competência — SERPRO+](https://arquivos.receitafederal.gov.br/index.php/s/YggdBLfdninEJX9)
- [CNPJ alfanumérico — Serpro](https://www.serpro.gov.br/menu/noticias/noticias-2026/cnpj-alfanumerico-o-que-muda)
