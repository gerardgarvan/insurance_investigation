# Summary 223-01: ADI 5-digit fallback comparison (D10)

**Status:** built and verified locally on synthetic data; **PENDING HIPERGATOR** run.

## Changed
- `R/223_adi_zip5_fallback_comparison.R` (new), `R/utils/utils_adi_fallback.R` (new), `tests/testthat/test-223-adi-fallback.R` (new, 28 expectations).
- `R/00_config.R`: `ADI_ZIP5_WEIGHTED_DIR`.
- `R/88_smoke_test_comprehensive.R`: Phase 223 section (structure, reproduction check present, sheets, SKIP when output absent).
- `R/SCRIPT_INDEX.md`: R/223 and utils entries. Not registered in R/39.
- Carry-over: `R/222_insurance_decision_scenarios.R`, `R/utils/utils_insurance_scenarios.R` (`ins_option_b_count_text`), `tests/testthat/test-222-insurance-scenarios.R`.

## Local verification
- `tools/rcheck.sh parse` on all changed .R files: OK. `tools/rcheck.sh test 223` and `test 222`: 0 failed.
- R/223 run end to end on a synthetic encounter file, median CSV, cohort and weighted files (temp dir, env pins): workbook written, KEY first, reach and D10 printed, negative test (missing `zip9_source`) stops with the available names. No HiPerGator data touched.
- R/88 not run locally (needs the full environment); its new checks parse.

## Assumptions (headless run)
- Encounter file `output/encounter_ses_index_<date>.rds` columns (from R/116:356-359, no probe): patient `PATID` (candidates ID, PATID), `ENCOUNTERID`, tier `zip9_source`, `ZIP5`, `adi_natrank`, `adi_natrank_zip5_median`. Resolved at run time; the script stops listing names if any is missing. Cohort file column `ID` (as in R/222).
- Default encounter file = highest date in the file NAME (not mtime); override with `R223_ENC_SES_RDS`. Recorded with pinned TRUE/FALSE on KEY.
- Scope of ADI-03 and ADI-04: tier-4 encounters of confirmed-cohort patients. ADI-01 shows cohort and all.
- Current encounter ADI = `adi_natrank_zip5_median` for tier 4, `adi_natrank` otherwise. Alternative changes tier-4 encounters only. A tier-4 ZIP5 absent from the weighted file (or with a missing value) keeps the current median; counted and reported.
- Low-coverage ZIP5s keep their weighted value; their count is reported. No sensitivity run excluding them.
- Patient ADI = mean over the patient's encounters with a value. Patients "affected" = any tier-4 encounter. The brief's "category at HL diagnosis" is not built (no categories in code; no encounter-to-diagnosis anchoring in this file).
- Weighted-file row counts (5,724 and 1,431) are QC warnings, not stops.
- Workbook UF colours pinned locally in R/223 (utils_pptx.R redefines `UF_BLUE` as #003087).
- Carry-over fix also applies to D09 (same function). The INS04_effect "patients with an insurance change" table in R/222 (line ~394) has the same pattern (both counts plus a `<11` difference) and was not changed; decision needed.

## HiPerGator steps
```r
# interactive session on a compute node, repo root
module load R/4.5
R --no-save
source("R/223_adi_zip5_fallback_comparison.R", local = new.env(parent = globalenv()))
```
Paste back (no full logs):
- The `[R223]` lines (encounter/patient counts, weighted file rows and methods, reproduction check PASS/stop).
- The console blocks `==== ADI-01 reach ====`, `==== D10 ====` (three tables) and `==== QC ====`.
- If it stops: the error line plus about 20 lines.

Then re-run the R/222 carry-over (changed file) and paste back the D07 and D08 blocks:
```r
source("R/222_insurance_decision_scenarios.R", local = new.env(parent = globalenv()))
```
Optional after both: `source("R/88_smoke_test_comprehensive.R", local = new.env(parent = globalenv()))`, paste the Phase 222 and Phase 223 lines and the final count.
