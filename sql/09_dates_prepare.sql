-- ===== Dates: parse 7 formats, flag the ambiguous ones, reconcile with the encounter register =====
-- Needs the table encounter_register (encounter_id, encounter_date) to exist.

-- 1) Parse every date string. nn/nn/yyyy is read BOTH ways (dd/mm and mm/dd); an impossible reading becomes NULL.
DROP TABLE IF EXISTS date_parse;
CREATE TABLE date_parse AS
WITH p AS (
    SELECT r.report_id, r.encounter_id, btrim(r.report_date_raw) AS raw,
           regexp_match(btrim(r.report_date_raw), '^(\d{1,2})/(\d{1,2})/(\d{4})$') AS nn
    FROM raw_reports r
), q AS (
    SELECT report_id, encounter_id, raw, nn,
           CASE WHEN raw ~ '^\d{4}-\d{2}-\d{2}$'          THEN 'yyyy-mm-dd'
                WHEN raw ~ '^\d{1,2}-[A-Za-z]{3}-\d{4}$'  THEN 'dd-Mon-yyyy'
                WHEN raw ~ '^\d{1,2} [A-Za-z]+ \d{4}$'    THEN 'dd Month yyyy'
                WHEN raw ~ '^\d{1,2}\.\d{1,2}\.\d{4}$'    THEN 'dd.mm.yyyy'
                WHEN raw ~ '^\d{1,2}/\d{1,2}/\d{2}$'      THEN 'dd/mm/yy'
                WHEN nn IS NOT NULL                       THEN 'nn/nn/yyyy'
                ELSE 'unrecognised' END AS fmt
    FROM p
), n AS (
    SELECT q.*, (nn)[1]::int AS a, (nn)[2]::int AS b, (nn)[3]::int AS y FROM q)
SELECT report_id, encounter_id, raw, fmt,
       CASE fmt WHEN 'yyyy-mm-dd'    THEN to_date(raw, 'YYYY-MM-DD')
                WHEN 'dd-Mon-yyyy'   THEN to_date(raw, 'DD-Mon-YYYY')
                WHEN 'dd Month yyyy' THEN to_date(raw, 'DD Month YYYY')
                WHEN 'dd.mm.yyyy'    THEN to_date(raw, 'DD.MM.YYYY')
                WHEN 'dd/mm/yy'      THEN to_date(raw, 'DD/MM/YY') END AS parsed_date,
       CASE WHEN fmt = 'nn/nn/yyyy' AND b BETWEEN 1 AND 12 THEN
            CASE WHEN a BETWEEN 1 AND EXTRACT(day FROM make_date(y, b, 1) + interval '1 month' - interval '1 day')
                 THEN make_date(y, b, a) END END AS dmy_date,
       CASE WHEN fmt = 'nn/nn/yyyy' AND a BETWEEN 1 AND 12 THEN
            CASE WHEN b BETWEEN 1 AND EXTRACT(day FROM make_date(y, a, 1) + interval '1 month' - interval '1 day')
                 THEN make_date(y, a, b) END END AS mdy_date
FROM n;

-- 2) Decide: what can the string alone tell us, and what needs the register?
DROP TABLE IF EXISTS date_final;
CREATE TABLE date_final AS
WITH c AS (
    SELECT d.*,
           CASE WHEN d.fmt <> 'nn/nn/yyyy'                                   THEN 'unambiguous format'
                WHEN d.dmy_date IS NOT NULL AND d.mdy_date IS NULL           THEN 'only dd/mm is possible'
                WHEN d.mdy_date IS NOT NULL AND d.dmy_date IS NULL           THEN 'only mm/dd is possible'
                WHEN d.dmy_date = d.mdy_date                                 THEN 'same either way'
                ELSE 'AMBIGUOUS (dd/mm or mm/dd)' END AS clarity
    FROM date_parse d
), r AS (
    SELECT c.*, g.encounter_date AS register_date,
           CASE WHEN c.clarity = 'AMBIGUOUS (dd/mm or mm/dd)' THEN NULL
                WHEN c.clarity = 'only mm/dd is possible'     THEN c.mdy_date
                WHEN c.fmt = 'nn/nn/yyyy'                     THEN c.dmy_date
                ELSE c.parsed_date END AS rule_date
    FROM c LEFT JOIN encounter_register g USING (encounter_id))
SELECT report_id, raw AS report_date_raw, fmt, clarity, register_date,
       CASE WHEN clarity = 'AMBIGUOUS (dd/mm or mm/dd)'
            THEN CASE WHEN dmy_date = register_date THEN dmy_date
                      WHEN mdy_date = register_date THEN mdy_date END
            ELSE rule_date END AS final_date,
       CASE WHEN clarity = 'AMBIGUOUS (dd/mm or mm/dd)'
            THEN CASE WHEN dmy_date = register_date OR mdy_date = register_date THEN 'resolved using register'
                      ELSE 'UNRESOLVED' END
            WHEN rule_date = register_date THEN 'agrees with register'
            ELSE 'DISAGREES with register' END AS status,
       CASE WHEN fmt = 'nn/nn/yyyy' THEN dmy_date ELSE parsed_date END AS naive_date   -- the "always assume dd/mm" rule
FROM r;

-- 3) Results
SELECT clarity, COUNT(*) AS rows FROM date_final GROUP BY 1 ORDER BY 2 DESC;
SELECT status, COUNT(*) AS rows FROM date_final GROUP BY 1 ORDER BY 2 DESC;
SELECT COUNT(*) FILTER (WHERE naive_date = register_date) AS naive_rule_correct,
       COUNT(*) FILTER (WHERE final_date = register_date) AS final_correct,
       COUNT(*) AS total
FROM date_final;
