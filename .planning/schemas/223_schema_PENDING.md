# Schema probe PENDING for Phase 223 (ADI fallback, D10)

Run on HiPerGator (interactive R, `module load R/4.5`, from the repo root). Replace `<DATE>` with the encounter SES file date actually delivered and `<WEIGHTED_FILE>` with the path of the population-weighted ZIP5 ADI file (GG to supply). Paste the written `.planning/schemas/223_schema_<date>.md` sections back.

```r
source("R/utils/utils_schema_probe.R")
probe_inputs(
  "223",
  files = c(
    "output/encounter_ses_index_<DATE>.rds",
    "data/reference/zip5_adi_summary.csv",
    "<WEIGHTED_FILE>",
    "output/cohort/confirmed_hl_cohort.rds"
  )
)
```

Needed from the probe: encounter file columns (ID, ZIP5, zip9_source values, adi_natrank, adi_natrank_zip5_median), median file columns, weighted file columns and any weight/vintage/method columns.
