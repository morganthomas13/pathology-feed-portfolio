-- First exploration: analysis questions on Synthea data
-- Overarching question: A population health manager wants to know which chronic or recurring
-- conditions, and which patient groups, drive the most encounters and cost, so they can decide where
-- prevention could reduce that cost.
-- Approach: identify the heaviest users (with the exposure-time limitation stated), compare their cost fairly,
-- find which chronic or recurring conditions they carry, then see who else has those conditions and what it costs.

-- Status: first exploration. It surfaced the limits noted below (lifetime counts, a definition too broad
--   to separate groups), which ANALYSIS_PLAN.md addresses with fixed cohorts, an index date and person-time.
--   Answers here are exploratory, not final.

-- Assumptions:
-- - "Preventable" is approximated as chronic (an open episode, no STOP date) or recurring (two or more closed
--   episodes of the same disorder; see below), inspired by AIHW's potentially preventable hospitalisations.
--   A proper mapping to the AIHW condition list was out of scope here; it's done in 02_analysis.sql (Q1a).
-- - Demographics means gender and county (age needs date arithmetic; age bands are part of the analysis plan).
-- - Cost: BASE_ENCOUNTER_COST is fixed per ENCOUNTERCLASS and CODE pair (see dq_checks.sql) and only ranges
--   from $75 to $146.18: named visit and admission codes sit in the top tier, generic encounter codes in the
--   bottom tier. Inpatient admissions cost the same as emergency visits, so base cost doesn't reflect real-world
--   acuity or length of stay, and volume dominates any total. TOTAL_CLAIM_COST varies by visit and likely adds
--   medications and procedures. Q2, Q3, Q9 and Q10 show both measures; the analysis plan uses TOTAL_CLAIM_COST (Q10 shows why).
-- - Encounter cost can't be split between the conditions recorded at an encounter. Q3 therefore shows the
--   cost of encounters where each condition appears (associated, not attributed): an encounter counts
--   towards every condition it records, so condition totals overlap and don't add up to total cost.
--   Totals across a group (Q9) count each encounter once.
-- - "Condition" means SNOMED disorders only (DESCRIPTION LIKE '%(disorder)'), from Q3 onwards. This excludes
--   social determinants, admin flags and history items recorded as findings or situations, and lines up with
--   the AIHW list (all disorders). It also drops clinical risk factors such as prediabetes and obesity, and a
--   few untagged rows (e.g. Gout). The analysis plan replaces this filter with an AIHW-mapped code list.
-- - Recurring means two or more closed episodes (with a STOP date) of the same disorder for a patient. An open
--   episode counts towards chronic only, so a patient with one closed and one open episode is chronic, not
--   recurring. Chronic and recurring stay separate until they're combined at patient level (Q6 to Q9).
-- - conditions.ENCOUNTER is the encounter where a condition was recorded (diagnosis, or the start of a new
--   episode), not every visit where it was managed. Checked: hypertension has 234 rows for 234 patients.
--   So Q3 covers recording encounters only and undercounts chronic conditions; Q9 works at patient level.
--   Follow-up visits may link through encounters.REASONCODE (see Follow-up questions).
-- - Joins: the base table comes first, and enrichment joins are LEFT JOINs even where profiling found no
--   orphans, so rows never drop if the data changes. Joins that are meant to filter are written as INNER JOIN.

-- Limitation: "frequent visitors" is ranked by lifetime encounter count. Synthea records whole lives, so older
-- or deceased patients have had longer to accumulate encounters; the top 10% may be older or sicker rather
-- than visiting more often. The analysis plan replaces lifetime counts with cost per person-year in a fixed window.

-- ===== Baseline: who and what drives activity =====

-- Q1. Which patients have the most encounters, and what are their gender and county?
-- Tables: patients, encounters | Method: join, GROUP BY, CTE with subquery for percentages
-- Assumption: "most encounters" = top 10% of patients (116 of 1,159), chosen to cover the steep part of the skew.
-- Answer: Encounter volume is right-skewed: the top ~40 patients have 250-720 encounters each, the next ~50 have 100-250.
--   County: the top 10% come from 13 of the 14 counties, broadly in line with where patients live. The exception is
--   Barnstable: 5.95% of all patients but 12.07% of frequent visitors, about twice its share.
--   Gender: 54% female (63), 46% male (53), against 50.13% female (581), 49.87% male (578) across all patients.
--   A difference of about 5 patients out of 116 is within normal variation, so gender isn't a meaningful factor here.
--   Deceased: 37.93% of frequent visitors (44 of 116) have a DEATHDATE, against 13.72% (159 of 1,159) of all
--   patients. This supports the exposure-time limitation, which the analysis plan addresses with person-time.
--   Ties at the cut-off (patients 116-118) are broken by Id, so the selection is repeatable.

-- All patients by encounter count
SELECT p.Id AS patient, GENDER, COUNTY, COUNT(e.Id) AS encounters
FROM 'patients.csv' AS p
LEFT JOIN 'encounters.csv' AS e
  ON p.Id = e.PATIENT
GROUP BY p.Id, GENDER, COUNTY
ORDER BY encounters DESC, p.Id;

-- Baseline: all patients by county
SELECT COUNTY, COUNT(*) AS patients,
       ROUND(COUNT(*) * 100.0 / (SELECT COUNT(*) FROM 'patients.csv'), 2) AS percent_total
FROM 'patients.csv'
GROUP BY COUNTY
ORDER BY percent_total DESC;

-- Baseline: all patients by gender
SELECT GENDER, COUNT(*) AS patients,
       ROUND(COUNT(*) * 100.0 / (SELECT COUNT(*) FROM 'patients.csv'), 2) AS percent_total
FROM 'patients.csv'
GROUP BY GENDER;

-- Top 10% by county
WITH top_ten_percent AS (
  SELECT p.Id AS patient, GENDER, COUNTY, COUNT(e.Id) AS encounters
  FROM 'patients.csv' AS p
  LEFT JOIN 'encounters.csv' AS e
    ON p.Id = e.PATIENT
  GROUP BY p.Id, GENDER, COUNTY
  ORDER BY encounters DESC, p.Id
  LIMIT 116
)
SELECT COUNTY, COUNT(*) AS patients,
       ROUND(COUNT(*) * 100.0 / (SELECT COUNT(*) FROM top_ten_percent), 2) AS percent_total
FROM top_ten_percent
GROUP BY COUNTY
ORDER BY percent_total DESC;

-- Top 10% by gender
WITH top_ten_percent AS (
  SELECT p.Id AS patient, GENDER, COUNTY, COUNT(e.Id) AS encounters
  FROM 'patients.csv' AS p
  LEFT JOIN 'encounters.csv' AS e
    ON p.Id = e.PATIENT
  GROUP BY p.Id, GENDER, COUNTY
  ORDER BY encounters DESC, p.Id
  LIMIT 116
)
SELECT GENDER, COUNT(*) AS patients,
       ROUND(COUNT(*) * 100.0 / (SELECT COUNT(*) FROM top_ten_percent), 2) AS percent_total
FROM top_ten_percent
GROUP BY GENDER;

-- Deceased share: top 10% frequent visitors
WITH top_ten_percent AS (
  SELECT p.Id AS patient, p.GENDER, p.COUNTY, p.DEATHDATE, COUNT(e.Id) AS encounters
  FROM 'patients.csv' AS p
  LEFT JOIN 'encounters.csv' AS e
    ON p.Id = e.PATIENT
  GROUP BY p.Id, p.GENDER, p.COUNTY, p.DEATHDATE
  ORDER BY encounters DESC, p.Id
  LIMIT 116
)

SELECT COUNT(DEATHDATE) AS num_deaths,
       ROUND(COUNT(DEATHDATE) * 100.0/COUNT(patient) ,2) AS percent_deaths
FROM top_ten_percent;

-- Deceased share: all patients
SELECT COUNT(DEATHDATE) AS num_deaths,
       ROUND(COUNT(DEATHDATE) * 100.0/COUNT(*),2) AS percent_deaths
FROM  'patients.csv';

-- Q2. How does frequent visitors' (the top 10%) average cost per encounter compare with all patients and with
--     the other 90%?
-- Tables: patients, encounters | Method: top-10% CTE plus IN and NOT IN, scalar subqueries for the other
--   averages. Base and total claim cost.
-- Answer: Frequent visitors account for 41.97% of encounters (28,252 of 67,321) but cost less per encounter on
--   both measures.
--   Base cost: $102.05 against $120.22 for the other 90% (15% lower) and $112.60 overall. Prices are fixed per
--   class and CODE, so this reflects a cheaper mix of encounter types, not lighter visits.
--   Total claim cost: $2,141.00 against $3,083.89 for the other 90% (31% lower) and $2,688.19 overall. Claim costs
--   are heavily skewed (see dq_checks.sql), so a few large claims among the other 90% could drive part of this
--   gap; the analysis plan reports medians alongside means.
--   Caveats: against all encounters the gap looks smaller because frequent visitors' own encounters pull the
--   average down. Exposure-time limitation applies (see top).
-- Notes: NOT IN is safe here because the list comes from a primary key.
-- Q?: Why is their mix cheaper? (See Follow-up questions.)

-- Average cost: top 10% frequent visitors, all patients, and patients who aren't in the top 10%
WITH top_ten_percent AS (
  SELECT p.Id AS patient
  FROM 'patients.csv' AS p
  LEFT JOIN 'encounters.csv' AS e
    ON p.Id = e.PATIENT
  GROUP BY p.Id
  ORDER BY COUNT(e.Id) DESC, p.Id
  LIMIT 116
)

SELECT COUNT(*) AS num_freq_patients_encounters,
       ROUND(AVG(BASE_ENCOUNTER_COST),2) AS avg_freq_patients_base_cost,
       ROUND(AVG(TOTAL_CLAIM_COST),2) AS avg_freq_patients_total_cost,
       (SELECT COUNT(*) FROM 'encounters.csv') AS num_all_patients_encounters,
       (SELECT ROUND(AVG(BASE_ENCOUNTER_COST),2) FROM 'encounters.csv') AS avg_all_patients_base_cost,
       (SELECT ROUND(AVG(TOTAL_CLAIM_COST),2) FROM 'encounters.csv') AS avg_all_patients_total_cost,
       (SELECT COUNT(*) FROM 'encounters.csv' WHERE PATIENT NOT IN (SELECT patient FROM top_ten_percent)) AS num_not_freq_encounters,
       (SELECT ROUND(AVG(BASE_ENCOUNTER_COST),2) FROM 'encounters.csv' WHERE PATIENT NOT IN (SELECT patient FROM top_ten_percent)) AS avg_not_freq_base_cost,
       (SELECT ROUND(AVG(TOTAL_CLAIM_COST),2) FROM 'encounters.csv' WHERE PATIENT NOT IN (SELECT patient FROM top_ten_percent)) AS avg_not_freq_total_cost
FROM 'encounters.csv'
WHERE PATIENT IN (SELECT patient FROM top_ten_percent);

-- Q3. Which conditions are linked to the most encounters, and what is the total cost of the encounters where they appear?
-- Tables: conditions, encounters | Method: join. Ranked by encounter count; base and total claim cost shown as
--   total and average cost of encounters with the condition (associated, not attributed; see Assumptions).
--   Disorders only.
-- Answer: By encounter count, dental and respiratory infections lead: gingivitis (2,990), viral sinusitis (1,159),
--   gingival disease (916), acute viral pharyngitis (725) and dental caries (719).
--   Base cost: average cost per encounter varies less than 2x across disorders ($83-146) while counts run from 1 to
--   2,990, so volume drives the totals (prices are nearly flat; see Assumptions). Averages reflect the setting
--   where a condition is recorded, not how sick the patient was (sepsis averages $87.71).
--   Total claim cost: the ranking changes. Dental disorders still lead (gingival disease $4.53M, gingivitis $4.15M,
--   dental caries $2.76M), but low-volume acute conditions rise sharply (polyp of colon: 81 encounters, $1.94M;
--   sepsis: 26 encounters averaging $47,795), and viral sinusitis drops because its claims equal base. So claim
--   cost reflects what happens at the visit, not just volume.
--   Caveats: chronic conditions (hypertension 234, ischemic heart disease 186) are undercounted because they're
--   recorded once, at diagnosis. The largest claim ($234,387) is one encounter recorded against three conditions,
--   which shows why condition totals overlap. Dental conditions are also the most common AIHW potentially
--   preventable hospitalisation.
-- Note: $146.18 is the top base price, shared by emergency and inpatient encounters (see dq_checks.sql).

SELECT c.CODE,
       c.DESCRIPTION,
       COUNT(c.ENCOUNTER) AS num_enc,
       ROUND(SUM(e.TOTAL_CLAIM_COST),2) AS total_enc_claim_with_disorder,
       ROUND(AVG(e.TOTAL_CLAIM_COST),2) AS avg_enc_claim_with_disorder,
       ROUND(SUM(e.BASE_ENCOUNTER_COST),2) AS total_enc_base_with_disorder,
       ROUND(AVG(e.BASE_ENCOUNTER_COST),2) AS avg_enc_base_with_disorder
FROM 'conditions.csv' AS c
LEFT JOIN 'encounters.csv' AS e
  ON c.ENCOUNTER = e.Id
WHERE c.DESCRIPTION LIKE '%(disorder)'
GROUP BY c.CODE, c.DESCRIPTION
ORDER BY num_enc DESC, total_enc_claim_with_disorder DESC;
-- To see the claim-cost ranking, sort by total_enc_claim_with_disorder DESC instead.

-- ===== The preventable group =====

-- Q4. Which conditions are most often ongoing (no STOP date)?
-- Tables: conditions | Method: WHERE, GROUP BY, COUNT(DISTINCT) patients
-- Answer: Ongoing disorders are led by a cardiometabolic cluster: essential hypertension (234 patients, 20.19%),
--   ischemic heart disease (186, 16.05%), metabolic syndrome (158, 13.63%), hyperlipidemia (120, 10.35%), and
--   type 2 diabetes with its kidney complications (diabetic kidney disorder 100, microalbuminuria 80, type 2
--   diabetes 78, CKD stages 1-4). This matches AIHW's chronic preventable conditions (diabetes complications,
--   hypertension, angina, heart failure). Anemia (381, 32.87%) and chronic sinusitis (226, 19.50%) are the other
--   large groups. Every ongoing disorder has one record per patient, consistent with recording at diagnosis.
--   Without the disorder filter, ongoing records are led by admin and social findings (medication review due 638,
--   full-time employment 600).
--   Caveat: some acute disorders have no STOP (all 26 sepsis records, acute MI 46, septic shock 9, pneumonia 8).
--   These likely ended at death or were open on the reference date, so "no STOP" isn't always chronic.
-- Q?: Do acute disorders with no STOP belong to deceased patients? (DQ09 covers this for the AIHW acute codes.)

-- Unfiltered, for comparison: admin and social findings lead
SELECT CODE, DESCRIPTION, COUNT(*) AS n
FROM 'conditions.csv'
WHERE STOP IS NULL
GROUP BY CODE, DESCRIPTION
ORDER BY n DESC;

SELECT CODE,
       DESCRIPTION,
       COUNT(DISTINCT PATIENT) AS patients,
       ROUND(COUNT(DISTINCT PATIENT) * 100.0 / (SELECT COUNT(*) FROM 'patients.csv'),2) AS percent_total
FROM 'conditions.csv'
WHERE STOP IS NULL AND DESCRIPTION LIKE '%(disorder)'
GROUP BY CODE, DESCRIPTION
ORDER BY patients DESC;

-- Q5. Which conditions most often recur for the same patient?
-- Tables: conditions | Method: CTE with GROUP BY and HAVING (clearer than a subquery in FROM here)
-- Approach: count closed episodes of each disorder per patient, keep those with more than one, then roll up by
--   condition: patients affected, share of all patients, episodes recorded and episodes per affected patient.
-- Answer: Gingivitis recurs far more than any other disorder: 682 patients (58.84%) have had more than one closed
--   episode, averaging 4.0 each, and it makes up 51.10% of recurring disorder records. Few gingivitis records are
--   ongoing (19), so recurrence is where its volume comes from. Viral sinusitis (314 patients), gingival disease
--   (190), acute viral pharyngitis (142) and dental caries (138) follow, at about 2-3 episodes each.
--   Overdose stands out: 42 patients average 3.74 episodes, suggesting a smaller at-risk group that needs targeted
--   interventions (mental health, medication management) rather than broad prevention.
--   Oral health looks like the strongest recurring prevention target; whether it drives cost is tested in Q9.
--   Caveats: the respiratory infections recur often, but most have no vaccine and fall outside the AIHW categories
--   (good hygiene may still help). Only recurrers were counted, so we can't yet say whether one overdose predicts another.
-- Q?: Of patients with one overdose, how many go on to have a second?
-- Q?: Do flu vaccinations (immunizations.csv) relate to respiratory episodes?

WITH recurring_disorders AS (
  SELECT PATIENT,
         CODE,
         DESCRIPTION,
         COUNT(DESCRIPTION) AS disorder_count
  FROM 'conditions.csv'
  WHERE STOP IS NOT NULL AND DESCRIPTION LIKE '%(disorder)'
  GROUP BY PATIENT, CODE, DESCRIPTION
  HAVING COUNT(DESCRIPTION) > 1
)
SELECT CODE,
       DESCRIPTION,
       COUNT(DISTINCT PATIENT) AS n_patients,
       ROUND(COUNT(DISTINCT PATIENT) * 100.0 / (SELECT COUNT(*) FROM 'patients.csv'), 2) AS p_patients,
       SUM(disorder_count) AS n_recorded_disorders,
       ROUND(SUM(disorder_count) * 100.0 / (SELECT SUM(disorder_count) FROM recurring_disorders), 2) AS p_recorded_disorders,
       ROUND(SUM(disorder_count) * 1.0 / COUNT(DISTINCT PATIENT), 2) AS episodes_p_patient
FROM recurring_disorders
GROUP BY CODE, DESCRIPTION
ORDER BY n_patients DESC;

-- ===== Who has them =====

-- Q6. Are frequent visitors (the top 10%) more likely than all patients to have a chronic or recurring condition?
-- Tables: patients, encounters, conditions | Method: CTE with UNION; IN and NOT IN against the top-10% CTE;
--   scalar subqueries for group sizes
-- Approach: build one list of patients with at least one chronic or recurring disorder (UNION of the two
--   definitions, duplicates removed), then compare the share of the top 10%, the other 90% and all patients who
--   appear on it. A yes/no per patient is used rather than episode counts, which exposure time would inflate.
-- Answer: Almost every frequent visitor has a chronic or recurring disorder: 99.14% (115 of 116), against 88.30%
--   of the other 90% (921 of 1,043) and 89.39% of all patients (1,036 of 1,159). The groups reconcile
--   (115 + 921 = 1,036). The 11-point gap fits the idea that these conditions build up with age and longer
--   records, but that needs validating with age (age bands are part of the analysis plan).
--   Caveat: the definition is broad. Gingivitis recurrence alone qualifies 59% of patients (Q5), and any open
--   disorder counts as chronic, including some that aren't preventable in the AIHW sense (e.g. scoliosis,
--   Alzheimer's disease). With nearly everyone qualifying, "at least one" separates groups poorly; mapping to
--   the AIHW categories (the analysis plan) or counting distinct conditions per patient should separate them better.
--   So what: if these conditions build up over a lifetime, prevention may need to start early.
-- Q?: Distinct chronic and recurring conditions per patient, top 10% against the rest.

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
)

SELECT (SELECT COUNT(*) FROM top_ten_percent) AS n_top_ten,
       COUNT(DISTINCT PATIENT) AS top_chronic_or_recurring,
       ROUND(COUNT(DISTINCT PATIENT) * 100.0 / (SELECT COUNT(*) FROM top_ten_percent),2) AS top_cr_percent
  FROM chronic_recurring_list
 WHERE PATIENT IN (SELECT patient FROM top_ten_percent);

SELECT (SELECT COUNT(*) FROM 'patients.csv' WHERE Id NOT IN (SELECT patient FROM top_ten_percent)) AS n_rest,
       COUNT(DISTINCT PATIENT) AS rest_chronic_or_recurring,
       ROUND(COUNT(DISTINCT PATIENT) * 100.0 / (SELECT COUNT(*) FROM 'patients.csv' WHERE Id NOT IN (SELECT patient FROM top_ten_percent)),2) AS rest_cr_percent
  FROM chronic_recurring_list
 WHERE PATIENT NOT IN (SELECT patient FROM top_ten_percent);

SELECT (SELECT COUNT(*) FROM 'patients.csv') AS n_all,
       COUNT(DISTINCT PATIENT) AS all_chronic_or_recurring,
       ROUND(COUNT(DISTINCT PATIENT) * 100.0 / (SELECT COUNT(*) FROM 'patients.csv'),2) AS all_cr_percent
  FROM chronic_recurring_list;

-- Q7. How many patients have at least one chronic or recurring condition, by gender and county?
-- Tables: patients, conditions | Method: CTE with UNION; LEFT JOIN from patients (base) to the list;
--   CTE for the overall rate; expected against actual counts
-- Approach: keep every patient, flag those on the chronic or recurring list, then compare each group's rate with
--   the overall rate, as patients (actual minus expected) as well as percentages.
-- Answer: Gender makes no difference: 89.33% of women (519 of 581) and 89.45% of men (517 of 578) have a chronic
--   or recurring disorder, so on this definition prevention doesn't need a gender-based approach.
--   County: every county is within about 7 patients of what the overall rate (89.39%) predicts, so the spread
--   follows the population, which reflects how widespread these conditions are on this definition. Norfolk has
--   the largest gap (79 against 85.81 expected); counties with one patient (Dukes, Nantucket) can't be read.
--   Barnstable is only about 3 patients above expected, so chronic or recurring conditions don't explain its
--   double share of frequent visitors (Q1); age or administrative visits may.
--   Caveat: the definition is broad (see Q6), so real differences between groups may be hidden.
-- Q?: Is Norfolk's lower rate still there after regrouping (AIHW categories, age)?
-- Q?: Does age or visit type explain Barnstable's frequent visitors? (Age bands; Q10 encounter class;
--   see Follow-up questions.)

-- By county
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
overall AS (
    SELECT (SELECT COUNT(*) FROM chronic_recurring_list) * 1.0
           / (SELECT COUNT(*) FROM 'patients.csv') AS rate
)
SELECT p.COUNTY,
       COUNT(*) AS n_patients,
       COUNT(DISTINCT cr.PATIENT) AS cr_patients,
       ROUND(COUNT(DISTINCT cr.PATIENT) * 100.0 / COUNT(*), 2) AS percent_with_cr,
       ROUND(COUNT(*) * (SELECT rate FROM overall), 2) AS exp_cr_patients,
       ROUND(COUNT(DISTINCT cr.PATIENT) - COUNT(*) * (SELECT rate FROM overall), 2) AS gap_patients
FROM 'patients.csv' AS p
LEFT JOIN chronic_recurring_list AS cr
  ON cr.PATIENT = p.Id
GROUP BY p.COUNTY
ORDER BY gap_patients;

-- By gender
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
)
SELECT p.GENDER,
       COUNT(*) AS n_patients,
       COUNT(DISTINCT cr.PATIENT) AS cr_patients,
       ROUND(COUNT(DISTINCT cr.PATIENT) * 100.0 / COUNT(*), 2) AS percent_with_cr
FROM 'patients.csv' AS p
LEFT JOIN chronic_recurring_list AS cr
  ON cr.PATIENT = p.Id
GROUP BY p.GENDER;

-- Q8. How do patients with neither a chronic nor a recurring condition compare, by gender and county?
-- Tables: patients, conditions | Method: correlated NOT EXISTS inside SUM(CASE ...), patients as the base table
-- Approach: keep every patient so COUNT(*) gives each group's total, and count only those the NOT EXISTS search
--   comes back empty for (not on the chronic or recurring list).
-- Answer: 123 patients (10.61%) have neither a chronic nor a recurring disorder. This mirrors Q7 and reconciles
--   with it in every county (e.g. Norfolk 96 - 17 = 79). Norfolk has the highest share without (17.71%) and
--   Barnstable among the lowest (5.80%), the same pattern as Q7 and within a few patients of expected. Gender is
--   even (62 women, 10.67%; 61 men, 10.55%). Mainly a reconciliation of Q7 rather than a new finding.
-- Notes: a LEFT JOIN + IS NULL anti-join gives the same result; NOT EXISTS reads closer to the question ("no matching row").
-- Q?: Who are the 123? Possibly younger patients with shorter records (exposure time); test with age.

-- By county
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
)
SELECT p.COUNTY,
       COUNT(*) AS n_patients,
       SUM(CASE WHEN NOT EXISTS (SELECT 1
                                 FROM chronic_recurring_list AS cr
                                 WHERE cr.PATIENT = p.Id)
                THEN 1 ELSE 0 END) AS no_cr_patients,
       ROUND(SUM(CASE WHEN NOT EXISTS (SELECT 1
                                       FROM chronic_recurring_list AS cr
                                       WHERE cr.PATIENT = p.Id)
                      THEN 1 ELSE 0 END) * 100.0 / COUNT(*), 2) AS percent_no_cr
FROM 'patients.csv' AS p
GROUP BY p.COUNTY
ORDER BY n_patients DESC;

-- By gender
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
)
SELECT p.GENDER,
       COUNT(*) AS n_patients,
       SUM(CASE WHEN NOT EXISTS (SELECT 1
                                 FROM chronic_recurring_list AS cr
                                 WHERE cr.PATIENT = p.Id)
                THEN 1 ELSE 0 END) AS no_cr_patients,
       ROUND(SUM(CASE WHEN NOT EXISTS (SELECT 1
                                       FROM chronic_recurring_list AS cr
                                       WHERE cr.PATIENT = p.Id)
                      THEN 1 ELSE 0 END) * 100.0 / COUNT(*), 2) AS percent_no_cr
FROM 'patients.csv' AS p
GROUP BY p.GENDER;

-- ===== What it costs =====

-- Q9. What is the total and average cost of all encounters for patients with a chronic or recurring condition?
-- Tables: encounters, conditions | Method: IN / NOT IN subqueries on PATIENT (counts each encounter once)
-- Note: works at patient level because conditions are recorded once, at diagnosis (see Assumptions).
--   Includes visits before diagnosis; the analysis plan's lookback and window handle timing.
--   Shows both BASE_ENCOUNTER_COST and TOTAL_CLAIM_COST.
--   NOT IN is safe here: profiling showed conditions.PATIENT is never NULL.
-- Answer:
-- Chronic-or-recurring (CR) patients are 89.39% of patients (1,036 of 1,159, Q6).
--   They account for 95.98% of encounters (64,612 of 67,321) and 95.35% of claim cost ($172.55M of $180.97M).
--   Base cost share is almost identical (95.38%, $7.23M of $7.58M).
-- Per encounter, the 123 patients with neither cost more.
--   Claim: $3,107.05 vs $2,670.63 for CR (about 16% higher).
--   Base: $129.22 vs $111.90 (about 15% higher).
-- Per patient, the trend reverses. CR patients cost $166,558.71 each in claims vs $68,430.98 (about 2.4x).
--   Base shows the same: $6,978.75 vs $2,845.98 (about 2.5x).
-- Volume drives the reversal. CR patients average about 62.4 encounters each vs about 22.0 (about 2.8x).
--   More visits outweigh a lower cost per visit. This confirms the volume pattern from Q2 and Q3.
-- Why neither costs more per encounter is open. Hypothesis: patients who need care less often
--   may need a more expensive intervention when they do.
--   The group is small (123 patients, 2,709 encounters) and claim cost is skewed,
--   so a few large claims could lift the mean. Check encounter class mix and medians first.
-- So what: the cost sits in how often CR patients visit, not in what each visit costs.
--   Reducing visit frequency is the prevention lever. Fits Q6: prevention may need to start early,
--   before visits accumulate over a lifetime.
-- Caveats: associated, not attributed. Lifetime totals, so longer records inflate CR figures
--   (exposure time, see Limitations). A fair comparison adjusts for age and record length
--   (cost per person-year, as in the analysis plan).
-- Reconciles: 64,612 + 2,709 = 67,321 encounters; $172,554,822.03 + $8,417,011.13 = $180,971,833.16.
-- Refactor: one CASE + GROUP BY (3 rows x 7 columns) would replace the 21 scalar subquery columns.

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
)

SELECT COUNT(*) AS num_cr_patients_encounters,
       ROUND(AVG(BASE_ENCOUNTER_COST), 2) AS avg_cr_patients_base_cost,
       ROUND(AVG(TOTAL_CLAIM_COST), 2) AS avg_cr_patients_total_cost,
       ROUND(SUM(BASE_ENCOUNTER_COST), 2) AS sum_cr_patients_base_cost,
       ROUND(SUM(TOTAL_CLAIM_COST), 2) AS sum_cr_patients_total_cost,
       ROUND(SUM(BASE_ENCOUNTER_COST) / COUNT(DISTINCT PATIENT), 2) AS cr_per_patients_base_cost,
       ROUND(SUM(TOTAL_CLAIM_COST) / COUNT(DISTINCT PATIENT), 2) AS cr_per_patients_total_cost,
       (SELECT COUNT(*) FROM 'encounters.csv') AS num_all_patients_encounters,
       (SELECT ROUND(AVG(BASE_ENCOUNTER_COST), 2) FROM 'encounters.csv') AS avg_all_patients_base_cost,
       (SELECT ROUND(AVG(TOTAL_CLAIM_COST), 2) FROM 'encounters.csv') AS avg_all_patients_total_cost,
       (SELECT ROUND(SUM(BASE_ENCOUNTER_COST), 2) FROM 'encounters.csv') AS sum_all_patients_base_cost,
       (SELECT ROUND(SUM(TOTAL_CLAIM_COST), 2) FROM 'encounters.csv') AS sum_all_patients_total_cost,
       (SELECT ROUND(SUM(BASE_ENCOUNTER_COST) / COUNT(DISTINCT PATIENT), 2) FROM 'encounters.csv') AS all_per_patients_base_cost,
       (SELECT ROUND(SUM(TOTAL_CLAIM_COST) / COUNT(DISTINCT PATIENT), 2) FROM 'encounters.csv') AS all_per_patients_total_cost,
       (SELECT COUNT(*) FROM 'encounters.csv' WHERE PATIENT NOT IN (SELECT PATIENT FROM chronic_recurring_list)) AS num_not_cr_encounters,
       (SELECT ROUND(AVG(BASE_ENCOUNTER_COST), 2) FROM 'encounters.csv' WHERE PATIENT NOT IN (SELECT PATIENT FROM chronic_recurring_list)) AS avg_not_cr_base_cost,
       (SELECT ROUND(AVG(TOTAL_CLAIM_COST), 2) FROM 'encounters.csv' WHERE PATIENT NOT IN (SELECT PATIENT FROM chronic_recurring_list)) AS avg_not_cr_total_cost,
       (SELECT ROUND(SUM(BASE_ENCOUNTER_COST), 2) FROM 'encounters.csv' WHERE PATIENT NOT IN (SELECT PATIENT FROM chronic_recurring_list)) AS sum_not_cr_base_cost,
       (SELECT ROUND(SUM(TOTAL_CLAIM_COST), 2) FROM 'encounters.csv' WHERE PATIENT NOT IN (SELECT PATIENT FROM chronic_recurring_list)) AS sum_not_cr_total_cost,
       (SELECT ROUND(SUM(BASE_ENCOUNTER_COST) / COUNT(DISTINCT PATIENT), 2) FROM 'encounters.csv' WHERE PATIENT NOT IN (SELECT PATIENT FROM chronic_recurring_list)) AS not_cr_pp_base_cost,
       (SELECT ROUND(SUM(TOTAL_CLAIM_COST) / COUNT(DISTINCT PATIENT), 2) FROM 'encounters.csv' WHERE PATIENT NOT IN (SELECT PATIENT FROM chronic_recurring_list)) AS not_cr_pp_total_cost
FROM 'encounters.csv'
WHERE PATIENT IN (SELECT PATIENT FROM chronic_recurring_list);

-- Q10. Which encounters have no condition recorded, and what do they cost by encounter class?
-- Tables: encounters, conditions | Method: LEFT JOIN + IS NULL anti-join (the LEFT JOIN changes the answer)
--   Shows both BASE_ENCOUNTER_COST and TOTAL_CLAIM_COST.
-- Answer:
-- 41,489 of 67,321 encounters (61.6%) have no condition recorded. Reconciles: 67,321 - 25,832 = 41,489.
--   They carry $118.00M of $180.97M claim cost (65.2%) and $4.52M of $7.58M base cost (59.6%).
-- Why LEFT JOIN: keeps every encounter; WHERE c.ENCOUNTER IS NULL keeps those with no match.
--   An INNER JOIN returns 0 rows here, hiding 41,489 encounters and $118.00M of claim cost.
-- Volume: ambulatory dominates (30,779 encounters, $81.60M claim). The top row is "Encounter for problem"
--   (16,128), then check-ups (4,720), prenatal visits (2,476) and other routine or follow-up visits.
-- Cost per encounter: inpatient ($29,444.02), SNF ($16,456.58) and hospice ($10,664.83) cost most.
--   Hypothesis: longer facility stays drive this. Untested; see the duration Q? below.
-- Base cost per encounter barely moves by class ($100.14 to $142.58). Claim ranges from $614.65 to $29,444.02.
--   Base cost can't see this difference, so total claim cost is the better measure (used in the analysis plan).
-- With vs without a condition (subtraction from Q9 totals):
--   with: $62,973,887.64 over 25,832 encounters = $2,437.82 per encounter.
--   without: $117,997,945.52 over 41,489 encounters = $2,844.08 per encounter (about 17% higher).
-- "No condition recorded" does not mean "unrelated to a condition". Conditions are recorded once,
--   at diagnosis, so follow-ups and ongoing care for an existing condition can appear here.
-- Open: what the 16,128 "Encounter for problem" visits are for. Two readings: ongoing care for a condition
--   diagnosed earlier, or a visit where nothing was found. Test with REASONDESCRIPTION (filled ~65%).
-- So what: most cost sits outside the condition link. Joining on conditions.ENCOUNTER (as in Q3) likely
--   undercounts what conditions cost. Linking by patient (Q9) or by REASONCODE gives a fuller picture.
-- Q?: Rate of inpatient, SNF, hospice and emergency encounters for CR vs neither, per year of record.
-- Q?: Duration (STOP - START) by class, to test whether longer stays drive cost.
-- Q?: REASONDESCRIPTION for no-condition "Encounter for problem" visits.
-- DQ: a disorder used as an encounter code (PTSD, 5 rows); "Death Certification" has no SNOMED tag.

-- Encounters by ENCOUNTERCLASS, CODE and DESCRIPTION
SELECT e.ENCOUNTERCLASS, e.CODE, e.DESCRIPTION, COUNT(e.*) AS n_encounters
FROM 'encounters.csv' AS e
LEFT JOIN 'conditions.csv' as c ON e.Id = c.ENCOUNTER
WHERE c.ENCOUNTER IS NULL
GROUP BY e.ENCOUNTERCLASS, e.CODE, e.DESCRIPTION
ORDER BY n_encounters DESC;

-- Costs by ENCOUNTERCLASS
SELECT e.ENCOUNTERCLASS, 
       COUNT(e.*) AS n_encounters,
       ROUND(SUM(e.BASE_ENCOUNTER_COST),2) AS class_base_total, 
       ROUND(SUM(e.TOTAL_CLAIM_COST),2) AS class_claim_total,
       ROUND(SUM(e.BASE_ENCOUNTER_COST) / COUNT(e.*),2) AS class_base_per_enc, 
       ROUND(SUM(e.TOTAL_CLAIM_COST) / COUNT(e.*),2) AS class_claim_per_enc
FROM 'encounters.csv' AS e
LEFT JOIN 'conditions.csv' as c ON e.Id = c.ENCOUNTER
WHERE c.ENCOUNTER IS NULL
GROUP BY e.ENCOUNTERCLASS
ORDER BY class_claim_per_enc DESC;

-- ===== Follow-up questions =====
-- Which encounter classes make up frequent visitors' visits, compared with all encounters? (Q2)
-- Encounters per patient by county (Q7, Barnstable)
-- How many patients have both a chronic and a recurring condition? (Q6)
-- Can REASONCODE attribute encounter cost to a condition? (Q10; filled for ~65% of encounters)
-- Do patients whose encounters record no condition go on to develop conditions later? (Q10)
-- Superseded by ANALYSIS_PLAN.md: re-ranking by encounters per year of record; the AIHW mapping
--   (done in 02_analysis.sql, Q1a).