# Phase 222 input schema: PENDING (no probe covers these files yet)

Phase 222 reads three delivered files that no `.planning/schemas/` probe describes: R/60 `payer_resolved_detail_all.csv`,
R/60 `payer_resolved_impact_all.csv`, and R/14 `hl_cohort.csv`. `confirmed_hl_cohort.rds` (column `ID`) is covered by
`203_schema_inputs_20261114.md`. ENCOUNTER columns used are those already validated in R/60 (`ID`, `ADMIT_DATE`, `SOURCE`,
`PAYER_TYPE_PRIMARY`, `PAYER_TYPE_SECONDARY`).

Column names in R/222 come from the code that writes the files (R/60:238-262 and 318-323, R/14:560-590), held as constants
in R/222 Section 1. They are unconfirmed against real files until this probe is run on HiPerGator:

```r
# module load R/4.5; R --no-save   (repo root)
source("R/00_config.R")
probe_inputs("222",
  files  = c("output/tables/payer_resolved_detail_all.csv",
             "output/tables/payer_resolved_impact_all.csv",
             "output/cohort/hl_cohort.csv"),
  tables = "ENCOUNTER")
```

Paste back nothing from it unless R/222 stops with a "lacks required column(s)" message; then paste that line and the
`## ` header lines of the probe output for the named file. The probe writes `.planning/schemas/222_schema_<date>.md`
(names, types, counts only; 1-10 shown as `<11`); rename this PENDING file after it exists.
