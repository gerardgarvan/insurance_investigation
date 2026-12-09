# Plan 218-03 SUMMARY: TR2/TR3 BDATE fix (INCOMPLETE: PENDING HIPERGATOR rerun)

## What changed
- `R/utils/utils_age_masking.R`: `age_tr_birth_year()` (days since 1899-12-30 = birth year; recovered 1900 = mask; returns integer year + mask flag only, never a Date or day-level age), `age_tr_year_band()` (year-level >89 "certain" = difference >= 91, "possible" = difference == 90; flags only), `age_assert_no_tr_bdate_age()`.
- `tests/testthat/test-218-age-masking.R`: 6 new tests (recovery, mask, NA/numeric/out-of-range, no Date returned, year band, assertion, and a source scan that no R script outside ingest/probes/R/218 references `BDATE`). `tools/rcheck.sh test 218`: 0 failures; parse OK on all three files.
- `R/218_dob_age_masking_audit.R` Part 2: TR2 and TR3 use the helper (no date, no DOB-derived age). DEMOGRAPHIC pull moved before the TR loop. New sheet `tr_bdate_daycount` and console lines: masked years, recovered year = DEMOGRAPHIC year (of rows with an unmasked DEMOGRAPHIC DOB), differs, corrected >89 (certain / possible, DXAGE 200 / 999), and a TR3 stored-year-1905 test. Assertion: registry age never from TR2/TR3 BDATE (DXAGE with 200 / 999 rules).
- `AGE01_notes` sheet updated (AGE-01 resolved, ingest line, limitation).

## AGE-01: RESOLVED (two causes of implausible ages)
- 1900 mask in `DEMOGRAPHIC.BIRTH_DATE`: 207 cohort patients, raw maximum age 124.
- `TUMOR_REGISTRY2.BDATE` is a birth year read as a spreadsheet day count: all 404 rows stored as year 1905; 376 of 384 rows with an unmasked DEMOGRAPHIC DOB have day count from 1899-12-30 equal to the DEMOGRAPHIC birth year (rest differ by a year or more); 60-year origin shift tested and rejected. The earlier R/218 result (348 of 353 TR2 patients with DOB-derived age >89, zero masked) is an artifact.
- Kept from earlier: n=215 reproduced; option a 189 above 89, option b 207, differing for 18.

## Ingest (documented, not changed)
- Line: `R/utils/utils_dates.R:114-119` (Attempt 4, Excel serial: a bare 4-digit string such as "1950" fails ISO parse, passes `numeric_vals > 1 & < 100000`, and `excel_numeric_to_date()` returns ~1905). Called from `R/01_load_pcornet.R:515-521`, where `^BDATE$` is in the date-column regex.
- `R/03_duckdb_ingest.R:179-186` then stores the Date; only dates before 1900 are set to NA, so 1905 is kept.
- **Follow-up task (not this phase):** exclude `BDATE` of TR2/TR3 from `date_cols` in R/01, keep as character, add integer `BIRTH_YEAR` (1900 = masked -> NA with a mask flag), rebuild DuckDB, then drop the day-count recovery. Needs a HiPerGator rebuild.

## Limitation
- For patients with a masked birth date and no valid registry age, "above 89 at diagnosis" is an assumption: the mask is based on age at report creation, not age at diagnosis.

## Assumptions (headless run)
- Year-level >89 uses year(dx) minus birth year: difference >= 91 certain, == 90 possible (reported separately); no numeric age output.
- Valid recovered year range 1901-2100; other values -> NA, not masked.
- "Same problem" for TR3 = every non-NA stored BDATE year is 1905; the match rate to DEMOGRAPHIC is reported with it (small counts print `<11`).
- Row counts for the BDATE test, patient counts for >89.
- New summary file used instead of editing 218-02-SUMMARY.md (executed plan).

## HiPerGator steps
```r
# module load R/4.5; R --no-save   (repo root)
source("R/00_config.R", local = new.env(parent = globalenv()))
source("R/218_dob_age_masking_audit.R", local = new.env(parent = globalenv()))
```
- Paste back: the `BDATE day-count test`, `corrected >89` and `same problem` lines for TUMOR_REGISTRY2 and TUMOR_REGISTRY3, the `assertion passed` line, and the earlier `n=215` through `D-AGE-1` lines (about 20 lines), or the error plus 20 lines.
- Check: TR2 masked years, recovered = DEMOGRAPHIC year ~376 of 384 rows; `assertion passed`; workbook has sheet `tr_bdate_daycount`.
