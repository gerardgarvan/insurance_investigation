# R/183 ADI assignment (note for GG; no code changed)

## How R/183 assigns ADI today
- **ZIP per patient:** `pat_zip5` = the most frequent non-missing `zip5_patient` among the patient's **post-anchor** encounters in the pinned R/122 file (`R/183_mice_sensitivity_distance.R` lines ~267-288; ties resolved by `sort(table())` order).
- **Value:** `adi_natrank_median` from `data/reference/zip5_adi_summary.csv` (pin `R183_ADI_CSV`), the unweighted ZIP5 median, joined by that ZIP5 (lines ~366-371, 426). Not read from the R/116 encounter file.
- **For whom:** every patient with at least one post-anchor encounter and a patient ZIP5 found in the summary file; others get NA (the `adi` column is dropped only if NA for all patients, D-07b).
- Consequence: no use of the 9-digit ZIP tiers, the population-weighted value, or the D10 = A rule.

## What reading the patient's ADI from the encounter file would take
- Pin the R/116 encounter RDS (as R/223 does) and read `ID`/`PATID`, `ADMIT_DATE`, `adi_natrank`, `adi_natrank_zip5`, `zip9_source`. Column names must come from a schema probe of that file (none run for R/183).
- Decide the patient rule: for example the mean (or modal-tier value) of `adi_natrank` over post-anchor encounters, using the tier-1/2 value where present and `adi_natrank_zip5` for tier 4. R/219.4 already uses the patient mean over encounters with a value.
- Join by patient `ID` instead of by ZIP5; keep the post-anchor window so exposure timing matches the other covariates.
- Add a check that the old and new `adi` agree for patients whose encounters are all tier 4 under method `median`, then report how many change.

## Outputs that would change
- The `adi` covariate in the MICE sensitivity models, hence the pooled estimates, intervals and any table or memo built from R/183 (distance sensitivity workbook, R/183 summary text).
- Missingness of `adi` (tier-1/2 encounters give a value even when the summary-file ZIP5 does not) and so the imputation counts.
- Nothing upstream of R/183 changes. GG decides whether to switch.
