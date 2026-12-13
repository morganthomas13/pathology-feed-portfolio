# Analysis plan: preventable cost in a synthetic population

Synthea data: 1,159 patients, seed 42, reference date 8 Nov 2026. Plan set 29 Nov 2026 and revised 13 Dec 2026 (cohort rules, measures, outcome end and date calendar), both before any outcome queries.

## Question
How can healthcare cost be reduced, and which costs are potentially preventable? Which patient groups would benefit most from prevention?

## Design
Fixed cohorts, compared on one variable at a time. Cohorts are assigned at the index date; outcomes are measured only in the follow-up window.

| Element | Definition |
|---|---|
| Index date | 8 Nov 2023 |
| Lookback | 3 years before the index date (8 Nov 2020 – 8 Nov 2023). Used only to classify patients |
| Window | 8 Nov 2023 – 8 Nov 2026 (3 years) |
| Person-time | From the later of the index date and the first encounter, to the earlier of DEATHDATE and 8 Nov 2026, in years (days / 365.25). Patients with no time in the window are excluded |
| Condition | SNOMED disorder: `DESCRIPTION LIKE '%(disorder)'` (general use) |
| Preventable condition | Any condition description, whatever its SNOMED tag, mapped by CASE to an AIHW potentially preventable hospitalisation category: vaccine-preventable, acute or chronic. Found by keyword search (`ILIKE`) across all descriptions, then reviewed by hand. Judgement calls logged in Q1a |
| Preventable cohort | Eligible patients with at least one preventable condition meeting its rule: codes that resolve by START in the lookback (candidate rules A–C, chosen at Q1d); long-term codes active at any point in the lookback; asthma at age 4+ at the index date. See Decisions |
| Not-preventable cohort | All other eligible patients |
| All patients | Both cohorts |
| Encounter types | ENCOUNTERCLASS as recorded. Where a split leaves a cell with fewer than 20 events, classes are combined into the setting groups below (logged) |
| Outcome | TOTAL_CLAIM_COST of encounters starting in the window and on or before the patient's DEATHDATE (Melbourne calendar; the same day counts) |
| Demographics | Gender, county, age band at the index date (0–17, 18–44, 45–64, 65+; patients born after it are in 0–17) |

**Encounter setting groups** (used only where a class is too sparse; named by care setting to avoid confusion with AIHW "acute conditions"):

| Group | Classes |
|---|---|
| Acute care | emergency, urgentcare, inpatient |
| Residential and end-of-life | snf, hospice, home |
| Routine | ambulatory, wellness, outpatient, virtual |

**Cohort size rule (set before outcomes):** if either cohort is under about 10% of eligible patients, revisit the definition before looking at cost (an assumption; no published threshold used).

## Measures
- Person-years (PY) per cohort.
- Frequency (encounters per PY), price (cost per encounter) and cost per PY. Cohort rates are pooled: totals divided by total PY.
- Cost per PY = encounters per PY × cost per encounter, so the gap between cohorts splits into frequency and price.
- Savings potential = (cost per PY, preventable − not preventable) × preventable PY, within each subgroup. This is an upper bound on what prevention could save: it assumes the whole gap is preventable (see Assumptions).

## Statistics
- Median and IQR (`QUANTILE_CONT` 0.25 and 0.75) of per-patient rates, for patients with at least 0.25 PY: the typical patient. Cost is right-skewed. Excluded patients are reported (see Decisions).
- Pooled rates and totals: budget and savings (total = pooled rate × PY).
- Main comparisons stated as ratios between cohorts.
- **Small cells:** rates from cells with fewer than 20 events are flagged as unstable. The NCHS does not publish rates below 20 observations; relative standard error = 1/√events, about 22% at 20 (NY State Department of Health, "Rates Based on Small Numbers"). Sparse cells are grouped rather than reported alone.
- No significance tests in SQL; parked for Python.

## Decisions and why
- **3-year window:** some encounter classes are rare (evidence below), so 12 months gives unstable rates once split by cohort and age band.
- **Person-time, not full enrolment:** keeps deaths (end-of-life cost) and new births.
- **Start at first encounter, not BIRTHDATE:** 26.3% of patients (305) have their first encounter ~18.1 years after birth; only 9.6% (111) are recorded from birth. Likely a generator artifact.
- **Fixed 3-year lookback (primary):** patients differ widely in how much history they have, and fixed-duration lookbacks are recommended when baseline time differs between groups (Pharmacoepidemiol Drug Saf 2019;28(5):665–670). All-available history is the sensitivity check.
- **Index-date cohorts, not lifetime history:** lifetime chronic-or-recurring covered 89% of patients in the first exploration (`01_exploration.sql`), too broad to compare.
- **Description-based AIHW mapping:** the AIHW defines these conditions with ICD-10-AM codes. A formal SNOMED CT to ICD-10 map wasn't used (parked); each mapped code was checked by hand against the ICD-10-AM code groups.
- **Evidence principle:** each decision cites a source or standard practice where one exists, or is labelled as an assumption.
- **Cohorts fixed at the index date and analysed as assigned:** the cohort is set before any outcome, as in a prospective cohort or a trial analysed as randomised. The cost is crossover (see Assumptions); it biases the gap downwards and is measured, not ignored.
- **Cohort rule by clinical course, not AIHW category:** the AIHW category describes the type of hospitalisation, not how long a condition lasts. Evidence: DQ09 (`dq_checks.sql`) found loss of teeth, seizure disorder, epilepsy and recurrent UTI never close in this dataset, while dental and ENT infections close within days to months.
  - *Codes that resolve* qualify by START in the lookback; STOP is ignored (it's unreliable for these codes: right-censoring and long tails).
  - *Long-term codes* (including chronic hepatitis B and all chronic codes) qualify if **active at any point in the lookback**: START on or before the index date, and STOP NULL or on or after the lookback start (8 Nov 2020). Evidence (closure check, `02_analysis.sql`): of 21 long-term codes, only childhood asthma ever closes (13 of 30 episodes), always at age 19–20, and 10 of those 13 patients have an adult asthma record starting 19–363 days later: a coding transition, likely a generator rule, not remission. Two patients are affected by the choice: one coding gap across the index date (kept in, correctly) and one possible remission (kept in; recent history treated as risk, an assumption).
  - *Asthma:* aged 4 or over at the index date (AIHW age rule).
- **Three candidate rules for codes that resolve, fixed before any cost query:** (A) any episode in the lookback; (B) recurrence: two or more episodes of the same code in the lookback, with thresholds refined from clinical definitions if needed; (C) an episode recorded at an inpatient encounter, with an inpatient-or-emergency variant (class groupings follow the OHDSI ETL-Synthea visit mapping; settings as in FHIR Encounter.class). Chosen at Q1d by cohort size (the size rule) and code mix only. Assumptions and limitations are stated for whichever rule is chosen. Why: a single routine dental visit may not mark a preventable problem, and AIHW counts hospitalisations, not any episode (AIHW; sources in `02_analysis.sql` Q1a).
- **Lookback requirement (open):** patients whose first encounter is after the lookback start (newborns and newcomers) have no or partial lookback, so they default to the not-preventable cohort. Count them with the eligibility check, then choose: keep and state the assumption, require a full lookback (a baseline period; source to confirm), or keep with a sensitivity run excluding them.
- **Two measures for rates:** pooled cohort rates (total ÷ total PY, everyone included) are primary. Per-patient medians are secondary, restricted to at least 0.25 PY (an assumption), with the excluded patients reported (count, deaths and births, their pooled rate). Why: very short person-time makes per-patient rates unstable, but excluding short follow-up is only valid if it's unrelated to outcome (Lanes, ISPOR 17th Annual International Meeting), and here it often isn't (deaths).
- **Outcome stops at DEATHDATE:** encounters count if they start in the window and on or before the patient's DEATHDATE (the same day counts), so cost and person-time cover the same period. Evidence (prerequisite checks, `02_analysis.sql`): every encounter after death is a Death Certification (wellness, $211.38), one per patient, 1–14 days after death; 148 in total, 10 in the window ($2,113.80, about 0.005% of window claim cost).
- **Dates compared on the Melbourne calendar:** encounter START is a timestamp stored in UTC; BIRTHDATE and DEATHDATE are plain dates on the Melbourne calendar (the data was generated on a machine set to Melbourne time). Evidence (prerequisite checks, `02_analysis.sql`): 55 well child encounters looked 1 day before birth on the UTC calendar, all at 13:00–23:00 UTC; on the Melbourne calendar there are none. Rule: convert a timestamp before comparing it with a plain date, `(START AT TIME ZONE 'Australia/Melbourne')::DATE`. Plain DATE columns are compared directly.

**Evidence for the window: encounters by class, 8 Nov 2023 – 8 Nov 2026**

```sql
SELECT ENCOUNTERCLASS, COUNT(*) AS n_encounters
FROM 'encounters.csv'
WHERE (START AT TIME ZONE 'Australia/Melbourne')::DATE >= DATE '2023-11-08'
  AND (START AT TIME ZONE 'Australia/Melbourne')::DATE < DATE '2026-11-09'
GROUP BY ENCOUNTERCLASS
ORDER BY n_encounters DESC;
```

| ENCOUNTERCLASS | n_encounters |
|---|---|
| ambulatory | 8,890 |
| wellness | 2,691 |
| outpatient | 1,855 |
| urgentcare | 536 |
| emergency | 526 |
| inpatient | 129 |
| home | 110 |
| virtual | 46 |
| snf | 41 |
| hospice | 18 |
| **Total** | **14,842** |

Inpatient is 0.9% of window encounters (about 43 a year); SNF and hospice together are 59 in three years.

## Assumptions and caveats
- **Enrolment:** there is no enrolment table. `payer_transitions.csv` shows continuous yearly coverage from birth, including periods with no member ID (26.34% of rows), so it can't separate "not attending" from "not enrolled". Patients are assumed enrolled from their first encounter to death or the reference date.
- **Registration before the first recorded encounter:** person-time starts at the first recorded encounter, so any earlier registration with no encounters isn't counted; for patients whose first encounter falls in the window, the rate may be overstated.
- **False negatives and crossover:** preventable conditions not recorded in the lookback, and new onsets during the window, sit in the not-preventable cohort. This raises that cohort's cost and shrinks the gap, so the excess is understated. Measured as a sensitivity check (Q2c) (how many not-preventable patients gain a mapped condition in the window, and their share of that cohort's cost).
- **Associated, not attributed:** costs are compared between cohorts, not linked to the condition behind each encounter (REASONCODE is filled for ~65%).
- Savings assume the not-preventable cohort is a fair comparison. Overall comparisons (Q2, Q3) are crude, not age-adjusted, and stated as such; subgroup comparisons (Q4b) are made within age bands to reduce age differences.
- Synthetic data; costs are nominal.

## Questions
| Q | Part | Question | Techniques |
|---|---|---|---|
| 1 | a | List condition descriptions and build the AIHW mapping | `ILIKE`, CASE |
| 1 | b | Person-time per eligible patient | Date calculation, COALESCE |
| 1 | c | Cohort flags at the index date | CTE, EXISTS |
| 1 | d | Cohort sizes (size rule) and demographics | CASE age bands, GROUP BY |
| 2 | a | Cost per PY by cohort: pooled rate (primary); median and IQR of per-patient rates (secondary) | CASE + GROUP BY + ROLLUP, MEDIAN, QUANTILE_CONT |
| 2 | b | Split the cohort gap into frequency and price | Derived columns |
| 2 | c | Crossover sensitivity: not-preventable patients who gain a mapped condition in the window, and their share of that cohort's cost | EXISTS, date filters |
| 3 | a | Frequency, price and cost per PY by encounter class and cohort | Deliberate INNER JOIN, three-table join |
| 3 | b | Which classes explain the gap | GROUP BY, ratios |
| 4 | a | Cost and excess by AIHW category | Reuses the mapping |
| 4 | b | Savings potential by age band × gender | Excess cost × PY |
| 4 | c | Savings potential by county | Excess cost × PY |

## Prerequisite checks (in `02_analysis.sql`, before Q1b–d)
| Check | Result | Effect on the plan |
|---|---|---|
| Long-term closure | Only childhood asthma closes (13 of 30), at age 19–20, mostly followed by adult asthma | Long-term rule: active at any point in the lookback |
| Encounters after death | 148 Death Certifications, one per patient, 1–14 days after death | Outcome stops at DEATHDATE |
| Encounters and conditions before birth | None on the Melbourne calendar (55 encounters looked 1 day early on the UTC calendar) | Dates compared on the Melbourne calendar |
| Completeness of BIRTHDATE, GENDER, COUNTY | 0 missing or blank | None |
| Eligibility and short lookback | To do: zero or negative person-time; first encounter after the lookback start | Sets the lookback requirement |

## Parked
- Sensitivity check with an all-available lookback.
- Formal SNOMED → ICD-10 mapping.
- Inferential tests (Python).
- Frequent visitors excluding wellness visits.
- Condition grouping for sparse AIHW categories: check at Q4a.
- Censoring at crossover: end not-preventable person-time at a new mapped diagnosis in the window (only if the crossover check shows it matters).