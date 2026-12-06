-- ===== Lab results, EXTRACT (safe to re-run after changing lab_name_map) =====
-- Needs lab_setup.sql to have been run once.

-- 1) Find the line that holds the lab result (labelled line, or the last sentence of the SOAP "O:" line)
DROP TABLE IF EXISTS lab_segment;
CREATE TABLE lab_segment AS
WITH t AS (
    SELECT report_id,
           -- protect full stops that are not sentence ends: "S. creatinine", "U. WBC", and a flag "crit." that is followed by a range
           regexp_replace(regexp_replace(report_text, '\m(s|u)\.\s+(?=creatinine|wbc)', E'\\1§ ', 'gi'),
                  '\m(crit)\.\s+(?=[\(\[]?\s*(?:ref|normal))', E'\\1§ ', 'gi') AS txt
    FROM raw_reports
), s AS (
    SELECT report_id,
           COALESCE(
               (regexp_match(txt, '\m(?:labs?|investigations|results)\s*:\s*(.*)', 'i'))[1],
               (regexp_match(txt, '(?:^|\n)\s*O:\s*([^\n]*)', 'i'))[1]) AS s,
           (regexp_match(txt, '\m(?:labs?|investigations|results)\s*:', 'i')) IS NOT NULL AS labelled
    FROM t
), c AS (
    SELECT report_id, labelled,
           CASE WHEN labelled THEN regexp_replace(split_part(s, E'\n', 1), '\.(\s.*)?$', '')
                ELSE (regexp_split_to_array(split_part(s, E'\n', 1), '\.\s+'))[array_length(regexp_split_to_array(split_part(s, E'\n', 1), '\.\s+'), 1)] END AS seg
    FROM s WHERE s IS NOT NULL)
SELECT report_id, labelled, NULLIF(btrim(seg), '') AS seg FROM c;

-- 2) Take the line apart: test name | value | unit | flag  (spaces collapsed, µ unified, reference range removed first)
DROP TABLE IF EXISTS lab_parsed;
CREATE TABLE lab_parsed AS
WITH a AS (
    SELECT report_id,
           -- a value written straight against a unit that starts with digits ("13.9" + "10*9/L") needs a space between them
           btrim(regexp_replace(
               regexp_replace(regexp_replace(translate(lower(replace(seg, '§', '.')), 'μ', 'µ'), '\s+', ' ', 'g'), '(\d)(10[\^*]9/l)', '\1 \2', 'g'),
               '\s*[\(\[]?\s*(?:ref|normal)\s*:?\s*-?[\d.]+\s*[-–]\s*-?[\d.]+\s*[\)\]]?\s*$', '')) AS s0
    FROM lab_segment WHERE seg ~ '(^|[\s:=])\d'
), b AS (
    -- flag = a flag word at the very end, optionally in (), [] or after a comma
    SELECT report_id, s0,
           (regexp_match(s0, '(?:\s*[\(\[,]\s*|\s+)(within normal limits|critical value|panic value|critical|elevated|decreased|reduced|raised|normal|high|crit\.?|wnl|low|h|l|n|↑|↓|\*\*\*)\s*[\)\]]?\s*$'))[1] AS flag_txt
    FROM a
), c AS (
    SELECT report_id, s0, flag_txt,
           btrim(regexp_replace(s0, '(?:\s*[\(\[,]\s*|\s+)(within normal limits|critical value|panic value|critical|elevated|decreased|reduced|raised|normal|high|crit\.?|wnl|low|h|l|n|↑|↓|\*\*\*)\s*[\)\]]?\s*$', '')) AS s1
    FROM b
), d AS (
    -- value = the LAST stand-alone number (so names that contain digits, like "CA 15-3", still work)
    SELECT report_id, flag_txt, s1,
           regexp_match(s1, '^(.*)(?<=[\s:=])(-?\d+(?:[.,]\d+)?)(?![\d^*]|[.,]\d)\s*(.*)$') AS m
    FROM c)
SELECT report_id,
       btrim(regexp_replace(btrim(m[1]), '[\s:=]+$', '')) AS name_norm,
       replace(m[2], ',', '.')::numeric AS value,
       NULLIF(btrim(m[3]), '') AS unit_norm,
       regexp_replace(flag_txt, '\.$', '') AS flag_norm
FROM d WHERE m IS NOT NULL;

-- 3) Standardise name, unit and flag; fill a missing unit from the test; recompute a missing flag from value and range
DROP TABLE IF EXISTS lab_final;
CREATE TABLE lab_final AS
WITH x AS (
    SELECT p.report_id, p.name_norm, p.value, p.unit_norm, p.flag_norm,
           COALESCE(r.test, m.test) AS test,
           CASE WHEN r.test IS NOT NULL THEN 'exact' WHEN m.test IS NOT NULL THEN 'map' END AS name_method
    FROM lab_parsed p
    LEFT JOIN lab_reference r ON p.name_norm = lower(r.test)
    LEFT JOIN lab_name_map m  ON p.name_norm = m.name_norm)
SELECT x.report_id, x.name_norm, x.test, x.name_method, x.value,
       COALESCE(u.unit, ref.unit) AS unit,
       CASE WHEN x.unit_norm IS NULL THEN 'filled from test' WHEN u.unit IS NULL THEN 'UNKNOWN unit text' ELSE 'from text' END AS unit_source,
       COALESCE(f.flag,
                CASE WHEN x.value > ref.hi + 3.5 * (ref.hi - ref.lo) THEN 'Critical'
                     WHEN x.value > ref.hi THEN 'High'
                     WHEN x.value < ref.lo - 0.8 * (ref.hi - ref.lo) THEN 'Critical'
                     WHEN x.value < ref.lo THEN 'Low'
                     ELSE 'Normal' END) AS flag,
       CASE WHEN x.value > ref.hi + 3.5 * (ref.hi - ref.lo) THEN 'Critical'
            WHEN x.value > ref.hi THEN 'High'
            WHEN x.value < ref.lo - 0.8 * (ref.hi - ref.lo) THEN 'Critical'
            WHEN x.value < ref.lo THEN 'Low'
            ELSE 'Normal' END AS rule_flag,
       CASE WHEN f.flag IS NOT NULL THEN 'from text' WHEN x.flag_norm IS NULL THEN 'recomputed from range' ELSE 'UNKNOWN flag text' END AS flag_source
FROM x
LEFT JOIN lab_reference ref ON ref.test = x.test
LEFT JOIN unit_map u ON u.unit_norm = x.unit_norm
LEFT JOIN flag_map f ON f.flag_norm = x.flag_norm
WHERE x.test IS NOT NULL;

-- 4) Fuzzy candidates for test names that were not recognised (vitals lines such as "BP 120/80 ... HR 88" are ignored)
CREATE EXTENSION IF NOT EXISTS pg_trgm;
DROP TABLE IF EXISTS lab_vocab;
CREATE TABLE lab_vocab AS
SELECT lower(test) AS term, test FROM lab_reference
UNION
SELECT name_norm, test FROM lab_name_map;

DROP TABLE IF EXISTS lab_fuzzy_candidates;
CREATE TABLE lab_fuzzy_candidates AS
SELECT u.name_norm AS term, COUNT(*) AS n_rows,
       b.test AS best_test, b.score,
       ROUND((b.score - COALESCE(s.score, 0))::numeric, 3) AS margin
FROM lab_parsed u
CROSS JOIN LATERAL (
    SELECT v.test, ROUND(similarity(u.name_norm, v.term)::numeric, 3) AS score
    FROM lab_vocab v ORDER BY similarity(u.name_norm, v.term) DESC LIMIT 1) b
LEFT JOIN LATERAL (
    SELECT similarity(u.name_norm, v.term) AS score
    FROM lab_vocab v WHERE v.test <> b.test
    ORDER BY similarity(u.name_norm, v.term) DESC LIMIT 1) s ON true
WHERE NOT EXISTS (SELECT 1 FROM lab_final f WHERE f.report_id = u.report_id)
  AND u.name_norm !~ '\d+\s*/\s*\d+'
  AND u.name_norm !~ '(^|[^a-z])(bp|b/p|hr|pr|pulse|temp|rr|spo2|sats?|o2|resp)([^a-z]|$)'
GROUP BY u.name_norm, b.test, b.score, s.score;

SELECT COUNT(*) AS names_to_review, COALESCE(SUM(n_rows), 0) AS rows FROM lab_fuzzy_candidates;

-- 5) Summary
SELECT 'labs extracted and standardised' AS what, COUNT(*) AS rows FROM lab_final
UNION ALL SELECT 'unit read from the text', COUNT(*) FROM lab_final WHERE unit_source = 'from text'
UNION ALL SELECT 'unit filled in from the test', COUNT(*) FROM lab_final WHERE unit_source = 'filled from test'
UNION ALL SELECT 'flag read from the text', COUNT(*) FROM lab_final WHERE flag_source = 'from text'
UNION ALL SELECT 'flag recomputed from value and range', COUNT(*) FROM lab_final WHERE flag_source = 'recomputed from range'
UNION ALL SELECT 'test names still to review', COUNT(*) FROM lab_fuzzy_candidates;

-- 6) Is the flag rule trustworthy? Compare it with the flags that WERE written in the text
SELECT COUNT(*) AS rows_with_a_written_flag,
       COUNT(*) FILTER (WHERE rule_flag = flag) AS rule_agrees
FROM lab_final WHERE flag_source = 'from text';
