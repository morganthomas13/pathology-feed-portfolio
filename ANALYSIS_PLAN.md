# Analysis plan: preventable cost in a synthetic population

Synthea data: 1,159 patients, seed 42, reference date 8 Nov 2026. Plan set 29 Nov 2026, before any outcome queries.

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
| Preventable cohort | Eligible patients with at least one preventable condition active at the index date (START before it; STOP NULL or on/after it) or starting in the lookback |
| Not-preventable cohort | All other eligible patients |
| All patients | Both cohorts |
| Encounter types | ENCOUNTERCLASS as recorded. Where a split leaves a cell with fewer than 20 events, classes are combined into the setting groups below (logged) |
| Outcome | TOTAL_CLAIM_COST of encounters starting in the window |
| Demographics | Gender, county, age band at the index date (0–17, 18–44, 45–64, 65+) |

**Encounter setting groups** (used only where a class is too sparse; named by care setting to avoid confusion with AIHW "acute conditions"):

| Group | Classes |
|---|---|
| Acute care | emergency, urgentcare, inpatient |
| Residential and end-of-life | snf, hospice, home |
| Routine | ambulatory, wellness, outpatient, virtual |

**Cohort size rule (set before outcomes):** if either cohort is under about 10% of eligible patients, revisit the definition before looking at cost.

## Measures
- Person-years (PY) per cohort.
- Frequency (encounters per PY), price (cost per encounter) and cost per PY. Cohort rates are totals divided by total PY.
- Cost per PY = encounters per PY × cost per encounter, so the gap between cohorts splits into frequency and price.
- Savings potential = (cost per PY, preventable − not preventable) × preventable PY, within each subgroup.

## Statistics
- Median and IQR (`QUANTILE_CONT` 0.25 and 0.75) of per-patient rates: the typical patient. Cost is right-skewed.
- Mean and totals: budget and savings (total = mean × n).
- Main comparisons stated as ratios between cohorts.
- **Small cells:** rates from cells with fewer than 20 events are flagged as unstable. The NCHS does not publish rates below 20 observations; relative standard error = 1/√events, about 22% at 20 (NY State Department of Health, "Rates Based on Small Numbers"). Sparse cells are grouped rather than reported alone.
- No significance tests in SQL; parked for Python.

## Decisions and why
- **3-year window:** some encounter classes are rare (evidence below), so 12 months gives unstable rates once split by cohort and age band.
- **Person-time, not full enrolment:** keeps deaths (end-of-life cost) and new births.
- **Start at first encounter, not BIRTHDATE:** 26.3% of patients (305) have their first encounter ~18.1 years after birth; only 9.6% (111) are recorded from birth. A generator artifact.
- **Fixed 3-year lookback (primary):** patients differ widely in how much history they have, and fixed-duration lookbacks are recommended when baseline time differs between groups (Pharmacoepidemiol Drug Saf 2019;28(5):665–670). All-available history is the sensitivity check.
- **Index-date cohorts, not lifetime history:** lifetime chronic-or-recurring covered 89% of patients in week 1, too broad to compare.
- **Description-based AIHW mapping:** the AIHW defines these conditions with ICD-10-AM codes; there is no ready SNOMED crosswalk.

**Evidence for the window: encounters by class, 8 Nov 2023 – 8 Nov 2026**

```sql
SELECT ENCOUNTERCLASS, COUNT(*) AS n_encounters
FROM 'encounters.csv'
WHERE START >= TIMESTAMP '2023-11-08' AND START < TIMESTAMP '2026-11-09'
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
- Time before a patient's first in-window encounter isn't counted if they were registered earlier, so their rate may be overstated.
- **False negatives:** preventable conditions not recorded in the lookback, and new onsets during the window, sit in the not-preventable cohort.
- **Associated, not attributed:** costs are compared between cohorts, not linked to the condition behind each encounter (REASONCODE is filled for ~65%).
- Savings assume the not-preventable cohort is a fair comparison; comparisons are made within age bands to reduce age differences.
- Synthetic data; costs are nominal.

## Questions
| Q | Part | Question | Techniques |
|---|---|---|---|
| 1 | a | List condition descriptions and build the AIHW mapping | `ILIKE`, CASE |
| 1 | b | Person-time per eligible patient | Date calculation, COALESCE |
| 1 | c | Cohort flags at the index date | CTE, EXISTS |
| 1 | d | Cohort sizes (size rule) and demographics | CASE age bands, GROUP BY |
| 2 | a | Cost per PY by cohort: median, IQR, mean | CASE + GROUP BY + ROLLUP, MEDIAN, QUANTILE_CONT |
| 2 | b | Split the cohort gap into frequency and price | Derived columns |
| 3 | a | Frequency, price and cost per PY by encounter class and cohort | Deliberate INNER JOIN, three-table join |
| 3 | b | Which classes explain the gap | GROUP BY, ratios |
| 4 | a | Cost and excess by AIHW category | Reuses the mapping |
| 4 | b | Savings potential by age band × gender | Excess cost × PY |
| 4 | c | Savings potential by county | Excess cost × PY |

## Parked
- Sensitivity check with an all-available lookback.
- Formal SNOMED → ICD-10 mapping.
- Inferential tests (Python).
- Frequent visitors excluding wellness visits.
- Condition grouping for sparse AIHW categories: check at Q4a.