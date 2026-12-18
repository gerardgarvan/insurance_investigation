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

## Addition 2026-12-10: registry age cleaning and tr_demo_dob_conflict (was PROPOSED RULE; D02 decided option B 2026-12-18: reported, no rule applied)
- HiPerGator check 2026-12-10: registry age at diagnosis = DEMOGRAPHIC-derived age in 1,075 of 1,092 comparable registry records; 17 differ, 10 by more than 5 years. The 10 (7 TUMOR_REGISTRY1, 3 TUMOR_REGISTRY2) have a registry birth year more than one year from the DEMOGRAPHIC birth year. Separately, 2 TUMOR_REGISTRY2 rows have a negative DXAGE (two different values, not a code); they are counted outside the comparable total. (Corrected 2026-12-10 from an earlier "1,073 / 19 / 12"; the HL share of the 10 is not restated here.)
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

## Decision 2026-12-10: D-AGE-1 CLOSED (analyst) -- numeric-90 rule
- Rule: age comes from `DEMOGRAPHIC.BIRTH_DATE` only. A masked birth date is stored as the number 90 (meaning 90 or older). A derived or registry age from 90 to 120 is capped at 90. Registry 200 is read as 90; 999 is missing. Kept from commit f2af00e: negative registry ages and ages above 120 other than 200 and 999 are missing; `tr_demo_dob_conflict` helpers; `HL_DX_DOB_CONFLICT_SWITCH`. No categorical conversion now.
- Switch: **removed** (not kept with one allowed value). `AGE_MASK_OPTION` and env `R218_AGE_MASK_OPTION` are gone from `R/00_config.R`; options a/b, `age_derive_dx()` and `age_option_diff()` are deleted. A one-value switch would be dead configuration; the rule lives in `age_from_dob()`.
- `R/utils/utils_age_masking.R`: new `age_from_dob(dob, ref_date, fractional = FALSE)` (the one age function; completed years, or days / 365.25 when `fractional = TRUE` for models and the existing `floor()` gantt formula); `age_completed_years()` (uncapped, used by the registry check); `age_assert_max_90()` replaces `age_assert_no_numeric_over89()` (no age above 90); `age_clean_tr_age()` now returns 90 for 200 and for 90-120; `age_category()` kept, unused (90 maps to ">89", above 90 refused); `age_summary_row()` reports max age, n above 89, n equal to 90, n missing.
- A masked birth date gives 90 only when the reference date is not missing (otherwise NA).

### Callers switched to `age_from_dob()`
| Script | Derived column | Basis |
|---|---|---|
| `R/14_build_cohort.R` | `age_at_dx`, `age_at_enr_start`, `age_at_enr_end` (then `AGE_GROUP`) | completed years (was `time_length(interval())`; a masked date gave ~124 and was set to NA) |
| `R/29_first_line_and_death_analysis.R` | `age_at_treatment` (21+ filter; membership unchanged: 90 and the old ~120 are both 21+) | fractional |
| `R/142_gantt_180_export.R` | `age_at_episode` (3 places: episodes, Death, HL Diagnosis rows) | `floor()` of fractional, same formula as before; masked 90 now comes from the helper |
| `R/52_gantt_v2_export.R` | `age_at_episode` (3 places) | same as R/142; R/142 and R/52 give identical values for the same input |
| `R/109_med_admin_dispensing_fix_impact_audit.R` | `age_at_episode` (21+ filter; membership unchanged) | completed years |
| `R/183_mice_sensitivity_distance.R`, `R/184_modality_rate_model.R` | `age_at_anchor` (model covariate) | fractional |
| `R/53_death_date_validation.R` | `age_at_death` in `death_only_investigation` (the death-before-birth day check at line 217 is a date-order check and is unchanged) | fractional |
- Not changed: the naive "before" age in `R/218` (kept as the before comparator); `R/216` and `utils_hl_dx_date.R` (read BIRTH_DATE for counts and years only).

### Delivered columns that change at the Phase 220 rerun (no rerun done here)
- Cohort (R/14 output): `age_at_dx`, `age_at_enr_start`, `age_at_enr_end`, `AGE_GROUP`. The 207 patients with a masked birth date go from NA (age ~124 failed the 0-120 check) to 90, `AGE_GROUP` "65+". Derived ages 91-120 become 90.
- Gantt exports (`gantt_episodes_180`, gantt v2): `age_at_episode`. Masked patients already carried 90; unmasked patients above 90 at the episode now show 90. Other values are unchanged (same fractional formula).
- Modelling outputs from R/183 and R/184 (`age_at_anchor` covariate): masked patients move from ~115-125 to 90, so adjusted estimates may shift.
- `R/53` `age_at_death` (death-only investigation workbook): masked patients show 90.
- R/29 first-line cohort membership and R/109 episode filters are unchanged.

### AGE-06 before / after (rule changed; run R/218 on HiPerGator to fill the PENDING cells)
| Version | Max age | n above 89 | n equal to 90 | n masked birth date |
|---|---|---|---|---|
| before: raw DEMOGRAPHIC DOB at first_hl_dx_date (no mask handling) | 124 | PENDING HIPERGATOR | n/a | 207 |
| before: gantt_episodes_180 `age_at_episode` (HL Diagnosis rows) | PENDING HIPERGATOR | PENDING HIPERGATOR | PENDING HIPERGATOR | 207 |
| after: numeric-90 rule, `age_from_dob()` at first_hl_dx_date | 90 | PENDING HIPERGATOR | 207 masked plus any unmasked 90+ (PENDING for the second part) | 207 |
- Counts 1-10 would show as `<11`. The previous "option a 189 / option b 207 / differ for 18" is superseded.

### Registry vs DEMOGRAPHIC age consistency check (`R/218`, sheet `registry_vs_demog_age`)
- Registry age (TUMOR_REGISTRY1 `AGE_AT_DIAGNOSIS`; TUMOR_REGISTRY2/3 `DXAGE`) vs completed years from `DEMOGRAPHIC.BIRTH_DATE` at the registry diagnosis date (TR1 `DATE_OF_DIAGNOSIS`, TR2/3 `DXDATE`), by table and for ALL. Bands, in order of assignment: registry age missing; 200 or 999; negative or implausible (below 0 or above 120); demographic date masked with a valid registry age; missing (no usable demographic or diagnosis date); same; differs by 1 year; 2-5 years; more than 5 years. Rows and distinct patients; 1-10 shown as `<11`; when exactly one comparable band is suppressed the smallest other comparable band is also suppressed ("suppressed"); the comparable total is always shown.
- Console: one line per table plus ALL, starting `age check`.
- Expected from the 2026-12-10 HiPerGator check: 1,075 of 1,092 comparable records the same, 17 differ, 10 by more than 5 years, plus 2 negative-registry-age records counted separately (ALL line). PENDING HIPERGATOR: reproduce.

### Assumptions (headless run, decision update)
- Switch removed rather than kept with one value (reason above).
- Derived ages above 120 and below 0 stay missing (as R/14 did); only 90-120 is capped.
- The registry-vs-demographic comparison uses uncapped completed years, so a registry age of 95 compares equal to a computed 95.
- Registry ages 90-120 are valid for the comparison; 200 and 999 are their own band, not comparable.
- R/142 and R/52 keep their `floor(days / 365.25)` basis (fractional helper) so unmasked values do not change at birthdays; R/14 and R/109 use completed years as they did.
- Local checks: Rscript parse of every changed .R file and `tools/rcheck.sh test 218` (85 expectations, 0 failed). R/88 and R/218 were parse-checked only (data on HiPerGator).

### HiPerGator steps (decision update)
```r
# module load R/4.5; R --no-save   (repo root; sync first)
source("R/218_dob_age_masking_audit.R", local = new.env(parent = globalenv()))
```
- Paste back: the 4 lines starting `age check` (TR1, TR2, TR3, ALL), the `AGE-06 before/after:` lines (3), and the line `cohort patients with a masked birth date carrying 90` (expect 207).
- Phase 220 rerun (CHAIN-01): R/14 and the chain through R/142 and R/52, then R/183, R/184 and R/53 as the chain requires, so the delivered age columns above reach the outputs.
