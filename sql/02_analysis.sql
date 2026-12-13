-- 02_analysis.sql: what drives encounter cost? Analysis queries for ANALYSIS_PLAN.md.
-- Plan set 29 Nov 2026 and revised 13 Dec 2026, both before any outcome queries.
-- Sections: plan checks (evidence for the design), prerequisite checks (what the cohort and outcome rules
--   rely on), analysis questions Q1-Q4, parked questions.
-- Dates: encounter START is a UTC timestamp; compared with plain dates on the Melbourne calendar (see P4).

-- =====================================================================
-- Plan checks: evidence for decisions in ANALYSIS_PLAN.md
-- =====================================================================

-- Start of record check (BIRTHDATE against first encounter):
-- Biggest: 305 patients (26.3%) have their first encounter exactly 6,629 days (~18.1 years) after birth.
-- Compared with: only 111 (9.6%) are recorded from birth (0 days). Other common gaps step down
--   by ~371 days (6,258, 5,887, 5,516), so records tend to start at a yearly check-up age.
-- Could the data mislead: very likely a Synthea generation rule, not real-world behaviour.
--   Many patients have no recorded childhood, so BIRTHDATE would add unobserved years.
-- So what: person-time starts at MIN(encounters.START), not BIRTHDATE.
SELECT p.Id, MIN(e.START) AS min_encounter, p.BIRTHDATE,
       MIN((e.START AT TIME ZONE 'Australia/Melbourne')::DATE) - p.BIRTHDATE AS diff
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
-- Result (Melbourne calendar, rerun 13 Dec): 14,842 encounters; inpatient 129, SNF 41, hospice 18. Rare
--   classes justify a 3-year window.
SELECT ENCOUNTERCLASS, COUNT(*) AS n_encounters
FROM 'encounters.csv'
WHERE (START AT TIME ZONE 'Australia/Melbourne')::DATE >= DATE '2023-11-08'
  AND (START AT TIME ZONE 'Australia/Melbourne')::DATE < DATE '2026-11-09'
GROUP BY ENCOUNTERCLASS
ORDER BY n_encounters DESC;

-- =====================================================================
-- Prerequisite checks: what the cohort and outcome rules rely on (see ANALYSIS_PLAN.md)
-- Each check states its rule, what it found, its share of the outcome where relevant, and the plan
-- decision it led to. General data-quality checks on the dataset are in dq_checks.sql.
-- =====================================================================

-- P1. Long-term codes: do they close, how soon, and when?
-- Why: the long-term cohort rule depends on STOP (whether a condition is active in the lookback).
-- Scope: 21 long-term codes: the 16 chronic codes, the 4 long-term "acute" codes (loss of teeth, seizure
--   disorder, epilepsy, recurrent UTI; DQ09) and chronic hepatitis B.
-- Predict: the 4 long-term acute codes and chronic hepatitis B have no closed episodes (DQ09 confirms the
--   acute ones). Most chronic codes rarely or never close. Closures are most likely for unstable angina,
--   asthma (childhood asthma can remit), hypertension, and the diabetes complication codes that can improve
--   with treatment (microalbuminuria, proteinuria); type 2 diabetes itself shouldn't close.
-- Result: 21 codes. Only childhood asthma (233678006) has closed episodes: 13 of 30 (4 closed before the
--   lookback, 5 during it, 4 after the index date), after 5,225-6,136 days (about 14-17 years). Every other
--   code has 0 closed episodes.
-- So what: the choice of long-term rule only matters for childhood asthma episodes closed during the
--   lookback (5). P2 looks at what happens to those patients.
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
),
long_term_episodes AS (
SELECT c.CODE, c.DESCRIPTION, a.aihw_condition, a.aihw_pph_category,
       CASE WHEN c.STOP IS NULL THEN 1 END AS open_flag,
       CASE WHEN c.STOP IS NOT NULL THEN c.STOP-c.START END AS closed_duration, 
       CASE WHEN c.STOP IS NOT NULL AND c.STOP < DATE '2020-11-08' THEN 1 END closed_pre_lookback,
       CASE WHEN c.STOP IS NOT NULL AND c.STOP >= DATE '2020-11-08' AND c.STOP < DATE '2023-11-08' THEN 1 END closed_in_lookback
FROM 'conditions.csv' AS c
INNER JOIN aihw_pph_snomed_map AS a -- INNER: only mapped long-term codes are tested
ON c.CODE = a.CODE AND (a.aihw_pph_category = 'chronic' OR c.CODE IN (61977001,37320007,128613002,84757009,197927001))
)

SELECT CODE, DESCRIPTION, aihw_condition, aihw_pph_category, COUNT(*) AS n_records,
       COUNT(open_flag) AS count_open,
       COUNT(closed_duration) AS count_closed,
       COUNT(closed_pre_lookback) AS count_closed_pre_lookback,
       COUNT(closed_in_lookback) AS count_closed_in_lookback,
       MIN(closed_duration) AS min_closed,
       MEDIAN(closed_duration) AS med_closed,
       ROUND(AVG(closed_duration),1) AS avg_closed,
       MAX(closed_duration) AS max_closed
FROM long_term_episodes
GROUP BY CODE, DESCRIPTION, aihw_condition, aihw_pph_category
ORDER BY count_closed DESC;


-- P2. Childhood asthma: remission or a change of code?
-- Hypotheses: (a) transition: childhood asthma is closed at about adulthood and adult asthma (195967001)
--   opened; (b) remission: no adult asthma record follows.
-- Result: 13 closed episodes, all closed at age 19.0-20.2 (a tight cluster, likely a generator rule).
--   10 of the 13 patients have an adult asthma record starting 19-363 days later: a coding transition.
--   3 have no adult record (possible remission).
-- So what: of the 5 episodes closed during the lookback, the rule choice changes the cohort for 2 patients:
--   one whose adult record only starts after the index date (a coding gap; "active at the index date only"
--   would drop them) and one with no adult record (possible remission).
-- Decision: long-term codes qualify if active at any point in the lookback (ANALYSIS_PLAN.md).
WITH adult_asthma AS (
SELECT PATIENT, MIN(START) AS adult_asthma_start
FROM 'conditions.csv'
WHERE CODE = 195967001
GROUP BY PATIENT
)

SELECT c.PATIENT, p.BIRTHDATE, c.START AS child_asthma_start, c.STOP AS child_asthma_stop,
       ROUND((c.STOP - p.BIRTHDATE) / 365.25, 1) AS age_at_stop,
       a.adult_asthma_start,
       a.adult_asthma_start - c.STOP AS days_to_adult_asthma
FROM 'conditions.csv' AS c
-- LEFT: patients only supplies BIRTHDATE (enrichment)
LEFT JOIN 'patients.csv' AS p
  ON c.PATIENT = p.Id
-- LEFT: keep episodes with no adult asthma record (possible remission)
LEFT JOIN adult_asthma AS a
  ON c.PATIENT = a.PATIENT
WHERE c.CODE = 233678006 AND c.STOP IS NOT NULL
ORDER BY c.STOP;      

-- P3. Encounters after the patient's death
-- Rule: an encounter starts on or before the patient's DEATHDATE (the same day passes). START is compared on
--   the Melbourne calendar, the calendar DEATHDATE uses (see P4).
-- Result: 148 encounters, one per patient, all Death Certification (wellness, $211.38), 1-14 days after
--   death; $31,284.24 in total. Same-day encounters (which pass) are 23: mostly emergency visits, plus 6
--   certifications, a hospice admission and an inpatient admission: real end-of-life care.
-- Impact: 11 in the window ($2,325.18), about 0.006% of the window's claim cost ($40,947,586.18).
-- Likely cause: a generator rule that adds an administrative certification encounter after death.
-- Decision: the outcome stops at DEATHDATE, so cost and person-time cover the same period (ANALYSIS_PLAN.md).

-- Failing rows: encounters starting after DEATHDATE
WITH deceased_pt_enc AS (
SELECT e.PATIENT, e.Id, (e.START AT TIME ZONE 'Australia/Melbourne')::DATE AS start_date, p.DEATHDATE,
       e.ENCOUNTERCLASS, e.DESCRIPTION, e.TOTAL_CLAIM_COST
FROM 'encounters.csv' AS e
-- INNER: only deceased patients can have encounters after death
INNER JOIN 'patients.csv' AS p
ON e.PATIENT = p.Id
WHERE p.DEATHDATE IS NOT NULL
)

SELECT PATIENT, Id, start_date, DEATHDATE, start_date - DEATHDATE AS days_after_death,
       ENCOUNTERCLASS, DESCRIPTION, TOTAL_CLAIM_COST
FROM deceased_pt_enc
WHERE start_date - DEATHDATE > 0
ORDER BY days_after_death DESC, PATIENT;

-- Investigation: same-day encounters (day 0 passes the rule; shows what end-of-life care looks like)
WITH deceased_pt_enc AS (
SELECT e.PATIENT, e.Id, (e.START AT TIME ZONE 'Australia/Melbourne')::DATE AS start_date, p.DEATHDATE,
       e.ENCOUNTERCLASS, e.DESCRIPTION, e.TOTAL_CLAIM_COST
FROM 'encounters.csv' AS e
-- INNER: only deceased patients
INNER JOIN 'patients.csv' AS p
ON e.PATIENT = p.Id
WHERE p.DEATHDATE IS NOT NULL
)

SELECT PATIENT, Id, start_date, DEATHDATE, ENCOUNTERCLASS, DESCRIPTION, TOTAL_CLAIM_COST
FROM deceased_pt_enc
WHERE start_date = DEATHDATE
ORDER BY ENCOUNTERCLASS, PATIENT;

-- Impact: per patient, with the grand total (window over the grouped rows); window encounters only
WITH deceased_pt_enc AS (
SELECT e.PATIENT, e.Id, (e.START AT TIME ZONE 'Australia/Melbourne')::DATE AS start_date, p.DEATHDATE,
       e.ENCOUNTERCLASS, e.DESCRIPTION, e.TOTAL_CLAIM_COST
FROM 'encounters.csv' AS e
-- INNER: only deceased patients
INNER JOIN 'patients.csv' AS p
ON e.PATIENT = p.Id
WHERE p.DEATHDATE IS NOT NULL
)

SELECT PATIENT, COUNT(*) AS n_records,
       ROUND(SUM(TOTAL_CLAIM_COST), 2) AS total_claim_cost_sum,
       ROUND(SUM(SUM(TOTAL_CLAIM_COST)) OVER (), 2) AS total_claim_impact
FROM deceased_pt_enc
WHERE start_date - DEATHDATE > 0
  AND start_date >= DATE '2023-11-08' AND start_date < DATE '2026-11-09'
GROUP BY PATIENT
ORDER BY n_records DESC, PATIENT;

-- Denominator: total claim cost of encounters in the window
SELECT ROUND(SUM(TOTAL_CLAIM_COST), 2) AS window_total_claim
FROM 'encounters.csv'
WHERE (START AT TIME ZONE 'Australia/Melbourne')::DATE >= DATE '2023-11-08'
  AND (START AT TIME ZONE 'Australia/Melbourne')::DATE < DATE '2026-11-09';

-- P4. Encounters and conditions dated before the patient's birth
-- Rule: nothing is dated before the patient's BIRTHDATE.
-- Predict: no rows.
-- Finding: on the UTC calendar, 55 encounters looked 1 day before birth, all "Well child visit", never more
--   than 1 day. Every one started at 13:00-23:00 UTC; every same-day birth encounter started at 01:00-13:00
--   UTC. The split sits at Melbourne midnight, including daylight saving (the 13:00 UTC rows split by season).
--   So BIRTHDATE is a plain date on the Melbourne calendar (the data was generated on a machine set to
--   Melbourne time), while START is a UTC timestamp.
-- Result: on the Melbourne calendar, 0 encounters and 0 conditions are dated before birth. Pass.
-- Likely cause: a time zone convention mismatch between two fields, not a data error.
-- Decision: timestamps are compared with plain dates on the Melbourne calendar (ANALYSIS_PLAN.md).

-- Investigation: the UTC calendar view, with the UTC hour (shows the split at Melbourne midnight)
SELECT e.PATIENT, e.Id, (e.START AT TIME ZONE 'UTC')::DATE AS start_date_utc,
       EXTRACT(HOUR FROM e.START AT TIME ZONE 'UTC') AS start_hour_utc, p.BIRTHDATE,
       p.BIRTHDATE - (e.START AT TIME ZONE 'UTC')::DATE AS days_before_birth,
       e.DESCRIPTION
FROM 'encounters.csv' AS e
-- INNER: every encounter has a patient (DQ01)
INNER JOIN 'patients.csv' AS p
ON e.PATIENT = p.Id
WHERE p.BIRTHDATE - (e.START AT TIME ZONE 'UTC')::DATE >= 0
ORDER BY days_before_birth DESC, start_hour_utc;

-- Encounters (START is a timestamp: converted to the Melbourne calendar once, in the CTE)
WITH pt_enc AS (
SELECT e.PATIENT, e.Id, (e.START AT TIME ZONE 'Australia/Melbourne')::DATE AS start_date, p.BIRTHDATE,
       e.ENCOUNTERCLASS, e.DESCRIPTION, e.TOTAL_CLAIM_COST
FROM 'encounters.csv' AS e
-- INNER: every encounter has a patient (DQ01)
INNER JOIN 'patients.csv' AS p
ON e.PATIENT = p.Id
)

SELECT PATIENT, Id, start_date, BIRTHDATE, BIRTHDATE - start_date AS days_before_birth,
       ENCOUNTERCLASS, DESCRIPTION, TOTAL_CLAIM_COST
FROM pt_enc
WHERE start_date < BIRTHDATE
ORDER BY days_before_birth DESC, PATIENT;

-- Conditions (START is already a plain DATE: compared directly, no conversion)
SELECT c.PATIENT, c.CODE, c.DESCRIPTION, c.START, p.BIRTHDATE,
       p.BIRTHDATE - c.START AS days_before_birth
FROM 'conditions.csv' AS c
-- INNER: every condition has a patient
INNER JOIN 'patients.csv' AS p
ON c.PATIENT = p.Id
WHERE c.START < p.BIRTHDATE
ORDER BY days_before_birth DESC;

-- P5. Completeness of the grouping columns (BIRTHDATE, GENDER, COUNTY)
-- Why: age bands, the asthma age rule and the demographic splits depend on them.
-- Result: 0, 0, 0. Pass.
SELECT SUM(CASE WHEN GENDER IS NULL OR TRIM(GENDER) = '' THEN 1 ELSE 0 END) AS missing_gender,
       SUM(CASE WHEN BIRTHDATE IS NULL THEN 1 ELSE 0 END) AS missing_birthdate,   -- DATE column: NULL only (can't be blank)
       SUM(CASE WHEN COUNTY IS NULL OR TRIM(COUNTY) = '' THEN 1 ELSE 0 END) AS missing_county
FROM 'patients.csv';


-- P6. Eligibility and short lookback (to do)
-- Q?: patients with zero or negative person-time in the window (e.g. died before the index date, or first
--     encounter after the window).
-- Q?: patients whose first encounter is after the lookback start (no or partial lookback); sets the
--     lookback requirement in ANALYSIS_PLAN.md.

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
-- Tables: patients, conditions, encounters | Technique: CTE, EXISTS
-- Rules (ANALYSIS_PLAN.md): codes that resolve qualify by START in the lookback (candidate rules A-C, chosen
--   at Q1d); long-term codes qualify if active at any point in the lookback (P1, P2); asthma counts only for
--   patients aged 4+ at the index date (AIHW age rule; see Q1a).
-- Check:

-- Q1d. How big is each cohort (size rule), and what is its age band, gender and county make-up?
-- Tables: patients + Q1 CTEs | Technique: CASE age bands, GROUP BY
-- Biggest:
-- Compared with:
-- Could the data mislead:
-- So what:

-- Q2a. What is the cost per PY in each cohort (pooled rate primary; median and IQR of per-patient rates,
--      patients with at least 0.25 PY, secondary)?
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

-- Q2c. Crossover: how many not-preventable patients gain a mapped condition in the window, and what share
--      of that cohort's cost do they carry? (Sensitivity check; cohorts stay as assigned.)
-- Tables: patients, conditions, encounters + Q1 CTEs | Technique: EXISTS, date filters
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
-- Q?: ROLLUP for the exploration Q2/Q9 rewrite
-- Q?: sensitivity check with an all-available lookback
-- Q?: formal SNOMED -> ICD-10 mapping
-- Q?: inferential tests (Python)
-- Q?: frequent visitors excluding wellness visits
-- Q?: condition grouping for sparse AIHW categories (check at Q4a)
-- Q?: records per patient by condition (recurrence intensity)
-- Q?: overlap of dental filling findings with caries disorders
-- Q?: encounter-level view: share of the preventable cohort's window cost where REASONCODE is a mapped
--     PPH code (closest to AIHW principal diagnosis; ~35% of encounters have no reason). Compare with
--     the cohort excess.
-- Q?: save the Q1a map as a view instead of repeating the CTE (used in Q1a and P1).
-- Q?: DQ candidate: reason codes with no matching condition (2 disorder codes found in an earlier check).