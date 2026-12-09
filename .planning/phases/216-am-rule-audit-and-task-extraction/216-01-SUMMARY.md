# Phase 216, Plan 01: SUMMARY

**Status:** local work complete; first HiPerGator run done 2026-12-09; small rerun PENDING HIPERGATOR for the new check lines (plan stays incomplete in STATE.md). No pipeline behavior changed.

## What was built
- `R/utils/utils_am_audit.R`: static `rule_matrix` (27 rows: AM-R01..R19 plus R02b, R03b, R20-R25), `gg_tasks` (23), `am_ambiguities`, count helpers (`am_immune_readings`, `am_death_gap_readings`, `am_tr_crosstab`), workbook writer (UF colours, KEY leftmost).
- `R/216_am_conformance_audit.R`: read-only; reproduces the nine AM counts, the TR HL x NHL crosstab, and the readings for AM-R04 / R05 / R17.
- `tests/testthat/test-utils-am-audit.R`: 39 expectations.

## Provisional status (code reading; 27 rows)
- Confirmed 4: R07, R09, R10, R18.
- Differs 8: R01 (R/49 residual 7-day), R06 (TR date not HL-specific), R11, R12, R13, R15, R17, R19.
- Not implemented 5: R02, R08, R14, R22, R23.
- AM ambiguous 5: R03b, R04, R16, R20, R24.
- Blocked 1: R02b (29 codes, SC).
- Pending HiPerGator 4: R03, R05, R21, R25.

## Findings needing a decision (not decided here)
- AM-R04 vs R02 path 3 vs code: `immune_flag` is MTX/RTX WITH a qualifying dx, so it is not the AM's "without" population. Counts under each reading come from the run.
- AM-R05: 8,420 is an outdated figure (the gantt patient count in probe 203). The current gantt has 9,179 patients (probe 216), equal to the v3.15 cohort.
- AM-R06, AM-R17, AM-R12, AM-R13, AM-R19: see `rule_matrix.evidence`.
- Statuses for rows 1-19 other than the four Pending ones rely on code reading plus Phase 191 verdicts (dated 2026-10-27, AM version 2026.10.28); line ranges were re-read 2026-12-09 for R01, R03-R06, R08, R15, R17, and again for R11, R12, R13, R19 (follow-up below, no longer taken from Phase 191).

## Follow-up 2026-12-09: re-read of AM-R11, R12, R13, R19 (static, from code)
- Changed: **AM-R13 Confirmed -> Differs**. Others keep status; script, line range and evidence updated in `rule_matrix` (`R/utils/utils_am_audit.R`).
- AM-R11 (Differs): flag built per patient x code in `R/45` 256-314; filtered in `R/49` 183-185 and `R/142` 170-172. No HL/NHL exclusion, code level not cancer type. Scripts now R/45, R/49, R/142 (was R/49, R/191).
- AM-R12 (Differs), six steps:
  - 93/14 -> Medicaid: match (`utils_payer` 196-203; `R/60` 244-251). 93 handled only by the override.
  - FLM -> Medicaid: match same-day (`R/60` 249); row-level override only in R/61, R/62.
  - Tricare as Private: match for 311 only (`config` 1001); other 3xx codes go to Other govt by prefix.
  - Self-pay as Uninsured: differs (81 = Self-pay, own tier; `config` 1018, 1505-1506).
  - Hierarchy: differs (8 tiers incl. Other govt; AM has none and merges Self-pay/Uninsured).
  - Same-day scope: match (per ID x ADMIT_DATE; all encounters and AV+TH; `R/60` 92-98, 336-340).
- AM-R13 (now Differs): patient ZIP9 by date matches ("temporally closest"), but ZIP5 ADI fallback is the unweighted median over Atlas ZIP+4 ranks (`R/118` line 42), not population-weighted; modal ZIP+4 and centroid tiers are not in the AM; no encounter-ZIP5 vs ZIP9-ZIP5 comparison or non-matching-ZIP5 rule found (`utils_address` 133-280, 321-387, 467-682; `R/116` 156-191). Decision for team.
- AM-R19 (Differs): zipcodeR on ZIP5, nearest-in-time patient ZIP, 100-mile cutoff all match (`utils_zip_calendar` 174-215, 244-282; config 239). Differs only by R/122 tiers 2-3 (351-427). Scripts now include `utils_zip_calendar.R`.
- Not decided here: all four remain team/AM wording questions.

## Close-out 2026-12-09: HiPerGator full run and follow-ups
**Run results (R/216 full run, 2026-12-09)**
- Gantt patients 9,179. TR crosstab: HL only 710, neither 129, both 11, NHL only 152, in TR 1,002. DEMOGRAPHIC 9,331; masked birth dates (year 1900) 215.
- Rule A 9,331; HL 7-day span 8,951; old cohort 7,696; new cohort 9,179. TR-HL-only in DEMOGRAPHIC 710, of which meeting rule A 710.
- AM-R04 (gantt scope), without dx broad / narrow 727 / 752; with BV 94 / 99; ABVD 16; AVD 17 broad, 20 narrow.
- AM-R17: death records 1,237; gap >= 14 242; > 14 239; 1 to 14 155; > 30 (code) 207.
- Statuses: Confirmed 6, Differs 9, Not implemented 5, AM ambiguous 5, Blocked 1, Pending 1.

**Task 1: is rule A = 9,331 (whole DEMOGRAPHIC) reliable?**
- Code check: `R/216` calls `hl_confirmed_two_encounters()` with the same arguments as `R/212` (lines 97-101) and `R/47` (~line 137): ID, ENCOUNTERID, DX_DATE, `DISTINCT_ENC_REQUIRE_DIFF_DATES` (default TRUE), ADMIT_DATE fallback. The helper (`R/utils/utils_cohort_rule.R` 28-79) requires `n_enc >= 2` distinct encounter keys and `n_dates >= 2` distinct dates. No audit fix needed; the audit applies the cohort rule as the cohort code does.
- Equality with DEMOGRAPHIC is arithmetically consistent: 9,331 - 152 (TR-NHL only, removed) = 9,179 = new cohort. The 7-day span count (8,951) is lower than rule A, so the rule is not trivially satisfied.
- Rule A was not intersected with DEMOGRAPHIC in the run, so "9,331 of 9,331" could still be a coincidence of two different ID sets. The 710-of-710 check is code-correct but weakly informative: if every DEMOGRAPHIC patient has two HL encounters on different dates, any TR-HL patient in DEMOGRAPHIC passes. It cannot be called reliable evidence until the new console line is seen.
- Added (R/216, after rule A): `rule A check:` line with patients having an HL dx date, exactly one distinct HL dx date, two or more, rule A within DEMOGRAPHIC, and DEMOGRAPHIC patients with no HL dx row. Helper `am_hl_date_profile()` in `utils_am_audit.R`, one test added. Same date key as rule A (DX_DATE, else ADMIT_DATE; no sentinel filter). Also written into the AM-R01 `code_count`.
- Reading the new line: if "rule A in DEMOGRAPHIC" = 9,331 and "DEMOGRAPHIC with no HL dx row" = 0, the 710-of-710 result is correct and means the DEMOGRAPHIC extract already holds only patients with rule A. If "exactly one HL dx date" is above 0 within DEMOGRAPHIC, those patients are not in rule A and 710-of-710 needs a second look.

**Task 2: AM-R05.** Static text corrected in `utils_am_audit.R`: 8,420 is outdated; the gantt now has 9,179. The AM-R05 status in the script stays "Differs" (8,420 vs 9,179).

**Task 3: probe 216 (`.planning/schemas/216_am_audit_schema_20261209.md`)**
- `ever_avd` is in the gantt (FALSE 21,482 / TRUE 2,081 rows). The assumption is resolved; `G$avd` kept, comment updated.
- `validated_death_dates.rds`: columns ID, DEATH_DATE, DEATH_SOURCE, death_valid, post_death_activity (1,344 rows, 47 NA DEATH_DATE). R/216 uses ID, DEATH_DATE, DEATH_SOURCE: resolved. The 1,237 death records are the subset in the v3.15 cohort.
- AM-R02 vs chemo combos workbook: column B of sheet `Just Chemo` is `Definitely.HL` (others: Drug.Names, Initial, Relapse, Definitely.NHL, Look.for.additional.Diagnoses, Notes); sheet `Chemo and Cancer Dx` has patient_id, episode_number, drug_names, episode_dx_categories, Definitely.HL, Definitely.NHL, Initial, Relapse, Notes, HL.and.NHL. Status stays "Not implemented": no cohort step reads the workbook. The probe lists no value labels, so path 1 to 3 membership cannot be audited yet. R/216 now prints the `Definitely.HL` label counts and how many distinct gantt `drug_names` appear in `Drug.Names` (new env pin `R216_COMBOS_XLSX`, default the probe path). Label-level audit follows from that output.
- The 29 new codes stay Blocked (AM-R02b).

**Still needs a HiPerGator rerun of R/216**
- `rule A check:` line (task 1).
- `R02 combos rows ...` and `R02 distinct gantt drug_names ...` lines (task 3).
- Regenerated `am_conformance_<date>.xlsx` so AM-R01, AM-R02 `code_count` and the AM-R05 evidence are filled.
- Paste back: those three console lines (about 5 lines).

## Verification
- `tools/rcheck.sh parse` on 3 changed files: OK.
- `tools/rcheck.sh test utils-am-audit`: 0 fail (close-out run, includes new `am_hl_date_profile` test).
- Local static run (`R216_STATIC_ONLY=TRUE`): wrote `output/internal/am_conformance_20261209.xlsx` (not staged).
- The full-run path (DuckDB, rds, Gantt) is parse-checked only; it cannot run locally.

## Assumptions (headless run)
See `216-CONTEXT.md`.

## HiPerGator steps
```r
# interactive session, repo root: module load R/4.5; R --no-save
source("R/216_am_conformance_audit.R", local = new.env(parent = globalenv()))
```
Optional: `Sys.setenv(R216_WF212_XLSX = "output/212_cohort_waterfall_<date>.xlsx")` before sourcing, to compare with the R/212 workbook. Other pins: `R216_GANTT_CSV`, `R216_COHORT_RDS`, `R216_TRFLAGS_RDS` (defaults in the script header).

Paste back (about 20 lines): the `R/216` console lines from `gantt patients:` to `R17:`, plus the `rules: ... statuses:` line. If it stops with `missing columns ... Available:`, paste that error (likely `ever_avd` or the death rds columns). Then, for the unprobed inputs:
```r
source("R/utils/utils_schema_probe.R")
probe_inputs("216_am_audit",
  files = c("output/gantt_episodes_180.csv",
            file.path(CONFIG$cache$outputs_dir, "validated_death_dates.rds"),
            CONFIG$chemo_combos_path))
```
Check: nine AM counts in `am_ambiguities` rows `COUNT-C01..C09`; `rule_matrix` status for AM-R03, R05, R25; crosstab rows (A05) for the AM "129 F/F" and "11 T/F" axes.
