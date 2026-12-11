# Plan 222-01 SUMMARY: insurance tier scenarios (D07, D08, D09)

**Status:** code complete and verified locally on synthetic data. **PENDING HIPERGATOR** (first real run, S0 reproduction, numbers). Plan marked incomplete in STATE.md until the run is pasted back.

## What changed
- `R/utils/utils_payer.R`: `classify_payer_tier()` and `classify_payer_tier_dt()` take optional `amc_lookup` (default `AMC_PAYER_LOOKUP`) and `category_recode` (default `NULL`). No existing caller changes. Mapping constants untouched.
- `R/utils/utils_insurance_scenarios.R` (new): scenario definitions, code discovery, same-day resolution, anchor mode, change counts, suppressed cross-tab.
- `R/222_insurance_decision_scenarios.R` (new): read-only workbook script; not in R/39.
- `tests/testthat/test-222-insurance-scenarios.R` (new); R/88 Phase 222 checks; `R/SCRIPT_INDEX.md` (script and utils rows).
- `.planning/schemas/222_schema_PENDING.md`, `222-01-PLAN.md`, this file.

## INS-02 answer (from the code)
- Same-day order, lowest rank wins: Medicaid 1, Medicare 2, Private 3, Other govt 4, Other 5, Self-pay 6, Uninsured 7, Missing 8 (`TIER_MAPPING`, R/00_config.R:1585).
- Remap happens before the same-day choice: each encounter is mapped to category and tier first (`classify_payer_tier_dt`), then R/60 picks the lowest rank per patient-day (FLM source or 93/14 forces Medicaid).
- Self-pay (6) sits next to Uninsured (7); Other govt (4) next to Other (5). Merging either pair changes a day's label, not which other tier wins. Military to Private (3) can change a day's winner when the day has no Medicaid, Medicare or Private encounter.
- Anchors and `PAYER_TRANSITION` do not use the same-day step: they are encounter-count modes of payer category (alphabetical tie-break), so a remap affects them through counts and the tie-break.

## Anchors and change definition found
- Anchors: `PAYER_CATEGORY_PRIMARY`, `PAYER_CATEGORY_AT_FIRST_DX` (R/02, +/-30 d), `PAYER_AT_CHEMO`, `PAYER_AT_RADIATION`, `PAYER_AT_SCT` (R/11, +/-30 d); delivered in `output/cohort/hl_cohort.csv` (R/14). "Overall modal" = `PAYER_CATEGORY_PRIMARY`; there is no separate "ever" definition.
- Insurance change: `PAYER_TRANSITION` (R/02 4e), 2+ distinct payer categories over valid encounters. Number of changes = distinct categories - 1.

## Verification (local)
- `tools/rcheck.sh parse` OK: R/222, utils_insurance_scenarios, utils_payer, R/88, the test file.
- `tools/rcheck.sh test 222`: 0 failures, 0 skipped (defaults unchanged; globals unchanged; dplyr and data.table variants agree; code 81 alone and with a private code; Other govt alone and with Medicaid; 311 vs non-311 military; self-pay -> uninsured change disappears under S1; vectorised same-day equals the R/60 expression on random data; suppression of cross-tab cells and differences).
- Synthetic end-to-end run (stubbed DuckDB, fixtures built with the same helpers, not committed): S0 reproduction passed, 9 sheets, KEY first, QC all PASS, console blocks printed. This proves plumbing only, not agreement with real R/60 output.
- Full testthat suite: see "Regression" below.

## Assumptions (headless run) - confirm on the first run
1. **Military codes (S3):** codes observed in ENCOUNTER that start with `31` (the brief's "31x family") plus any code whose lookup comment says TRICARE/CHAMPUS/military/defense (today only 311). VA (32, Department of Veterans Affairs) is not military here. 312 and 313 (if present) are included because they are in the 31x family. The script prints the list. S3b (31x only) is produced only if it differs; with this definition it will not.
2. **S0 reproduction basis:** R/60 `payer_resolved_detail_all.csv` and `payer_resolved_impact_all.csv` (all encounters, row-for-row) and `hl_cohort.csv` anchors for the cohort. These files are overwritten on each run of R/60 and R/14, so the pins default to undated paths and KEY records `pinned TRUE/FALSE`. If R/14 ran before the Phase 219 diagnosis-date change, `PAYER_CATEGORY_AT_FIRST_DX` may differ and the script stops; pin `R222_HL_COHORT_CSV` to a current file.
3. **Cohort:** `output/confirmed_hl_cohort.rds` IDs; every cohort ID must be present in `hl_cohort.csv` or the script stops. Reported tables use cohort encounters only; military code discovery and the S0 reproduction use all encounters.
4. **Columns unconfirmed by a probe:** `payer_resolved_detail_all.csv` (`ID`, `ADMIT_DATE`, `resolved_payer`), `payer_resolved_impact_all.csv` (`category`, `n_patient_dates_after`), `hl_cohort.csv` (anchor, date and `PAYER_TRANSITION` columns). Names come from the writing code. A missing name stops the script with the probe call.
5. **Change counts:** patients with no valid payer record count as 0 changes (as `PAYER_TRANSITION` coalesces to 0). Distribution buckets: 0, 1, 2, 3, 4 or more.
6. **"Patients affected":** patients with at least one cohort encounter whose effective payer code is in the affected set (D07 code 81; D08 current category Other govt; D09 military codes not already Private). Patients with a changed patient-day are reported separately on INS03.
7. **Suppression of differences:** a difference of 1-10 prints `<11 (increase|decrease)`; a difference is `suppressed` when either side is a hidden cell. A difference of 1-10 is still derivable when both totals print (totals of 11+ always print, per the rule). Confirm this is acceptable.
8. **Scenario mechanics:** S2 recodes the category after lookup and prefix rule, so prefix-mapped Other govt codes (e.g. 4x, non-311 31x when not S3) also move. In S4 military codes go to Private first; the remaining Other govt then fold into Other. 93/14 and FLM overrides still apply in every scenario.
9. **Self-pay codes** are every lookup entry labelled Self-pay (only 81). An unlisted 8x code stays Uninsured by the prefix rule in every scenario.
10. Inventory descriptions are the comments on the `AMC_PAYER_LOOKUP` entries in R/00_config.R (read at run time); codes that reach a tier by prefix show "no description in the lookup".
11. Pins use undated defaults, not dated ones (see 2). No patient-level output is written, so no `output/internal/` file exists.

## HiPerGator steps
```r
# interactive session, repo root: module load R/4.5; R --no-save
# 1. Optional but recommended (confirms column names; see .planning/schemas/222_schema_PENDING.md)
source("R/00_config.R")
probe_inputs("222",
  files  = c("output/tables/payer_resolved_detail_all.csv",
             "output/tables/payer_resolved_impact_all.csv",
             "output/cohort/hl_cohort.csv"),
  tables = "ENCOUNTER")
# 2. Run (read-only). Optional pins: R222_COHORT_RDS, R222_R60_DETAIL, R222_R60_IMPACT, R222_HL_COHORT_CSV, R222_DATE
source("R/222_insurance_decision_scenarios.R", local = new.env(parent = globalenv()))
```
Paste back:
- All lines starting `[R222]` (about 20): cohort N, S0 reproduction counts, military list, per-scenario patient-days, anchor reproduction line.
- The three console blocks `==== D07 ====`, `==== D08 ====`, `==== D09 ====`, plus the `D09 variant / S4` block.
- If it stops: the error and about 20 lines above it. A stop on "does not reproduce" prints counts only (no IDs).
- Check: QC sheet rows all PASS; workbook at `output/222_insurance_decision_scenarios_<date>.xlsx`.
- Then (optional) `source("R/88_smoke_test_comprehensive.R", local = new.env(parent = globalenv()))`; paste only failing Phase 222 lines.

## Regression
- Full local suite (`tools/rcheck.sh test`, 54 files): 4 failures, all in `test-205-regimen-dict.R` (lines 181-203, regimen classification for brentuximab / immunotherapy). That code path does not touch payer code; not re-run at baseline here. 0 errors; 0 failures in the 222 file. Report separately from this plan.

## Note 2026-12-11: first HiPerGator run, hl_cohort.csv covers an older cohort (ds_A2)

- Run reached the anchor step: confirmed cohort N = 9,179; ENCOUNTER rows 1,983,780; cohort encounters 1,933,783.
- S0 vs R/60: 1,017,029 patient-days, 0 differences (hard check passed).
- Only military code observed: `311` (31x family and lookup-labelled give the same set, no S3b). Self-pay code in lookup: `81`.
- Stopped because 547 confirmed-cohort patients are absent from `output/cohort/hl_cohort.csv`.
- Schema probe `.planning/schemas/222_schema_20261211.md` was written on HiPerGator and is not in this working copy (not invented here). Facts from it: `hl_cohort.csv` has 8,770 rows (one per ID), 97 columns, incl. `PAYER_CATEGORY_PRIMARY`, `PAYER_CATEGORY_AT_FIRST_DX`, `PAYER_TRANSITION`, `PAYER_AT_CHEMO`, `PAYER_AT_RADIATION`, `PAYER_AT_SCT`, `first_hl_dx_date`, `FIRST_CHEMO_DATE`, `FIRST_RADIATION_DATE`, `FIRST_SCT_DATE`, `SOURCE`. It is the R/14 file from before the v3.15/v3.16 cohort rule; regenerated only after the chain rerun (Phase 220, on hold).
- Change: no stop on this mismatch. Population rule:
  - Full confirmed cohort: INS-01 to INS-03, insurance-change measure (`PAYER_TRANSITION` definition, computed from encounters alone), `PAYER_CATEGORY_PRIMARY`.
  - Overlap (in both files): `PAYER_CATEGORY_AT_FIRST_DX`, `PAYER_AT_CHEMO/RADIATION/SCT` (need hl_cohort.csv dates), and the S0 anchor check.
  - Stop only if overlap is zero or below `R222_MIN_OVERLAP` (default 0.5) of the cohort (`ins_population_overlap()` in utils_insurance_scenarios.R).
  - S0 anchor differences vs stored file: per-anchor counts on the QC sheet, WARN not stop.
  - KEY lists the five population counts; anchor sheets carry a `population` column; D07/D08/D09 carry an "N each number is based on" row.
  - D09 states plainly when option A changes nothing and lists other 3x codes with descriptions and suppressed counts.
- Tests: `test-222-insurance-scenarios.R` (overlap case, encounter-only change measure); R/88 Phase 222 checks updated (WARN allowed on overlap/stored-anchor QC rows).

### Assumptions (headless run)
- The insurance-change measure was already computed from encounters alone; no hl_cohort.csv field needed for it.
- "Other 3x codes" = effective payer codes starting with `3`, not in the military set.

### HiPerGator steps
```r
module load R/4.5
R --no-save
source("R/222_insurance_decision_scenarios.R", local = new.env(parent = globalenv()))
```
Paste back: the `[R222] population:` line, the `S0 anchor comparison` line, and the console blocks printed at the end (`==== D09 plain statement and other 3x codes ====`, `==== population ====`, `==== QC ====`). On error: the message plus about 20 lines.
