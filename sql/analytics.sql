-- ============================================================================
-- RADAR LEGISLATIVO (BÚSSOLA PÚBLICA) — QUERIES ANALÍTICAS DO CEO
-- ============================================================================

-- 1. Proposições por tema (IA) e por semana
SELECT
    DATE_TRUNC('week', data_apresentacao)::DATE AS semana_inicio,
    tema_ia,
    COUNT(*) AS total_proposicoes,
    ROUND(AVG(score_tema_ia)::NUMERIC, 3) AS confianca_media
FROM fato_proposicoes
WHERE tema_ia IS NOT NULL
GROUP BY 1, 2
ORDER BY semana_inicio DESC, total_proposicoes DESC;

-- 2. Ranking consolidado por tema nos últimos 30 dias
SELECT
    tema_ia,
    COUNT(*) AS total_proposicoes,
    COUNT(resumo_ia) AS com_resumo_executivo,
    ROUND(AVG(score_tema_ia)::NUMERIC, 3) AS score_medio
FROM fato_proposicoes
GROUP BY tema_ia
ORDER BY total_proposicoes DESC;

-- 3. Deputados com maior gasto na cota parlamentar (amostra de 20 deputados)
SELECT
    d.nome AS deputado,
    d.sigla_partido AS partido,
    d.sigla_uf AS uf,
    COUNT(f.id_registro) AS qtd_despesas,
    ROUND(SUM(f.valor_liquido)::NUMERIC, 2) AS total_gasto_brl
FROM fato_despesas f
INNER JOIN dim_deputados d ON f.deputado_id = d.id
GROUP BY d.id, d.nome, d.sigla_partido, d.sigla_uf
ORDER BY total_gasto_brl DESC
LIMIT 15;

-- 4. Votações registradas nos últimos 30 dias por órgão da Câmara
SELECT
    COALESCE(sigla_orgao, 'Não informado') AS orgao,
    COUNT(*) AS total_votacoes,
    SUM(CASE WHEN aprovacao = 1 THEN 1 ELSE 0 END) AS aprovadas
FROM fato_votacoes
GROUP BY sigla_orgao
ORDER BY total_votacoes DESC
LIMIT 15;

-- 5. Amostra pronta para relatório semanal executivo (IA aplicada)
SELECT
    sigla_tipo || ' ' || COALESCE(numero::TEXT, 's/n') || '/' || COALESCE(ano::TEXT, 's/ano') AS proposicao,
    tema_ia,
    TO_CHAR(data_apresentacao, 'DD/MM/YYYY') AS data_apresentacao,
    resumo_ia,
    url_ficha
FROM fato_proposicoes
WHERE resumo_ia IS NOT NULL
ORDER BY data_apresentacao DESC NULLS LAST, id DESC
LIMIT 10;