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

## Addition 2026-12-10: registry age cleaning and tr_demo_dob_conflict (PROPOSED RULE, pending team confirmation)
- HiPerGator check 2026-12-10: registry age at diagnosis = DEMOGRAPHIC-derived age in 1,073 of 1,092 comparable registry records; 19 differ, 12 by more than 5 years. Of the 12: 2 TUMOR_REGISTRY2 rows have a negative DXAGE (two different values, not a code); 10 (7 TUMOR_REGISTRY1, 3 TUMOR_REGISTRY2) have a registry birth year more than one year from the DEMOGRAPHIC birth year. 11 of the 12 are HL records.
- `R/utils/utils_age_masking.R`: `age_clean_tr_age()` treats negative ages and ages above 120 (other than 200 and 999) as missing (`AGE_TR_MAX_PLAUSIBLE`). New `age_tr_demo_dob_records()`, `age_tr_demo_dob_conflict_ids()`, `age_tr_demo_dob_conflict_counts()`: flag `tr_demo_dob_conflict` when a TR1 (year of DATE_OF_BIRTH) or TR2 (year recovered from BDATE day count) birth year differs from the unmasked DEMOGRAPHIC birth year by more than one year. Masked years and TUMOR_REGISTRY3 are skipped. Years only, no dates or ages returned.
- `R/218_dob_age_masking_audit.R`: new sheet `tr_demo_dob_conflict` (records compared, records in conflict, patients flagged, by table and ANY; `<11` suppression; TR3 shown as skipped); `tr_masks` gains `age_negative` and `age_implausible_gt120`; AGE01_notes records the proposed rule.
- Tests: `tests/testthat/test-218-dob-conflict.R` (new). `test-218-age-masking.R` allow-list for BDATE readers now includes `utils_hl_dx_date.R` (loader passes BDATE to `age_tr_birth_year()` only).
- Status: proposed rule, not confirmed by the team. Cohort membership unchanged.

### Assumptions (headless run, addition)
- "Differs by more than one year" = absolute difference of integer years greater than 1 (`AGE_DOB_CONFLICT_YEARS`).
- Registry ages 90-120 stay ">89"; only values above 120 other than 200 and 999 become missing.
- DEMOGRAPHIC year-only or non-parsable dates are compared by the year `age_dob_year()` returns; masked (1900) and NA are skipped.
- Column names (TR1 DATE_OF_BIRTH, TR2 BDATE, DEMOGRAPHIC BIRTH_DATE) are from probe `.planning/schemas/218_tr_age_schema_20261209.md` and 184.

### HiPerGator steps (addition)
```r
# module load R/4.5; R --no-save   (repo root; sync first)
source("R/218_dob_age_masking_audit.R", local = new.env(parent = globalenv()))
```
- Paste back the lines starting `tr_demo_dob_conflict` (3 lines) and the `tr_masks` columns `age_negative`, `age_implausible_gt120` for TUMOR_REGISTRY2.
- Expect about 10 flagged patients (7 TR1, 3 TR2 records) if the check is reproduced; shown as `<11` when 1-10.
