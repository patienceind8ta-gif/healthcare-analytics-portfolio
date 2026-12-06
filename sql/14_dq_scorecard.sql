-- ===== Data quality scorecard: one tidy source for the Power BI dashboard =====
-- Needs the finished tables: dx_final, clean_reports, icd_repair, med_final, date_final, lab_final, answer_key.

-- 1) One row per field: where it started, where it ended, and how it was scored against the answer key
DROP TABLE IF EXISTS dq_scorecard;
CREATE TABLE dq_scorecard AS
SELECT 1 AS field_order, 'Diagnosis' AS field,
       (SELECT COUNT(*) FROM dx_final) AS rows_in_scope,
       (SELECT COUNT(*) FROM clean_reports c JOIN dx_reference r ON c.dx_norm = lower(r.standard_diagnosis) WHERE c.dx_source = 'field') AS baseline_correct,
       (SELECT COUNT(*) FROM dx_final WHERE primary_icd10 IS NOT NULL) AS standardised,
       (SELECT COUNT(*) FROM dx_final f JOIN answer_key k USING (report_id) WHERE f.primary_icd10 = k.std_primary_icd10) AS final_correct
UNION ALL
SELECT 2, 'ICD-10 code', (SELECT COUNT(*) FROM icd_repair),
       (SELECT COUNT(*) FROM raw_reports r JOIN answer_key k USING (report_id) WHERE r.icd_code_raw = k.std_primary_icd10),
       (SELECT COUNT(*) FROM icd_repair WHERE final_icd10 IS NOT NULL),
       (SELECT COUNT(*) FROM icd_repair i JOIN answer_key k USING (report_id) WHERE i.final_icd10 = k.std_primary_icd10)
UNION ALL
SELECT 3, 'Medication',
       (SELECT COUNT(*) FROM answer_key WHERE std_medication IS NOT NULL),
       (SELECT COUNT(*) FROM med_final WHERE med_source = 'field' AND method = 'exact'),
       (SELECT COUNT(*) FROM med_final WHERE medication IS NOT NULL),
       (SELECT COUNT(*) FROM med_final f JOIN answer_key k USING (report_id) WHERE f.medication = k.std_medication)
UNION ALL
SELECT 4, 'Report date', (SELECT COUNT(*) FROM date_final),
       (SELECT COUNT(*) FROM date_final WHERE naive_date = register_date),
       (SELECT COUNT(*) FROM date_final WHERE final_date IS NOT NULL),
       (SELECT COUNT(*) FROM date_final f JOIN answer_key k USING (report_id) WHERE f.final_date = k.std_report_date::date)
UNION ALL
SELECT 5, 'Lab results', (SELECT COUNT(*) FROM answer_key WHERE std_lab_test_name IS NOT NULL),
       (SELECT COUNT(*) FROM lab_final WHERE name_method = 'exact'),
       (SELECT COUNT(*) FROM lab_final),
       (SELECT COUNT(*) FROM lab_final f JOIN answer_key k USING (report_id)
         WHERE f.test = k.std_lab_test_name AND f.value = k.std_lab_value::numeric AND f.unit = k.std_lab_unit AND f.flag = k.std_lab_flag);

ALTER TABLE dq_scorecard ADD COLUMN baseline_pct numeric, ADD COLUMN final_pct numeric;
UPDATE dq_scorecard SET baseline_pct = ROUND(100.0 * baseline_correct / rows_in_scope, 1),
                        final_pct    = ROUND(100.0 * final_correct / rows_in_scope, 1);

-- 2) Long format: how each field's values were resolved (for stacked bars and breakdown pages)
DROP TABLE IF EXISTS dq_breakdown;
CREATE TABLE dq_breakdown AS
SELECT 'Diagnosis' AS field, 'Method' AS dimension, COALESCE(method, 'unmatched') AS category, COUNT(*) AS rows FROM dx_final GROUP BY 3
UNION ALL SELECT 'Diagnosis', 'Source of wording', COALESCE(c.dx_source, 'field'), COUNT(*) FROM dx_final f JOIN clean_reports c USING (report_id) GROUP BY 3
UNION ALL SELECT 'ICD-10 code', 'Status', icd_status, COUNT(*) FROM icd_repair GROUP BY 3
UNION ALL SELECT 'Medication', 'Method', COALESCE(method, CASE WHEN med_norm IS NULL THEN 'blank - nothing documented' ELSE 'unmatched' END), COUNT(*) FROM med_final GROUP BY 3
UNION ALL SELECT 'Medication', 'Source of wording', COALESCE(med_source, 'none'), COUNT(*) FROM med_final GROUP BY 3
UNION ALL SELECT 'Report date', 'Clarity', clarity, COUNT(*) FROM date_final GROUP BY 3
UNION ALL SELECT 'Report date', 'Status', status, COUNT(*) FROM date_final GROUP BY 3
UNION ALL SELECT 'Lab results', 'Test name method', name_method, COUNT(*) FROM lab_final GROUP BY 3
UNION ALL SELECT 'Lab results', 'Unit', unit_source, COUNT(*) FROM lab_final GROUP BY 3
UNION ALL SELECT 'Lab results', 'Flag', flag_source, COUNT(*) FROM lab_final GROUP BY 3;

SELECT field, rows_in_scope, baseline_correct, baseline_pct, final_correct, final_pct FROM dq_scorecard ORDER BY field_order;
