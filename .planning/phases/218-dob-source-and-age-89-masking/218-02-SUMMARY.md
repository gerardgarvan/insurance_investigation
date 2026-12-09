# Plan 218-02 SUMMARY: INCOMPLETE (PENDING HIPERGATOR for Task 3; Task 4 pending D-AGE-1)

## What changed
- `R/218_dob_age_masking_audit.R` Part 2 implemented (parse OK; `tools/rcheck.sh test 218` 0 failures, helpers unchanged).
- Per TR table (constants from probe): distinct patients with 1900 DOB, DOB NA, `_VALID` false, age 200, age 999, age NA, other age >89, DOB-derived age >89 (own dx date), of which masked DOB / unmasked DOB.
- AGE-06 table: gantt `age_at_episode` (HL Diagnosis rows) and raw DEMOGRAPHIC DOB age, vs option a and option b (max numeric age, n >89, n missing).
- D-AGE-1: count of cohort patients whose age category differs, option a vs b, plus `age_source` and `age_category` by option.
- Workbook `output/internal/age_masking_audit_<date>.xlsx`, KEY leftmost, all counts 1-10 as `<11`.
- Inputs pinned by env var with KEY entries: `R218_COHORT_RDS`, `R218_GANTT_CSV`, `R218_TR_NEITHER_CSV`.

## AGE-01 (from code and probe)
- Code: no script reads TR `DATE_OF_BIRTH` / `BDATE`. Cohort `age_at_dx` comes from DEMOGRAPHIC.BIRTH_DATE (R/14; see `218-CONTEXT.md`).
- `tr_neither_hl_nhl_dx.csv` has `age_at_dx` (character, 64 distinct) and `source_table`; no script in `R/` writes that file. Whether 200 / 999 / >89 appear in it is not known until the run (sheet `tr_neither_age_at_dx`).
- The DOB inside the AM "TR analysis file" is not traceable from code; confirm with the file author.

## Not done
- No result counts yet (no data locally).
- R/14, R/142, R/52, R/29 not switched to `age_derive_dx()`: follow-up pending D-AGE-1 and a rerun (changes delivered outputs; removes "age set to 90").
- D-AGE-1 not decided.

## Assumptions (headless run)
- Cohort = `output/confirmed_hl_cohort.rds` (7,696 per probe 203); dx = `first_hl_dx_date`; DOB = DEMOGRAPHIC.BIRTH_DATE.
- TR age per patient = raw value from the TR row with the earliest TR dx date (TR1 `DATE_OF_DIAGNOSIS`, TR2/3 `DXDATE`).
- TR counts are distinct patients per table, so a patient in two tables counts in each.
- TR2/TR3 `BDATE` are DATE in DuckDB (probe), so year 1900 is detected by year; text "1900" is covered in the helper tests.
- `_VALID` flags are counted, not used to filter.

## HiPerGator steps
```r
# module load R/4.5; R --no-save   (repo root)
source("R/00_config.R", local = new.env(parent = globalenv()))
source("R/218_dob_age_masking_audit.R", local = new.env(parent = globalenv()))
```
- Paste back: the lines from `n=215 ...` through `D-AGE-1: option a vs b ...` (about 20 lines), or the error plus 20 lines.
- Check: `n=215 reproduced`; the three `TUMOR_REGISTRY*` lines; the four AGE-06 lines show no numeric age >89 for the after rows; `wrote output/internal/age_masking_audit_<date>.xlsx`.
- If it stops with `input missing`, set the env var named in the message.
