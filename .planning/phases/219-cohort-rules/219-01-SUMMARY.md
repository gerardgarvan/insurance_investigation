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

---

## Fix round after HiPerGator run 2026-12-09 (cohort 9,179 / 9,179; DX-03 and DX-04 OK; dates changed 402 = 222 earlier + 180 later; paths code_first 8,456, tr_hl_record 714)

### (1) Why 222 dates are earlier
- Old derivation (R/47 Section 5 before Phase 219; `resolve_hl_dx_date(rule = "old")`): `min(DIAGNOSIS HL date, earliest TR1 DATE_OF_DIAGNOSIS of any record)`. Read in R/47, R/02, R/14, R/34: nothing else bounds it. No study-window floor (only `SENTINEL_CUTOFF` 1910-01-01 on the DIAGNOSIS date), no validity flag, no 7-day logic (that governs membership only, not the date), no pinned rds (R/219 recomputes both rules from the same tables).
- So an HL-record TR1 date cannot be earlier than the old date. The only inputs the new rule reads that the old rule did not: TR2/TR3 `DXDATE` (via `coalesce(DATE_OF_DIAGNOSIS, DXDATE)`). Most likely cause of the 222: HL records with a `DXDATE` earlier than both the first HL code date and any TR1 date. Not yet confirmed on data.
- Confirm: R/219 now prints `earlier-date basis:` (sheet `earlier_date_basis`): earlier patients by basis `DXDATE` vs `DATE_OF_DIAGNOSIS` (`new_tr_basis`, new in `resolve_hl_dx_date()`; `date_basis` in `hl_dx_tr_records()`). If `DATE_OF_DIAGNOSIS` is non-zero, there is a second cause and it needs a closer look (paste the line).
- New report (sheet `pre_window_dates`, console `before 2012-01-01:` line), old rule and new rule side by side: patients with a date before `HL_DX_STUDY_START`; year bands (<1, 1-<2, 2-<5, 5-<10, >=10); patients with date before first encounter (ENCOUNTER `min(ADMIT_DATE)` per ID, sentinel < 1990-01-01 excluded, per 203 schema).
- Config `HL_DX_PRE_WINDOW` (`R219_PRE_WINDOW`): `separate` (default) / `off`; `HL_DX_STUDY_START` (`R219_STUDY_START`, default 2012-01-01). Neither changes a date or membership. Not decided here: what to do with pre-window dates.

### (2) dates_changed `<11` vs 402
- Cause (from code, same data pattern): the waterfall `dates_changed` ALL row is shown `<11` when any site cell of that step is 1-10 (existing ALL masking), while the console `dates:` line printed the raw total (402). Two code paths, two displays.
- Fix: console `dates:` line now built by `hl_dx_dates_line()` from the waterfall's `dates_changed` ALL display; direction counts from `hl_dx_direction_totals()` (same site masking; `unchanged` also masked when any other direction of that site or ALL is hidden). New sheet `date_change_totals`; `unchanged` rows in `date_change_by_site` follow it.
- Consequence to note: with the site masking active, the console no longer shows 402; it shows `<11`. The count is still in the log of the previous run. If the team wants the ALL total shown when sites are masked, that is a separate privacy decision.
- Tests: `dates_changed: console 'changed' figure equals waterfall ALL display` (masked and unmasked fixtures).

### (3) Complementary suppression
- `R/utils/utils_complementary_suppression.R`: `supp_cell()`, `suppress_close_totals()` (second total `<11` when within 1-10 of an earlier related total; 0 never masked), `suppress_cells_complementary()` (one masked cell in a group masks the smallest other positive cell).
- Applied: console cohort line (old / include / exclude), rule A line, DX-03 line, DX-04 lines; workbook sheets `nhl_decision` (cohort column vs old cohort and each other), `dx04_guard`, `waterfall_old_new`, `waterfall_nhl_exclude` (new vs old per site and ALL), `date_change_totals`, `pre_window_dates`.
- Expected on the 2026-12-09 numbers: exclude cohort 9,177 now shown `<11` beside old 9,179 / include 9,179; DX-03 exclude "in cohort" masked.
- Tests: `test-219-hl-dx-date.R` now 99 expectations (helpers, waterfall, direction totals, basis, pre-window). `new` waterfall test updated (29 vs 30 now `<11`).

### Verification (local)
- `tools/rcheck.sh parse`: R/219, utils_hl_dx_date, utils_complementary_suppression, R/00_config, test file OK. `test 219-hl`, `test 212`, `test tr-histology`: 0 failures. R/219 DuckDB path parse-checked only.

### Assumptions (headless run, fix round)
- ENCOUNTER has `ADMIT_DATE` (203 schema, `.planning/schemas/203_schema_inputs_20261114.md`); first-encounter sentinel floor 1990-01-01 as in that probe.
- Study start 2012-01-01 (project study period; also `HISTORICAL_CUTOFF` in R/26).
- Cause of the 222 is a hypothesis from code; the `earlier-date basis` line tests it.
- Close-totals rule compares each total with all earlier totals in the group (shown or not); a total of 0 is not masked.
- R/47 console line (`removed by the NHL decision switch`) unchanged: only a removed count, no second total.

## PENDING HIPERGATOR (fix round)
```r
# module load R/4.5; R --no-save   (repo root; sync first)
source("R/219_cohort_rules_report.R", local = new.env(parent = globalenv()))
```
Paste back (about 12 lines): `cohort old ...`, `DX-03 OK`, `dates:` (both lines), `earlier-date basis:`, `before 2012-01-01:` (old/new, before first encounter), `waterfall ... dates_changed`. Open sheets `pre_window_dates` and `date_change_totals`; paste `pre_window_dates` (about 20 rows).
