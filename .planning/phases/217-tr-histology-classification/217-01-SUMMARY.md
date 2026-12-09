# Plan 217-01 SUMMARY: CODE COMPLETE LOCALLY; PENDING HIPERGATOR RUN

## What changed
- Probe used (Task 0): `.planning/schemas/217_tr_histology_schema_20261209.md`.
- `reference/tr_histology_categories.csv` (TR-06): one row per 4-digit code, `category_old`, `category_new`, `note`. Seeded from the old inline lists; only change is `9657` -> HL in `category_new` (TR-01, so `96573` is HL).
- `R/00_config.R`: inline lists removed. `ICD_CODES$hl_histology` / `nhl_histology` = `category_old` (cohort code R/10, R/14 unchanged, so cohort membership does not move). New `ICD_CODES$tr_hl_histology` / `tr_nhl_histology` = `category_new`. New `CONFIG$tr_histology_categories_path`, `CONFIG$tr_review_dir`.
- `R/utils/utils_cancer.R`: `build_tr_lymphoma_flags()` uses the `tr_*` lists.
- `R/utils/utils_tr_histology.R` (new): `normalize_tr_histology_code()` (5-digit, 4-digit, blank, slash and invalid forms), `classify_tr_histology()` (range 9650-9667 and unlisted-lymphoid flags), `tr_flags_from_codes()`, sitetype lookup/description, range table, proposals, mapped-diagnosis frequency.
- `R/217_tr_histology_classification.R` (new): code-level table (TR-02), range check (TR-03), neither-HL-nor-NHL mapping (TR-04), before/after crosstab (TR-05), EMM `Final.Decision` counts. Registered in `R/SCRIPT_INDEX.md` and `R/88`.
- `R/utils/utils_schema_probe.R` (extra task): xlsx probing prints sheet names, row counts and column names only (no first-column labels, no cell values). Date-named columns and character columns shaped like dates (ISO, US, compact, datetime; half or more of non-blank values) list a distinct count only. `out_dir` accepts absolute paths.
- Tests: `tests/testthat/test-utils-tr-histology.R` (45 expectations), `tests/testthat/test-schema-probe.R` (43). Both pass.

## Verification (local)
- `tools/rcheck.sh parse` OK on all changed `.R` files.
- `tools/rcheck.sh test tr-histology` and `test schema-probe`: 0 failures.
- Synthetic harness (mocked DuckDB, fake staged files, run once, not committed) ran R/217 to the end and found one bug (a local named `pick` clashed with `dplyr::pick`), fixed.
- Full suite: 4 failures in `test-205-regimen-dict.R` (BV mono / PD-1 mono labels). They reproduce with the Phase 217 changes stashed when files `20*` run together (cross-file test state), and pass in isolation. Not caused by 217; not fixed here.

## Assumptions (headless run)
- Cohort membership is untouched: cohort code keeps the old lists. `build_tr_lymphoma_flags()` now uses the new lists, so `tr_hl_dx` / `tr_nhl_dx` can change. Downstream consumer to be aware of: the TR-NHL-only exclusion in `R/utils/utils_cohort_rule.R` (R/212 candidate rule, not the committed cohort). **Decision for Gerard**: keep the new lists feeding that rule, or hold until Phase 219.
- Only `9657` was added to the reference. 9656, 9658, 9660, 9666 and any other code in 9650-9667 are NOT added: sitetype cannot be read locally. R/217 lists all 18 codes with sitetype presence and description, and reports a third crosstab column `after_with_range_proposals` (range codes that sitetype describes as Hodgkin). Proposals are reported, not applied.
- NHL list unchanged (UNVERIFIED, D-201-03). `review_flag` in `code_level` marks codes for registry review. Any NHL change is a count, not a decision.
- `Final.Decision` labels are not in the probe (xlsx values are not probed). R/217 does not hard-code any label: it counts whatever values exist, by rows and by patients, and reports patients with more than one distinct decision. The 11 both-HL-and-NHL patients keep their code-based cell in the crosstab; `Final.Decision` is read and counted only, never overridden. The csv `Diagnosis Category` is not used.
- "Before" flags are recomputed from `TUMOR_REGISTRY1/2/3` (`HISTOLOGICAL_TYPE`, `MORPH`; IDs only, no dates) and must reproduce the pinned flags rds crosstab (same default as R/216) or the script stops. Control totals (HL only 710, neither 129, both 11, NHL only 152) are compared by reading the pinned rds at run time, not typed into code; confirm them in the printed lines.
- Matching is on 4-digit histology (as before). `BEHAV` is not used for classification.
- Sitetype description for a code: the 4-digit `Histology.Description`; the 5-digit label is used for the neither-patients mapping when the behavior digit is listed.
- Code lists: `dx_code` shapes seen (5-digit, one 4-digit, blank) are all handled; any other shape is counted as "unrecognised code format".

## PENDING HIPERGATOR
Run steps below and paste back the lines listed.

## HiPerGator steps
```r
# module load R/4.5; R --no-save   (repo root; sync the repo first, including reference/tr_histology_categories.csv)
source("R/217_tr_histology_classification.R", local = new.env(parent = globalenv()))
```
Optional pins (defaults are the four staged files in `/blue/erin.mobley-hl.bcu/tumor_registry_review` and the 2026-11-13 TR flags rds): `Sys.setenv(R217_TR_BOTH_CSV=..., R217_TR_BOTH_EMM=..., R217_TR_NEITHER_CSV=..., R217_SITETYPE_XLSX=..., R217_TRFLAGS_RDS=...)`.

Check and paste back (about 30 lines, all `[R217]` lines):
- `before-flags reproduce pinned flags crosstab ...: TRUE`. If FALSE the script prints both crosstabs and stops; paste that.
- `TR code shapes` and `rows where legacy substr(1,4) != normalized hist4` (expect 0).
- `Hodgkin range 9650-9667` line (codes in sitetype, seen in TR, proposed additions) and the `HL=... NHL=...` crosstab lines (before / after / after+proposals).
- `EMM rows ... Final.Decision [..]` lines (counts by label) and `same ID set as EMM`.
- `neither csv` line: 141 rows / 129 IDs expected; `IDs HL or NHL under new lists`.
- `category changed` / `flagged for review` counts. If a `describe_histology unavailable` message appears, the `icdo3_term_215` column is blank; nothing else is affected.
- Outputs: `output/tr_histology_classification_<date>.xlsx` (KEY first) and `output/internal/tr_neither_mapped_dx_<date>.csv` (patient-level, internal only; do not paste).
- After the run: `source("R/88_smoke_test_comprehensive.R", local = new.env(parent = globalenv()))` and confirm the Phase 217 check passes.
