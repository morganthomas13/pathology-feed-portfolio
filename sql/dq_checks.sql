-- Data-quality checks: Synthea data
-- Built from findings in 00_profile.sql.

-- ===== Week 1 priority checks (profiling for the Week 1 analysis) =====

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
-- Why: Q2, Q3, Q9 and Q10 show it alongside base cost; Week 2 chooses which measure to carry forward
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

-- ===== Week 3 DQ pack =====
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
--   get their own DATE. Cap 40 min; after Gate 1.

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
-- Assumption: DATE is TIMESTAMPTZ, stored in UTC. Birth dates are compared on the UTC calendar day, so the
--   result doesn't depend on the session time zone.

-- INNER: an observation with no patient can't be tested here; orphans are checked separately
SELECT o.PATIENT, p.BIRTHDATE, o.DATE, o.ENCOUNTER, o.CODE,
       (o.DATE AT TIME ZONE 'UTC')::DATE - p.BIRTHDATE AS date_diff
FROM 'observations.csv' AS o
INNER JOIN 'patients.csv' AS p
ON o.PATIENT = p.Id
WHERE (o.DATE AT TIME ZONE 'UTC')::DATE < p.BIRTHDATE;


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

-- Create a value range CTE and join to observations:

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
-- Predict:
-- Result:
-- Likely cause:


-- DQ09: Acute disorders still open (no STOP) for living patients
-- Rule: an acute disorder has a STOP date unless the patient died during the episode
-- Acute definition used:
-- Predict:
-- Result:
-- Likely cause:



-- DQ10: Encounters with STOP before START
-- Rule: encounters.STOP is on or after encounters.START
-- Predict:
-- Result:
-- Likely cause:



-- ===== Parked candidates (after the pack; Sunday if time, otherwise after Gate 1) =====
-- patients: ZIP 00000 with NULL FIPS (possible placeholder data)
-- patients: oldest patients (born 1915) with no DEATHDATE
-- encounters: encounters dated before the patient's BIRTHDATE
-- encounters: encounter duration implausibly long
-- conditions: conditions starting before the patient's BIRTHDATE
-- observations: observations with no ENCOUNTER (found: 31,911); same rows as those with no CATEGORY?
-- observations: observation DATE outside its encounter's START and STOP
-- observations: each observation CODE has exactly one DESCRIPTION
-- observations: CODE X9999-2 (possible placeholder)
-- observations: UNITS consistent per CODE; some CODEs carry two UNITS (e.g. eGFR, troponin, AST)
-- observations: VALUE consistent with TYPE; n_not_numeric = 0 for all numeric codes (one direction checked)

-- Types: FIPS read as BIGINT (should be text). CODE and REASONCODE in encounters and conditions read as BIGINT
-- (low risk; SNOMED IDs never start with 0). Fix types at load in Week 4.