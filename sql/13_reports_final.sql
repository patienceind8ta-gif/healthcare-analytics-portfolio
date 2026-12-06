-- ===== reports_final: one row per report, cleaned columns only, ready for Power BI =====
-- Built only from columns already used in dq_scorecard.sql, so no guessed names.
-- Joins to the encounters table in Power BI on encounter_id.

-- 0) Safety check: each cleaned table should have at most ONE row per report.
--    If any "dup_reports" value is above 0, stop and send me this result.
SELECT 'dx_final' AS tbl, COUNT(*) - COUNT(DISTINCT report_id) AS dup_reports FROM dx_final
UNION ALL SELECT 'icd_repair', COUNT(*) - COUNT(DISTINCT report_id) FROM icd_repair
UNION ALL SELECT 'med_final',  COUNT(*) - COUNT(DISTINCT report_id) FROM med_final
UNION ALL SELECT 'date_final', COUNT(*) - COUNT(DISTINCT report_id) FROM date_final
UNION ALL SELECT 'lab_final',  COUNT(*) - COUNT(DISTINCT report_id) FROM lab_final;

-- 1) Build the table
DROP TABLE IF EXISTS reports_final;
CREATE TABLE reports_final AS
SELECT r.report_id,
       r.encounter_id,
       r.patient_id,
       d.final_date          AS report_date,
       d.clarity             AS date_clarity,
       ref.standard_diagnosis AS diagnosis,
       x.primary_icd10       AS diagnosis_icd10,
       x.method              AS diagnosis_method,
       i.final_icd10         AS icd10_code,
       i.icd_status,
       (i.final_icd10 IS DISTINCT FROM x.primary_icd10) AS icd_conflict,
       m.medication,
       m.method              AS medication_method,
       l.test                AS lab_test,
       l.value               AS lab_value,
       l.unit                AS lab_unit,
       l.flag                AS lab_flag
FROM raw_reports r
LEFT JOIN dx_final     x   USING (report_id)
LEFT JOIN dx_reference ref ON ref.icd10_code = x.primary_icd10
LEFT JOIN icd_repair   i   USING (report_id)
LEFT JOIN med_final    m   USING (report_id)
LEFT JOIN date_final   d   USING (report_id)
LEFT JOIN lab_final    l   USING (report_id);

ALTER TABLE reports_final ADD PRIMARY KEY (report_id);

-- 2) Check: expect 216,648 rows, one per report, and one report per encounter
SELECT COUNT(*)                     AS total_rows,
       COUNT(DISTINCT report_id)    AS reports,
       COUNT(DISTINCT encounter_id) AS encounters,
       COUNT(diagnosis)             AS with_diagnosis,
       COUNT(medication)            AS with_medication,
       COUNT(lab_test)              AS with_lab,
       SUM(icd_conflict::int)       AS icd_conflicts
FROM reports_final;
