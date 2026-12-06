# Healthcare Performance Analytics: from messy clinical notes to an executive dashboard

An end-to-end analytics project. I cleaned and standardised **216,648 free-text clinical reports**, joined them to structured encounter records, and built a **six-page interactive Power BI dashboard** with an executive report of findings and recommendations.

> All patients, clinicians, facilities and values are **synthetic**. This is a portfolio project, not real health data.

## Results at a glance

| | |
| --- | --- |
| Accuracy gain from cleaning | **+43.75 percentage points** against a reference answer key |
| Values corrected | **416,944** across diagnosis, ICD-10, medication, date and lab fields |
| Frequent attenders | **11%** of patients account for **36%** of encounters |
| Chronic illness | Raises 30-day readmission from **8.1%** to **12–13%** |
| Revenue | **87.0%** of charges collected; self-pay patients pay only **77%** |
| Data issue found | **668** deceased patients still flagged for follow-up |

## Process

```
Raw clinical reports ──► 1. Profile ──► 2. Clean ──► 3. Standardise ──► 4. Validate ──► 5. Model & analyse
(216,648 notes,           (counts,       (case,         (35 diagnoses     (score vs         (Power BI: 41
 11.8 errors each)         top            spacing,       + ICD-10,         answer key,       measures,
                           spellings)     splits,        generic drugs,    rule checks)      6 pages)
                                          dates)         ISO dates, labs)
```

1. **Profile.** Count distinct values per field and list the most common spellings. The 35 diagnoses appeared in about 7,700 different spellings.
2. **Clean.** Normalise case and spacing, split combined fields, separate drug names from dose text, fix decimal commas, and parse dates from seven formats.
3. **Standardise.** For each field: exact match, then a curated mapping table, then reviewed fuzzy matching (PostgreSQL `pg_trgm`), with the free text as the fallback. Every value records the method that produced it.
4. **Validate.** Score each field against the answer key before and after cleaning, and run consistency rules (code against diagnosis, date against register, death against follow-up).
5. **Model and analyse.** Join the cleaned reports one-to-one to the encounters, add a calendar table, define KPIs and build the dashboard.

The full write-up is in **[docs/executive-report.md](docs/executive-report.md)**.

## Dashboard

| Page | What it answers |
| --- | --- |
| Overview | How much activity, from whom, and how it is trending |
| Access & experience | Waiting times by triage level and department; satisfaction |
| Inpatient | Admissions, length of stay, outcomes, readmissions by diagnosis |
| Revenue | Charges, collections, balances owed and write-offs by insurance type |
| Chronic care | Chronic-condition impact; frequent attenders by diagnosis category |
| Data quality | Accuracy before and after cleaning; how each value was resolved |

### Overview
![Overview page](docs/images/1-overview.png)

### Access & experience
![Access and experience page](docs/images/2-access-and-experience.png)

### Inpatient care
![Inpatient care page](docs/images/3-inpatient-care.png)

### Revenue
![Revenue page](docs/images/4-revenue.png)

### Chronic care and frequent attenders
![Chronic care page](docs/images/5-chronic-care.png)

### Data quality
![Data quality page](docs/images/6-data-quality.png)

### Data model
Cleaned reports join one-to-one to encounters on `encounter_id`. A calendar table drives the year slicer, and every measure sits in a dedicated `_Measures` table.

![Model relationships](docs/images/model-relationships.png)

### Video walkthrough
Live interaction with the dashboard.

![Walkthrough](docs/images/walkthrough.mp4).

## SQL pipeline

The scripts in [`sql/`](sql/) are numbered in the order they run.

| # | Script | What it does |
| --- | --- | --- |
| 01 | `dx_reference_insert` | Reference list of 35 diagnoses and their ICD-10 codes |
| 02 | `dx_map_insert` | About 240 abbreviations and synonyms mapped to ICD-10 codes |
| 03 | `dx_split` | Splits combined diagnosis fields and matches each part (exact, then mapping table) |
| 04 | `dx_fuzzy_candidates` | `pg_trgm` similarity candidates, with score and margin, for unmatched spellings |
| 05 | `dx_from_text` | Recovers blank diagnoses from the report text (SOAP "A:" line or labelled line) |
| 06 | `icd_repair` | Repairs missing dots and truncated codes; flags codes that contradict the diagnosis |
| 07 | `med_prepare` | Drug reference (79 generics), brand and abbreviation map, dose text stripped |
| 08 | `med_text_fuzzy` | Recovers blank medications from text; fuzzy candidates for the rest |
| 09 | `dates_prepare` | Parses seven date formats; resolves dd/mm vs mm/dd ambiguity against the encounter register |
| 10 | `lab_setup` | Lab reference ranges, test-name, unit and flag mapping tables |
| 11 | `lab_extract` | Parses test, value, unit and flag from free text; recomputes missing flags from the range |
| 12 | `lab_reference_fix` | Refills only the lab reference table (safe repair script) |
| 13 | `reports_final` | Assembles one cleaned row per report for Power BI |
| 14 | `dq_scorecard` | Scores each field against the answer key before and after cleaning |

Every standardised value keeps a `method` or `source` column (exact, map, split, text, fuzzy), so you can trace how it was produced.

## Repository contents

```
powerbi/   Power BI project (PBIP format: report and model as readable text files)
sql/       PostgreSQL cleaning pipeline, numbered in run order
docs/      Executive report, dashboard screenshots and data model
```

## Running it yourself

The data files are not included, because they exceed GitHub's file size limit.

1. Open `powerbi/score card.pbip` in Power BI Desktop (it opens without data).
2. To refresh, point the **Encounters** query at your copy of `healthcare_encounters_dataset.csv` (it is set to `C:\data\`). Point the **Final Reports**, **ScoreCard** and **Cleaning_Breakdown** queries at a PostgreSQL database holding the cleaned tables (`reports_final`, `dq_scorecard`, `dq_breakdown`).

## Tools

PostgreSQL (SQL, `pg_trgm` fuzzy matching) · Power BI (Power Query, DAX, PBIP) · Python (validation checks)

## Key KPI definitions

- **30-day readmission rate:** readmissions ÷ admissions, excluding in-hospital deaths.
- **Collection rate:** (insurance paid + patient paid) ÷ total charges.
- **Frequent attender:** a patient with 10 or more encounters in the selected period.
