-- ===== Repair: refill ONLY lab_reference (23 tests with unit and reference range) =====
-- Safe to run: it does not touch lab_name_map, unit_map or flag_map.
DROP TABLE IF EXISTS lab_reference;
CREATE TABLE lab_reference (test text PRIMARY KEY, unit text, ref_range text, lo numeric, hi numeric);
INSERT INTO lab_reference (test, unit, ref_range) VALUES
  ('Arterial pO2', 'mmHg', '80-100'),
  ('BNP', 'pg/mL', '0-100'),
  ('Blood glucose', 'mg/dL', '70-140'),
  ('CA 15-3', 'U/mL', '0-30'),
  ('CD4 count', 'cells/uL', '500-1500'),
  ('CRP', 'mg/L', '0-5'),
  ('Creatinine', 'mg/dL', '0.6-1.2'),
  ('ESR', 'mm/hr', '0-20'),
  ('Eosinophil count', 'x10^9/L', '0-0.5'),
  ('Fasting glucose', 'mg/dL', '70-100'),
  ('HbA1c', '%', '4.0-5.6'),
  ('Hemoglobin', 'g/dL', '12-16'),
  ('IgE total', 'IU/mL', '0-100'),
  ('LDH', 'U/L', '140-280'),
  ('LDL cholesterol', 'mg/dL', '0-100'),
  ('Platelet count', 'x10^9/L', '150-400'),
  ('Potassium', 'mmol/L', '3.5-5.0'),
  ('TSH', 'mIU/L', '0.4-4.0'),
  ('Triglycerides', 'mg/dL', '0-150'),
  ('Troponin I', 'ng/mL', '0-0.04'),
  ('Urine WBC', '/hpf', '0-5'),
  ('WBC count', 'x10^9/L', '4-11'),
  ('eGFR', 'mL/min', '90-120');
UPDATE lab_reference SET lo = split_part(ref_range, '-', 1)::numeric, hi = split_part(ref_range, '-', 2)::numeric;

SELECT COUNT(*) AS lab_reference_rows, COUNT(lo) AS rows_with_lo_hi FROM lab_reference;
