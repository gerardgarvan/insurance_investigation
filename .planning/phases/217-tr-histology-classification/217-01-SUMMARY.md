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

## Fix after HiPerGator run 2026-12-09 (sitetype key)
- Symptom: distinct 4-digit sitetype codes 0, Hodgkin range in sitetype 0 of 18, no sitetype description for 101 of 101 registry codes.
- Cause: in `sitetype.icdo3.d20220429.xlsx`, `Histology` is a 3-digit group code (e.g. 965); the full code is `Histology/Behavior` as text (`9650/3`) with `Histology/Behavior.Description`; rows repeat per `Site.recode`. The old lookup read `Histology` as the 4-digit code.
- `R/utils/utils_tr_histology.R`: `prep_sitetype_lookup()` now keys on `Histology/Behavior` with the slash removed (5-digit `96503`, 4-digit `9650`), one description per key. 4-digit description = lowest-behavior-digit key (behavior 3 preferred). 3-digit group description kept as a fallback (`sitetype_match = "group3"`, shown as `<desc> [group]` in the mapped diagnosis). Site ranges kept in `lookup$sites` (`Site.recode`, `Site.Description`). `in_sitetype` in the range table means the 4-digit key is listed (group fallback does not count).
- New `assert_sitetype_coverage()`: R/217 stops if fewer than half of the distinct registry 4-digit codes match sitetype (4-/5-digit key).
- New `disclose_after_counts()`: complementary disclosure in `crosstab_before_after`. Where after differs from before by 1-10 patients, the `after` display (and `after_with_range_proposals`) is masked as `suppressed (change <11)`. If only one cell would be masked, the smallest unmasked cell is masked too (cells sum to a fixed total). With the 2026-12-09 counts, HL only (710 to 712) and neither (129 to 127) are masked; both (11) and NHL only (152) show as counts (difference 0). Console crosstab lines print the masked displays.
- Tests: `test-utils-tr-histology.R` fixture now uses the real format (3-digit `Histology`, `9650/3` text, rows per site); new tests: key built from `Histology/Behavior`, Hodgkin range 9650-9667 found, coverage assertion (fail below half, pass at half), old-format failure caught, disclosure masking. 63 expectations, 0 failures; `test 215` passes; parse OK.
- Unchanged by this fix (2026-12-09 results confirmed correct): HL list 13 to 14 codes, NHL 34 unchanged, crosstab HL only 710 to 712, neither 129 to 127, both 11, NHL only 152. EMM `Final.Decision` has three values (`Both`; `Include, but don't use TR diagnosis date`; `NHL`), one decision per patient. Flag logic uses 4-digit TR codes, not sitetype, so these cannot move.
- ~~Question for the team~~ **CLOSED 2026-12-10 (analyst decision)**: Final.Decision `NHL` = counted as NHL (`tr_hl_dx` FALSE, `tr_nhl_dx` TRUE), so the patient is excluded from the HL cohort. See "Addition 2026-12-10" at the end.
- Disclosure review of the other sheets: `transitions`, `code_level` (n_patients), `hodgkin_range`, `neither_mapped_dx`, `both_final_decision` all use `am_fmt_n` (1-10 shown as `<11`). The `transitions` 2-patient row shows `<11`; with the crosstab `after` masked, that count is no longer derivable. Not partition-masked: `neither_mapped_dx` columns (a patient can have several codes, and no column total is published). Check the printed row counts when the workbook is next reviewed.

## Assumptions (headless run), fix
- Difference 0 is not masked (nothing about moved patients is revealed); only 1-10 differences are.
- Mask label wording is mine; change in `disclose_after_counts()` if the team prefers another.

## PENDING HIPERGATOR
Re-run after the sitetype fix (below). Run steps below and paste back the lines listed.

## HiPerGator steps
```r
# module load R/4.5; R --no-save   (repo root; sync the repo first, including reference/tr_histology_categories.csv)
source("R/217_tr_histology_classification.R", local = new.env(parent = globalenv()))
```
Optional pins (defaults are the four staged files in `/blue/erin.mobley-hl.bcu/tumor_registry_review` and the 2026-11-13 TR flags rds): `Sys.setenv(R217_TR_BOTH_CSV=..., R217_TR_BOTH_EMM=..., R217_TR_NEITHER_CSV=..., R217_SITETYPE_XLSX=..., R217_TRFLAGS_RDS=...)`.

Check and paste back (about 30 lines, all `[R217]` lines). After the sitetype fix, first check:
- `sitetype rows ... distinct 4-digit codes: N` with N above 0 (expect a few hundred), plus 5-digit keys, 3-digit groups, site rows kept.
- `registry codes matched in sitetype: X of Y` (Y about 101; X at least half, else the run stops with a message; paste it).
- `Hodgkin range 9650-9667: codes in sitetype .../18` (was 0) and the proposed-additions count.
- `no sitetype description` in the code-level line (was 101 of 101).
- `crosstab` lines: HL only and neither `after` show `suppressed (change <11)`; both and NHL only show counts.
- Then the items below:
- `before-flags reproduce pinned flags crosstab ...: TRUE`. If FALSE the script prints both crosstabs and stops; paste that.
- `TR code shapes` and `rows where legacy substr(1,4) != normalized hist4` (expect 0).
- `Hodgkin range 9650-9667` line (codes in sitetype, seen in TR, proposed additions) and the `HL=... NHL=...` crosstab lines (before / after / after+proposals).
- `EMM rows ... Final.Decision [..]` lines (counts by label) and `same ID set as EMM`.
- `neither csv` line: 141 rows / 129 IDs expected; `IDs HL or NHL under new lists`.
- `category changed` / `flagged for review` counts. If a `describe_histology unavailable` message appears, the `icdo3_term_215` column is blank; nothing else is affected.
- Outputs: `output/tr_histology_classification_<date>.xlsx` (KEY first) and `output/internal/tr_neither_mapped_dx_<date>.csv` (patient-level, internal only; do not paste).
- After the run: `source("R/88_smoke_test_comprehensive.R", local = new.env(parent = globalenv()))` and confirm the Phase 217 check passes.

## Addition 2026-12-10: NHL Final.Decision closed
- Decision (analyst): `Final.Decision` `NHL` is counted as NHL. `Both` and `Include, but don't use TR diagnosis date` are unchanged.
- `R/217_tr_histology_classification.R`: after the `Final.Decision` counts it builds `flags_dec = apply_nhl_decision_to_flags(flags_after, decisions)` (decisions read from the pinned EMM workbook; no IDs in code). New sheet `crosstab_nhl_decision`: the HL x NHL crosstab before and after the decision (lists = category_new in both). Complementary suppression (`hl_dx_nhl_decision_tables()`, `disclose_after_counts()`): an `after` cell that changes by 1-10 prints `suppressed (change <11)` and the moved count prints `<11`, so it cannot be derived. Where the earlier `crosstab_before_after` sheet masked a cell, the decision sheet masks it too.
- The `crosstab_before_after` sheet (old lists vs new lists) is unchanged and is before the decision.
- Tests: `tests/testthat/test-219-hl-dx-date.R` (one fixture patient per Final.Decision value; masking cases).

### PENDING HIPERGATOR (addition)
```r
# module load R/4.5; R --no-save   (repo root; sync first)
source("R/217_tr_histology_classification.R", local = new.env(parent = globalenv()))
```
- Paste back the `Final.Decision NHL patients moved from HL to NHL only` line and the four `decision HL=... NHL=...` lines.
