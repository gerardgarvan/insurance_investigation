# Plan 218-01 SUMMARY: INCOMPLETE (PENDING HIPERGATOR for Tasks 5-6)

## What changed
- `R/utils/utils_age_masking.R`: `age_dob_masked` (Date, "01JAN1900", "1900", ISO, YYYYMMDD), `age_dob_to_date`, `age_clean_tr_age` (200 -> >89, 999 -> missing), `age_category` (with ">89"), `age_derive_dx` (options a/b), `age_option_diff`, `age_assert_no_numeric_over89`, `age_summary_row`.
- `R/00_config.R`: `AGE_MASK_OPTION` (default "a", env `R218_AGE_MASK_OPTION`).
- `tests/testthat/test-218-age-masking.R`: 30 expectations, all pass locally.
- `R/218_dob_age_masking_audit.R`: Part 1 (DEMOGRAPHIC masked n vs 215) written, parse-checked, not run (needs DuckDB).
- Findings: see `218-CONTEXT.md` (DOB sources in R/14, 142, 52, 29; "age set to 90" in the gantt exports).

## Not done
- AGE-01 TR DOB origin, AGE-06 before/after table, D-AGE-1 patient count: need TR column names (no probe).
- Callers not rewired (changes delivered outputs; needs D-AGE-1 decision).
- D-AGE-1 left open for the team.

## Assumptions (headless run)
See `218-CONTEXT.md`.

## HiPerGator steps
```r
# module load R/4.5; R --no-save   (repo root)
source("R/00_config.R", local = new.env(parent = globalenv()))
source("R/utils/utils_schema_probe.R")
probe_inputs("218_tr_age", tables = c("TUMOR_REGISTRY1","TUMOR_REGISTRY2","TUMOR_REGISTRY3"))
```
- Paste back: the probe lines for the DOB and AGE_AT_DIAGNOSIS columns of each TR table (names, types, NA counts, level counts for 200/999); about 20 lines. Then commit `.planning/schemas/218_schema_<date>.md`.
```r
source("R/218_dob_age_masking_audit.R", local = new.env(parent = globalenv()))
```
- Check: `dob_masked` line says n=215 reproduced (else paste the two numbers). Part 2 prints BLOCKED until the probe fixes `C_TR_DOB` / `C_TR_AGE`.
