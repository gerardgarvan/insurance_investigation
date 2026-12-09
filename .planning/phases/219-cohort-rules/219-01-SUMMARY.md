# Plan 219-01 SUMMARY: CODE COMPLETE LOCALLY; PENDING HIPERGATOR RUN

## What changed
- `R/utils/utils_hl_dx_date.R` (new): `resolve_hl_dx_date()` (old and new date per patient, path), `hl_dx_tr_records()` (TR1 `DATE_OF_DIAGNOSIS` + TR2/3 `DXDATE`, sentinel dates dropped), `hl_dx_decision_class()` / `hl_dx_decisions_from_emm()`, `hl_dx_date_change_class()` / `_by_site()` (direction; bands 1-30 / 31-180 / 181-365 / >365 days), `apply_nhl_decision_switch()`, `assert_tr_hl_not_excluded()` (DX-03), `assert_cohort_independent_of_chemo()` (DX-04), `hl_dx_cohort_date_waterfall()` (DX-05).
- `R/00_config.R`: `HL_DX_DATE_RULE` ("new" default, env `R219_HL_DX_DATE_RULE`), `TR_NHL_DECISION` ("include" default, env `R219_NHL_DECISION`), `TR_BOTH_EMM_PATH` (env `R219_TR_BOTH_EMM`, default `<tr_review_dir>/tr_both_hl_nhl_dx_EMM.xlsx`). No patient IDs in code.
- `R/47`: Section 4 reads EMM decisions, applies the NHL switch, runs DX-03; Section 5 uses `resolve_hl_dx_date()`. Cohort rds gains column `hl_dx_date_path`. `R/02`: first_dx block uses the same helper.
- `R/219_cohort_rules_report.R` (new, read-only; in `R/SCRIPT_INDEX.md`): workbook `output/219_cohort_rules_<date>.xlsx` (KEY first, UF colours): `derivation_sites`, `date_change_by_site`, `nhl_decision`, `dx04_guard`, `waterfall_old_new`, `waterfall_nhl_exclude`.
- `R/88`: three Phase 219 checks (DX-03, DX-04, DX-02 helper).
- Tests: `tests/testthat/test-219-hl-dx-date.R` (59 expectations, in-test fixtures: each Final.Decision value, each date path, switch, DX-03, DX-04, bands, suppression, waterfall).

## Derivation sites (task 1 list)
- Derive: R/47 Section 5 (authoritative, switched), R/02 (switched), R/34 (diagnostic code-date overlap check, left as is).
- Consume `first_hl_dx_date`: R/14, R/142 (4C HL Diagnosis rows), R/52, R/53, R/203, R/31, R/32, R/48, R/49, R/75, R/93. They change only when R/47 is rerun (Phase 220).

## Record for DX-04
- Cohort = rule A set + TR-HL (in DEMOGRAPHIC) - TR-NHL-only; chemo designation is not an input to membership. Rule A holds for every DEMOGRAPHIC patient (9,331 of 9,331), so chemo designation cannot admit a patient without HL diagnoses. R/219 asserts this and reports how many of the 127 neither patients are in the cohort and meet rule A (expected 127 / 127; not yet seen).

## Verification (local)
- `tools/rcheck.sh parse` OK: R/219, R/88, R/47, R/02, utils_hl_dx_date, R/00_config, test file.
- `tools/rcheck.sh test 219-hl`: 0 failures. `test 212` and `test tr-histology`: 0 failures.
- R/88 block logic checked in a temporary test (not kept). R/47, R/02 and R/219 full paths need DuckDB: parse-checked only.

## Assumptions (headless run)
- EMM labels (`Both`; `Include, but don't use TR diagnosis date`; `NHL`) come from the 217 run and the task text; xlsx values are not in the probe. Held as constants; any other non-blank label stops the run. Blank decision = default rule.
- New rule: earliest `date_tr` (DATE_OF_DIAGNOSIS, else DXDATE) among records whose 4-digit histology is in `ICD_CODES$tr_hl_histology`; if none, first HL-code date (same key as R/47: DX_DATE else ADMIT_DATE, sentinel filtered). An HL record without a date falls to the code date.
- `Include, but don't use TR diagnosis date`: first HL-code date; NA if none (no TR fallback).
- `NHL` decision, include: patient stays with the default-rule date (the date for these patients is also open). Exclude: removed after the v3.15 rule; the cohort rule function is unchanged.
- Old rule kept for comparison: TR1 `DATE_OF_DIAGNOSIS` only, any record, no sentinel filter (as R/47 before). The new rule also reads TR2/3 `DXDATE`, so some changes come from that, not only from record choice.
- "Old cohort" in R/219 = same membership function with `category_old` lists; no pinned cohort rds is read.
- Chemo designation for DX-04 = gantt rows with `treatment_type == "Chemotherapy"` (pinned gantt csv).
- Complementary suppression: the ALL row is shown `<11` when any site cell of that direction/band (or step) is masked. Site = R/169 primary_source (as R/212).
- Not decided here: the NHL decision; whether `NHL`-decision patients should use the HL record date.

## PENDING HIPERGATOR
Run the steps below and paste the listed lines into this section.

## HiPerGator steps
```r
# module load R/4.5; R --no-save   (repo root; sync first)
source("R/219_cohort_rules_report.R", local = new.env(parent = globalenv()))
```
Paste back (about 15 lines, the `R/219` console lines):
- `EMM decisions:` (expect 11 patients; classes both / first_code / nhl).
- `rule A ... (in DEMOGRAPHIC X of Y)`: X = Y = 9,331 expected.
- `TR crosstab (new lists)`: HL only 712, neither 127, NHL only 152 (both 11 shows as 11).
- `cohort old ...; new (NHL include) ...; new (NHL exclude) ...`: 9,179 expected for include.
- `DX-03 OK` for both options. If it stops with `DX-03 violated`, paste that line.
- `DX-04 OK` and `DX-04 neither ... in cohort ... meet rule A ...; rule A holds for all DEMOGRAPHIC: TRUE`.
- `dates:` and `new-rule paths:` lines (changed count and directions).
- Workbook `output/219_cohort_rules_<date>.xlsx`: check sheets `date_change_by_site` and `nhl_decision`.

Switches (not needed for this run): `Sys.setenv(R219_HL_DX_DATE_RULE = "old")` reproduces the previous R/47 rule; `Sys.setenv(R219_NHL_DECISION = "exclude")` applies the NHL option. The downstream rerun is Phase 220.
After sync: `source("R/88_smoke_test_comprehensive.R", local = new.env(parent = globalenv()))` and confirm the three Phase 219 checks pass.
