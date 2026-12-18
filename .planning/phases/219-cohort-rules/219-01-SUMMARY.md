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
- ~~Not decided here: the NHL decision~~ **CLOSED 2026-12-10 (analyst decision)**; see "Addition 2026-12-10 (NHL decision)" at the end. `TR_NHL_DECISION` is removed.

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

---

## Fix round 2 (after second HiPerGator run: over-masking; R/88 Phase 213 check)

### (1) Suppression rules corrected (`R/utils/utils_complementary_suppression.R`, `R/utils/utils_hl_dx_date.R`, `R/219_cohort_rules_report.R`)
- Run showed `cohort 9,179; changed <11; earlier=<11; later=<11; unchanged=<11; new (NHL exclude) <11` where the true values are 9,179; 402; 222; 180; 8,777. Cause: `suppress_close_totals()` hid any total within 1-10 of another total, and the ALL row was hidden whenever any site cell was small.
- Rules now: a count of 1-10 prints `<11`; a value hidden only to block derivation prints `suppressed` (`SUPP_WORD`), never `<11`; overall, row and column totals of 11 or more always print.
- `suppress_close_totals()` removed. New: `suppress_derived_total()` (include total minus a removed count of 1-10 prints `suppressed`), `suppress_table_complementary()` (matrix rule: a row or column with exactly one hidden cell also hides its next-smallest positive cell, repeated until stable; totals untouched), `suppress_cells_complementary()` (one-row case).
- Applied: `hl_dx_date_change_by_site()` and `hl_dx_direction_totals()` (site x direction/band table; ALL row is its own group, ALL totals not masked by site cells), `hl_dx_cohort_date_waterfall()` (ALL prints; complementary within the site cells of one step), `hl_dx_pre_window_summary()` (totals print; year bands per rule), console lines in R/219, `nhl_decision` sheet.
- NHL switch: include total prints; exclude total prints `suppressed` when the removed count is 1-10, else the number. Console line `new (NHL exclude)` and DX-03 `exclude: in cohort` follow this.
- Waterfall `dates_changed` ALL row now shows 402 (test with 9,179 / 222 / 180 / 8,777 and a 3-patient site cell).
- Known limit: waterfall steps are not a partition, so no row rule is applied across old/gained/lost/new within a site; a site `gained` or `lost` of 1-10 with `old` and `new` shown can be derived from `new - old` when the other is 0. Not changed: the specified rule is by-site row/column only.
- Tests (`test-219-hl-dx-date.R`): rule 1 (`<11`), rule 3 (8,777 never `<11`; close totals print), rule 2 (`suppressed`, not `<11`), cells helper, matrix helper, by-site table, waterfall ALL prints, real-size case. 0 failures.

### (2) R/88 Phase 213 check "R/47 saves the cohort with 3 columns ID, first_hl_dx_date, first_hl_dx_source"
- Cause: Phase 219 added `hl_dx_date_path` to the `select()` that builds `confirmed_hl_cohort` in R/47 Section 6 (4 columns).
- Readers checked (grep of `confirmed_hl_cohort.rds` in R/, excluding .bak): R/14, R/31, R/32, R/34, R/48, R/49, R/52, R/53, R/59, R/77, R/142, R/177, R/202, R/203, R/208, R/212, R/218, R/tools/213_chain_checks.R. None reads `hl_dx_date_path`; R/53 drops `first_hl_dx_date`/`first_hl_dx_source` by name, so an extra column would have flowed into its joins.
- Chosen: restore the 3-column contract. R/47 saves `ID, first_hl_dx_date, first_hl_dx_source`; `hl_dx_date_path` goes to `output/internal/hl_dx_date_path.rds` (ID, path; patient level, internal only). Delivered outputs are unaffected: the rds columns are as before Phase 219. R/88 check unchanged and now matches. The other nine R/88 failures untouched.
- Not run here: R/88 itself (needs the full repo state); the check is a string match on R/47 and the string is present.

### (3) Open team decision: registry dates before the data window
- The 222 earlier dates all come from `DXDATE` in TUMOR_REGISTRY2 and 3, which the old rule did not read.
- Confirmed HL date before 2012-01-01: 191 under the old rule, 301 under the new rule.
- Confirmed HL date before the patient's first encounter: 300 old, 413 new.
- **Open decision (team):** should registry dates before the data window (2012-01-01) or before the first encounter be accepted as the confirmed HL diagnosis date? Not decided; `HL_DX_PRE_WINDOW` stays `separate` (report only), no date or membership changed.

### Verification (local)
- `tools/rcheck.sh parse`: R/47, R/219, utils_hl_dx_date, utils_complementary_suppression, test file OK. `test 219`: 0 failures. `test tr-histology`: 0 failures.

### Assumptions (headless run, fix round 2)
- The ALL row of a by-site table is treated as one group: if exactly one of its cells is 1-10, its next-smallest cell prints `suppressed` (the cohort total is printed on the console, so a lone small cell would otherwise be derivable). With 402 / 222 / 180 / 8,777 no ALL cell is small, so nothing is hidden there.
- Cascade: hiding a cell by the row rule can leave a column with one hidden cell; the column rule then hides its next-smallest too, until stable.

## PENDING HIPERGATOR (fix round 2)
```r
# module load R/4.5; R --no-save   (repo root; sync first)
source("R/47_cancer_summary_refined.R", local = new.env(parent = globalenv()))   # only if rerunning R/47 is planned (Phase 220)
source("R/219_cohort_rules_report.R", local = new.env(parent = globalenv()))
```
Paste back: the `cohort old ...` and `dates:` lines (expect 9,179 / `changed 402; earlier=222; later=180; unchanged=8,777`, exclude total as number or `suppressed`), and `waterfall (NHL include) dates_changed: ALL`.

## Addition 2026-12-10: tr_demo_dob_conflict switch for the confirmed HL date (was PROPOSED RULE; D02 decided option B 2026-12-18, switch now off by default)
- Config `HL_DX_DOB_CONFLICT_SWITCH` (env `R219_DOB_CONFLICT`; `on` was the default here, now `off`) in `R/00_config.R`.
- `resolve_hl_dx_date()` (`R/utils/utils_hl_dx_date.R`) takes `dob_conflict_ids` and `dob_conflict_switch`. With the switch on, a flagged patient who would take a registry date uses the first HL diagnosis-code date instead; new path label `dob_conflict_first_code`. EMM `first_code` keeps path `emm_first_code`; EMM `both` is overridden by the flag. Rule `old` ignores the switch. The patient stays in the cohort (membership code untouched; 7-day logic and D-201-04 untouched).
- `hl_dx_dob_conflict_records()` collects TR1 DATE_OF_BIRTH, TR2 BDATE and DEMOGRAPHIC BIRTH_DATE through `get_pcornet_table()` (no new connection). Wired into `R/47`, `R/02` and `R/219`.
- `R/219_cohort_rules_report.R`: new sheet `dob_conflict_switch` (patients flagged, in cohort, confirmed dates that change with the switch on vs off, by direction; `<11` suppression, totals print) and console lines `dob-conflict ...`; KEY lists the switch and its status.
- Tests: `tests/testthat/test-219-dob-conflict-switch.R` (on, off, NULL ids, EMM first_code and both, no registry date, no code date, old rule, change class, default on).
- Status (superseded 2026-12-18, am_S): D02 decided option B. The default is now off (`R219_DOB_CONFLICT=off`); the conflict is reported, no rule applied, and flagged patients take the registry HL date like any other registry patient. The "on" behaviour described above is kept unchanged and is reproduced with `R219_DOB_CONFLICT=on`. The cohort file on disk predates this change; it takes effect when R/47 next runs (Phase 220).

### Assumptions (headless run, addition)
- A flagged patient with no registry HL record date is not re-routed (same date either way, path stays `code_first`).
- A flagged patient with a registry date but no HL code date gets no date and stays listed (path `none`), same as the existing `first_code` behaviour.
- Dates compared in R/219 are for the NHL-include cohort.

### PENDING HIPERGATOR (addition)
```r
# module load R/4.5; R --no-save   (repo root; sync first)
source("R/219_cohort_rules_report.R", local = new.env(parent = globalenv()))
```
- Paste back the `dob-conflict switch` line and the three `dob-conflict TUMOR_REGISTRY...` lines (about 5 lines total), and the sheet `dob_conflict_switch` rows.

## Addition 2026-12-10 (NHL decision): Final.Decision NHL = counted as NHL, excluded
- Decision (analyst, closes the open question on `tr_both_hl_nhl_dx_EMM.xlsx`): `NHL` -> tumor registry NHL only (`tr_hl_dx` FALSE, `tr_nhl_dx` TRUE), so the existing rule (registry NHL without registry HL is excluded) removes the patient. `Both`: include, registry HL record date. `Include, but don't use TR diagnosis date`: include, first HL diagnosis-code date. Unchanged: cohort membership rules, 7-day logic, D-201-04.
- **Override: none kept.** Exclude is the default and only behaviour. `TR_NHL_DECISION` / `R219_NHL_DECISION` and `apply_nhl_decision_switch()` are removed. An override was not needed to reproduce the earlier 9,179: R/219 builds the cohort before the decision from the same inputs (`cohort_pre`) and prints it next to the cohort after the decision.
- Reclassification in one place: `apply_nhl_decision_to_flags()` (`R/utils/utils_hl_dx_date.R`), decisions from `hl_dx_load_decisions()` (file at `TR_BOTH_EMM_PATH`; stops if missing). Called by `build_tr_lymphoma_flags()` (`R/utils/utils_cancer.R`), so these agree: gantt flags (`R/142`), `R/47`, `R/193`, `R/212`, `R/216`; and by `R/217` and `R/219` (which build flags from codes). `attr(, "tr_hl_ids_all")` (D-06) drops the NHL-decision patients; `tr_hl_ids_all_before_decision` keeps them.
- DX-03 now: `assert_tr_hl_not_excluded(cohort, tr_hl_before_decision, demog, nhl_decision_ids)` stops if a TR-HL patient is missing from the cohort and is not a Final.Decision NHL patient, and stops if a Final.Decision NHL patient is in the cohort. R/88 DX-03 check updated (also asserts no include/exclude switch remains).
- R/219: console and workbook show the HL x NHL crosstab and the cohort before and after the decision with complementary suppression (`hl_dx_nhl_decision_tables()`): changed crosstab cells print `suppressed (change <11)`, the moved count prints `<11` when 1-10, the cohort-before total prints `suppressed` when the removed count is 1-10 (the cohort after the decision prints, as in `waterfall_old_new`). New sheet `nhl_decision_crosstab`; the `nhl_decision` sheet holds the class table and the cohort before/after; sheet `waterfall_nhl_exclude` removed; `waterfall_old_new` is old to after-decision. The DX-03 console line no longer prints totals that would reveal the excluded count.
- Tests: `tests/testthat/test-219-hl-dx-date.R` (in-test fixtures for `Both`, `Include, but don't use TR diagnosis date`, `NHL`, blank; flags, cohort rule before/after, xlsx read via writexl, DX-03, masking). `test 219`, `test tr-histology`, `test cohort`: 0 failures. Parse OK on all changed files. R/88 not run locally (needs the HiPerGator environment).

### Delivered files that change (Phase 220 rerun)
- Patients with Final.Decision NHL leave `gantt_episodes_180` (csv and any xlsx copy) and `confirmed_hl_cohort.rds`, and therefore every cohort-based output that reads the cohort: the R/47 summary tables, the R/14 cohort and everything built on it (R/142 gantt export and detail, R/52, R/53, R/203, the single-source and payer analyses, workbooks and memos that count the cohort). The cohort falls by a count of 1-10.
- Unchanged: patients with `Both` or `Include, but don't use TR diagnosis date`; their dates follow the rules above.
- `tr_hl_dx` / `tr_nhl_dx` (R/193 flags file, gantt columns): the NHL-decision patients show FALSE / TRUE.

### Assumptions (headless run, NHL decision)
- A Final.Decision NHL patient not in the registry flags (NA) is left as NA (they are in the EMM sheet, so this should not occur).
- R/02 still reads decisions for the `first_code` date path; no other R/02 change is needed because cohort membership is built in R/47.
- Phase 220 plan files do not exist yet; the rerun step is recorded in `.planning/phases/220-rerun-chain-and-ac-hand-off-files/220-NHL-DECISION-STEP.md` and in ROADMAP Phase 220.

### PENDING HIPERGATOR (NHL decision)
```r
# module load R/4.5; R --no-save   (repo root; sync first)
source("R/219_cohort_rules_report.R", local = new.env(parent = globalenv()))
```
- Paste back: the `TR crosstab HL=... NHL=...` lines, the `Final.Decision NHL patients reclassified` line (before decision should equal the earlier 9,179 or print `suppressed`; after decision a number) and the `DX-03 OK` line.
- Then (Phase 220): `source("R/88_smoke_test_comprehensive.R", local = new.env(parent = globalenv()))` and confirm the DX-03 check passes.
