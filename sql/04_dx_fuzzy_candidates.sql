-- ===== PART A: generate fuzzy-match CANDIDATES for review (changes nothing in dx_map) =====
CREATE EXTENSION IF NOT EXISTS pg_trgm;

-- 1) Vocabulary to match against: standard names + everything already in dx_map
DROP TABLE IF EXISTS dx_vocab;
CREATE TABLE dx_vocab AS
SELECT lower(standard_diagnosis) AS term, icd10_code FROM dx_reference
UNION
SELECT dx_norm, icd10_code FROM dx_map;

-- 2) Distinct strings that are still unmatched (whole strings and unmatched parts of split strings)
DROP TABLE IF EXISTS dx_unmatched;
CREATE TABLE dx_unmatched AS
SELECT c.dx_norm AS term, COUNT(*) AS n_rows
FROM dx_final f JOIN clean_reports c USING (report_id)
WHERE f.primary_icd10 IS NULL AND c.dx_norm IS NOT NULL
  AND c.dx_norm !~ '[;,]|\s[/+&]\s'
GROUP BY c.dx_norm
UNION ALL
SELECT part, COUNT(*) FROM dx_parts_matched
WHERE icd10_code IS NULL AND part <> '' GROUP BY part;

-- 3) For each one: best match, its score, and the best match pointing at a DIFFERENT code
DROP TABLE IF EXISTS dx_fuzzy_candidates;
CREATE TABLE dx_fuzzy_candidates AS
SELECT u.term, SUM(u.n_rows) AS n_rows,
       b.term AS best_match, b.icd10_code, ROUND(b.score::numeric, 3) AS score,
       ROUND((b.score - COALESCE(s.score, 0))::numeric, 3) AS margin
FROM dx_unmatched u
CROSS JOIN LATERAL (
    SELECT v.term, v.icd10_code, similarity(u.term, v.term) AS score
    FROM dx_vocab v ORDER BY similarity(u.term, v.term) DESC LIMIT 1) b
LEFT JOIN LATERAL (
    SELECT similarity(u.term, v.term) AS score
    FROM dx_vocab v WHERE v.icd10_code <> b.icd10_code
    ORDER BY similarity(u.term, v.term) DESC LIMIT 1) s ON true
GROUP BY u.term, b.term, b.icd10_code, b.score, s.score;
