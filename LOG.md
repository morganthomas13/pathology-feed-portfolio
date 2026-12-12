# Project log

## 8 Nov 2026: Week 0 setup
**Done:**
- Created this repo with a README and .gitignore. Installed Homebrew, Java and DuckDB.
- Generated synthetic data with Synthea (seed 42, clinician seed 42, reference date
  2026-11-08): 1,159 patients (1,000 alive, 159 deceased) across 18 CSVs in data/.
- Confirmed git ignores the data folder (`git check-ignore`).
**Checks:**
- Row count reconciled three ways: Synthea's run summary (1,159), `wc -l` on
  patients.csv (1,160 including the header) and `SELECT COUNT(*)` in DuckDB (1,159).
**Problems and fixes:**
- Push failed with "password authentication is not supported". Cause: an old saved
  GitHub password on my Mac. Fix: removed it and signed in again.
- Synthea wouldn't run. Cause: Java 8 installed; Synthea needs 11 or newer.
  Fix: installed Java 25.
- Homebrew wasn't installed, and the shell setup pointed at a path that didn't exist yet.
  Fix: installed Homebrew, which created that path.
- Updated macOS from 14 to 27 before installing DuckDB, which flagged
  macOS 14 as unsupported.
- Repo was created inside iCloud Drive. Moved to a fresh local copy to avoid syncing
  large data files and git conflicts.
**Decisions:**
- Data generation is seeded and date-pinned so the dataset can be reproduced exactly.
- DuckDB runs in memory against the CSVs; queries worth keeping will be saved as .sql files.
**Next:** Week 1 SQL (joins, CTEs, window functions) and git basics.

## Wed 11 Nov 2026: exploration checklist and SQLBolt
- **Did:** Turned my LSE NHS notebook into a reusable Data Exploration Checklist (pandas checks mapped to DuckDB SQL). SQLBolt lessons 1–12. Set up `sql/00_profile.sql`.
- **Confused me:** Nothing; SQLBolt was a comfortable refresher.
- **Fixed it:** n/a

## Fri 13 Nov 2026: PostgreSQL "Basic" and profiling patients
- **Did:** PostgreSQL Exercises "Basic". Profiled patients (grain, shape, column profile, duplicates, category values).
- **Confused me:** Filtering on a timestamp (reached for EXTRACT). Used ORDER BY … LIMIT 1 where MAX fitted. Needed a subquery in WHERE for the last question. Profiling took far too long because I chased every finding.
- **Fixed it:** Compare timestamps directly (`>=`); EXTRACT pulls out parts for grouping. Before writing, ask "do I want a value or a row?" and "could rows tie?" `WHERE x = (SELECT MAX(x) …)` returns all tied rows. Profiling is for recording, not chasing: note `DQ:` or `Q?:` and move on. SUMMARIZE covers missing values, types and ranges. `approx_unique` is an estimate.

## Sat 14 Nov 2026: profiling all tables and PostgreSQL "Joins and Subqueries"
- **Did:** Redid the "Basic" timestamp question unaided (Basic now clean). Finished "Joins and Subqueries". Profiled encounters, conditions and observations. Found 262 exact duplicate observations across 40 encounters. Decided data-quality checks go in `dq_checks.sql`, separate from analysis in `week1.sql`.
- **Confused me:** When to use a subquery or a join. BETWEEN on timestamps. Filtering on a CASE result. Correlated subqueries (a long-standing gap). Subquery versus CTE. 31,911 "orphan" observations.
- **Fixed it:** Join when the output needs columns from both tables. Use an `IN` subquery when only filtering; it also avoids duplicate rows. `NOT IN` fails if the list has a NULL, so use `NOT EXISTS`. Use a half-open range (`>=` start, `<` next day) for timestamps. WHERE runs before SELECT, so it can't use a SELECT alias: compute once in a CTE, or repeat the expression. Correlated subqueries need aliases on both tables. A CTE is a named derived table (a subquery in FROM). A NULL foreign key counts as an orphan in a LEFT JOIN check, so count blanks separately: all 31,911 were blank ENCOUNTERs, with 0 true orphans. A column read as BIGINT already proves its values are clean numbers.
**Open:** redo the recommender question unaided.

## Sun 15 Nov 2026: scoping the analysis, priority DQ checks and Q1
- **Did:** Redid the recommender question unaided ("Joins and Subqueries" complete). Wrote a one-sentence explanation of LEFT JOIN against INNER JOIN. Framed the overarching question (where prevention could reduce cost), with "preventable" approximated as chronic or recurring, inspired by AIHW's potentially preventable hospitalisations. Cut a 30+ question brainstorm down to 10. Wrote the priority DQ checks: CODE and DESCRIPTION are one-to-one for encounters and conditions; some CODEs sit under several classes; each ENCOUNTERCLASS and CODE pair has exactly one price. Answered Q1: frequent visitors are right-skewed, and Barnstable has about twice its share of them.
- **Confused me:** Correlated subqueries are still a bit fuzzy, because I find them hard to picture. Getting from a brainstorm to key questions. The interpretations take far longer than the queries.
- **Fixed it:** A row-by-row trace makes correlated subqueries visible (`m` = the row being described, `r` = the list being searched). Build queries in stages, with `SELECT *` on the join first. The six-step scoping process is now in my Data Exploration Checklist. `COUNT(DISTINCT x)` checks one-to-one relationships in one pass. HAVING can't use a SELECT alias outside DuckDB. Compare shares against a baseline before reading anything into them. With a LEFT JOIN, `COUNT(e.Id)` gives 0 for no matches, where `COUNT(*)` gives 1. Use Q1 as the worked example and keep the other answers to 1–2 lines.
**Open:** practise correlated subqueries with `NOT EXISTS` in Q8.

## Mon 16 Nov 2026: deceased share, Q2 and Q3
- **Did:** Re-scoped the week 1 questions before starting (Q2 now compares cost per encounter; new Q6; exposure-time limitation stated up front). Finished Q1 with the deceased share: 37.93% of frequent visitors against 13.72% of all patients, which supports the limitation. Answered Q2: frequent visitors make up 41.97% of encounters but cost less per encounter ($102.05) than the other 90% ($120.22). Answered Q3 on disorders only: dental and respiratory infections lead, and volume drives the totals. Found that conditions are recorded once, at diagnosis or a new episode, so Q9 moves to patient level.
- **Confused me:** Why the outer WHERE didn't filter my scalar subqueries. Whether NOT IN was safe to use. Which SNOMED tags count as conditions. What conditions.ENCOUNTER actually links to. Total or average cost, and whether to keep cost in Q3 at all. Whether average cost shows how acute a condition is. Why the questions took so much longer than writing the queries.
- **Fixed it:** Brackets start a new query, so a subquery is only filtered by its own WHERE; non-correlated subqueries run once and return one value. NOT IN drops every row if the list holds a NULL, so it's only safe when the list comes from a primary key (NOT EXISTS has no trap). Put `* 100.0` first, because integer division truncates outside DuckDB. Use `COUNT(*)` on a unique key, not `COUNT(DISTINCT Id)`. Add a unique tie-breaker (`p.Id`) so every query gets the same top 116. Compare a group with the rest, not only with the total, because its own rows pull the overall average; reconcile by checking the counts add up and the weighted average matches. "Clinical finding" covers disorders too; the non-clinical rows are social determinants, admin flags and history items, so filter with `LIKE '%(disorder)'` (brackets included), which lines up with the AIHW list. Rows against distinct patients (234 and 234 for hypertension) showed conditions are recorded at diagnosis. Show total and average cost together (total = count × average) and never rank by average alone. Prices follow the encounter setting, not acuity (sepsis averages $87.71). Most of the time went on data discovery, not query writing, which is a one-off cost for a new dataset.

## Tue 17 – Wed 18 Nov 2026: price structure, total claim cost and Q4
- **Did:** Explored base cost by class and CODE: two price tiers, inpatient priced the same as emergency, and about 88% of base cost in ambulatory, wellness and outpatient. Found TOTAL_CLAIM_COST and profiled it: no NULLs, never below base, heavily skewed (mean $2,688 against a median of about $906), with base only about 4% of it. Added claim cost to Q2 (frequent visitors are 31% cheaper per encounter than the rest) and Q3 (dental still leads, but sepsis and colon polyps rise sharply). Answered Q4 in about 20 minutes: a cardiometabolic cluster leads the ongoing disorders. Added a join convention to week1.sql. From Q5, I write each answer first using a four-question reading routine, now in my Data Exploration Checklist.
- **Confused me:** Whether base cost really showed that volume drives cost. Which way round the below-base check should go. Why my distinct list of claim costs couldn't show skew. When a LEFT JOIN is needed if there are no orphans. Which denominator to use for a share of patients.
- **Fixed it:** Base cost is a fee schedule, so volume dominates any total; total claim cost varies per visit and changes the ranking (sepsis averages $87.71 on base but $47,795 on claim). A check that expects 0 must show the 0: no HAVING on a single aggregate row. DISTINCT collapses repeats, so use SUMMARIZE quartiles and compare the median with the mean. LEFT JOIN for enrichment as a convention so rows never drop, explicit INNER JOIN when filtering; a WHERE on the right-hand table breaks a LEFT JOIN, except the IS NULL anti-join. Use patients.csv for the denominator, not a count that only happens to match. Write the answer first, then ask: what's biggest, compared with what, could the data mislead me, how does this help me answer the overarching question or make a decision?

## Fri 20 – Sat 21 Nov 2026: Q5 to Q8
- **Did:** Planned Q5–Q7 before writing any queries (15 min). Answered Q5: gingivitis recurs for 682 patients (58.84%) at 4.0 episodes each, and overdose stands out at 3.74 episodes per affected patient. Q6: 99.14% of frequent visitors have a chronic or recurring disorder, against 88.30% of the rest. Q7: no gender difference, and every county is within about 7 patients of expected. Q8: 123 patients have neither, which reconciles with Q7. Times: Q5 ~45 min, Q6 ~45, Q7 ~50, Q8 ~30.
- **Confused me:** Whether Q5 needed a subquery in FROM when a CTE reads better. Whether an open episode should count towards recurring. Why Q6 gave 18,523 recurring episodes for 116 patients. Whether to count episodes or a yes/no per patient. What the UNION list actually filters. Why county shares just tracked county size. Why my expected-gap column made no sense. How NOT EXISTS works with SELECT 1.
- **Fixed it:** Kept the CTE: it's what production uses and coverage was already met. Recurring now means 2+ closed episodes, with open episodes counted as chronic only (stated as an assumption). A subset can't exceed the whole, so 18,523 against 5,337 total pointed to a join fan-out: aggregate to one row per patient before joining. "More likely" needs a yes/no per patient, which also resists exposure time. GROUP BY PATIENT, CODE with HAVING checks recurrence per patient. UNION removes duplicates; UNION ALL keeps them. A within-group rate needs the group's own denominator, so patients is the base with a LEFT JOIN to the list. Compare actual with expected in patients, not patients minus percent, and calculate the overall rate in a CTE rather than typing it in. A CTE only lasts for one statement. NOT EXISTS (resolves the 15 Nov open item): a match returns a row, so NOT EXISTS is false; it's true only when the search comes back empty. SUM(CASE WHEN NOT EXISTS ...) counts within groups while COUNT(*) keeps the totals. The LEFT JOIN + IS NULL anti-join does the same job.
**Open:** NOT EXISTS feels less natural through low use. Plan 2–3 short spaced drills and one cold, unaided self-test before Gate 1.

## Sun 22 Nov

**Done**
- Q9 and Q10 answered on both cost measures. All ten Week 1 questions are complete.
- Q10 header added; session timings removed from week1.sql.

**Findings**
- Q9: chronic-or-recurring patients cost less per encounter ($2,670.63 vs $3,107.05 claim) but about 2.4x more per patient ($166,558.71 vs $68,430.98). Volume drives it: about 62.4 encounters each vs 22.0. They account for 95.35% of claim cost.
- Q10: 41,489 encounters (61.6%) have no condition recorded, carrying 65.2% of claim cost. Conditions are recorded at diagnosis, so this group includes follow-ups and ongoing care, not just unrelated visits.
- Base cost per encounter barely moves by class ($100.14 to $142.58) while claim cost ranges from $614.65 to $29,444.02. Total claim cost is the better measure for Week 2.

**Learned**
- WHERE removes rows (like a spreadsheet filter). CASE in SELECT keeps every row and flags it (like a helper column). Use CASE when the query needs the group's total as well as the subset.
- NOT IN fails silently if the list contains a NULL: every row drops. Safe here because profiling showed conditions.PATIENT is never NULL. NOT EXISTS has no such trap.
- ROUND goes around the whole calculation, not inside it: ROUND(SUM(x) / COUNT(DISTINCT y), 2).
- LEFT JOIN + IS NULL anti-join: an INNER JOIN with the same WHERE returns 0 rows, because unmatched rows are gone before the filter runs.
- Reconcile every split against the total (64,612 + 2,709 = 67,321; 67,321 - 25,832 = 41,489).

**Open**
- NOT EXISTS feels less natural through low use. Plan 2–3 short spaced drills and one cold, unaided self-test before Gate 1.
- Test what the 16,128 no-condition "Encounter for problem" visits are for, using REASONDESCRIPTION.
- Re-run Q9 per year of record to remove the exposure-time effect.
- Rewrite Q2 and Q9 as CASE + GROUP BY instead of scalar subquery columns.

## Mon 23 Nov · Week 2

**Done**
- PostgreSQL Exercises "Aggregates": all non-window questions (window ones left for week 3).
- Drill 1: patients who have never had an emergency encounter, with NOT EXISTS. Saved at the top of `sql/week2.sql`.

**Findings**
- 358 of 1,159 patients (30.9%) have never had an emergency encounter. Matched the prediction from distinct-patient counts (all patients minus those with an emergency encounter).

**Learned**
- NOT EXISTS takes a whole subquery, with nothing on its left (unlike NOT IN). Three parts: the outer table (what's being listed), the correlation inside, and the condition. In practice it's always correlated.
- The outer table sets the grain: patients, not encounters, so no DISTINCT is needed. DISTINCT inside EXISTS does nothing, because EXISTS stops at the first match.
- Date ranges: `>=` start and `<` next period's start. Timestamps carry a time, so `<= '2012-09-30'` and BETWEEN miss most of the last day.
- `EXTRACT(MONTH FROM col)` (also `date_part`, and `month()` in DuckDB). Month numbers merge across years unless filtered to one year or grouped by year too.
- Logical order: FROM → WHERE → GROUP BY → HAVING → SELECT → ORDER BY. That's why PostgreSQL's HAVING can't use a SELECT alias (DuckDB can). Long or reused expressions go in a CTE.
- Conditional aggregation: CASE ... END sits inside SUM. `SUM(slots * CASE ... END)` is valid.
- Subtotals and grand totals: UNION ALL of one query per level with NULL placeholders, or GROUP BY ROLLUP (new).
- Grouping by a primary key lets PostgreSQL select that table's other columns. Listing them is the portable form. Include the key when grouping by a name.
- Read the error message before deciding an operation isn't allowed.

**Open**
- Practice: NOT EXISTS shape needed showing (drill 2 next). Low-use recall: HAVING, EXTRACT syntax, half-open date ranges by default.
- Practice: when reusing a query, reread GROUP BY and WHERE first.
- Q?: ROLLUP for the Q2/Q9 rewrite (adds an all-patients row).
- Payback month count was hardcoded (3). Compare the MIN/MAX span with a count of distinct months in the Date work.

## Wed 25 Nov

**Done**
- Week 2 questions Q1–Q8 written in `sql/week2.sql` (question text, tables and tentative techniques).
- PostgreSQL Exercises "Date": all 10 questions.

**Decisions**
- Question set: encounters per person-year (re-rank), Q9 cost per person-year, age bands, medians against means, county patterns within age bands, AIHW mapping, acute-care rates per person-year, encounter duration by class.
- DEATHDATE check on acute disorders with no STOP moved to the week 3 DQ pack.
- Start of record: patients has only BIRTHDATE and DEATHDATE (no registration date). Q1 checks how close MIN(encounters.START) is to BIRTHDATE before choosing.
- Medians belong to Q4 only. Q8 is duration by class; Q7 covers whether target patients have more acute encounters.

**Learned**
- Timestamp literals: `TIMESTAMP '2012-08-31 01:00:00'`, `'...'::timestamp` or `CAST(... AS TIMESTAMP)`.
- `generate_series(start, stop, step)` creates rows, stop included. It can sit in FROM as a table: `FROM generate_series(...) AS m(month_start)`. Use it as a calendar to LEFT JOIN data onto, so empty periods show as zero.
- A number times an interval is an interval: `slots * INTERVAL '30 minutes'`.
- Days in a month, or days left: next period's start minus this period's start, with DATE_TRUNC to round down. No need to know month lengths.
- EXTRACT on an interval reads one field (DAY drops the hours). For total length, use EPOCH seconds. Timestamp minus timestamp gives days and time, never months; AGE gives calendar years and months.
- PostgreSQL allows a SELECT alias in GROUP BY (not in HAVING). Subqueries in FROM need an alias in most databases.
- PostgreSQL can't divide an interval by an interval. Go through EPOCH seconds.

**Open**
- Practice: DATE_TRUNC (name needed showing); days-remaining approach needed a nudge (end point minus start point).
- Check DuckDB's `age()` and `date_diff()` behaviour on Saturday (Q3, Q8).
- Q?: carry the AIHW mapping from Q6 into the other questions (after week 2).

## Fri 27 Nov

**Done**
- CTE rewrite test: `week1.sql` Q9, Q6 and Q8 (gender) rewritten with CTEs. Results match week 1 exactly.
- COUNT(DEATHDATE) prediction: `COUNT(*)` = 1,159; `COUNT(DEATHDATE)` = the deceased only, because COUNT(column) skips NULLs. Result 159, matching 1,159 − 1,000 living.
- Drill 2: never had an emergency encounter, with LEFT JOIN + IS NULL. 358, matches drill 1.
- Drill 3: patients with at least one emergency encounter, by gender, out of the gender total. M 372 of 578, F 429 of 581 (801 + 358 = 1,159).

**Learned**
- One-row CTEs sit side by side with CROSS JOIN (1 × 1 × 1 = 1 row), replacing scalar subqueries in the final SELECT.
- One overall value (a fixed denominator): a scalar subquery against a one-row CTE is fine and readable. A value per group: join on the group key.
- In an aggregate query every selected column must be aggregated or grouped. A cross-joined value needs GROUP BY or MAX.
- A correlated NOT EXISTS can be lifted out of SUM(CASE ...) into a named CTE, then joined per group.
- Anti-join: filter the right-hand table in ON or inside the joined block. A filter like `ENCOUNTERCLASS = 'emergency'` in the outer WHERE returns 0 rows. `IS NULL` is the exception: it keeps only unmatched rows.
- EXISTS filters without fan-out: each patient is counted once, however many matches.
- `chronic_recurring_list` is already one row per patient (UNION removes duplicates), so COUNT(*) is enough.
- Three near-identical CTEs reading the same table read it three times. One GROUP BY on a CASE label reads it once (week 2 Q2).
- NULLs: COUNT(col), SUM and AVG skip them; `= NULL` is never true; NOT IN returns nothing if the list holds a NULL; LEFT JOIN creates them; arithmetic with NULL gives NULL; COALESCE substitutes a value.
- Conditional counts: SUM(CASE ...) runs everywhere; `COUNT(*) FILTER (WHERE ...)` in PostgreSQL and DuckDB; Snowflake has `COUNT_IF` (check in week 4).

**Open**
- Practice: SUM(CASE ...) not yet comfortable. Rewrite drill 3 with `SUM(CASE WHEN EXISTS ...)` and compare with FILTER.
- Q1: years of record needs `COALESCE(DEATHDATE, reference date)`.
- Q?: emergency rate by gender: is the gap meaningful?

## Sun 29 Nov

**Done**
- `ANALYSIS_PLAN.md` written: fixed cohorts at an index date (8 Nov 2023), 3-year lookback and window, person-time, AIHW-mapped preventable cohort, cost per PY = frequency × price, small-cell rule.
- Plan checks: start of record against BIRTHDATE, payer_transitions coverage, encounters by class in the window.
- `week2.sql` restructured around the plan (Q1a–Q4c).
- Q1a: vaccine-preventable and acute groups mapped to codes, with a judgement log. Chronic pending.

**Findings**
- 271 distinct condition codes (CODE and DESCRIPTION 1:1).
- 14,842 encounters in the window; inpatient 129, SNF 41, hospice 18.
- AIHW ENT codes exclude sinusitis, which removes about 1,070 patient-rows from the keyword hits (viral sinusitis alone 718 patients).

**Learned**
- Lookbacks: fixed-duration vs all-available history; fixed is preferred when groups differ in how much history they have.
- Person-time: from the later of the index date and first record, to the earlier of death and the end of the window.
- Rates from fewer than 20 events are unstable (relative standard error = 1/√n).
- Map by CODE, not by keyword: keywords find candidates, codes define the mapping.
- COUNT(DISTINCT PATIENT) for prevalence, COUNT(*) for volume.

**Open**
- Practice: substring false positives (cholecystitis contains cystitis); plurals in keyword searches (tooth vs teeth).
- Q1a chronic group, checked against AIHW codes.
- Verify the dental and convulsion codes against the current PI 18 specification.
- Q?: records per patient by condition (recurrence intensity).
- Q?: overlap of dental filling findings with caries disorders.

## Mon 30 Nov

### Done
- PostgreSQL Exercises "Aggregates": all remaining window questions (member count, numbered members, top facility again, rank members by hours, top three revenue, classify facilities, rolling average)

### Learned
- Window functions keep every row; GROUP BY collapses them. `OVER ()` = all rows, `PARTITION BY` = restart per group, `ORDER BY` inside OVER = running/ranked
- Windows run after GROUP BY and HAVING, so they can rank group totals, but can't be filtered in WHERE: rank in a CTE, filter outside
- RANK counts the rows ahead of you; DENSE_RANK counts the scores ahead. Same at `= 1`, different at a cut-off. ROW_NUMBER silently drops ties
- Always alias window columns; auto-naming differs by engine
- If an expression appears twice, give it its own CTE step
- NULL sort order differs by engine (Postgres: first in DESC; DuckDB: last). Handle with COALESCE or `NULLS LAST`
- COALESCE to 0 when absence means zero (sums, revenue); keep NULL for AVG, MIN, MAX. After a LEFT JOIN, COUNT(*) counts an unmatched row as 1: count a right-hand column
- AVG skips NULLs, so COALESCE before averaging, at the step where the NULLs appear (after the LEFT JOIN)
- 15-day rolling window = `ROWS BETWEEN 14 PRECEDING AND CURRENT ROW`. ROWS counts rows, so it needs one row per day (date series)
- Filter after the window, or the window loses the earlier rows
- generate_series returns timestamps: cast once at the source to the grain's type (`::date`)

### Open
- INNER vs LEFT: write a one-line comment above each join for the next week (does an unmatched base row belong in the answer?)
- Spotting where NULLs first appear in a CTE chain
- Redo cold on Fri: top three revenue (chained CTEs) and rolling average

## Wed 2 Dec

### Done
- Q1a complete: chronic group mapped against the AIHW code groups; final code-based map built as two CTEs (condition by code, then category from condition)
- Sources updated to NHA PI 18, 2024 (METeOR 800169); dental and convulsion codes verified against it
- Sense check against the 2024 codes: pneumonia (unspecified, J18.9) and acute infective cystitis (N30.0) excluded. Final map: 31 codes (vaccine-preventable 1, acute 14, chronic 16)

### Learned
- Map what the code says, not the likely cause: "due to diabetes" maps; CKD or hyperglycaemia with no stated cause doesn't
- Read the codes, not the category name: "diabetes complications" covers the whole E10-E14 headings, including uncomplicated type 2 diabetes
- "~" in the spec means every code under that heading
- ICD defaults matter: mitral stenosis with no cause recorded is classed as rheumatic (I05.0); regurgitation isn't unless stated
- Spec rules about principal diagnosis and procedures filter hospital episodes, so they don't carry over to patient-level cohorts; age rules can be applied at the cohort stage
- Derive dependent columns from one source (category from condition) so each code is typed once; keep explicit lists and check for NULLs
- Keyword traps: substrings (immunodeficiency), plurals (teeth) and synonyms (preinfarction syndrome = unstable angina)
- Check carried-over decisions against the final source: two acute codes from the first pass didn't survive the code-level check

### Open
- Q1c: apply the asthma age rule (4+ at the index date)
- Q?: save the map as a view once CREATE is covered (SQLBolt 13-18)
- Practice: keyword traps (substrings, plurals, synonyms)

## Thu 3 Dec

### Done
- NOT EXISTS cold self-test (new question: disorders never given as an encounter reason): passed, 74 disorders; confirmed by reconciliation (113 + 74 = 187; 113 + 2 = 115)
- Cold redos: top three revenue (chained CTEs, INNER JOIN) and rolling average

### Findings
- DQ: 2 disorder codes given as encounter reasons have no matching condition record (sudden cardiac death; major depression single episode, where conditions holds major depressive disorder)

### Learned
- An independent check must not share the logic it's checking; a check built on the same filtered list agrees with its own bug
- When a prediction misses, work backwards from the result to find which assumption failed (here, that two code lists fully overlapped)
- encounters.REASONCODE is what the visit was for; conditions.ENCOUNTER is where a condition was recorded. A reason doesn't have to become a condition record (FHIR models them separately)
- DQ labels: error (breaks a guaranteed rule), inconsistency (allowed but likely unintended), documented feature (by design)
- SNOMED granularity: a more specific child code doesn't match its parent on exact code
- The GROUP BY key is what defines one row of the answer (a day here), not necessarily the join column; every selected column is grouped or aggregated
- ORDER BY inside OVER sets how ranks are calculated, not the output order; only a final ORDER BY guarantees order
- WHERE runs before window functions, so filter in an outer query (found while debugging)
- Orphans in an enrichment LEFT JOIN are handled around the query (foreign keys, DQ orphan checks), not patched inside it; never COALESCE a missing price to 0

### Open
- Practice: reread WHERE when reusing a query (repeat item); note anything removed while debugging so it goes back; comment above each join (INNER vs LEFT)
- Window practice still to do: LAG/LEAD and PARTITION BY (DataLemur not reached)
- DQ pack candidate: reason codes with no matching condition
- Q?: encounter-level view by REASONCODE (after Gate 1)

## Sat 5 Dec

**Done**
- Laid out the DQ pack in `sql/dq_checks.sql`: 10 numbered checks, each with Rule / Predict / Result / Likely cause headers; unused candidates moved to a Parked block.
- DQ01–DQ05 written and run. DQ06 design step: profiled every numeric observation code.

**Findings**
- DQ01: 0 encounters whose patient doesn't exist.
- DQ02: no duplicate Ids in patients or encounters.
- DQ03: 262 extra copies of exact duplicate observations (524 rows in total, 262 groups x 2). Cause unresolved: recorded twice, or repeat tests sharing a timestamp.
- DQ04: 0 observations dated before the patient's birth (compared on the UTC calendar day).
- DQ05: 15 numeric results with no units. Risser sign and posture are unitless by design (10 rows); Cobb angle never has units (5 rows), a systematic inconsistency.
- DQ06 profile: every value under a numeric code casts to a number. Some codes carry two UNITS (eGFR, troponin, AST).

**Learned**
- A DQ check returns the failing records at the rule's grain (key plus the tested columns); zero rows means pass, as in dbt tests. Summaries are built from that.
- Three duplicate views: GROUP BY HAVING lists each duplicated key once; ROW_NUMBER with `rn > 1` returns the extra copies to remove; a windowed COUNT shows every copy side by side.
- Investigate copies before removing them (exact or conflicting). Which copy to keep is the data owner's call; reproduce and fix at source.
- PARTITION BY and GROUP BY treat NULLs as matching. Use `COUNT(*)`, not `COUNT(col)`, in duplicate checks.
- TIMESTAMPTZ is an instant shown in the session time zone; DATE is a calendar label with no zone.
- TRY_CAST returns NULL instead of an error when a value won't convert.
- Include row identity in check outputs, and keep WHERE and SELECT expressions matching.
- A missing comma between columns becomes a silent alias.

**Open**
- DQ03: what do the 40 affected encounters share?
- Codes with two UNITS values.

## Mon 7 Dec

**Done**
- DQ06 (numeric results outside a plausible range) and DQ07 (reason codes with no matching condition) written and run.

**Findings**
- DQ06: 34 rows, matching the prediction. LDL 5 rows (-19.3 to -0.6), likely a Friedewald calculation despite the direct-assay code. Blood creatinine 29 rows (40.1 to 137.4) from 15 patients, 6 of whom account for 20 rows as repeat results, likely a generator artifact. Vital signs: 0 rows.
- DQ07: 21 encounters across the 2 expected disorder codes (sudden cardiac death; major depression, single episode).

**Learned**
- A VALUES CTE builds a small reference table inside a query. Holding ranges as data (code, low, high) instead of CASE branches means adding a code is adding a row. In production the same idea is a reference table or a dbt seed.
- WHERE runs before SELECT, so most engines can't filter on a SELECT alias (DuckDB is lenient). Compute once in a CTE, then filter on the column by name.
- `NOT BETWEEN low AND high` writes the test once; BETWEEN includes both bounds.
- INNER JOIN to the ranges tests only codes with a range; a LEFT JOIN would also surface codes missing one.
- Plausible ranges come from a standard where one exists (OHDSI DQD). Otherwise, reason from the most extreme real case and state the assumption.
- Check where the data sits before saying a bound doesn't matter: values running right up to a bound make the count sensitive to it.
- Spotting outliers without domain knowledge: a max far above the average, or two versions of the same test that disagree.
- From a profile you can predict which codes fail but only a minimum row count.
- Encounter reasons are modelled separately from conditions (as in FHIR), so a finding given as a reason needn't have a condition record; a disorder should.
- Code-level matching (the code exists anywhere) is weaker than patient-level matching (this patient has it).

**Open**
- DQ06: recompute LDL from TC, HDL and TG for the same encounter.
- DQ06: blood creatinine values by band; do the 15 patients have kidney disease conditions?
- DQ07: do the sudden cardiac death encounters fall at the patient's DEATHDATE? Do the depression patients carry a different depression code?
- DQ07: patient-level version of the rule.

## Wed 9 Dec

**Done**
- DQ08 (SSN shared by more than one patient) and DQ10 (STOP before START, widened to conditions and encounters) written and run.
- DQ09 design set; first profile of open acute episodes run.

**Findings**
- DQ08: one SSN (999-41-9812) shared by two clearly different people (born 1916 and 2009). Every SSN starts with 999 (1,159 of 1,159), a range never issued as a real SSN, so one random collision is about what chance alone would produce.
- DQ10: 0 rows with STOP before START in conditions or encounters. 10,416 condition episodes (26.0%) are open (NULL STOP); no NULL STOP in encounters; no NULL START in either table.
- DQ09 profile: 312 open episodes across 8 of the 14 mapped acute codes. Loss of teeth (152), seizure disorder (50), recurrent UTI (45) and epilepsy (36) are long-term states, open by design, with starts going back to 1923. Every open otitis media (6) and acute viral pharyngitis (3) episode, and 14 of 19 gingivitis episodes, started in 2026: still running when the data ends.

**Learned**
- The AIHW "acute" category describes the type of hospitalisation, not how long a condition lasts; some mapped acute codes are long-term.
- Right-censoring: when the observation period ends before an outcome happens, recent episodes look open.
- Testing an exposure explanation: more people at risk would lift every code, not just one group.
- SSNs are never reissued, and the 999 range is never issued. Chance collisions grow quickly with the number of records (the birthday problem).
- A comparison with NULL is neither true nor false, so rows with NULLs drop out of a check silently; count them separately.
- One rule per check: ordering and completeness are separate rules.
- A NULL STOP means different things by table: an open episode in conditions, no designed meaning in encounters.
- Reuse one definition (the map CTE) instead of retyping codes, so checks and analysis can't drift apart.
- Choose checks against what the analysis relies on, not only from profiling candidates.

**Open**
- DQ09: classify each acute code as resolves or long-term; closed-episode durations per code; boundaries; final list.
- Condition and encounter date alignment.
- Encounters after death; events before birth; completeness of BIRTHDATE, GENDER and COUNTY.

## Sat 12 Dec

**Done**
- DQ09 finished: acute disorder episodes lasting longer than clinically plausible (warning severity). The DQ pack now has all 10 checks.
- Open and closed duration profiles per acute code; clinical thresholds for 7 codes, with sources, held in a VALUES CTE.

**Findings**
- 8 episodes flagged: otitis media 6 of 182 (about 3%, close to the share of glue ear that lasts beyond a year), gingivitis 1, and one urinary tract infectious disease episode open for about 78 years (that code's only record).
- Four mapped "acute" codes (loss of teeth, seizure disorder, epilepsy, recurrent UTI) never close: long-term states. The AIHW category describes the type of hospitalisation, not how long a condition lasts.

**Learned**
- MEDIAN skips NULLs like AVG, and averages the two middle values for an even count. Next to AVG, it shows the shape of a tail.
- An open duration is time so far (a lower bound). Test it against a threshold; don't use it to set one.
- DQ thresholds should be plausible upper bounds, not typical durations. A threshold at the typical duration flags about half the episodes.
- Severity: a warning flags unusual records for review; an error breaks a rule.
- VALUES syntax: each row in its own brackets, rows separated by commas, nothing wrapping the list.
- A duration check runs in a different direction by code type: an upper bound for codes that resolve, a closure check for long-term codes.
- With no fixed numbers, predict the shape: which rows stand out, rough magnitude bands, spread and order.

**Open**
- Long-term codes with a STOP: which chronic codes close, and how that affects who is active at the index date.
- Whether a long-term episode that started in the lookback but closed before the index date should count, and how to treat one that started before the lookback and closed during it the same way.
- Eligibility: patients with zero or negative person-time in the window.
- The urinary tract infectious disease patient's other UTI records around the same START.