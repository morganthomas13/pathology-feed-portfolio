# Pathology Results Feed: Portfolio Project

A simulated hospital pathology results feed, built end to end on synthetic patient data.
It shows the core work of a clinical systems or data analyst: querying, checking data
quality, reporting, moving results between systems, and validating the result.

**All data is synthetic, generated with [Synthea](https://github.com/synthetichealth/synthea). No real patient data is used.**

## What this project covers
- **SQL:** analysis and data-quality checks on patient, encounter and lab data
- **Power BI:** a results and data-quality dashboard, reconciled to SQL
- **HL7 v2:** lab results (ORU^R01) routed through an interface engine into PostgreSQL
- **FHIR R4:** Patient, Observation and DiagnosticReport resources
- **Validation:** requirements, risk assessment, test scripts and traceability

## Status
| Phase | Focus | Status |
|---|---|---|
| 1 | SQL and data quality | In progress |
| 2 | Power BI | Not started |
| 3 | HL7 v2 and FHIR | Not started |
| 4 | Validation pack | Not started |

## SQL analysis: what drives encounter cost?

**The question.** A population health manager wants to know which chronic or recurring conditions,
and which patient groups, drive the most encounters and cost, so they can decide where prevention
could reduce it.

**Approach.**
- Profiled all four tables (patients, encounters, conditions, observations).
- Built a 10-check data-quality pack (results below).
- Explored the question in 10 queries ([`01_exploration.sql`](sql/01_exploration.sql)).
- Wrote an analysis plan with fixed cohorts to answer it properly ([`ANALYSIS_PLAN.md`](ANALYSIS_PLAN.md)).

**Exploratory finding.** Patients with a chronic or recurring condition are 89% of patients but 95% of
claim cost. They cost about 2.4 times as much per patient, yet less per visit. The difference is
volume: they average about 2.8 times as many encounters.

**Context.** 62% of encounters have no condition recorded. That doesn't mean they're unrelated to
one. Conditions are recorded once, at diagnosis, so follow-up care isn't linked to them, and visit
reasons are only filled for about 65% of encounters.

**What the exploration showed, and how the plan fixes it.**
- Lifetime counts favour older and deceased patients, who have had longer to build up visits.
  The plan measures cost per person-year in a fixed 3-year window.
- "Chronic or recurring" covered 89% of patients, too broad to separate groups. The plan uses a
  cohort mapped to the AIHW potentially preventable hospitalisation categories (31 SNOMED codes),
  classified on a 3-year lookback before the window.

## Data-quality checks
Ten checks on the Synthea tables, in [`sql/dq_checks.sql`](sql/dq_checks.sql). Each query returns only
the failing rows, so zero rows is a pass.

- **Severity:** *error* means a rule that must hold; *warning* means unusual records to review, not
  necessarily wrong.
- **Likely cause** (a hypothesis until investigated): *error* (breaks a guaranteed rule),
  *inconsistency* (allowed but likely unintended), or *documented feature* (by design in Synthea).

| Check | Rule | Rows failing | Severity | Likely cause |
|---|---|---|---|---|
| DQ01 | Every encounter's patient exists | 0 | Error | Pass |
| DQ02 | Patient and encounter IDs are unique | 0 | Error | Pass |
| DQ03 | No observation is repeated in full | 262 extra copies | Warning | Unresolved: results recorded twice (error), or repeat tests sharing a timestamp |
| DQ04 | No observation is dated before the patient's birth | 0 | Error | Pass |
| DQ05 | Numeric results have units | 15 | Warning | Documented feature: Risser sign and posture are unitless scales (10); inconsistency: Cobb angle has no units on any row (5) |
| DQ06 | Numeric results fall in a physiologically possible range | 34 | Error | Error: negative LDL, likely calculated (5); inconsistency: implausible blood creatinine for 15 patients, likely a generator artifact (29) |
| DQ07 | Every disorder given as an encounter's reason is also recorded as a condition | 21 | Warning | Documented feature: sudden cardiac death appears as a visit reason but is stored as the patient's death date, not as a condition; inconsistency: visits give "major depression, single episode" as the reason, but conditions record depression under a different code |
| DQ08 | Each SSN belongs to one patient | 2 | Error | Inconsistency: a random collision in generated SSNs (two different people) |
| DQ09 | Acute episodes don't last longer than clinically plausible | 8 | Warning | Plausible long episodes for review: otitis media (6), gingivitis (1); inconsistency: a UTI episode open for about 78 years (1) |
| DQ10 | STOP is on or after START (conditions, encounters) | 0 | Error | Pass |

Checks specific to the analysis design (closure of long-term conditions, encounters after death or before
birth, date calendars, completeness of grouping columns) are prerequisite checks in
[`sql/02_analysis.sql`](sql/02_analysis.sql).

## Data
Raw CSVs aren't committed. To regenerate them:
`java -jar synthea-with-dependencies.jar -p 1000 -s 42 -cs 42 -r 20261108 --exporter.csv.export true --exporter.fhir.export false`