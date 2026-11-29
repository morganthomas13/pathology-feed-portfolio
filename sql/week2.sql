-- week2.sql: Week 2 (23–29 Nov 2026)
-- Tests: drills 1–3 and the CTE rewrite test (Q9, Q6, Q8 from week1.sql).
-- Analysis: four questions defined in ANALYSIS_PLAN.md (plan set 29 Nov 2026, before any outcome queries).


-- =====================================================================
-- Drills
-- =====================================================================

-- 1. List the patients who never had an emergency encounter using NOT EXISTS
-- Answer: 358 patients, which reconciles against 1,159 total patients - 801 patients with an
-- emergency ENCOUNTERCLASS
SELECT a.Id
FROM 'patients.csv' AS a
WHERE NOT EXISTS (SELECT 1
                  FROM 'encounters.csv' AS b
                  WHERE a.Id = b.PATIENT AND b.ENCOUNTERCLASS = 'emergency');

-- 2. List the patients who never had an emergency encounter using LEFT JOIN, IS NULL
-- Answer: 358 patients, matching drill 1

-- 2a. Filter inside the joined block
SELECT p.Id
FROM 'patients.csv' AS p
LEFT JOIN (SELECT DISTINCT PATIENT FROM 'encounters.csv' WHERE ENCOUNTERCLASS = 'emergency') AS e
ON p.Id = e.PATIENT
WHERE e.PATIENT IS NULL;

-- 2b. Filter in the ON clause (preferred for a one-off filter)
-- Note: the emergency filter must sit in ON. In the outer WHERE it returns 0 rows.
SELECT p.Id
FROM 'patients.csv' AS p
LEFT JOIN 'encounters.csv' AS e
  ON p.Id = e.PATIENT AND e.ENCOUNTERCLASS = 'emergency'
WHERE e.PATIENT IS NULL;

-- 3. By gender, how many patients have had at least one emergency encounter,
--    out of how many patients in total. All in one query, with one row per gender showing both counts.
-- Answer: M 372 + F 429 = 801 and M 578 + F 581 = 1,159
WITH total_gender_count AS (
SELECT GENDER, COUNT(*) AS n_total_patients
FROM 'patients.csv'
GROUP BY GENDER
)

SELECT p.GENDER, COUNT(*) AS n_emergency_patients, t.n_total_patients
FROM 'patients.csv' AS p
LEFT JOIN total_gender_count AS t
ON p.GENDER = t.GENDER
WHERE EXISTS (SELECT 1
              FROM 'encounters.csv' AS e
              WHERE p.Id = e.PATIENT AND e.ENCOUNTERCLASS = 'emergency')
GROUP BY p.GENDER, t.n_total_patients;


-- =====================================================================
-- CTE rewrite test
-- =====================================================================

-- CTE rewrite test: week1.sql Q9
-- Result: matches week 1 exactly (same column labels and values)
-- Note: column aliasing should have a standard syntax for easier readability. A GROUP BY on a CASE label
--       with ROLLUP would read encounters once instead of three times.
WITH chronic_recurring_list AS (
    SELECT PATIENT
    FROM 'conditions.csv'
    WHERE STOP IS NULL AND DESCRIPTION LIKE '%(disorder)'      -- chronic: any open episode

    UNION

    SELECT PATIENT
    FROM 'conditions.csv'
    WHERE STOP IS NOT NULL AND DESCRIPTION LIKE '%(disorder)'  -- recurring: 2+ closed episodes
    GROUP BY PATIENT, CODE
    HAVING COUNT(*) > 1
),
cr_costs AS (
    SELECT COUNT(*) AS num_cr_patients_encounters,
           ROUND(AVG(BASE_ENCOUNTER_COST), 2) AS avg_cr_patients_base_cost,
           ROUND(AVG(TOTAL_CLAIM_COST), 2) AS avg_cr_patients_total_cost,
           ROUND(SUM(BASE_ENCOUNTER_COST), 2) AS sum_cr_patients_base_cost,
           ROUND(SUM(TOTAL_CLAIM_COST), 2) AS sum_cr_patients_total_cost,
           ROUND(SUM(BASE_ENCOUNTER_COST) / COUNT(DISTINCT PATIENT), 2) AS cr_per_patients_base_cost,
           ROUND(SUM(TOTAL_CLAIM_COST) / COUNT(DISTINCT PATIENT), 2) AS cr_per_patients_total_cost
    FROM 'encounters.csv' AS e
    WHERE EXISTS (SELECT 1
                  FROM chronic_recurring_list AS cr
                  WHERE cr.PATIENT = e.PATIENT)
),
all_patients_costs AS (
    SELECT COUNT(*) AS num_all_patients_encounters,
           ROUND(AVG(BASE_ENCOUNTER_COST), 2) AS avg_all_patients_base_cost,
           ROUND(AVG(TOTAL_CLAIM_COST), 2) AS avg_all_patients_total_cost,
           ROUND(SUM(BASE_ENCOUNTER_COST), 2) AS sum_all_patients_base_cost,
           ROUND(SUM(TOTAL_CLAIM_COST), 2) AS sum_all_patients_total_cost,
           ROUND(SUM(BASE_ENCOUNTER_COST) / COUNT(DISTINCT PATIENT), 2) AS all_per_patients_base_cost,
           ROUND(SUM(TOTAL_CLAIM_COST) / COUNT(DISTINCT PATIENT), 2) AS all_per_patients_total_cost
    FROM 'encounters.csv'
),
not_cr_costs AS (
    SELECT COUNT(*) AS num_not_cr_encounters,
           ROUND(AVG(BASE_ENCOUNTER_COST), 2) AS avg_not_cr_base_cost,
           ROUND(AVG(TOTAL_CLAIM_COST), 2) AS avg_not_cr_total_cost,
           ROUND(SUM(BASE_ENCOUNTER_COST), 2) AS sum_not_cr_base_cost,
           ROUND(SUM(TOTAL_CLAIM_COST), 2) AS sum_not_cr_total_cost,
           ROUND(SUM(BASE_ENCOUNTER_COST) / COUNT(DISTINCT PATIENT), 2) AS not_cr_pp_base_cost,
           ROUND(SUM(TOTAL_CLAIM_COST) / COUNT(DISTINCT PATIENT), 2) AS not_cr_pp_total_cost
    FROM 'encounters.csv' AS e
    WHERE NOT EXISTS (SELECT 1
                      FROM chronic_recurring_list AS cr
                      WHERE cr.PATIENT = e.PATIENT)
)

SELECT *
FROM cr_costs
CROSS JOIN all_patients_costs
CROSS JOIN not_cr_costs;

-- CTE rewrite test: week1.sql Q6
-- Result: matches week 1 exactly (same values, column names cleaned for readability)
-- Note: scalar subqueries kept for single denominators (reads more clearly than a CROSS JOIN plus GROUP BY).
WITH chronic_recurring_list AS (
    SELECT PATIENT
    FROM 'conditions.csv'
    WHERE STOP IS NULL AND DESCRIPTION LIKE '%(disorder)'      -- chronic: any open episode

    UNION

    SELECT PATIENT
    FROM 'conditions.csv'
    WHERE STOP IS NOT NULL AND DESCRIPTION LIKE '%(disorder)'  -- recurring: 2+ closed episodes
    GROUP BY PATIENT, CODE
    HAVING COUNT(*) > 1
),
top_ten_percent AS (
  SELECT p.Id AS patient
  FROM 'patients.csv' AS p
  LEFT JOIN 'encounters.csv' AS e
    ON p.Id = e.PATIENT
  GROUP BY p.Id
  ORDER BY COUNT(e.Id) DESC, p.Id
  LIMIT 116
),
n_top_ten AS (
    SELECT COUNT(*) AS n_top_ten FROM top_ten_percent
),
top_ten_cr_prev AS (
    SELECT COUNT(DISTINCT PATIENT) AS top_ten_cr_patients,
           ROUND(COUNT(DISTINCT PATIENT) * 100.0 / (SELECT * FROM n_top_ten),2) AS top_cr_percent
    FROM chronic_recurring_list AS cr
    WHERE EXISTS (SELECT 1
                  FROM top_ten_percent AS ttp
                  WHERE ttp.patient = cr.PATIENT)
),
n_not_top_ten AS (
    SELECT COUNT(*) AS n_not_top_ten
    FROM 'patients.csv' AS p
    WHERE NOT EXISTS (SELECT 1
                      FROM top_ten_percent AS ttp
                      WHERE ttp.patient = p.Id)
),
not_top_ten_cr_prev AS (
    SELECT COUNT(DISTINCT PATIENT) AS not_top_ten_cr_patients,
           ROUND(COUNT(DISTINCT PATIENT) * 100.0 / (SELECT * FROM n_not_top_ten),2) AS not_top_ten_cr_percent
    FROM chronic_recurring_list as cr
    WHERE NOT EXISTS (SELECT 1
                      FROM top_ten_percent AS ttp
                      WHERE ttp.patient = cr.PATIENT)
),
all_cr_prev AS (
    SELECT (SELECT COUNT(*) FROM 'patients.csv') AS n_all,
            COUNT(DISTINCT PATIENT) AS all_chronic_or_recurring,
            ROUND(COUNT(DISTINCT PATIENT) * 100.0 / (SELECT COUNT(*) FROM 'patients.csv'),2) AS all_cr_percent
    FROM chronic_recurring_list
)

SELECT *
FROM n_top_ten
CROSS JOIN top_ten_cr_prev
CROSS JOIN n_not_top_ten
CROSS JOIN not_top_ten_cr_prev
CROSS JOIN all_cr_prev;

-- CTE rewrite test: week1.sql Q8
-- Result: matches week 1 exactly (same values, column names cleaned for readability)
WITH chronic_recurring_list AS (
    SELECT PATIENT
    FROM 'conditions.csv'
    WHERE STOP IS NULL AND DESCRIPTION LIKE '%(disorder)'      -- chronic: any open episode

    UNION

    SELECT PATIENT
    FROM 'conditions.csv'
    WHERE STOP IS NOT NULL AND DESCRIPTION LIKE '%(disorder)'  -- recurring: 2+ closed episodes
    GROUP BY PATIENT, CODE
    HAVING COUNT(*) > 1
),
not_cr_gender_count AS (
    SELECT p.GENDER, COUNT(*) AS n_no_cr
    FROM 'patients.csv' AS p
    WHERE NOT EXISTS (SELECT 1
                      FROM chronic_recurring_list AS cr
                      WHERE cr.PATIENT = p.Id)
    GROUP BY GENDER
)
SELECT p.GENDER,
       COUNT(*) AS n_patients,
       gc.n_no_cr,
       ROUND(gc.n_no_cr * 100.0 / COUNT(*), 2) AS percent_no_cr
FROM 'patients.csv' AS p
LEFT JOIN not_cr_gender_count AS gc
ON p.GENDER = gc.GENDER
GROUP BY p.GENDER, gc.n_no_cr;


-- =====================================================================
-- Plan checks (28–29 Nov): evidence for decisions in ANALYSIS_PLAN.md
-- =====================================================================

-- Start of record check (BIRTHDATE against first encounter):
-- Biggest: 305 patients (26.3%) have their first encounter exactly 6,629 days (~18.1 years) after birth.
-- Compared with: only 111 (9.6%) are recorded from birth (0 days). Other common gaps step down
--   by ~371 days (6,258, 5,887, 5,516), so records tend to start at a yearly check-up age.
-- Could the data mislead: very likely a Synthea generation rule, not real-world behaviour.
--   Many patients have no recorded childhood, so BIRTHDATE would add unobserved years.
-- So what: person-time starts at MIN(encounters.START), not BIRTHDATE.
SELECT p.Id, MIN(e.START) AS min_encounter, p.BIRTHDATE, MIN(e.START) - p.BIRTHDATE AS diff
FROM 'patients.csv' AS p
LEFT JOIN 'encounters.csv' AS e
ON p.Id = e.PATIENT
GROUP BY p.Id, p.BIRTHDATE
ORDER BY diff DESC;

-- Lifetime encounters per year of record (28 Nov) were noisy on short records
-- (e.g. 1 encounter in 7 days = 50 a year) and mixed in childhood check-ups.
-- Replaced by person-time within a fixed window (see ANALYSIS_PLAN.md).

-- Enrolment check: payer_transitions.csv
-- Result: continuous yearly coverage from birth, including periods with no member ID (26.34% of rows),
-- so it can't separate "not attending" from "not enrolled". Enrolment assumed from first encounter.
DESCRIBE 'payer_transitions.csv';
SELECT * FROM 'payer_transitions.csv' LIMIT 10;

-- Window check: encounters by class, 8 Nov 2023 – 8 Nov 2026
-- Result: 14,842 encounters; inpatient 129, SNF 41, hospice 18. Rare classes justify a 3-year window.
SELECT ENCOUNTERCLASS, COUNT(*) AS n_encounters
FROM 'encounters.csv'
WHERE START >= TIMESTAMP '2023-11-08' AND START < TIMESTAMP '2026-11-09'
GROUP BY ENCOUNTERCLASS
ORDER BY n_encounters DESC;


-- =====================================================================
-- Analysis (ANALYSIS_PLAN.md)
-- Index date 8 Nov 2023; lookback 8 Nov 2020 – 8 Nov 2023; window 8 Nov 2023 – 8 Nov 2026.
-- Cohorts: preventable / not preventable / all. Outcome: TOTAL_CLAIM_COST per person-year (PY).
-- =====================================================================

-- Q1a. Which condition descriptions map to an AIHW potentially preventable category?
-- Tables: conditions | Technique: ILIKE keyword search, CASE; final map by CODE
-- Check: expected ~276 distinct conditions (profiling approx_unique); actual 271 rows. approx_unique is an
--        estimate, so the gap is expected. CODE and DESCRIPTION are 1:1 (profiling).
-- Method: keyword search to find candidates, then each hit checked against the AIHW wording and ICD-10-AM
--         code groups. Final map lists kept codes only. Situations and findings are excluded (not conditions).
-- Status: vaccine-preventable and acute done (29 Nov). Chronic pending.
--
-- Sources:
--   Conditions and categories: AIHW, Potentially preventable hospitalisations 2020-22,
--     https://aihw.gov.au/reports/primary-health-care/potentially-preventable-hospitalisations-2020-22/contents/what-are-potentially-preventable-hospitalisations
--   ENT codes J02, J03, J06, J31.2, H66 (NHA PI 18, 2021), as used in O'Neill, Begg and Spelten (2023), BMC Public Health,
--     https://bmcpublichealth.biomedcentral.com/articles/10.1186/s12889-023-16448-3
--   Dental codes K02-K06, K08, K09.8, K09.9, K12, K13; convulsions and epilepsy G40, G41, O15, R56
--     (earlier PPH specification, METeOR): https://meteor.aihw.gov.au/content/443687/download/pdf
--   Note: verify against the current specification (PI 18, METeOR 725793) before final use.
--
-- Judgement calls (patients = distinct patients, all time):
--   EXCLUDED sinusitis: 444814009 viral (718), 40055000 chronic (229), 36971009 unspecified (65),
--     75498004 acute bacterial (61). Sinusitis (J01, J32) is not in the AIHW ENT codes.
--   EXCLUDED dental findings: 278598003, 278558000, 278588009, 278602001 (filling problems, 110-127 each).
--     Findings, not conditions; most patients likely also have a caries disorder (overlap not yet checked).
--   EXCLUDED 196416002 Impacted molars (62): outside the AIHW dental codes (K01); not preventable.
--   EXCLUDED 61804006 Alveolitis of jaw (32): outside the AIHW dental codes (K10).
--   EXCLUDED 1255252008 Resorption of alveolar process due to dental trauma (11): injury, not a preventable dental condition.
--   INCLUDED 37320007 Loss of teeth (152): AIHW dental codes include K08. Missed by '%tooth%' (plural "teeth").
--   INCLUDED 43878008 Streptococcal sore throat (160): throat infection (J02).
--   EXCLUDED 398254007 Pre-eclampsia (16): AIHW wording and codes are eclampsia (O15), not pre-eclampsia (O14).
--   EXCLUDED 1290882004 History of seizure (situation) (50) and 267102003 Sore throat (finding) (10): not conditions.
--   EXCLUDED 65275009 Acute cholecystitis (2): keyword false positive ("cholecystitis" contains "cystitis").
--   EXCLUDED 128302006 Chronic hepatitis C (2): no vaccine; not on the list.
--   EXCLUDED 840539006 COVID-19 (84) and 10509002 Acute bronchitis (446): not on the AIHW list.
--   INCLUDED 233604007 Pneumonia (24) as acute "pneumonia (not vaccine-preventable)": no organism recorded.
--     Either AIHW pneumonia group puts it in the preventable cohort; only the category label depends on this.
--   INCLUDED 61977001 Chronic type B viral hepatitis (1): AIHW codes may cover acute hepatitis B only. Immaterial.

-- Step 1: distinct conditions with prevalence (n_patients) and volume (n_records)
SELECT CODE, DESCRIPTION, COUNT(DISTINCT PATIENT) AS n_patients, COUNT(PATIENT) AS n_records
FROM 'conditions.csv'
GROUP BY CODE, DESCRIPTION
ORDER BY n_patients DESC, n_records DESC;

-- Step 2a: keyword discovery, vaccine-preventable
WITH code_desc_patient_cnts AS (
      SELECT CODE, DESCRIPTION, COUNT(DISTINCT PATIENT) AS n_patients, COUNT(PATIENT) AS n_records
      FROM 'conditions.csv'
      GROUP BY CODE, DESCRIPTION
)

SELECT CODE,
       DESCRIPTION,
       CASE WHEN description ILIKE '%varicella%' OR description ILIKE '%chickenpox%' THEN 'chicken pox (varicella)'
            WHEN description ILIKE '%diphtheria%' THEN 'diphtheria'
            WHEN description ILIKE '%hemophilus%' OR description ILIKE '%haemophilus%' THEN 'haemophilus meningitis'
            WHEN description ILIKE '%hepatitis b%' OR description ILIKE '%type b%hepatitis%' THEN 'hepatitis B'
            WHEN description ILIKE '%rubella%' THEN 'German measles (rubella)'
            WHEN description ILIKE '%measles%' THEN 'measles'
            WHEN description ILIKE '%mumps%' THEN 'mumps'
            WHEN description ILIKE '%polio%' THEN 'polio'
            WHEN description ILIKE '%rotavirus%' THEN 'rotavirus'
            WHEN description ILIKE '%tetanus%' THEN 'tetanus'
            WHEN description ILIKE '%pertussis%' THEN 'whooping cough (pertussis)'
        END AS aihw_condition,
        n_patients,
        n_records
FROM code_desc_patient_cnts
ORDER BY aihw_condition DESC;

-- Step 2b: keyword discovery, acute (sinusitis kept here to surface it; excluded after review)
WITH code_desc_patient_cnts AS (
      SELECT CODE, DESCRIPTION, COUNT(DISTINCT PATIENT) AS n_patients, COUNT(PATIENT) AS n_records
      FROM 'conditions.csv'
      GROUP BY CODE, DESCRIPTION
)

SELECT CODE,
       DESCRIPTION,
       CASE WHEN description ILIKE '%cellulitis%' THEN 'cellulitis'
            WHEN description ILIKE '%epilep%' OR description ILIKE '%seizure%' OR description ILIKE '%convuls%' THEN 'convulsions and epilepsy'
            WHEN description ILIKE '%dental%' OR description ILIKE '%caries%' OR description ILIKE '%gingiv%' OR description ILIKE '%periodont%' OR description ILIKE '%tooth%' THEN 'dental conditions'
            WHEN description ILIKE '%otitis%' OR description ILIKE '%sinusitis%' OR description ILIKE '%pharyngitis%' OR description ILIKE '%tonsillitis%' THEN 'ear, nose and throat infections'
            WHEN description ILIKE '%eclampsia%' THEN 'eclampsia'
            WHEN description ILIKE '%gangrene%' THEN 'gangrene'
            WHEN description ILIKE '%pelvic inflammatory%' THEN 'pelvic inflammatory disease'
            WHEN description ILIKE '%ulcer%' THEN 'perforated/bleeding ulcer'
            WHEN description ILIKE '%pneumonia%' THEN 'pneumonia (not vaccine-preventable)'
            WHEN description ILIKE '%urinary tract%' OR description ILIKE '%cystitis%' OR description ILIKE '%pyelonephritis%' THEN 'urinary tract infections (including kidney infections)'
        END AS aihw_condition,
        n_patients,
        n_records
FROM code_desc_patient_cnts
ORDER BY aihw_condition DESC;

-- Step 2c: keyword discovery, chronic (to do)

-- Step 3: final code-based map (to build once chronic is reviewed)

-- AIHW potentially preventable conditions (22 conditions, 3 categories)
-- Source: AIHW, Potentially preventable hospitalisations 2020-22
-- Search terms in [ ]; mark each: MAPPED (codes) / NO MATCH / EXCLUDED (reason)

-- Vaccine-preventable
--   [NO MATCH] chicken pox (varicella)            [varicella, chickenpox]
--   [NO MATCH] diphtheria                         [diphtheria]
--   [NO MATCH] haemophilus meningitis             [hemophilus, haemophilus]
--   [MAPPED (61977001)] hepatitis B               [hepatitis b, type b hepatitis]
--   [NO MATCH] German measles (rubella)           [rubella]
--   [NO MATCH] measles                            [measles]
--   [NO MATCH] mumps                              [mumps]
--   [NO MATCH] polio                              [polio]
--   [NO MATCH] rotavirus                          [rotavirus]
--   [NO MATCH] tetanus                            [tetanus]
--   [NO MATCH] whooping cough (pertussis)         [pertussis]

-- Acute
--   [NO MATCH] cellulitis                         [cellulitis]
--   [MAPPED (128613002, 84757009)]                [epilep, seizure, convuls]
--    convulsions and epilepsy
--   [MAPPED (66383009, 18718003,                  [dental, caries, gingiv, periodont, tooth, teeth]
--    109570002, 427898007, 37320007)]
--    dental conditions
--   [MAPPED (195662009, 43878008, 65363002)]      [otitis, pharyngitis, tonsillitis, strep; sinusitis excluded]
--    ear, nose and throat infections
--   [MAPPED (198992004)] eclampsia                [eclampsia]
--   [NO MATCH] gangrene                           [gangrene]
--   [NO MATCH] pelvic inflammatory disease        [pelvic inflammatory]
--   [NO MATCH] perforated/bleeding ulcer          [ulcer]
--   [MAPPED (233604007)] pneumonia                [pneumonia]
--    (not vaccine-preventable)
--   [MAPPED (307426000, 197927001, 45816000,      [urinary tract, cystitis, pyelonephritis]
--    68566005)] urinary tract infections
--    (including kidney infections)

-- Chronic
--   [ ] angina                             [angina]
--   [ ] asthma                             [asthma]
--   [ ] bronchiectasis                     [bronchiectasis]
--   [ ] chronic obstructive pulmonary disease (COPD) [chronic obstructive, emphysema, chronic bronchitis]
--   [ ] congestive cardiac failure         [heart failure]
--   [ ] diabetes complications             [diabet]
--   [ ] hypertension                       [hypertens]
--   [ ] iron deficiency anaemia            [anemia]
--   [ ] nutritional deficiencies           [deficiency, malnutrition]
--   [ ] rheumatic heart diseases           [rheumatic]

-- Q1b. How many person-years does each eligible patient contribute to the window?
-- Tables: patients, encounters | Technique: date calculation, COALESCE
-- Check:

-- Q1c. Which eligible patients are in the preventable cohort at the index date?
-- Tables: patients, conditions | Technique: CTE, EXISTS
-- Check:

-- Q1d. How big is each cohort (size rule), and what is its age band, gender and county make-up?
-- Tables: patients + Q1 CTEs | Technique: CASE age bands, GROUP BY
-- Biggest:
-- Compared with:
-- Could the data mislead:
-- So what:

-- Q2a. What is the cost per PY in each cohort (median, IQR, mean)?
-- Tables: patients, encounters + Q1 CTEs | Technique: CASE + GROUP BY + ROLLUP, MEDIAN, QUANTILE_CONT
-- Biggest:
-- Compared with:
-- Could the data mislead:
-- So what:

-- Q2b. How much of the cost gap comes from frequency (encounters per PY) and how much from price (cost per encounter)?
-- Tables: as Q2a | Technique: derived columns
-- Biggest:
-- Compared with:
-- Could the data mislead:
-- So what:

-- Q3a. What are frequency, price and cost per PY by encounter class in each cohort?
-- Tables: patients, encounters + Q1 CTEs | Technique: deliberate INNER JOIN, three-table join
-- Biggest:
-- Compared with:
-- Could the data mislead:
-- So what:

-- Q3b. Which encounter classes explain the cost gap between cohorts?
-- Tables: as Q3a | Technique: GROUP BY, ratios
-- Biggest:
-- Compared with:
-- Could the data mislead:
-- So what:

-- Q4a. Which AIHW categories carry the most cost and excess cost?
-- Tables: as Q3a + Q1a mapping | Technique: reuse the mapping CTE
-- Biggest:
-- Compared with:
-- Could the data mislead:
-- So what:

-- Q4b. Where is the savings potential by age band and gender?
-- Tables: as Q4a | Technique: excess cost per PY × preventable PY
-- Biggest:
-- Compared with:
-- Could the data mislead:
-- So what:

-- Q4c. Where is the savings potential by county?
-- Tables: as Q4a | Technique: excess cost per PY × preventable PY
-- Biggest:
-- Compared with:
-- Could the data mislead:
-- So what:


-- =====================================================================
-- Parked
-- =====================================================================
-- Q?: emergency rate by gender (is the gap meaningful?)
-- Q?: ROLLUP for the week 1 Q2/Q9 rewrite
-- Q?: sensitivity check with an all-available lookback
-- Q?: formal SNOMED -> ICD-10 mapping
-- Q?: inferential tests (Python)
-- Q?: frequent visitors excluding wellness visits
-- Q?: condition grouping for sparse AIHW categories (check at Q4a)
-- Q?: records per patient by condition (recurrence intensity)
-- Q?: overlap of dental filling findings with caries disorders