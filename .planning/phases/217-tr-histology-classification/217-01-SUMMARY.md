# Plan 217-01 SUMMARY: INCOMPLETE (PENDING HIPERGATOR)

## What was done
- CONTEXT and PLAN written. No code changed: probes for `tr_both` and `sitetype` are not in `.planning/schemas/`.

## PENDING HIPERGATOR
Fill in the two staged file paths, then run the probe below. Paste back the console output, then commit/sync the generated `.planning/schemas/217_schema_<date>.md`.

## Assumptions (headless run)
See `217-CONTEXT.md`.

## HiPerGator steps
```r
# module load R/4.5; R --no-save   (repo root)
source("R/00_config.R", local = new.env(parent = globalenv()))
source("R/utils/utils_schema_probe.R")
probe_inputs("217_tr_histology",
  files = c("<path to tr_both file>", "<path to sitetype file>"))
```
- If the files are xlsx, list sheet names too; add the three TR tables as DuckDB tables: `tables = c("TUMOR_REGISTRY1","TUMOR_REGISTRY2","TUMOR_REGISTRY3")` (see `probe_inputs` signature).
- Check: both files report FOUND, with column names, the code column format (4 vs 5 digit) and `sitetype` description column. Paste back: the probe's printed lines, about 20.
- Then rerun phase 217 execution; the script run later will need: `source("R/217_tr_histology_classification.R", local = new.env(parent = globalenv()))` and checks on crosstab control totals 710 / 129.
