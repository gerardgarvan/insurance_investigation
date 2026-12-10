# Proposed Analytic Manual insertion: Domain: Date of Birth (dated 2026-12-10)

Insertion only. No existing Analytic Manual text is deleted or replaced. Counts are placeholders for GG to fill from the HiPerGator run of `R/218_1_dob_discrepancy_table.R`.

## Cleaning rule as implemented (Phase 218, D-AGE-1 closed 2026-12-10)
- Age comes from `DEMOGRAPHIC.BIRTH_DATE` only. Registry birth dates are not used to calculate age.
- A masked birth date (1900-01-01) gives age 90, meaning 90 or older. A derived or registry age from 90 to 120 is capped at 90. A derived age below 0 or above 120 is missing. Registry age 200 is read as 90 and 999 as missing. No age above 90 exists in any output.
- `TUMOR_REGISTRY2.BDATE` holds a birth year that the ingest read as a day count; it is read as a birth year only (no full date exists for that source).

## Date-of-birth discrepancies between sources (Unresolved Issues, item 1)
- Sources compared: DEMOGRAPHIC.BIRTH_DATE, TUMOR_REGISTRY1.DATE_OF_BIRTH, TUMOR_REGISTRY2.BDATE (year), TUMOR_REGISTRY3.BDATE. A masked (1900) value is not a discrepancy.
- Three levels are reported so the team can choose: full dates differ (`dob_diff_any`); birth years differ (`birth_year_diff`); birth years differ by more than one year (`birth_year_diff_gt1`).
- Patients with DEMOGRAPHIC vs TR1/TR2 birth years more than one year apart (Phase 218 flag `tr_demo_dob_conflict`): [N, from run].
- Patients with `dob_diff_any`: [N] (cohort [N]). `birth_year_diff`: [N] (cohort [N]). `birth_year_diff_gt1`: [N] (cohort [N]).
- Negative age at diagnosis: [N] patients (cohort [N]); [N] of them also have a DOB discrepancy.

## Where the table lives (Unresolved Issues, item 2)
- Patient-level table (ID, DOB from every source and the source, diagnosis dates and their sources, confirmed HL date and path, registry-recorded ages): `output/internal/dob_discrepancy_table_<YYYYMMDD>.xlsx` on /blue. It is patient-level and does not leave HiPerGator.
- Aggregate counts (small cells shown as `<11`): `output/218_1_dob_discrepancy_summary_<YYYYMMDD>.xlsx`.
- Script: `R/218_1_dob_discrepancy_table.R` (GSD Phase 218.1).
