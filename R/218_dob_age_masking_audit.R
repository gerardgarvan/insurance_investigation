# ==============================================================================
# Script:  218_dob_age_masking_audit.R
# Phase:   218 (AGE-01..06) -- READ-ONLY audit of DOB source and >89 masking
# Purpose: Part 1 (active): DEMOGRAPHIC.BIRTH_DATE masked n (expect 215, AGE-03).
#          Part 2 (BLOCKED until a TR probe exists): TR DOB / AGE_AT_DIAGNOSIS mask counts,
#          before/after age at diagnosis table (AGE-06), D-AGE-1 option a vs b count.
# Inputs:  DuckDB DEMOGRAPHIC (ID, BIRTH_DATE) -- probe .planning/schemas/184_schema_20261016.md.
#          Part 2 needs TUMOR_REGISTRY_ALL DOB / age column names: NOT in any probe, so
#          C_TR_DOB / C_TR_AGE stay NULL and Part 2 stops (see 218-01-SUMMARY.md, probe call).
# Output:  output/internal/age_masking_audit_<date>.xlsx (KEY leftmost; counts only, 1-10 "<11").
# Run:     module load R/4.5; R --no-save
#          source("R/218_dob_age_masking_audit.R", local = new.env(parent = globalenv()))
# ==============================================================================

suppressPackageStartupMessages({ library(dplyr); library(glue); library(openxlsx) })
RUN_DATE <- format(Sys.Date(), "%Y%m%d")

# Constants from the probe (DEMOGRAPHIC only).
C_ID <- "ID"; C_BIRTH <- "BIRTH_DATE"
# TR column names: fill from the 218 probe file, never guess.
C_TR_DOB <- NULL; C_TR_AGE <- NULL

message("--- Phase 218 Part 1: DEMOGRAPHIC masked birth dates ---")
open_pcornet_con()
demog <- DBI::dbGetQuery(pcornet_con, glue(
  "SELECT COUNT(DISTINCT {C_ID}) AS n_all, ",
  "COUNT(DISTINCT CASE WHEN YEAR({C_BIRTH}) = {AGE_MASK_YEAR} THEN {C_ID} END) AS n_masked, ",
  "COUNT(DISTINCT CASE WHEN {C_BIRTH} IS NULL THEN {C_ID} END) AS n_null FROM DEMOGRAPHIC"))
close_pcornet_con()
message(glue("  DEMOGRAPHIC patients {age_fmt_n(demog$n_all)}; dob_masked {age_fmt_n(demog$n_masked)} (AM: 215); BIRTH_DATE NA {age_fmt_n(demog$n_null)}"))
if (isTRUE(demog$n_masked == 215)) message("  n=215 reproduced") else message("  n=215 NOT reproduced: report both numbers")

key <- data.frame(Field = c("Phase", "Run date", "DOB source (AGE-02)", "D-AGE-1 option in use (config)",
                            "D-AGE-1 status", "Part 2 (TR)", "Suppression"),
                  Value = c("218 (AGE-01..06)", RUN_DATE, "DEMOGRAPHIC.BIRTH_DATE", AGE_MASK_OPTION,
                            "OPEN: team decision; counts for both options reported in Part 2",
                            if (is.null(C_TR_DOB) || is.null(C_TR_AGE)) "BLOCKED: no TR probe" else "run",
                            "counts 1-10 shown as <11"))
sheets <- list(KEY = key,
               dob_masked = data.frame(measure = c("DEMOGRAPHIC patients", "dob_masked", "BIRTH_DATE missing"),
                                       n = age_fmt_n(c(demog$n_all, demog$n_masked, demog$n_null))))

if (is.null(C_TR_DOB) || is.null(C_TR_AGE)) {
  message("--- Part 2 BLOCKED: TR DOB / AGE_AT_DIAGNOSIS column names are not in a schema probe. ",
          "Run the probe in 218-01-SUMMARY.md, set C_TR_DOB / C_TR_AGE, rerun. ---")
} else {
  # Part 2 body is added after the probe (patient-level pulls stay in R memory; only counts are written).
  stop("[R218] Part 2 not implemented until the probe fixes column names and first_hl_dx_date source")
}

dir.create("output/internal", showWarnings = FALSE, recursive = TRUE)
out <- file.path("output/internal", glue("age_masking_audit_{RUN_DATE}.xlsx"))
wb <- createWorkbook()
hs <- createStyle(fgFill = "#0021A5", fontColour = "#FFFFFF", textDecoration = "bold")
for (nm in names(sheets)) { addWorksheet(wb, nm); writeData(wb, nm, sheets[[nm]], headerStyle = hs) }
saveWorkbook(wb, out, overwrite = TRUE)
message(glue("  wrote {out} ({length(sheets)} sheets)"))
