-- week2.sql: Week 2 analysis and tests (started 23 Nov 2026; analysis continues through weeks 3-4)
-- Tests: drills 1-3, the CTE rewrite test (Q9, Q6, Q8 from week1.sql) and the week 3 NOT EXISTS self-test.
-- Analysis: four questions defined in ANALYSIS_PLAN.md (plan set 29 Nov 2026, before any outcome queries).

-- =====================================================================
-- Drills and self-tests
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

-- Week 3 self-test: NOT EXISTS, cold and unaided (Thu 3 Dec)
-- Which disorders are never given as the reason for an encounter? For each distinct disorder in conditions
--   (DESCRIPTION LIKE '%(disorder)'), return CODE, DESCRIPTION and the number of distinct patients with it,
--   where the code never appears as an encounter REASONCODE. Sort by patients, highest first.
-- Grain: one row per distinct disorder code (CODE and DESCRIPTION are 1:1).
-- Check: 187 distinct disorders in conditions; 115 distinct disorder codes given as encounter reasons.
--        Predicted 187 - 115 = 72; actual 74. Reconciled below: 113 condition disorders appear as reasons
--        (187 - 74), and 2 reason disorders have no condition record (113 + 2 = 115).
-- Result: 74 disorders are never given as an encounter reason. Passed (NOT EXISTS written cold).
-- Practice: the first attempt filtered the reason list on encounters.DESCRIPTION (the encounter type, not the
--   reason), reused from an older query; the first check used the same filtered list, so it agreed with the bug.
WITH reason_codes AS (
SELECT DISTINCT REASONCODE
FROM 'encounters.csv'
)

SELECT c.CODE, c.DESCRIPTION, COUNT(DISTINCT c.PATIENT) AS n_patients
FROM 'conditions.csv' AS c
WHERE c.DESCRIPTION LIKE '%(disorder)'
      AND NOT EXISTS (SELECT 1
                      FROM reason_codes AS r
                      WHERE c.CODE = r.REASONCODE)
GROUP BY c.CODE, c.DESCRIPTION
ORDER BY n_patients DESC;

-- Reconciliation: disorder codes given as encounter reasons with no record in conditions
-- Result: 2 (sudden cardiac death; major depression, single episode).
-- DQ: reason codes with no matching condition. Likely a documented feature (a reason needn't become a condition
--   record); the depression code is a more specific SNOMED child of major depressive disorder (370143000).
SELECT DISTINCT e.REASONCODE, e.REASONDESCRIPTION
FROM 'encounters.csv' AS e
WHERE e.REASONDESCRIPTION LIKE '%(disorder)'
      AND NOT EXISTS (SELECT 1
                      FROM 'conditions.csv' AS c
                      WHERE c.CODE = e.REASONCODE);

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
-- Status: all three groups done (2 Dec 2026). Final map: 31 codes (vaccine-preventable 1, acute 14, chronic 16).
--
-- Sources:
--   Conditions and categories: AIHW, Potentially preventable hospitalisations 2020-22,
--     https://aihw.gov.au/reports/primary-health-care/potentially-preventable-hospitalisations-2020-22/contents/what-are-potentially-preventable-hospitalisations
--   All codes (vaccine-preventable, acute, chronic): NHA PI 18, 2024 (ICD-10-AM 12th ed.), METeOR 800169,
--     https://meteor.aihw.gov.au/content/800169  ("~" = all codes under that heading)
--   Dental K02-K06, K08, K09.8, K09.9, K12, K13, K14.0; convulsions and epilepsy G40, G41, R56; eclampsia O15
--     (checked 2 Dec 2026; the earlier spec grouped O15 with convulsions and had no K14.0).
--   Assumption: principal-diagnosis and procedure rules in the spec are not applied (Synthea has no principal
--     diagnosis; procedure rules filter hospital episodes, not patients). Age rules are applied in Q1c
--     (asthma 4+ at the index date). Mapping is by condition code only.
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
--   EXCLUDED 307426000 Acute infective cystitis (121): N30.0; the AIHW UTI codes (N10, N11, N12, N13.6, N15.1,
--     N15.9, N28.9, N39.0, N39.9) don't include cystitis. Pyelonephritis (N12) and UTI (N39.0) kept.
--   EXCLUDED 128302006 Chronic hepatitis C (2): no vaccine; not on the list.
--   EXCLUDED 840539006 COVID-19 (84) and 10509002 Acute bronchitis (446): not on the AIHW list.
--   EXCLUDED 233604007 Pneumonia (24): unspecified organism (J18.9). AIHW lists organism-specific codes only
--     (vaccine-preventable J10, J11, J13, J14; acute J15.3, J15.4, J15.7, J16.0).
--   INCLUDED 61977001 Chronic type B viral hepatitis (1): B18.1 (chronic viral hepatitis B) is listed.
--   EXCLUDED 271737000 Anemia (412): not specified as iron deficiency (AIHW D50.1, D50.8, D50.9 only).
--   EXCLUDED 714628002 Prediabetes (427): finding; codes to R73, not E10-E14.
--   EXCLUDED 86406008 HIV infection (4), 62479008 AIDS (1): keyword false positive ("immunodeficiency").
--   EXCLUDED 414545008 Ischemic heart disease (186): I25, not in the angina codes (I20, I24.0, I24.8, I24.9).
--   EXCLUDED Myocardial infarction codes (I21): not listed.
--   EXCLUDED CKD stages 1-4, ESRD, hyperglycaemia, metabolic syndrome: cause not recorded; not E10-E14.
--   INCLUDED 4557003 Preinfarction syndrome (1): unstable angina (I20.0); missed by keyword (synonym).
--   INCLUDED 233678006 Childhood asthma (30): J45; AIHW age rule (4+) applied at the index date in Q1c.
--   INCLUDED 79619009 Mitral valve stenosis (2): I05.0; I05 covers I05.0 and I05.2-I05.9 whether or not
--     specified as rheumatic (ICD-10 5th ed., https://classbrowser.nhs.uk/ICD-10-5TH-Edition/vol1/block-i05-i09.htm).
--   EXCLUDED 48724000 Mitral valve regurgitation (3): I05.1 needs "rheumatic" stated, so I34.0; aortic and pulmonic
--     valve codes non-rheumatic (I35, I37).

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

-- Step 2b: keyword discovery, acute (sinusitis, cystitis and pneumonia kept here to surface them; excluded after review)
WITH code_desc_patient_cnts AS (
      SELECT CODE, DESCRIPTION, COUNT(DISTINCT PATIENT) AS n_patients, COUNT(PATIENT) AS n_records
      FROM 'conditions.csv'
      GROUP BY CODE, DESCRIPTION
)

SELECT CODE,
       DESCRIPTION,
       CASE WHEN description ILIKE '%cellulitis%' THEN 'cellulitis'
            WHEN description ILIKE '%epilep%' OR description ILIKE '%seizure%' OR description ILIKE '%convuls%' THEN 'convulsions and epilepsy'
            WHEN description ILIKE '%dental%' OR description ILIKE '%caries%' OR description ILIKE '%gingiv%' OR description ILIKE '%periodont%' OR description ILIKE '%tooth%' OR description ILIKE '%teeth%' THEN 'dental conditions'
            WHEN description ILIKE '%otitis%' OR description ILIKE '%sinusitis%' OR description ILIKE '%pharyngitis%' OR description ILIKE '%tonsillitis%' OR description ILIKE '%strep%' THEN 'ear, nose and throat infections'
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

-- Step 2c: keyword discovery, chronic
WITH code_desc_patient_cnts AS (
      SELECT CODE, DESCRIPTION, COUNT(DISTINCT PATIENT) AS n_patients, COUNT(PATIENT) AS n_records
      FROM 'conditions.csv'
      GROUP BY CODE, DESCRIPTION
)

SELECT CODE,
       DESCRIPTION,
       CASE WHEN description ILIKE '%angina%' THEN 'angina'
            WHEN description ILIKE '%asthma%' THEN 'asthma'
            WHEN description ILIKE '%bronchiectasis%' THEN 'bronchiectasis'
            WHEN description ILIKE '%chronic obstructive%' OR description ILIKE '%emphysema%' OR description ILIKE '%chronic bronchitis%' THEN 'chronic obstructive pulmonary disease (COPD)'
            WHEN description ILIKE '%heart failure%' THEN 'heart failure'
            WHEN description ILIKE '%diabet%' THEN 'diabetes complications'
            WHEN description ILIKE '%hypertens%' THEN 'hypertension'
            WHEN description ILIKE '%anemia%' THEN 'iron deficiency anaemia'
            WHEN description ILIKE '%rheumatic%' THEN 'rheumatic heart diseases'
            WHEN description ILIKE '%deficiency%' OR description ILIKE '%malnutrition%' THEN 'nutritional deficiencies'
        END AS aihw_condition,
        n_patients,
        n_records
FROM code_desc_patient_cnts
ORDER BY aihw_condition DESC;

-- Step 3: final code-based map
-- Check: expected 31 codes (vaccine-preventable 1, acute 14, chronic 16); no row with a condition but no category.
-- Actual: 31 codes (vaccine-preventable 1, acute 14, chronic 16); 0 rows with a condition but no category. Matched.
WITH code_desc_aihw_cond AS (
SELECT DISTINCT CODE,
       DESCRIPTION,
       CASE WHEN CODE = 61977001 THEN 'hepatitis B'
            WHEN CODE IN (128613002,84757009) THEN 'convulsions and epilepsy'
            WHEN CODE IN (66383009,18718003,109570002,427898007,37320007) THEN 'dental conditions'
            WHEN CODE IN (195662009,43878008,65363002) THEN 'ear, nose and throat infections'
            WHEN CODE = 198992004 THEN 'eclampsia'
            WHEN CODE IN (197927001,45816000,68566005) THEN 'urinary tract infections (including kidney infections)'
            WHEN CODE = 4557003 THEN 'angina'
            WHEN CODE IN (195967001,233678006) THEN 'asthma'
            WHEN CODE IN (87433001,185086009) THEN 'chronic obstructive pulmonary disease (COPD)'
            WHEN CODE IN (88805009,84114007) THEN 'congestive cardiac failure'
            WHEN CODE IN (44054006,127013003,90781000119102,157141000119108,1551000119108,368581000119106,60951000119105) THEN 'diabetes complications'
            WHEN CODE = 59621000 THEN 'hypertension'
            WHEN CODE = 79619009 THEN 'rheumatic heart diseases'
        END AS aihw_condition
FROM 'conditions.csv'
  ),
aihw_pph_snomed_map AS (
SELECT CODE,
       DESCRIPTION,
       aihw_condition,
       CASE WHEN aihw_condition = 'hepatitis B' THEN 'vaccine-preventable'
            WHEN aihw_condition IN ('convulsions and epilepsy', 'dental conditions', 'ear, nose and throat infections',
                                    'eclampsia', 'urinary tract infections (including kidney infections)') THEN 'acute'
            WHEN aihw_condition IN ('angina', 'asthma', 'chronic obstructive pulmonary disease (COPD)', 'congestive cardiac failure',
                                    'diabetes complications', 'hypertension', 'rheumatic heart diseases') THEN 'chronic'
        END AS aihw_pph_category
FROM code_desc_aihw_cond
WHERE aihw_condition IS NOT NULL
)

SELECT *
FROM aihw_pph_snomed_map
ORDER BY aihw_pph_category, aihw_condition;

-- AIHW potentially preventable conditions (22 conditions, 3 categories)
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
--   [EXCLUDED (233604007, J18.9 unspecified)]     [pneumonia]
--    pneumonia (not vaccine-preventable)
--   [MAPPED (197927001, 45816000, 68566005)]      [urinary tract, cystitis, pyelonephritis; acute cystitis excluded]
--    urinary tract infections
--    (including kidney infections)

-- Chronic
--   [MAPPED (4557003)] angina                     [angina; synonym found by review: preinfarction syndrome]
--   [MAPPED (195967001, 233678006)] asthma        [asthma; age rule 4+ in Q1c]
--   [NO MATCH] bronchiectasis                     [bronchiectasis]
--   [MAPPED (87433001, 185086009)]                [chronic obstructive, emphysema, chronic bronchitis]
--    chronic obstructive pulmonary disease (COPD)
--   [MAPPED (88805009, 84114007)] congestive      [heart failure]
--    cardiac failure
--   [MAPPED (44054006, 127013003, 90781000119102, [diabet]
--    157141000119108, 1551000119108, 368581000119106,
--    60951000119105)] diabetes complications
--   [MAPPED (59621000)] hypertension              [hypertens]
--   [NO MATCH] iron deficiency anaemia            [anemia; generic anaemia excluded]
--   [NO MATCH] nutritional deficiencies           [deficiency, malnutrition; HIV/AIDS false positives]
--   [MAPPED (79619009)] rheumatic heart diseases  [rheumatic; mitral stenosis by ICD default]

-- Q1b. How many person-years does each eligible patient contribute to the window?
-- Tables: patients, encounters | Technique: date calculation, COALESCE
-- Check:

-- Q1c. Which eligible patients are in the preventable cohort at the index date?
-- Tables: patients, conditions | Technique: CTE, EXISTS
-- Note: asthma counts only for patients aged 4+ at the index date (AIHW age rule; see Q1a).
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
-- Q?: encounter-level view: share of the preventable cohort's window cost where REASONCODE is a mapped
--     PPH code (closest to AIHW principal diagnosis; ~35% of encounters have no reason). Compare with
--     the cohort excess. Cap 40 min; after Gate 1.
-- Q?: save the Q1a map as a view once CREATE is covered (SQLBolt 13-18), instead of repeating the CTE.
-- DQ candidate (week 3 pack): reason codes with no matching condition (2 disorder codes; see self-test).