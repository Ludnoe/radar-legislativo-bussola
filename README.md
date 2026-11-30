# 🏛️ Radar Legislativo — Bússola Pública

Pipeline completo de Engenharia de Dados com **IA Generativa** e **Automação**, desenvolvido para transformar dados abertos da Câmara dos Deputados em inteligência legislativa acionável.

---

## 🎯 O Problema de Negócio (Cenário)

A consultoria fictícia **Bússola Pública** entrega inteligência legislativa semanal para clientes corporativos (escritórios de advocacia, áreas de Relações Governamentais e associações setoriais). Antes deste projeto, a operação sofria com 5 gargalos críticos:

1. **Ausência de base de dados:** analistas trabalhavam em planilhas isoladas.
2. **Sem histórico organizado:** consultas anteriores se perdiam no tempo.
3. **Classificação inconsistente:** cada analista nomeava os temas legislativos de um jeito.
4. **Alertas manuais:** dependiam da memória humana para não surpreender clientes.
5. **Falta de indicadores:** não havia medição de volume semanal por tema, atuação ou gastos parlamentares.

Este pipeline resolve os 5 gargalos automatizando a coleta diária, padronizando a modelagem relacional na nuvem, classificando e resumindo proposições com IA sob controle estrito de custo e disparando alertas automáticos via **n8n + Telegram**.

---

## 🏗️ Arquitetura do Pipeline

![Arquitetura do Pipeline](docs/prints/arquitetura_pipeline.png)

**Fluxo de ponta a ponta (`python -m src.main`):**

1. **Extração (`src/extract.py`):** Consome 5 endpoints da API v2 da Câmara dos Deputados (`/partidos`, `/deputados`, `/proposicoes`, `/votacoes` e `/deputados/{id}/despesas`) com paginação automática (`links -> rel: next`), tratamento de erros/timeouts e salvamento bruto em `data/raw/*.json`.
2. **Transformação (`src/transform.py`):** Validações com **Pandas** (campos obrigatórios não nulos, normalização de datas, tratamento de `ano = 0`, descarte de estornos/valores `<= 0` nas despesas e deduplicação por chave única/Hash MD5).
3. **Carga (`src/load.py`):** Persistência no **Supabase (PostgreSQL)** em modelo dimensional usando **Batch Upsert (`ON CONFLICT DO UPDATE` em lotes de 500 linhas)** via `psycopg2.extras.execute_values` — garantindo idempotência em segundos.
4. **Camada de IA (`src/ai_enrich.py`):**
   - **Caminho A (Classificação Temática):** Embeddings (`text-embedding-3-small`) + Similaridade de Cosseno contra 10 temas estratégicos em cache local.
   - **Caminho B (Resumo Executivo):** `gpt-4o-mini` gerando resumos de 3 linhas para executivos, filtrado apenas para proposições substantivas (`PL`, `PLP`, `PEC`, `MPV`) fora de homenagens/trâmite interno.
5. **Automação (`n8n/radar_workflow.json`):** Workflow no **n8n Cloud** agendado diariamente às 06h, consultando o Supabase diretamente pelas colunas enriquecidas pela IA (`tema_ia` e `resumo_ia`) e enviando alertas no **Telegram**.

---

## 🗄️ Modelo de Dados (Supabase / PostgreSQL)

Definido em [`sql/schema.sql`](sql/schema.sql) seguindo modelagem dimensional (**2 Dimensões + 3 Fatos**), populado com **30 dias de histórico real**:

| Tabela | Tipo | Chave Primária | Volume Carregado (30 dias) | Descrição |
| :--- | :--- | :--- | :---: | :--- |
| `dim_partidos` | Dimensão | `id (INTEGER)` | 21 | Cadastro oficial dos partidos políticos. |
| `dim_deputados` | Dimensão | `id (INTEGER)` | 513 | Deputados em exercício, partido, UF, e-mail e foto. |
| `fato_proposicoes` | Fato | `id (BIGINT)` | 7.402 | Projetos/matérias apresentadas + `tema_ia`, `score_tema_ia` e `resumo_ia`. |
| `fato_votacoes` | Fato | `id (TEXT)` | 1.974 | Registro de votações (ID composto textual, órgão, descrição e aprovação). |
| `fato_despesas` | Fato | `id_registro (TEXT)` | 1.217 *(amostra 20 deps)* | Gastos líquidos da cota parlamentar (FK `deputado_id -> dim_deputados.id`). |

### 🔗 Acesso ao Banco em Modo Leitura (Supabase REST API)

O projeto conta com políticas de **Row Level Security (RLS)** habilitadas liberando exclusivamente leitura (`SELECT`) para consultas públicas de auditoria:

- **Base URL (Data API):** `https://hfppthrrbsnnkdwwfjvu.supabase.co/rest/v1/`
- **Consultar proposições classificadas e resumidas pela IA (JSON ao vivo):**
  [Abrir consulta de proposições com IA no navegador](https://hfppthrrbsnnkdwwfjvu.supabase.co/rest/v1/fato_proposicoes?select=id,sigla_tipo,numero,ano,tema_ia,score_tema_ia,resumo_ia,url_ficha&resumo_ia=not.is.null&order=data_apresentacao.desc&limit=10&apikey=sb_publishable_e1duaZgw45lb25oRjxBY7g_h6Mu8joV)
- **Consultar ranking de deputados (JSON ao vivo):**
  [Abrir dim_deputados no navegador](https://hfppthrrbsnnkdwwfjvu.supabase.co/rest/v1/dim_deputados?select=id,nome,sigla_partido,sigla_uf&limit=15&apikey=sb_publishable_e1duaZgw45lb25oRjxBY7g_h6Mu8joV)

---

## 🧠 Camada de IA: Prompts e Controle de Custo

### Taxonomia de 10 Temas (Embeddings)

`Tributário e Fiscal` • `Tecnologia, IA e Dados` • `Trabalho e Previdência` • `Saúde` • `Educação` • `Meio Ambiente e Saneamento` • `Agronegócio e Energia` • `Segurança Pública e Justiça` • `Economia, Mercado e Infraestrutura` • `Administração Pública e Homenagens`

### Prompt do Resumo Executivo (`gpt-4o-mini`)

- **System:** *"Você é analista sênior de relações governamentais da consultoria Bússola Pública. Escreva em português claro e direto para executivos (CEOs e diretores), sem jargão jurídico excessivo."*
- **User:** *"Tema classificado: {tema_ia} | Proposição: {sigla_tipo} {numero}/{ano} | Ementa: {ementa}. Resuma essa proposição em exatamente 3 linhas curtas e objetivas para um executivo: 1) O que muda na prática; 2) Quem ou qual setor é impactado; 3) Ponto de atenção."*

### Medição Real de Custo (Piloto de 10 → Escala de 30 dias)

Antes do processamento completo, validamos o custo com exatamente **10 registros**:

| Etapa | Modelo | Teste Piloto (10 itens) | Projeção / 1.000 itens | Execução 30 dias (novos itens) |
| :--- | :--- | :---: | :---: | :---: |
| **Caminho A (Embeddings)** | `text-embedding-3-small` | US$ 0,000026 | US$ 0,000918 | **US$ 0,004970** *(5.413 itens)* |
| **Caminho B (Resumos)** | `gpt-4o-mini` | US$ 0,000779 | US$ 0,077074 | **US$ 0,015415** *(200 itens)* |

> **Custo total para enriquecer a janela de 30 dias:** **~US$ 0,022 (~R$ 0,13)**.

---

## ⚙️ Principais Decisões Técnicas (e por quê)

1. **Começar com 7 dias e escalar para 30 dias:** Reduziu o tempo de depuração na API e no banco antes da carga completa.
2. **Camada Raw antes do Pandas:** Salvar os JSONs brutos em `data/raw/` permite reprocessar regras de negócio sem refazer requisições HTTP na Câmara.
3. **Filtro de estornos (`valor_liquido <= 0`) e Hash MD5 em Despesas:** A API da Câmara retorna milhares de estornos/ajustes negativos (5.176 descartados nos 6.399 registros brutos) e não fornece uma PK única garantida nem o `deputado_id` dentro do item — resolvido com injeção do ID na extração e geração determinística de Hash MD5.
4. **`votacoes.id` como `TEXT`:** A API utiliza IDs compostos com hífen (ex.: `1194323-116`).
5. **Batch Upsert (`execute_values` em lotes de 500):** Reduziu o tempo de carga no Supabase (West US) de ~6 minutos (linha a linha) para **~6,5 segundos**, garantindo idempotência.
6. **Filtro inteligente no Caminho B + Cache dos Temas:** 4.005 das 7.402 proposições eram trâmites internos/homenagens. Filtrar resumos apenas para `PL/PLP/PEC/MPV` estratégicos (284 proposições) economizou **~96% do custo de LLM**, e o cache local (`temas_embeddings_cache.json`) zerou re-chamadas de embeddings dos temas.

---

## 📸 Evidências de Execução

### Distribuição por Tema (Query Analítica — [`sql/analytics.sql`](sql/analytics.sql))

![Query Analítica no Supabase](docs/prints/supabase_analytics.png)

### Tabela Enriquecida pela IA no Supabase (`fato_proposicoes`)

![Tabela fato_proposicoes no Supabase](docs/prints/supabase_fato_proposicoes.png)

### Automação no n8n ([`n8n/radar_workflow.json`](n8n/radar_workflow.json))

![Execução verde no n8n](docs/prints/n8n_workflow_sucesso.png)

---

## 🚀 Como Executar Localmente

```bash
# 1. Clonar o repositório
git clone https://github.com/ludnoe/radar-legislativo-bussola.git
cd radar-legislativo-bussola

# 2. Criar e ativar o ambiente virtual
python -m venv .venv
# Windows PowerShell:
.venv\Scripts\Activate.ps1

# 3. Instalar dependências
pip install -r requirements.txt

# 4. Configurar variáveis de ambiente
cp .env.example .env
# Preencha DATABASE_URL (Supabase Session Pooler) e OPENAI_API_KEY no arquivo .env

# 5. Criar tabelas no Supabase executando sql/schema.sql no SQL Editor

# 6. Rodar o pipeline completo (Extract -> Transform -> Load -> IA)
python -m src.main
```

### Comandos auxiliares

- `python -m src.extract` — roda apenas a extração RAW
- `python -m src.load` — roda transformações Pandas + carga no Supabase
- `python -m src.ai_enrich` — teste piloto seguro de IA (apenas 10 proposições)
- `python -m src.ai_enrich --todos --resumos` — processa apenas registros pendentes (`IS NULL`)

---

## 📊 Apresentação Executiva (Pitch)

   Acesse os slides completos do projeto no Google Drive: [Ver Apresentação no Google Slides](https://docs.google.com/presentation/d/1-ZZxXQb2DtcTdI6sxv8joXDU1gjdn0e1nDvS_Kdx9oI/edit?usp=sharing)
