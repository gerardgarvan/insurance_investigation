# Phase 218 CONTEXT: DOB source and >89 age masking (brief Phase C)

Brief: `.planning/prompts/MILESTONE_am_conformance_tr_dx.md` (Phase C, AGE-01..06, D-AGE-1).

## DOB sources found in code (AGE-01, code trace only)
- Cohort age: `R/14_build_cohort.R` 125 (`BIRTH_DATE` from DEMOGRAPHIC) and 448-477: `age_at_dx` from `interval(BIRTH_DATE, first_hl_dx_date)`, valid range 0-120, `AGE_GROUP` top level `65+`. A 1900 DOB gives first_hl_dx_date NA only if dx is nullified; otherwise an age of about 114 passes the 0-120 check. Plausible origin of the "114" patients; to be confirmed with counts on HiPerGator.
- Gantt exports: `R/142_gantt_180_export.R` 190-211 and `R/52_gantt_v2_export.R` 288-300 read DEMOGRAPHIC.BIRTH_DATE; masked 1900 patients get "age set to 90" (a numeric age). `R/29_first_line_and_death_analysis.R` 111-137 computes `age_at_treatment` with no mask handling.
- Not found in code: any TR `DATE_OF_BIRTH` use. The DOB inside the "TR analysis file" is untraced (needs the probe below).
- TR `AGE_AT_DIAGNOSIS` loaded as integer for TR1 only (`R/01_load_pcornet.R` 266-272); sentinel 200 noted there; the loader flags >120 invalid only for TR1 (531-543), so 200 is flagged invalid there but 90-120 would pass.

## Decisions / assumptions
- D-AGE-1 not decided. `AGE_MASK_OPTION` in `R/00_config.R` (env `R218_AGE_MASK_OPTION`, default "a").
- Callers (R/14, R/142, R/52, R/29) are NOT yet rewired. Rewiring changes delivered outputs and needs a HiPerGator rerun, so it is a follow-up task after the probe and the D-AGE-1 decision.

## Assumptions (headless run)
- Under option "a", a masked-DOB patient with a valid numeric TR age uses it; unmasked-DOB patients always use DEMOGRAPHIC.BIRTH_DATE (AGE-02 single source), even if a TR age exists.
- Any TR age >89 other than 200 is treated as ">89"; negative or 999 or NA is missing.
- An unmasked DOB giving a calculated age >89 is shown as ">89" (never numeric).
- Categories: 0-17, 18-39, 40-64, 65-89, >89, Unknown (the existing `65+` splits at 89).
- TR2 bare-year DOB: year 1900 = masked; any other bare year gives no Date (no day/month invented).
- Local test of the n=215 reproduction is impossible; it is a HiPerGator check.
