# Phase 216, Plan 01: SUMMARY

**Status:** local work complete; HiPerGator run PENDING HIPERGATOR (plan stays incomplete in STATE.md). No pipeline behavior changed.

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
- AM-R05: 8,420 matches the Gantt patient count (probe 203), not a cohort definition.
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

## Verification
- `tools/rcheck.sh parse` on 3 changed files: OK.
- `tools/rcheck.sh test utils-am-audit`: 39 pass, 0 fail.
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
