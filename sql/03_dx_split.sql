-- ===== Split combined diagnosis fields (only strings that did NOT match whole) =====

-- 1) Which known terms contain a comma? These commas must NOT be treated as separators.
DROP TABLE IF EXISTS split_pattern;
CREATE TABLE split_pattern AS
SELECT '\s*;\s*|\s*,(?!\s*(?:' || string_agg(DISTINCT trim(split_part(term, ',', 2)), '|') || '))\s*|\s+(?:[/+&]|w/)\s+' AS pat
FROM (SELECT lower(standard_diagnosis) AS term FROM dx_reference WHERE standard_diagnosis LIKE '%,%'
      UNION
      SELECT dx_norm FROM dx_map WHERE dx_norm LIKE '%,%') t;

-- 2) Split the unmatched strings that contain a separator; keep the position of each part
DROP TABLE IF EXISTS dx_parts;
CREATE TABLE dx_parts AS
SELECT c.report_id, p.ord, btrim(p.part) AS part
FROM clean_reports c
LEFT JOIN dx_reference r ON c.dx_norm = lower(r.standard_diagnosis)
LEFT JOIN dx_map m       ON c.dx_norm = m.dx_norm
CROSS JOIN LATERAL regexp_split_to_table(c.dx_norm, (SELECT pat FROM split_pattern))
       WITH ORDINALITY AS p(part, ord)
WHERE r.icd10_code IS NULL
  AND m.icd10_code IS NULL
  AND c.dx_norm ~ '[;,]|\s(?:[/+&]|w/)\s'
  AND btrim(p.part) <> '';

-- 3) Match each part
DROP TABLE IF EXISTS dx_parts_matched;
CREATE TABLE dx_parts_matched AS
SELECT p.report_id, p.ord, p.part, COALESCE(r.icd10_code, m.icd10_code) AS icd10_code
FROM dx_parts p
LEFT JOIN dx_reference r ON p.part = lower(r.standard_diagnosis)
LEFT JOIN dx_map m       ON p.part = m.dx_norm;

-- 4) Final diagnosis table: exact -> map -> split (part 1 = primary, part 2 = secondary)
DROP TABLE IF EXISTS dx_final;
CREATE TABLE dx_final AS
SELECT c.report_id,
       COALESCE(r.icd10_code, m.icd10_code, s1.icd10_code) AS primary_icd10,
       s2.icd10_code AS secondary_icd10,
       CASE WHEN r.icd10_code  IS NOT NULL THEN 'exact'
            WHEN m.icd10_code  IS NOT NULL THEN 'map'
            WHEN s1.icd10_code IS NOT NULL THEN 'split' END AS method
FROM clean_reports c
LEFT JOIN dx_reference r ON c.dx_norm = lower(r.standard_diagnosis)
LEFT JOIN dx_map m       ON c.dx_norm = m.dx_norm
LEFT JOIN dx_parts_matched s1 ON s1.report_id = c.report_id AND s1.ord = 1
LEFT JOIN dx_parts_matched s2 ON s2.report_id = c.report_id AND s2.ord = 2;
