-- Data-quality checks: Synthea data
-- Built from findings in 00_profile.sql.

-- ===== Priority checks (profiling for the first exploration, 01_exploration.sql) =====

-- Check: each encounter CODE has exactly one DESCRIPTION (and the reverse)
-- Why: the cost and service-type questions group by CODE or DESCRIPTION
SELECT CODE, COUNT(DISTINCT DESCRIPTION) AS n
FROM 'encounters.csv'
GROUP BY CODE
HAVING COUNT(DISTINCT DESCRIPTION) > 1;

SELECT DESCRIPTION, COUNT(DISTINCT CODE) AS n
FROM 'encounters.csv'
GROUP BY DESCRIPTION
HAVING COUNT(DISTINCT CODE) > 1;
-- Result: no rows either way. CODE and DESCRIPTION are one-to-one.

-- Check: each encounter CODE sits under one ENCOUNTERCLASS
-- Why: Q10 compares classes, and price depends on the class
SELECT CODE, COUNT(DISTINCT ENCOUNTERCLASS) AS n
FROM 'encounters.csv'
GROUP BY CODE
HAVING COUNT(DISTINCT ENCOUNTERCLASS) > 1;

-- Investigate: which codes, and in which classes
SELECT DISTINCT CODE, DESCRIPTION, ENCOUNTERCLASS
FROM 'encounters.csv'
WHERE CODE IN (SELECT CODE
               FROM 'encounters.csv'
               GROUP BY CODE
               HAVING COUNT(DISTINCT ENCOUNTERCLASS) > 1)
ORDER BY CODE, ENCOUNTERCLASS;
-- Result: some CODEs appear under more than one ENCOUNTERCLASS. Not an error: ENCOUNTERCLASS classifies
-- the individual encounter (its setting), while CODE describes what the encounter was.

-- Check: each condition CODE has exactly one DESCRIPTION (and the reverse)
-- Why: Q3 to Q9 group conditions by CODE or DESCRIPTION
SELECT CODE, COUNT(DISTINCT DESCRIPTION) AS n
FROM 'conditions.csv'
GROUP BY CODE
HAVING COUNT(DISTINCT DESCRIPTION) > 1;

SELECT DESCRIPTION, COUNT(DISTINCT CODE) AS n
FROM 'conditions.csv'
GROUP BY DESCRIPTION
HAVING COUNT(DISTINCT CODE) > 1;
-- Result: no rows either way. CODE and DESCRIPTION are one-to-one.

-- Check: is BASE_ENCOUNTER_COST fixed by ENCOUNTERCLASS, by CODE, or by both together?
-- Why: Q2, Q3, Q9 and Q10 all use encounter cost
SELECT ENCOUNTERCLASS, COUNT(DISTINCT BASE_ENCOUNTER_COST) AS n
FROM 'encounters.csv'
GROUP BY ENCOUNTERCLASS
HAVING COUNT(DISTINCT BASE_ENCOUNTER_COST) > 1
ORDER BY ENCOUNTERCLASS;
-- Result: home, hospice, snf and urgentcare have one price each; the other classes have two.

SELECT CODE, COUNT(DISTINCT BASE_ENCOUNTER_COST) AS n
FROM 'encounters.csv'
GROUP BY CODE
HAVING COUNT(DISTINCT BASE_ENCOUNTER_COST) > 1
ORDER BY CODE;
-- Result: some CODEs have more than one price.

SELECT ENCOUNTERCLASS, CODE, COUNT(DISTINCT BASE_ENCOUNTER_COST) AS n
FROM 'encounters.csv'
GROUP BY ENCOUNTERCLASS, CODE
HAVING COUNT(DISTINCT BASE_ENCOUNTER_COST) > 1;
-- Result: no rows. Each ENCOUNTERCLASS and CODE pair has exactly one price.

-- Investigate: prices for codes used in more than one class
SELECT DISTINCT CODE, DESCRIPTION, ENCOUNTERCLASS, BASE_ENCOUNTER_COST
FROM 'encounters.csv'
WHERE CODE IN (SELECT CODE
               FROM 'encounters.csv'
               GROUP BY CODE
               HAVING COUNT(DISTINCT ENCOUNTERCLASS) > 1)
ORDER BY CODE, ENCOUNTERCLASS;
-- Finding: neither ENCOUNTERCLASS nor CODE sets the price alone; the combination does (like a fee schedule).

-- Investigate: every price, by class and by code
SELECT DISTINCT ENCOUNTERCLASS, BASE_ENCOUNTER_COST
FROM 'encounters.csv'
ORDER BY BASE_ENCOUNTER_COST DESC;

SELECT DISTINCT CODE, DESCRIPTION, ENCOUNTERCLASS, BASE_ENCOUNTER_COST
FROM 'encounters.csv'
ORDER BY BASE_ENCOUNTER_COST DESC, ENCOUNTERCLASS, CODE;
-- Finding: two price tiers. Named visit and admission codes cost $110.92-146.18 (highest in emergency and
--   inpatient); generic codes ("Encounter for problem", "Follow-up visit", "Check up") cost $75.00-87.71.
--   Within a CODE, class adds a small difference (virtual lowest). Both tiers are mostly "(procedure)", so the
--   SNOMED semantic tag doesn't explain price; the split between named and generic codes does.

-- Investigate: total and average base cost by class
SELECT ENCOUNTERCLASS,
       ROUND(SUM(BASE_ENCOUNTER_COST),2) AS total_base,
       ROUND(AVG(BASE_ENCOUNTER_COST),2) AS avg_base
FROM 'encounters.csv'
GROUP BY ENCOUNTERCLASS
ORDER BY total_base DESC;
-- Finding: ambulatory ($3.75M), wellness ($1.92M) and outpatient ($1.01M) hold about 88% of the $7.58M total;
--   emergency and inpatient together hold about 6%.
-- Impact: inpatient admissions (including ICU) cost the same as emergency visits ($146.18), so base cost doesn't
--   reflect real-world acuity or length of stay, and volume dominates any total. "Volume drives cost" holds for
--   this dataset but wouldn't carry over to real costs, where admissions cost far more than visits.
-- Impact: on base cost, differences in Q2, Q3, Q9 and Q10 reflect the mix of encounter types, not visit length
--   or complexity.

-- Check: TOTAL_CLAIM_COST range and distinct values, and whether it varies within a class and CODE pair
-- Why: Q2, Q3, Q9 and Q10 show it alongside base cost; the later analysis carries TOTAL_CLAIM_COST forward
SELECT MAX(TOTAL_CLAIM_COST) AS max_claim_cost,
       MIN(TOTAL_CLAIM_COST) AS min_claim_cost,
       (SELECT COUNT(*) FROM
                            (SELECT DISTINCT CODE, ENCOUNTERCLASS FROM 'encounters.csv')
                            ) AS code_enc_pairs,
       (SELECT COUNT(*) FROM
                            (SELECT DISTINCT CODE, ENCOUNTERCLASS, TOTAL_CLAIM_COST FROM 'encounters.csv')
                            ) AS code_enc_total_pairs,
       COUNT(DISTINCT BASE_ENCOUNTER_COST) AS distinct_base_cost,
       COUNT(DISTINCT TOTAL_CLAIM_COST) AS distinct_claim_cost,
       (SELECT COUNT(*) FROM (SELECT DISTINCT TOTAL_CLAIM_COST - BASE_ENCOUNTER_COST FROM 'encounters.csv')) AS distinct_total_sub_base
  FROM 'encounters.csv';

-- Check: rows where TOTAL_CLAIM_COST < BASE_ENCOUNTER_COST
SELECT COUNT(*) AS n
  FROM 'encounters.csv'
 WHERE BASE_ENCOUNTER_COST > TOTAL_CLAIM_COST;

-- Result: no NULLs (see 00_profile.sql). 0 rows below base; 59,347 (88%) above base; 7,974 (12%) equal to base.
-- Finding: consistent with TOTAL_CLAIM_COST being base plus extras (e.g. medications, procedures). It varies per
--   visit (17,995 distinct class, CODE and cost combinations against 78 class and CODE pairs) and ranges from
--   $75 to $234,387.31, against $75-146.18 for base.
-- Finding: heavily right-skewed (see 00_profile.sql). Mean $2,688 against a median of about $906; middle half
--   about $525-2,208. Base cost is about 4% of total claim cost on average.
-- Q?: The $234k claim is one encounter with three conditions (see Q3); which encounter types carry the other
--   large claims?

-- ===== DQ pack: 10 checks =====
-- Each query returns only the failing rows (no rows = pass).
-- Likely cause labels: error (breaks a guaranteed rule); inconsistency (allowed but likely unintended);
--   documented feature (by design in Synthea).
-- Results and likely causes go in the README results table.


-- DQ01: Encounters whose patient doesn't exist
-- Rule: every encounters.PATIENT matches a patients.Id
-- Predict: 1,159 distinct patients in both encounters and patients, so expect 0 rows. Matching counts are
--          consistent with no orphans but don't prove it (an orphan and a patient with no encounters would
--          cancel out), so the check itself decides.
-- Result: 0 rows; matched prediction. Pass.
-- Likely cause: none (pass)

SELECT e.Id, e.PATIENT
FROM 'encounters.csv' AS e
WHERE NOT EXISTS (SELECT 1
                  FROM 'patients.csv' AS p
                  WHERE e.PATIENT = p.Id);


-- DQ02: Duplicate IDs in patients and encounters
-- Rule: patients.Id and encounters.Id are each unique (one row per Id)
-- Predict: patients has 1,159 rows and 1,159 distinct Ids; encounters has 67,321 rows and 67,321 distinct
--          Ids. Expect 0 rows for both.
-- Result: 0 rows in both tables; matched prediction. Pass.
-- Likely cause: none (pass)

-- Detection: duplicated keys, once each (GROUP BY)
SELECT Id, COUNT(*) AS n_copies
FROM 'encounters.csv'
GROUP BY Id
HAVING COUNT(*) > 1;

SELECT Id, COUNT(*) AS n_copies
FROM 'patients.csv'
GROUP BY Id
HAVING COUNT(*) > 1;

-- Investigation: every copy side by side (windowed COUNT), to see whether copies match or conflict
WITH duplicate_count AS (
SELECT Id, PATIENT, START, COUNT(*) OVER (PARTITION BY Id) AS n_copies
FROM 'encounters.csv'
)
SELECT Id, PATIENT, START, n_copies
FROM duplicate_count
WHERE n_copies > 1
ORDER BY Id;

WITH duplicate_count AS (
SELECT Id, BIRTHDATE, SSN, COUNT(*) OVER (PARTITION BY Id) AS n_copies
FROM 'patients.csv'
)
SELECT Id, BIRTHDATE, SSN, n_copies
FROM duplicate_count
WHERE n_copies > 1
ORDER BY Id;


-- DQ03: Exact duplicate observations
-- Rule: no observation row is repeated in full
-- Profiling found: 262 extra copies (262 groups, each appearing twice) across 40 encounters (00_profile.sql)
-- Predict: 262 copies in total and 131 extras (halved in error: groups and rows confused). Corrected
--          before reading results: 262 extras (ROW_NUMBER) and 524 copies in total (windowed COUNT).
-- Result: 262 rows (extra copies), matched profiling; 524 rows including originals (262 groups x 2)
-- Likely cause: unresolved. Either an error (results recorded twice) or a false positive
--   (repeat tests in the same encounter sharing a timestamp). Identical VALUEs suggest copies, but
--   Synthea's timestamp behaviour isn't confirmed yet.
-- Q?: what do the 40 affected encounters share? Join to encounters (class, description); compare
--   observation DATE with encounter START and STOP; check whether repeat CODEs in other encounters
--   get their own DATE.

-- Check: extra copies to remove (ROW_NUMBER, n_row > 1)
WITH duplicate_rows AS (
SELECT DATE, PATIENT, ENCOUNTER, CATEGORY, CODE, DESCRIPTION, VALUE, UNITS, TYPE,
       ROW_NUMBER() OVER (PARTITION BY DATE, PATIENT, ENCOUNTER, CATEGORY, CODE,
                                       DESCRIPTION, VALUE, UNITS, TYPE) AS n_row
FROM 'observations.csv'
)
SELECT DATE, PATIENT, ENCOUNTER, CATEGORY, CODE, DESCRIPTION, VALUE, UNITS, TYPE, n_row
FROM duplicate_rows
WHERE n_row > 1
ORDER BY PATIENT, ENCOUNTER, DATE, CODE;

-- Investigation: every copy (windowed COUNT, n_copies > 1)
WITH duplicate_count AS (
SELECT DATE, PATIENT, ENCOUNTER, CATEGORY, CODE, DESCRIPTION, VALUE, UNITS, TYPE,
       COUNT(*) OVER (PARTITION BY DATE, PATIENT, ENCOUNTER, CATEGORY, CODE,
                                   DESCRIPTION, VALUE, UNITS, TYPE) AS n_copies
FROM 'observations.csv'
)
SELECT DATE, PATIENT, ENCOUNTER, CATEGORY, CODE, DESCRIPTION, VALUE, UNITS, TYPE, n_copies
FROM duplicate_count
WHERE n_copies > 1
ORDER BY PATIENT, ENCOUNTER, DATE, CODE;


-- DQ04: Observations dated before the patient's birth
-- Rule: observations.DATE is on or after the patient's BIRTHDATE
-- Predict: first encounters happen at birth or later, so expect 0 rows. If any fail, they're most likely
--          among the observations with no encounter.
-- Result: 0 rows; matched prediction. Pass.
-- Likely cause: none (pass). Synthea generates records forwards from birth.
-- Assumption: DATE is TIMESTAMPTZ, stored in UTC; BIRTHDATE is a plain date on the Melbourne calendar
--   (evidence: P4 in 02_analysis.sql). DATE is converted to the Melbourne calendar before comparing, so the
--   result doesn't depend on the session time zone.

-- INNER: an observation with no patient can't be tested here; orphans are checked separately
SELECT o.PATIENT, p.BIRTHDATE, o.DATE, o.ENCOUNTER, o.CODE,
       (o.DATE AT TIME ZONE 'Australia/Melbourne')::DATE - p.BIRTHDATE AS date_diff
FROM 'observations.csv' AS o
INNER JOIN 'patients.csv' AS p
ON o.PATIENT = p.Id
WHERE (o.DATE AT TIME ZONE 'Australia/Melbourne')::DATE < p.BIRTHDATE;


-- DQ05: Numeric results with no units
-- Rule: every numeric observation has a UNITS value
-- Predict: since the data is synthetic I'd expect units wherever a row is declared numeric, but some
--          numeric values plausibly have no units, e.g. a pain-rating scale.
-- Result: 15 rows (5 patients x 3 codes: posture, Risser sign, Cobb angle)
-- Likely cause: Risser sign (grade 0-5) and posture (coded scale) are unitless by design:
--   documented feature (10 rows). Cobb angle is measured in degrees but no Cobb angle row in the
--   table has UNITS: inconsistency, systematic (generator or export; possibly a lost ° symbol) (5 rows).
-- Fix: once the cause is confirmed, a code-level rule at load could set UNITS = 'deg' (UCUM) for Cobb angle.

SELECT DATE, PATIENT, ENCOUNTER, CODE, DESCRIPTION, TYPE, VALUE, UNITS
FROM 'observations.csv'
WHERE LOWER(TYPE) = 'numeric' AND (UNITS IS NULL OR TRIM(UNITS) = '')
ORDER BY CODE, PATIENT, DATE;

-- Investigation: does any Cobb angle row have UNITS? (No: one UNITS value, blank; also shown in the DQ06 profile)
SELECT UNITS, COUNT(*) AS n_rows
FROM 'observations.csv'
WHERE CODE = '285285000'
GROUP BY UNITS;


-- DQ06: Numeric results outside a plausible range
-- Rule: numeric values fall inside physiologically possible ranges for their CODE
--   (plausible, not normal: only impossible values should fail)
-- Design: profiled every numeric code (query below; n_not_numeric = 0 for all). Tested 5 vital signs plus
--   2 labs whose profile min or max looked impossible. Ranges are held in a VALUES CTE joined to
--   observations.
-- Codes, ranges and source or assumption for each:
--   Systolic BP 20-300, diastolic BP 10-200 mm[Hg]; respiratory rate 1-120, heart rate 0-300 /min;
--   body weight 0.2-500 kg: OHDSI DQD plausible ranges.
--   LDL (18262-6) 0-1000 mg/dL: no DQD range; a concentration can't be negative, and the upper bound is
--   well above the highest genetic (familial hypercholesterolaemia) cases.
--   Creatinine, blood (38483-4) 0.1-40 mg/dL: no DQD range; the upper bound is set above end-stage kidney
--   failure values. The count is sensitive to it (values run right up to 40), so the result is a floor.
-- Predict: LDL and blood creatinine fail for at least one row each (from the profile min and max); all
--   other codes pass.
-- Result: 34 rows; matched prediction. LDL 5 rows (-19.3 to -0.6); blood creatinine 29 rows (40.1 to
--   137.4) from 15 patients, 6 of whom account for 20 rows as repeat results over years. Vitals: 0 rows.
-- Likely cause: LDL: error, likely calculated (Friedewald: TC - HDL - TG/5 goes negative when TG is high)
--   despite the direct-assay code.
--   Creatinine: inconsistency, most likely a generator artifact: repeat implausible results for a small
--   group of patients rather than random entry errors. In real data, a unit mix (µmol/L stored as mg/dL)
--   would be the first thing to trace at source.
-- Q?: recompute LDL from TC, HDL and TG for the same encounter.
-- Q?: blood creatinine values by band, and whether the 15 patients have kidney disease conditions.

-- Profile: numeric codes by volume, with value range
SELECT CODE, DESCRIPTION, UNITS,
       COUNT(*) AS n_rows,
       COUNT(*) - COUNT(TRY_CAST(VALUE AS DOUBLE)) AS n_not_numeric,
       MIN(TRY_CAST(VALUE AS DOUBLE)) AS min_val,
       AVG(TRY_CAST(VALUE AS DOUBLE)) AS avg_val,
       MAX(TRY_CAST(VALUE AS DOUBLE)) AS max_val
FROM 'observations.csv'
WHERE LOWER(TYPE) = 'numeric'
GROUP BY CODE, DESCRIPTION, UNITS
ORDER BY n_rows DESC;

-- Check: ranges held in a VALUES CTE, joined to observations, then flagged and filtered
WITH lab_ranges (code, low, high) AS (
    VALUES
        ('8480-6',   20,  300),   -- Systolic BP (mm[Hg]): DQD
        ('8462-4',   10,  200),   -- Diastolic BP (mm[Hg]): DQD
        ('9279-1',    1,  120),   -- Respiratory rate (/min): DQD
        ('8867-4',    0,  300),   -- Heart rate (/min): DQD
        ('29463-7', 0.2,  500),   -- Body weight (kg): DQD
        ('18262-6',   0, 1000),   -- LDL (mg/dL): no DQD range
        ('38483-4', 0.1,   40)    -- Creatinine, blood (mg/dL): no DQD range
),
range_flag AS (
SELECT o.DATE, o.PATIENT, o.ENCOUNTER, o.CODE, o.DESCRIPTION, o.VALUE, o.UNITS,
       l.low, l.high,
       CASE WHEN
                 TRY_CAST(o.VALUE AS DOUBLE) NOT BETWEEN l.low AND l.high
                 THEN 'out of range'
      END as out_of_range
FROM 'observations.csv' AS o
-- INNER: only codes with a defined range can be tested; a LEFT JOIN would also surface codes missing a range
INNER JOIN lab_ranges AS l
ON o.CODE = l.code
)

SELECT DATE, PATIENT, ENCOUNTER, CODE, DESCRIPTION, VALUE, UNITS, low, high, out_of_range
FROM range_flag
WHERE out_of_range = 'out of range'
ORDER BY DATE, PATIENT, ENCOUNTER, CODE;


-- DQ07: Reason codes with no matching condition
-- Rule: every disorder given as encounters.REASONCODE also appears as a CODE in conditions
--   (matched at code level: the code exists anywhere in conditions, not necessarily for the same patient)
-- Scope: disorders only. Reasons recorded as findings, situations or procedures needn't have a condition
--   record (the encounter reason is modelled separately from the condition, as in FHIR).
-- Predict: 2 distinct codes (sudden cardiac death; major depression, single episode), at least 1 row
--   each; row count unknown (earlier reconciliation counted codes, not encounters).
-- Result: 21 rows; both codes as predicted.
-- Likely cause (hypotheses): sudden cardiac death: documented feature; death seems to be recorded as
--   patients.DEATHDATE, not as a condition (test: DEATHDATE at or near the encounter START).
--   Major depression, single episode: inconsistency; the same idea may be coded differently in
--   conditions, e.g. major depressive disorder (test: other depression codes for these patients).
-- Q?: patient-level version: encounters whose disorder reason isn't among that patient's conditions.

SELECT e.Id, e.START, e.PATIENT, e.REASONCODE, e.REASONDESCRIPTION
FROM 'encounters.csv' AS e
WHERE NOT EXISTS (SELECT 1
                    FROM 'conditions.csv' AS c
                    WHERE c.CODE = e.REASONCODE)
      AND e.REASONDESCRIPTION LIKE '%(disorder)'
ORDER BY e.REASONCODE, e.REASONDESCRIPTION, e.PATIENT, e.START;


-- DQ08: SSN shared by more than one patient
-- Rule: each SSN belongs to one patient
-- Profiling found: 999-41-9812
-- Predict: 2 patients share one SSN (from profiling).
-- Result: 2 rows; matched prediction. One SSN (999-41-9812) shared by two clearly different people
--   (different names, genders, addresses; born 1916 and 2009).
-- Likely cause: inconsistency, generator artifact. Every SSN starts with 999 (1,159 of 1,159), a range
--   never issued as a real SSN, so Synthea draws them at random from about 1 million values. With 1,159
--   patients, one shared number is about what chance alone would produce.
--   In real data, SSNs are never reassigned, so a shared SSN would be an error or misuse (e.g. a
--   deceased person's number reused) and would go to administrative investigation.

WITH duplicates AS (
SELECT Id, BIRTHDATE, SSN, FIRST, MIDDLE, LAST, GENDER, ADDRESS,
       COUNT(*) OVER(PARTITION BY SSN) AS n_copies
FROM 'patients.csv'
    )

SELECT Id, BIRTHDATE, SSN, FIRST, MIDDLE, LAST, GENDER, ADDRESS, n_copies
FROM duplicates
WHERE n_copies > 1
ORDER BY SSN, Id, BIRTHDATE;

-- Investigation: does every SSN start with 999, a range never issued? (Yes: 1,159 of 1,159)
SELECT COUNT(SSN) AS n_999
FROM 'patients.csv'
WHERE SSN LIKE '999%';


-- DQ09: Acute disorder episodes lasting longer than clinically plausible (warning)
-- Rule: an episode of an acute code that is expected to resolve shouldn't last longer than a clinically
--   plausible duration for that code, whether closed or still open. Severity: warning (unusual, not
--   impossible); flagged episodes are for review, not removal.
-- Acute definition used: the 14 acute codes in the AIHW map (02_analysis.sql), reused as CTEs below.
-- Design: open duration runs from START to DEATHDATE for deceased patients and to the data end date
--   (8 Nov 2026) for living patients. Open durations are time so far (a lower bound), so they are
--   tested against the thresholds, not used to set them.
-- Profile (queries below): 312 open episodes across 8 of the 14 codes. Loss of teeth, seizure disorder,
--   recurrent UTI and epilepsy have no closed episodes and starts back to 1923: long-term states, open by
--   design, so not tested here (tested for closure separately). Open otitis media, acute viral
--   pharyngitis and most open gingivitis episodes started in 2026 (right-censoring). Closed episodes:
--   9 codes; gingival disease, primary dental caries and infection of tooth close in 0-1 days (nothing
--   to test); otitis media (median 103.5 days, max 1,089) and gingivitis (median 14, max 609) have tails.
-- Finding: the AIHW "acute" category describes the type of hospitalisation, not how long a condition
--   lasts, so some mapped acute codes are long-term.
-- Thresholds (days, in a VALUES CTE): plausible upper bounds, not typical durations. Pharyngitis and
--   strep throat 30 (NICE NG84: about 1 week); otitis media 365 (about 95% of glue ear resolves within
--   a year; BMJ Clinical Evidence); urinary tract infectious disease 30 (about 6 days untreated, NHS
--   Scotland; 3-7 days of antibiotics, NICE QS90); pyelonephritis 60 (7-14 days of antibiotics, AAFP);
--   eclampsia 224 (onset from about 20 weeks of pregnancy, resolves within 12 weeks of delivery, CMAJ);
--   gingivitis 365 (10-14 days once treated, but the chronic plaque-induced form is common).
-- Predict (from the profile maxes; not written before the run): otitis media, gingivitis and the
--   68566005 episode fail; all other codes pass.
-- Result: 8 rows. Otitis media 6 of 182 episodes (about 3%; 4 just over at 379-384 days, 2 well
--   over at 895 and 1,089), all closed. Gingivitis 1 (609 days, closed). Urinary tract infectious
--   disease 1 (open 28,569 days, about 78 years; the code's only record).
-- Sensitivity: the otitis count depends on the threshold (4 of 6 sit within 20 days of it); accepted as
--   this is a warning, and about 3% is close to the share of glue ear expected to last beyond a year.
-- Likely cause: otitis media and gingivitis: plausible long episodes (persistent glue ear; untreated
--   chronic gingivitis), flagged for review. Urinary tract infectious disease: inconsistency; repeat
--   infections would normally be coded as recurrent UTI (197927001), not one first episode left open.
-- Q?: the urinary tract infectious disease patient's other UTI records around the same START.

-- Profile: open acute episodes by code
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

SELECT c.CODE, c.DESCRIPTION, a.aihw_condition, a.aihw_pph_category, COUNT(*) AS n_records
FROM 'conditions.csv' AS c
-- INNER: only mapped acute codes are tested
INNER JOIN aihw_pph_snomed_map AS a
ON c.CODE = a.CODE AND a.aihw_pph_category = 'acute'
WHERE c.STOP IS NULL
GROUP BY c.CODE, c.DESCRIPTION, a.aihw_condition, a.aihw_pph_category
ORDER BY n_records DESC;

-- Profile: open acute episodes by code and START year (the map CTEs are repeated: a CTE lasts for one statement)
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

SELECT c.CODE, c.DESCRIPTION, a.aihw_condition, a.aihw_pph_category,
       YEAR(c.START) AS year_start, COUNT(*) AS n_records
FROM 'conditions.csv' AS c
-- INNER: only mapped acute codes are tested
INNER JOIN aihw_pph_snomed_map AS a
ON c.CODE = a.CODE AND a.aihw_pph_category = 'acute'
WHERE c.STOP IS NULL
GROUP BY c.CODE, c.DESCRIPTION, a.aihw_condition, a.aihw_pph_category, YEAR(c.START)
ORDER BY year_start, c.CODE;

-- Profile: open episodes by code, with duration so far (to DEATHDATE or the data end date)
-- Result: long-term codes (loss of teeth, seizure disorder, recurrent UTI, epilepsy) run to years or
--   decades, with a wide spread as some started recently. Codes that resolve (gingivitis, otitis media,
--   acute viral pharyngitis) are open for days to months only (max 271 days): recent starts still
--   running at the data end. Anomaly: one urinary tract infectious disease episode (68566005) open
--   28,569 days (about 78 years).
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
open_cond_duration AS (
SELECT c.CODE, c.DESCRIPTION, a.aihw_condition, a.aihw_pph_category,
       COALESCE(p.DEATHDATE, DATE '2026-11-08')-c.START AS open_duration
FROM 'conditions.csv' AS c
INNER JOIN aihw_pph_snomed_map AS a -- INNER: only mapped acute codes are tested
ON c.CODE = a.CODE AND a.aihw_pph_category = 'acute'
LEFT JOIN 'patients.csv' AS p -- LEFT: patients only supplies DEATHDATE (enrichment)
ON c.PATIENT = p.Id
WHERE c.STOP IS NULL
)

SELECT CODE, DESCRIPTION, aihw_condition, aihw_pph_category, COUNT(*) AS n_records,
       MIN(open_duration) AS min_open,
       MEDIAN(open_duration) AS med_open,
       ROUND(AVG(open_duration),1) AS avg_open,
       MAX(open_duration) AS max_open
FROM open_cond_duration
GROUP BY CODE, DESCRIPTION, aihw_condition, aihw_pph_category
ORDER BY n_records DESC;

-- Profile: closed episodes by code, with duration
-- Predict: about 10 codes with closed episodes (the 14 less the 4 long-term codes, expected never to
--   close); durations mostly weeks to months; 68566005 present with short durations.
-- Result: 9 codes. The 4 long-term codes have no closed episodes, as predicted. 68566005 has none
--   either: its open episode is the code's only record. Gingival disease, primary dental caries and
--   infection of tooth close in 0-1 days; throat infections 7-14 days; eclampsia 14-35; pyelonephritis
--   0-4 (2 episodes). Tails: otitis media (median 103.5, max 1,089) and gingivitis (median 14, max 609).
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
closed_cond_duration AS (
SELECT c.CODE, c.DESCRIPTION, a.aihw_condition, a.aihw_pph_category,
       c.STOP-c.START AS closed_duration
FROM 'conditions.csv' AS c
INNER JOIN aihw_pph_snomed_map AS a -- INNER: only mapped acute codes are tested
ON c.CODE = a.CODE AND a.aihw_pph_category = 'acute'
WHERE c.STOP IS NOT NULL
)

SELECT CODE, DESCRIPTION, aihw_condition, aihw_pph_category, COUNT(*) AS n_records,
       MIN(closed_duration) AS min_closed,
       MEDIAN(closed_duration) AS med_closed,
       ROUND(AVG(closed_duration),1) AS avg_closed,
       MAX(closed_duration) AS max_closed
FROM closed_cond_duration
GROUP BY CODE, DESCRIPTION, aihw_condition, aihw_pph_category
ORDER BY n_records DESC;

-- Check: thresholds held in a VALUES CTE, joined to conditions, then flagged and filtered
-- Not tested: gingival disease, primary dental caries, infection of tooth (close in 0-1 days); loss of
--   teeth, seizure disorder, epilepsy, recurrent UTI (long-term; closure check: P1 in 02_analysis.sql)
WITH duration_ranges (code, threshold_days) AS (
    VALUES
        (195662009,  30),   -- Acute viral pharyngitis: NICE NG84 (about 1 week)
        (43878008,   30),   -- Streptococcal sore throat: NICE NG84 (about 1 week)
        (65363002,  365),   -- Otitis media: about 95% of glue ear resolves within a year (BMJ Clinical Evidence)
        (68566005,   30),   -- Urinary tract infectious disease: about 6 days untreated (NHS Scotland); 3-7 days of antibiotics (NICE QS90)
        (45816000,   60),   -- Pyelonephritis: 7-14 days of antibiotics (AAFP); allows for complicated cases
        (198992004, 224),   -- Eclampsia: onset from about 20 weeks of pregnancy; resolves within 12 weeks of delivery (CMAJ)
        (66383009,  365)    -- Gingivitis: 10-14 days once treated; chronic plaque-induced form is common (warning threshold)
),
cond_duration AS (
SELECT c.PATIENT, c.ENCOUNTER, c.START, c.CODE, c.DESCRIPTION,
       CASE WHEN c.STOP IS NULL THEN 'open' ELSE 'closed' END AS duration_status,
       CASE WHEN c.STOP IS NULL THEN COALESCE(p.DEATHDATE, DATE '2026-11-08')-c.START ELSE c.STOP-c.START END AS duration
FROM 'conditions.csv' AS c
LEFT JOIN 'patients.csv' AS p -- LEFT: patients only supplies DEATHDATE (enrichment)
ON c.PATIENT = p.Id
),
threshold_warn AS (
SELECT c.PATIENT, c.ENCOUNTER, c.START, c.CODE, c.DESCRIPTION, c.duration_status, c.duration, d.threshold_days,
       CASE WHEN c.duration > d.threshold_days THEN 'warning' END AS warn_flag
FROM cond_duration AS c
INNER JOIN duration_ranges AS d -- INNER: only codes with a threshold are tested
ON c.CODE = d.code
)
SELECT PATIENT, ENCOUNTER, START, CODE, DESCRIPTION, duration_status, duration, threshold_days, warn_flag
FROM threshold_warn
WHERE warn_flag IS NOT NULL
ORDER BY PATIENT, ENCOUNTER, START, CODE;

-- DQ10: STOP before START (conditions and encounters)
-- Rule: STOP is on or after START in conditions and in encounters. Equal START and STOP passes
--   (an instant or very short encounter or episode).
-- Why conditions first: condition dates drive the cohort rules (codes that resolve: START in the
--   lookback; long-term codes: active at any point in the lookback) and DQ09's episode durations; a STOP
--   before START would give a negative duration.
-- NULLs: a comparison with NULL is neither true nor false, so rows with a NULL STOP or START never
--   appear in this check. Counted separately (query below):
--   conditions NULL STOP: 10,416 (26.0% of 40,041) (open episodes, by design; acute codes tested in DQ09)
--   encounters NULL STOP: 0
--   conditions NULL START: 0
--   encounters NULL START: 0
-- Predict: Expect no NULL START for conditions as per profiling, and about 25% of conditions to be NULL STOP.
--          No NULL START or NULL STOP for encounters as per profiling. Due to the generated data expect all START
--          and STOP to have STOP on or after START.
-- Result: 0 rows in both tables; matched prediction. Pass.
-- Likely cause: none (pass)

SELECT PATIENT, ENCOUNTER, CODE, START, STOP
FROM 'conditions.csv'
WHERE STOP < START
ORDER BY PATIENT, ENCOUNTER, START;

SELECT Id, START, STOP, PATIENT
FROM 'encounters.csv'
WHERE STOP < START
ORDER BY PATIENT, START;

-- NULL counts (rows the ordering check can't see)
SELECT (SELECT COUNT(*) FROM 'conditions.csv' WHERE STOP IS NULL)  AS conditions_null_stop,
       (SELECT COUNT(*) FROM 'encounters.csv' WHERE STOP IS NULL)  AS encounters_null_stop,
       (SELECT COUNT(*) FROM 'conditions.csv' WHERE START IS NULL) AS conditions_null_start,
       (SELECT COUNT(*) FROM 'encounters.csv' WHERE START IS NULL) AS encounters_null_start;


-- ===== Parked candidates =====
-- patients: ZIP 00000 with NULL FIPS (possible placeholder data)
-- patients: oldest patients (born 1915) with no DEATHDATE
-- encounters: encounter duration implausibly long
-- conditions and encounters: condition START and STOP aligned with the recording encounter's dates
-- observations: observations with no ENCOUNTER (found: 31,911); same rows as those with no CATEGORY?
-- observations: observation DATE outside its encounter's START and STOP
-- observations: each observation CODE has exactly one DESCRIPTION
-- observations: CODE X9999-2 (possible placeholder)
-- observations: UNITS consistent per CODE; some CODEs carry two UNITS (e.g. eGFR, troponin, AST)
-- observations: VALUE consistent with TYPE; n_not_numeric = 0 for all numeric codes (one direction checked)
-- Types: FIPS read as BIGINT (should be text). CODE and REASONCODE in encounters and conditions read as BIGINT
-- (low risk; SNOMED IDs never start with 0). Fix types at load.

-- Moved to 02_analysis.sql as prerequisite checks (they test what the analysis relies on):
--   long-term closure (P1, P2), encounters after death (P3), encounters and conditions before birth (P4),
--   completeness of BIRTHDATE, GENDER and COUNTY (P5), eligibility and person-time (P6, to do).