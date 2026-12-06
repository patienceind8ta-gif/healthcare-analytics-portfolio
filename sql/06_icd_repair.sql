-- ===== ICD-10 repair: check every typed code against the diagnosis it was meant to describe =====
-- Principle: a code is assigned from the documentation (the diagnosis), so the typed code is
-- verified against dx_final.primary_icd10 instead of being trusted.
DROP TABLE IF EXISTS icd_repair;
CREATE TABLE icd_repair AS
WITH step1 AS (
    -- 1) format: add the missing dot (E119 -> E11.9, S060X0 -> S06.0X0)
    SELECT c.report_id,
           NULLIF(c.icd_norm, '') AS typed,
           CASE WHEN c.icd_norm ~ '^[A-Z][0-9]{2}[0-9A-Z]+$'
                THEN left(c.icd_norm, 3) || '.' || substr(c.icd_norm, 4)
                ELSE NULLIF(c.icd_norm, '') END AS fmt
    FROM clean_reports c
), step2 AS (
    -- 2) truncated codes: expand a 3-character stub only if exactly one reference code starts with it
    SELECT s.report_id, s.typed, s.fmt,
           CASE WHEN s.fmt ~ '^[A-Z][0-9]{2}$'
                     AND s.fmt NOT IN (SELECT icd10_code FROM dx_reference)
                THEN (SELECT CASE WHEN COUNT(*) = 1 THEN MIN(r.icd10_code) END
                      FROM dx_reference r WHERE r.icd10_code LIKE s.fmt || '.%')
                ELSE s.fmt END AS repaired
    FROM step1 s
)
SELECT p.report_id, p.typed, p.fmt, p.repaired,
       f.primary_icd10 AS diagnosis_code,
       -- 3) verdict: compare the repaired code with the code the diagnosis calls for
       CASE WHEN p.typed IS NULL                                  THEN 'missing - filled from diagnosis'
            WHEN p.typed = f.primary_icd10                        THEN 'ok as typed'
            WHEN p.repaired = f.primary_icd10 AND p.fmt <> p.typed THEN 'format repaired (dot added)'
            WHEN p.repaired = f.primary_icd10                     THEN 'truncated - expanded'
            WHEN p.repaired IS NULL                               THEN 'unresolved (ambiguous stub)'
            ELSE 'CONFLICT - typed code disagrees with diagnosis' END AS icd_status,
       f.primary_icd10 AS final_icd10
FROM step2 p
JOIN dx_final f USING (report_id);

SELECT icd_status, COUNT(*) AS rows, ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct
FROM icd_repair GROUP BY icd_status ORDER BY rows DESC;
