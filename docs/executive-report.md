# Healthcare Performance Review: Executive Report

December 2026

## Executive summary

This project turned 216,648 messy free-text clinical reports into clean, standardised data, joined it to the structured encounter records, and built a six-page Power BI dashboard on top. The work ran in five stages:

1. **Data and scope.** Two linked sources: structured encounter records and free-text clinical reports, one per encounter.
2. **Cleaning.** Profiling the raw reports, which averaged 11.8 errors each.
3. **Standardisation.** Mapping five fields to recognised standards: diagnosis to 35 conditions with ICD-10 codes, medicines to generic names, dates to ISO format, and lab results to standard tests, units and flags.
4. **Validation.** Scoring the result against a reference answer key: accuracy rose by 43.75 percentage points and 416,944 values were corrected.
5. **Analysis.** A joined data model, 41 KPI measures and an interactive dashboard.

**Headline findings:**

- 11% of patients, those with 10 or more visits, account for 36% of all encounters.
- Any chronic condition raises 30-day readmission from 8.1% to 12–13%.
- 87.0% of charges are collected, but self-pay patients pay only 77% of their bills.
- 668 patients who died in hospital are still flagged for follow-up.

All data is simulated, built for portfolio use.

## 1. Data and scope

The project used two linked sources covering 47,765 patients at 12 facilities between January 2022 and September 2026, joined on a shared encounter ID.

| Source | Rows | What it holds |
| --- | --- | --- |
| Encounter records | 216,648 | 66 structured fields: patient, facility, visit type, triage, waiting time, vital signs, diagnosis, admission and discharge, charges and payments, satisfaction |
| Clinical reports | 216,648 | One free-text report per encounter, plus fields typed by clerks: diagnosis, ICD-10 code, medication, procedure and report date |
| Encounter register | 216,648 | The recorded date of each encounter, used to check report dates |
| Answer key | 216,648 | The correct standard value for every report field, used only to score the cleaning |

The work set out to answer two questions:

1. **Can messy clinical text be turned into reliable, standard data?** Answered by measuring accuracy before and after cleaning.
2. **What does the clean data say about activity, access, inpatient outcomes, revenue and chronic care?** Answered through the dashboard and the findings in section 6.

**Tools.** PostgreSQL for cleaning and standardisation (including its trigram extension for fuzzy text matching), Python for checks, and Power BI for modelling and the dashboard.

## 2. Data cleaning

Profiling showed the raw reports averaged 11.8 errors each, so none of the report fields could be used as typed. The 35 diagnoses alone appeared in about 7,700 different spellings.

**Profiling.** The raw reports were loaded into PostgreSQL. Every field was counted by distinct value, and the most common spellings of each diagnosis, drug and lab test were listed. Each issue was then measured across the full dataset:

| Field | Problems found | Share of reports |
| --- | --- | --- |
| Diagnosis | Abbreviations (HTN, T2DM), lay terms ("sugar disease"), misspellings; two diagnoses typed in one field (3.5%); field left blank (3.0%) | About 55% reworded |
| ICD-10 code | Missing (14.0%), wrong code (5.1%), badly formatted, e.g. no dot, lowercase or a prefix (about 31%) | Only about 50% exactly right |
| Medication | Brand names (Panadol, Coartem), abbreviations, misspellings; dose frequency glued to the drug name (24.9%); blank (3.3%) | About 46% reworded |
| Report date | 7 different formats; US month-first dates (11.0%), of which 9,422 cannot be told apart from day-first dates | All reports |
| Lab results | Test-name variants (28%), unit variants (10.3%), missing units (6.8%), flag variants such as H, ↑ or "raised" (42.5%), decimal commas | Most reports |

**Cleaning steps.** Before any field was matched, the text was normalised:

1. Case was standardised, and extra and trailing spaces removed.
2. Fields holding two values, such as two diagnoses in one, were split on their separators.
3. Drug names were separated from dose and frequency text ("BD", "x 5 days").
4. Decimal commas were converted to points, and the dates were parsed from their seven formats.
5. Where a field was blank, the value was looked for in the free-text report instead, and its source recorded as "field" or "text".

## 3. Standardisation

Each field was mapped to a recognised standard using the same layered approach: exact match first, then a curated mapping table, then fuzzy matching, and finally the free text as a fallback. Every value records which method produced it, so results can be traced and audited.

| Field | Target standard | How values were matched |
| --- | --- | --- |
| Diagnosis | 35 standard conditions, each with its ICD-10 code | Exact match to the reference list; a mapping table for abbreviations, synonyms and misspellings; combined fields split and each part matched; fuzzy matching for what remained; the report text when the field was blank |
| ICD-10 code | Valid ICD-10 format, consistent with the diagnosis | Typed codes reformatted (dot, case, prefix, padding) and then checked against the code implied by the standardised diagnosis; disagreements flagged as conflicts rather than silently overwritten |
| Medication | Generic (INN) drug names | Brand names and abbreviations mapped to generics (Panadol to paracetamol, for example); dose text removed; fuzzy matching for misspellings; the report text when the field was blank; blanks with nothing documented kept blank |
| Report date | ISO 8601 (YYYY-MM-DD) | Seven formats parsed; each date checked against the encounter register; dates that could be day-first or month-first marked ambiguous and resolved using the register date |
| Lab results | Standard test names, units and high/low/normal flags | The lab section found in the text and split into test, value, unit and flag; test names mapped; units normalised (g/dl to g/dL, for example) or filled from the test's usual unit; flags mapped, or recomputed from the reference range when missing |

**Fuzzy matching was reviewed, not automatic.** For each unmatched term, the closest standard term and its similarity score were generated, along with the margin over the best match for a different code. Only clear matches with a strong score and a wide margin were added to the mapping tables. Close calls were left for review, so a misspelling of one disease could not be mapped to another.

**One table per report.** The five cleaned fields were combined into a single table, one row per report, keyed by encounter ID, ready to load into Power BI.

## 4. Validation and scoring

Against the reference answer key, accuracy across the five fields rose by 43.75 percentage points, and 416,944 values were corrected. Before cleaning, raw values matched the key between about 42% (diagnosis) and 89% (report date) of the time. After cleaning, every field is close to full accuracy.

**How it was scored.** For each field, a baseline was taken: the share of raw values that already matched the key exactly. The same comparison was then made on the cleaned values. Both results were stored in a scorecard table, with a breakdown of how each value was resolved (exact match, mapping table, split field, from the free text, filled from the test, or recomputed from the range), so weak methods can be found and improved.

| Data quality measure | Result |
| --- | --- |
| Accuracy gain across the five fields | 43.75 percentage points |
| Field values corrected | 416,944 |
| ICD-10 codes contradicting the diagnosis | 11,054 |
| Medication fields confirmed genuinely blank | 36,534 |
| Dates with an ambiguous day/month order | 34,929 |

**Validation rules.** Beyond accuracy, rules checked that values make sense together:

- **Code against diagnosis.** A typed ICD-10 code that disagrees with the diagnosis is flagged as a conflict (11,054 cases).
- **Report date against encounter date.** Each report date is checked against the encounter register.
- **Death against follow-up.** Patients who died should not be flagged for follow-up; 668 are, and this is reported as a data issue in section 6.

**The answer key stays out of the dashboard.** It exists only to measure accuracy. The dashboard uses the cleaned data alone, as it would with real records that have no answer key.

## 5. Analysis and dashboard

The cleaned reports were joined one-to-one to the encounter records and analysed through 41 measures on a six-page interactive Power BI dashboard.

**Data model.** Four parts, each with one job:

- **Encounters:** the structured visit records, loaded from file with each column's type set.
- **Cleaned reports:** one row per report, linked one-to-one on encounter ID, so every visit carries its standardised diagnosis, medication and lab result.
- **Calendar:** a date table linked to the encounter date, so one year filter drives every page.
- **Measures:** all 41 KPI calculations held in one table, grouped by page.

Both tables were checked to hold exactly 216,648 rows, and the link was confirmed as one-to-one.

**Key definitions.**

| KPI | Definition |
| --- | --- |
| Admission rate | Admitted encounters ÷ all encounters |
| 30-day readmission rate | Readmitted within 30 days ÷ admissions, excluding in-hospital deaths, who cannot be readmitted |
| Inpatient mortality | In-hospital deaths ÷ admissions |
| Collection rate | (Insurance paid + patient paid) ÷ total charges |
| Written off | Charges not paid and no longer owed |
| Frequent attender | A patient with 10 or more encounters in the selected period |

Each measure was checked against an independent calculation from the source file before it was used: for example 216,648 encounters, a 9.8% readmission rate and an 87.0% collection rate.

**Dashboard.** Six pages, each with a header, page navigation buttons and a shared year filter. Clicking any chart filters the rest of its page.

| Page | What it answers |
| --- | --- |
| Overview | How much activity, from whom, and how it is trending |
| Access and experience | How long patients wait, and how satisfied they are |
| Inpatient | Admissions, length of stay, outcomes and readmissions |
| Revenue | Charges, collections, balances owed and write-offs |
| Chronic care | The impact of chronic illness, and of patients who visit most often |
| Data quality | How accurate the cleaned data is, and how each value was resolved |

## 6. Findings

The findings below come from the cleaned reports joined to the encounters table, covering January 2022 to September 2026.

### Activity and access

Monthly volume grew 16% in under five years, from an average of 3,534 encounters a month in 2022 to 4,092 in 2026 (January to September). Growth was steady every year, with no sudden jumps. The dips each February come from its shorter month, not from lower demand.

**Visit mix.** Outpatient visits make up 47% of activity, follow-ups 19%, inpatient stays 12%, emergency visits 12% and telehealth 9%.

**Waiting times follow clinical priority.** In the emergency department, resuscitation cases wait about 2 minutes on average, urgent cases 38 minutes and non-urgent cases 103 minutes. The average wait across all visits is 27 minutes. Emergency waits vary by specialty: ENT patients wait longest (89 minutes on average), while neurology, obstetrics and pulmonology patients wait about 34–35 minutes.

**Satisfaction depends on the type of visit, not the facility.**

| Visit type | Average satisfaction (1–5) |
| --- | --- |
| Telehealth | 4.30 |
| Follow-up | 4.19 |
| Inpatient | 4.11 |
| Outpatient | 4.03 |
| Emergency | 3.78 |

Across all visit types, every facility averages 4.06–4.07. Within emergency care, the gap widens slightly: community clinics have the longest waits (about 50 minutes) and the lowest scores (3.71), while the private hospital has the shortest waits (about 45 minutes) and the highest score (3.81). The overall average is 4.07, from a 65% survey response rate.

### Inpatient care

One visit in six (16.1%) ends in admission: 34,861 admissions using 209,345 bed days. The average stay is 6.0 days (median 5), rising with severity from 3.1 days for mild cases to 4.9 for moderate and 8.3 for severe. Three in four admissions (26,070) are to general wards and one in eight (4,304) to intensive care.

**Outcomes.** 77% of patients go home and a further 10% go home with home care. 8% transfer to another facility, 2% leave against medical advice, and 3.0% (1,038) die in hospital.

**Readmissions.** 9.8% of surviving patients return within 30 days. In-hospital deaths are excluded from this rate because those patients cannot be readmitted. Rates are highest for conditions linked to frailty and chronic disease:

| Diagnosis (top 10 by admissions) | Admissions | 30-day readmission |
| --- | --- | --- |
| Hip fracture | 1,237 | 15.2% |
| Stroke | 1,564 | 14.2% |
| Heart failure | 3,034 | 14.0% |
| Chronic kidney disease | 1,895 | 11.6% |
| COPD | 2,019 | 11.5% |
| Coronary artery disease | 2,427 | 11.2% |
| Pneumonia | 4,850 | 11.1% |
| Type 2 diabetes | 2,131 | 8.1% |
| Malaria | 1,805 | 7.9% |
| Hypertension | 1,969 | 7.3% |

**Data issue.** 668 of the 1,038 patients who died are still marked as needing follow-up. In a live system these would generate calls or appointments for deceased patients, so the records need correcting and a validation rule to stop it recurring.

### Revenue

The organisation collected 244.4M (87.0%) of 280.8M billed. A further 16.2M (5.8%) is still owed and 20.3M (7.2%) has been written off. Every bill reconciles exactly: charges equal payments plus the balance owed plus write-offs.

| Insurance type | Charges (M) | Share collected |
| --- | --- | --- |
| National Insurance | 134.7 | 93.7% |
| Private Insurance | 55.5 | 94.5% |
| Self-Pay | 39.8 | 76.9% |
| Employer Plan | 36.7 | 95.5% |
| Charity / Waived | 14.1 | 0% |

**Self-pay is the collection gap.** Insured groups pay 94–96% of their bills; self-pay patients pay 77%. Charity and waived care (14.1M) collects nothing by design and makes up most of the write-offs.

**Inpatient stays carry the cost.** An average inpatient encounter is billed about 6,630, against 2,727 for an emergency visit and under 250 for outpatient, follow-up and telehealth visits.

### Chronic care and frequent attenders

One patient in three (32.0%) has at least one chronic condition, and those patients are readmitted about 50% more often than patients with none. The average patient visits 4.5 times over the period.

| Chronic conditions | Encounters | Admission rate | 30-day readmission | Average charge |
| --- | --- | --- | --- | --- |
| 0 | 134,871 | 15.1% | 8.1% | 1,173 |
| 1 | 49,161 | 17.5% | 12.5% | 1,495 |
| 2 | 29,172 | 18.2% | 11.7% | 1,511 |
| 3 | 3,444 | 17.6% | 13.5% | 1,480 |

The step change comes with the first chronic condition. Additional conditions add little further risk or cost.

**Frequent attenders.** A frequent attender is a patient with 10 or more visits in the period. There are 5,371 of them (11.2% of patients), and they account for 77,358 encounters (35.7%). Their share of activity is highest in renal (45%), cardiovascular (44%), endocrine (42%) and oncology (41%) care, and lowest in ENT (10%) and maternity (22%), which are mostly one-off episodes.

## 7. Recommendations

In order of expected impact:

1. **Case-manage frequent attenders.** Target the 5,371 patients with 10 or more visits, starting with renal, cardiovascular and endocrine patients, where they account for over 40% of activity. Even a modest cut in their visits would free significant capacity.
2. **Add a post-discharge programme for chronic patients.** Follow-up calls and medication review within 7 days of discharge, prioritising hip fracture, stroke and heart failure, whose readmission rates are 14–15%. Track the 30-day readmission rate as the measure of success.
3. **Close the self-pay collection gap.** Offer payment plans and up-front cost estimates, and screen self-pay patients for insurance or charity eligibility. Bringing self-pay collection from 77% to 85% would recover about 3M on current volumes.
4. **Fix the deceased follow-up records now.** Clear follow-up flags for the 668 deceased patients and add a rule that blocks the flag when the discharge outcome is death.
5. **Improve the emergency department experience.** It is the lowest-rated service at 3.78 out of 5. Review waiting times in ENT (89 minutes on average) and in the community clinics, which combine the longest waits with the lowest scores.
6. **Keep the data checks running.** Build the report-cleaning rules and validation checks into the regular data pipeline, so the dashboard stays accurate as new data arrives.

## 8. Limitations

- **Simulated data.** Every patient, clinician, facility and value is synthetic. The findings show what the method can reveal, not the performance of a real organisation.
- **No currency.** The source gives charges without a currency, so money is shown as plain amounts in millions.
- **Definitions shape the numbers.** Readmission excludes in-hospital deaths. A frequent attender means 10 or more visits in the selected period, so the count falls when a single year is selected. 2026 covers January to September only.
- **Satisfaction is partial.** Scores come from the 65% of encounters with a survey response and may not represent patients who did not respond.
- **Association, not cause.** Links such as chronic illness and readmission, or waiting time and satisfaction, are correlations. Testing any recommendation needs a controlled pilot.
- **Accuracy is measured against a synthetic key.** Real clinical data has no answer key, so accuracy in live use would have to be checked by manual sampling.
