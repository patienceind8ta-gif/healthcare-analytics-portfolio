-- ===== Recover blank diagnoses from report_text =====
-- 1) Pull the diagnosis wording out of the free text (5 layouts), only for rows with a blank field
DROP TABLE IF EXISTS dx_from_text;
CREATE TABLE dx_from_text AS
WITH t AS (
    SELECT r.report_id,
           -- protect full stops inside abbreviations ("resp. ", "ca. ", "p. ") so they are not read as sentence ends
           regexp_replace(r.report_text, '\m(resp|ca|p)\.\s+(?=infection|breast|falciparum)', E'\\1§ ', 'gi') AS txt
    FROM raw_reports r JOIN clean_reports c USING (report_id)
    WHERE c.dx_norm IS NULL
), seg AS (
    SELECT report_id,
           COALESCE(
               (regexp_match(txt, '(?:^|\n)\s*A:\s*([^\n]*)', 'i'))[1],                           -- SOAP "A:" line
               (regexp_match(txt, '(?:diagnosis|dx|impression|assessment)\s*:\s*(.*)', 'i'))[1]   -- labelled / narrative
           ) AS s
    FROM t
), cut AS (
    SELECT report_id,
           -- keep only the first line, and stop at the first full stop that ends a sentence
           regexp_replace(split_part(s, E'\n', 1), '\.(\s.*)?$', '') AS s1
    FROM seg
)
SELECT report_id,
       NULLIF(btrim(regexp_replace(lower(replace(
           -- remove a trailing severity word, e.g. "htn (mod)", "htn, severe", and "  Severity: mild"
           regexp_replace(regexp_replace(s1, '\s+severity\s*:.*$', '', 'i'),
                          '(\s*,\s*|\s+)\(?(mild|mld|mil|moderate|mod|severe|sev)\)?\s*$', '', 'i'),
           '§', '.')), '\s+', ' ', 'g')), '') AS dx_extracted
FROM cut;

-- 2) How many blank rows did we manage to extract something for?
SELECT COUNT(*) AS blank_rows, COUNT(dx_extracted) AS extracted FROM dx_from_text;

-- 3) Put the recovered wording into clean_reports, remembering where each diagnosis came from
ALTER TABLE clean_reports ADD COLUMN IF NOT EXISTS dx_source text;
UPDATE clean_reports SET dx_source = 'field' WHERE dx_norm IS NOT NULL AND dx_source IS NULL;
UPDATE clean_reports c
SET dx_norm = d.dx_extracted, dx_source = 'text'
FROM dx_from_text d
WHERE c.report_id = d.report_id AND c.dx_norm IS NULL AND d.dx_extracted IS NOT NULL;
