-- ===== Medication standardisation, part 2: recover blanks from the text, then list fuzzy candidates =====
-- 1) For blank fields only: find the drug in report_text. If the report mentions no treatment, the result stays blank.
DROP TABLE IF EXISTS med_from_text;
CREATE TABLE med_from_text AS
WITH seg AS (
    SELECT c.report_id,
           (regexp_match(r.report_text,
               '(?:\mrx\s*:|\mtreatment\s*:|\mmeds\s*:|\mmedication\s*:|\mstarted\s+on|\mprescribed)\s*(.*)', 'i'))[1] AS s
    FROM med_clean c JOIN raw_reports r USING (report_id)
    WHERE c.med_norm IS NULL
), cut AS (
    -- keep the first line, and stop at the first ';' or sentence-ending full stop
    SELECT report_id, regexp_replace(split_part(s, E'\n', 1), ';.*$|\.(\s.*)?$', '') AS s1 FROM seg
)
SELECT report_id,
       NULLIF(btrim(regexp_replace(lower(btrim(regexp_replace(s1, '\s+', ' ', 'g'))),
           '\s+(?:od|bd|tds|qid|prn|nocte|mane|stat)(?:\s+(?:x\s*\d+/\d+|for\s+\d+\s+(?:days?|weeks?)))?$|\s+(?:1 dose|single dose)$',
           '')), '') AS med_extracted
FROM cut;

SELECT COUNT(*) AS blank_fields_searched, COUNT(med_extracted) AS drug_found_in_text FROM med_from_text;

-- 2) Write what was found into med_clean, remembering the source
ALTER TABLE med_clean ADD COLUMN IF NOT EXISTS med_source text;
UPDATE med_clean SET med_source = 'field' WHERE med_norm IS NOT NULL AND med_source IS NULL;
UPDATE med_clean c SET med_norm = t.med_extracted, med_source = 'text'
FROM med_from_text t
WHERE c.report_id = t.report_id AND c.med_norm IS NULL AND t.med_extracted IS NOT NULL;

-- 3) Rebuild the final table
DROP TABLE IF EXISTS med_final;
CREATE TABLE med_final AS
SELECT c.report_id, c.med_norm, c.med_source,
       COALESCE(r.standard_medication, m.standard_medication) AS medication,
       CASE WHEN r.standard_medication IS NOT NULL THEN 'exact'
            WHEN m.standard_medication IS NOT NULL THEN 'map' END AS method
FROM med_clean c
LEFT JOIN med_reference r ON c.med_norm = lower(r.standard_medication)
LEFT JOIN med_map m       ON c.med_norm = m.med_norm;

-- 4) Fuzzy candidates for what is still unmatched (changes nothing in med_map yet)
CREATE EXTENSION IF NOT EXISTS pg_trgm;
DROP TABLE IF EXISTS med_vocab;
CREATE TABLE med_vocab AS
SELECT lower(standard_medication) AS term, standard_medication FROM med_reference
UNION
SELECT med_norm, standard_medication FROM med_map;

DROP TABLE IF EXISTS med_fuzzy_candidates;
CREATE TABLE med_fuzzy_candidates AS
SELECT u.med_norm AS term, COUNT(*) AS n_rows,
       b.standard_medication AS best_medication, b.score,
       ROUND((b.score - COALESCE(s.score, 0))::numeric, 3) AS margin
FROM med_final u
CROSS JOIN LATERAL (
    SELECT v.standard_medication, ROUND(similarity(u.med_norm, v.term)::numeric, 3) AS score
    FROM med_vocab v ORDER BY similarity(u.med_norm, v.term) DESC LIMIT 1) b
LEFT JOIN LATERAL (
    SELECT similarity(u.med_norm, v.term) AS score
    FROM med_vocab v WHERE v.standard_medication <> b.standard_medication
    ORDER BY similarity(u.med_norm, v.term) DESC LIMIT 1) s ON true
WHERE u.medication IS NULL AND u.med_norm IS NOT NULL
GROUP BY u.med_norm, b.standard_medication, b.score, s.score;

SELECT COUNT(*) AS strings_to_review, SUM(n_rows) AS rows FROM med_fuzzy_candidates;
