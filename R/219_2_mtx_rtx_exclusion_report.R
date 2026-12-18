# ==============================================================================
# 219_2_mtx_rtx_exclusion_report.R -- Phase 219.2: methotrexate / rituximab exclusion (drug-matched)
# ==============================================================================
# Decisions D03, D14 (drug-matched), D16 (no registry exemption); GG 2026-12-10/11. D03 changed to option C (flag only,
# remove none) on 2026-12-18 (am_R): the switch R2192_EXCLUSION is OFF by default. With the switch OFF this report
# lists the patients the rule identifies as "flagged, not removed"; with R2192_EXCLUSION=on it reports them as removed
# (the Phase 219.2 behaviour). The report states the switch state at the top of the console output and in the KEY sheet.
# Read-only: recomputes the v3.15 cohort (rule A + TR-HL - TR-NHL incl. Final.Decision NHL), identifies the patients
# with the same helper as R/47 and R/219, writes counts. Does NOT write the cohort rds, does NOT rerun the chain.
#
# Outputs
#   output/219_2_mtx_rtx_exclusion_<RUN_DATE>.xlsx   KEY sheet first; UF colours; Arial; 1-10 -> "<11" with
#                                                    complementary suppression; totals of 11+ print; no IDs.
#   output/internal/mtx_rtx_excluded_<RUN_DATE>.csv  patient-level (ID + flags, NO dates); stays on /blue (git-ignored).
# Inputs (DuckDB: DIAGNOSIS, DEMOGRAPHIC, PROCEDURES, PRESCRIBING, MED_ADMIN, DISPENSING, TUMOR_REGISTRY1/2/3)
#   R2192_GANTT_CSV  default output/gantt_episodes_180.csv  (ever_abvd, ever_avd for the removed patients only;
#                    pinned; pinned TRUE/FALSE in KEY; stop if missing). Column names: .planning/schemas/216_am_audit_schema_20261209.md
#   R2192_ABSENT_GANTT_OK=TRUE skips the ABVD/AVD rows when the file is absent (default: stop).
# Switches (R/00_config.R): R2192_EXCLUSION (default off; the report always computes the flagged/removed group; the
#   switch only changes the wording and affects R/47 and R/219), R2192_BOTH_RULE (report shows each AND any).
#
# Run interactively on HiPerGator:
#   module load R/4.5; R --no-save
#   source("R/219_2_mtx_rtx_exclusion_report.R", local = new.env(parent = globalenv()))
# ==============================================================================

suppressPackageStartupMessages({ library(dplyr); library(tidyr); library(glue); library(stringr) })
source("R/00_config.R")
message("=== R/219.2: methotrexate / rituximab exclusion report ===")
RUN_DATE <- Sys.getenv("RUN_DATE", format(Sys.Date(), "%Y%m%d"))
SW_ON <- isTRUE(MTX_RTX_EXCLUSION_SWITCH)
ACT <- if (SW_ON) "removed" else "flagged, not removed"   # wording for the rule's patients in both switch states
SHEET_PFX <- if (SW_ON) "removed" else "flagged"
message(glue("  MTX/RTX exclusion switch (R2192_EXCLUSION) is {if (SW_ON) 'ON: the rule patients are REMOVED from the cohort in R/47 and R/219' else 'OFF (default, D03 flag only): the rule patients are FLAGGED, NOT REMOVED; the cohort is unchanged'}"))

C_ID <- "ID"; C_ENC <- "ENCOUNTERID"; C_DXDATE <- "DX_DATE"; C_DX <- "DX"; C_ADMIT <- "ADMIT_DATE"
GANTT_ID <- "patient_id"; GANTT_ABVD <- "ever_abvd"; GANTT_AVD <- "ever_avd"

pins <- list()
gantt_path <- {
  v <- Sys.getenv("R2192_GANTT_CSV", "")
  p <- if (nzchar(v)) v else here::here("output", "gantt_episodes_180.csv")
  pins$gantt <- list(path = p, pinned = nzchar(v))
  p
}
have_gantt <- file.exists(gantt_path)
if (!have_gantt && !identical(toupper(Sys.getenv("R2192_ABSENT_GANTT_OK", "FALSE")), "TRUE"))
  stop("[R219.2] input missing (R2192_GANTT_CSV): ", gantt_path)
as_flag <- function(x) toupper(trimws(as.character(x))) %in% c("TRUE", "T", "1", "YES")
gantt_flags <- if (have_gantt) {
  g <- readr::read_csv(gantt_path, col_select = all_of(c(GANTT_ID, GANTT_ABVD, GANTT_AVD)),
                       col_types = readr::cols(.default = "c"), progress = FALSE)
  if (!all(c(GANTT_ID, GANTT_ABVD, GANTT_AVD) %in% names(g))) stop("[R219.2] gantt lacks patient_id / ever_abvd / ever_avd")
  g |> transmute(ID = as.character(.data[[GANTT_ID]]), abvd = as_flag(.data[[GANTT_ABVD]]), avd = as_flag(.data[[GANTT_AVD]])) |>
    group_by(ID) |> summarise(abvd = any(abvd), avd = any(avd), .groups = "drop")
} else NULL

# ---- the pre-exclusion cohort: same inputs and functions as R/47 Section 4 --------------------------
open_pcornet_con()
dx_tbl <- get_pcornet_table("DIAGNOSIS")
has_admit <- C_ADMIT %in% colnames(dx_tbl)
dx_hl <- dx_tbl |> select(any_of(c(C_ID, C_ENC, C_DX, C_DXDATE, if (has_admit) C_ADMIT))) |> collect() |>
  mutate(DX_norm = toupper(str_remove_all(.data[[C_DX]], "\\."))) |>
  filter(str_detect(DX_norm, "^C81") | str_detect(DX_norm, "^201")) |> select(-DX_norm, -all_of(C_DX))
ids_demog <- get_pcornet_table("DEMOGRAPHIC") |> distinct(ID) |> collect() |> pull(ID) |> as.character()
close_pcornet_con()

dx2 <- hl_confirmed_two_encounters(dx_hl, id_col = C_ID, enc_col = C_ENC, date_col = C_DXDATE,
  require_diff_dates = DISTINCT_ENC_REQUIRE_DIFF_DATES, fallback_date_col = if (has_admit) C_ADMIT else NULL)
trf <- build_tr_lymphoma_flags(ids_demog)     # opens/closes its own connection; applies the Final.Decision NHL step
ids_tr_hl  <- trf$patient_id[trf$tr_hl_dx  %in% TRUE]
ids_tr_nhl <- trf$patient_id[trf$tr_nhl_dx %in% TRUE]
sets <- apply_cohort_rule_v315(dx2$ID, ids_tr_hl, ids_tr_nhl, character(0), ids_demog)
cohort_before <- sets$new
message(glue("  cohort before the exclusion: {supp_cell(length(cohort_before))} (all printed totals >= 11 print in full)"))

# ---- exposure and drug-matched diagnoses (existing helpers; each opens/closes its own connection) -------
tbl <- mtx_rtx_build_table(cohort_before, rule = "each")        # excl_each and excl_any are both in the table
n_exposed <- nrow(tbl)

tbl_r <- tbl |> mutate(mtx_rtx_excluded = if (MTX_RTX_BOTH_DRUGS_RULE == "each") excl_each else excl_any)
st <- mtx_rtx_apply_exclusion(cohort_before, tbl_r, enabled = TRUE)
mtx_rtx_assert_guards(cohort_before, st$cohort, tbl_r, enabled = TRUE, rule = MTX_RTX_BOTH_DRUGS_RULE)
cohort_after <- st$cohort
if (!SW_ON) message("  note: switch OFF: counts below are the patients the rule would remove if the switch were on; none are removed")

# ---- TR-HL status (flags after the Final.Decision step, as used by the cohort rule) --------------------
tr_hl_ids <- as.character(ids_tr_hl)
tr_nhl_ids <- as.character(ids_tr_nhl)
tr_hl_only_ids <- setdiff(tr_hl_ids, tr_nhl_ids)

# ---- broad / narrow comparison on the same cohort (diagnoses from the table's source) -----------------
# broad  = no valid-dated diagnosis with a key in AUTOIMMUNE_DX_CODES; narrow = none with a key in IMMUNE_FLAG_DX_CODES
exposed_ids <- tbl$ID     # one row per exposed patient (methotrexate or rituximab, any date)
recs <- build_autoimmune_dx_flags(exposed_ids, sentinel = SENTINEL_CUTOFF, codes = AUTOIMMUNE_DX_CODES,
                                  return_records = TRUE)$records
broad_has  <- unique(as.character(recs$ID))
narrow_has <- unique(as.character(recs$ID[recs$matched_key %in% c(names(IMMUNE_FLAG_DX_CODES$icd10), names(IMMUNE_FLAG_DX_CODES$icd9))]))
n_no_broad  <- sum(!exposed_ids %in% broad_has)
n_no_narrow <- sum(!exposed_ids %in% narrow_has)
n_other_drug_only <- sum(tbl$excl_any & tbl$listed_dx_any_drug)   # exposed, no match for any received drug, but a diagnosis listed for the other drug
n_other_drug_only_each <- sum(tbl$excl_each & !tbl$excl_any)      # not in the group under 'any', in it under 'each' (both drugs, one matched)

# ---- counts --------------------------------------------------------------------------------------------
by_drug <- function(excl) {
  x <- tbl[excl, , drop = FALSE]
  c(`rituximab only` = sum(x$ever_rituximab & !x$ever_methotrexate), `methotrexate only` = sum(!x$ever_rituximab & x$ever_methotrexate),
    both = sum(x$ever_rituximab & x$ever_methotrexate), total = nrow(x))
}
d_each <- by_drug(tbl$excl_each); d_any <- by_drug(tbl$excl_any)
rem <- tbl_r[tbl_r$mtx_rtx_excluded, , drop = FALSE]
rem$abvd <- if (!is.null(gantt_flags)) gantt_flags$abvd[match(rem$ID, gantt_flags$ID)] %in% TRUE else NA
rem$avd  <- if (!is.null(gantt_flags)) gantt_flags$avd[match(rem$ID, gantt_flags$ID)] %in% TRUE else NA
rem$tr_hl <- rem$ID %in% tr_hl_ids
rem$tr_hl_only <- rem$ID %in% tr_hl_only_ids
n_rem <- nrow(rem)
rem_counts <- c(`ever brentuximab` = sum(rem$ever_brentuximab), `ever ABVD` = if (have_gantt) sum(rem$abvd) else NA_real_,
                `ever AVD` = if (have_gantt) sum(rem$avd) else NA_real_,
                `tumor-registry HL` = sum(rem$tr_hl), `tumor-registry HL only (no registry NHL)` = sum(rem$tr_hl_only))

# one disclosure-safe display for a count list: complementary suppression within the group only; totals print
disp_group <- function(v) suppress_cells_complementary(v)
cohort_before_disp <- suppress_derived_total(length(cohort_before), n_rem)
rem_disp <- supp_cell(n_rem)
sheet_cohort <- tibble(item = c("Cohort (before any exclusion; the actual cohort when the switch is off)", glue("Patients {ACT}"),
                                if (SW_ON) "Cohort after the exclusion" else "Cohort if the exclusion were applied (NOT applied; switch off)",
                                "Exposed to methotrexate or rituximab (in cohort before)"),
                       patients = c(cohort_before_disp, rem_disp, supp_cell(length(cohort_after)), supp_cell(n_exposed)))
sheet_drug <- bind_rows(
  tibble(rule = "each", group = names(d_each)[1:3], patients = disp_group(d_each[1:3])),
  tibble(rule = "each", group = glue("total {ACT}"), patients = supp_cell(d_each[4])),
  tibble(rule = "any", group = names(d_any)[1:3], patients = disp_group(d_any[1:3])),
  tibble(rule = "any", group = glue("total {ACT}"), patients = supp_cell(d_any[4])))
sheet_removed <- tibble(group = names(rem_counts)[1:3], patients = if (have_gantt) disp_group(rem_counts[1:3]) else disp_group(c(rem_counts[1], 0, 0))) |>
  bind_rows(tibble(group = names(rem_counts)[4:5], patients = disp_group(rem_counts[4:5])))
if (!have_gantt) sheet_removed$patients[2:3] <- "not computed (gantt csv absent)"
sheet_removed <- mutate(sheet_removed, scope = glue("{ACT} patients under rule '{MTX_RTX_BOTH_DRUGS_RULE}'"))

cmp <- c(`exposed, no diagnosis on the broad list (AUTOIMMUNE_DX_CODES)` = n_no_broad,
         `exposed, no diagnosis on the narrow list (IMMUNE_FLAG_DX_CODES)` = n_no_narrow,
         `drug-matched removal, rule each` = d_each[["total"]], `drug-matched removal, rule any` = d_any[["total"]])
sheet_cmp <- tibble(item = names(cmp), patients = supp_cell(cmp)) |>
  bind_rows(tibble(item = "reference audit values: read from the Phase 216 audit workbook, not typed here", patients = ""))
if (d_each[["total"]] < n_no_broad || d_any[["total"]] < n_no_broad)
  warning("[R219.2] drug-matched removal is below the broad-list count; investigate (expected: drug-matched >= broad)", call. = FALSE)
sheet_other <- tibble(item = c("Exposed, no diagnosis listed for any received drug, but a diagnosis listed for the other drug (added by drug-matching)",
                               "Both drugs, matched for one only (in the group under 'each', not under 'any')"),
                      patients = disp_group(c(n_other_drug_only, n_other_drug_only_each)))

# ---- console (same numbers as the workbook) -------------------------------------------------------------
message(glue("  cohort before {cohort_before_disp}; {ACT} {rem_disp} (rule '{MTX_RTX_BOTH_DRUGS_RULE}'); after {supp_cell(length(cohort_after))}; exposed {supp_cell(n_exposed)}"))
message(glue("  {ACT} by drug, each: rtx only {sheet_drug$patients[1]}; mtx only {sheet_drug$patients[2]}; both {sheet_drug$patients[3]}; total {sheet_drug$patients[4]}"))
message(glue("  {ACT} by drug, any:  rtx only {sheet_drug$patients[5]}; mtx only {sheet_drug$patients[6]}; both {sheet_drug$patients[7]}; total {sheet_drug$patients[8]}"))
message(glue("  of the {ACT} group: ", paste0(sheet_removed$group, " ", sheet_removed$patients, collapse = "; ")))
message(glue("  comparison on this cohort: no dx broad {supp_cell(n_no_broad)}; no dx narrow {supp_cell(n_no_narrow)}; drug-matched each {supp_cell(d_each[['total']])}; any {supp_cell(d_any[['total']])}"))
message(glue("  exposed with only the other drug's listed dx: {sheet_other$patients[1]}; both drugs, one matched: {sheet_other$patients[2]}"))

# ---- internal patient-level list (ID + flags, no dates) -------------------------------------------------
dir.create(here::here("output", "internal"), recursive = TRUE, showWarnings = FALSE)
int_csv <- here::here("output", "internal", glue("mtx_rtx_excluded_{RUN_DATE}.csv"))
rem_out <- rem |> transmute(ID, ever_rituximab, ever_methotrexate, ever_brentuximab, ever_abvd = abvd, ever_avd = avd,
                            tr_hl, tr_hl_only, rtx_matched_dx, mtx_matched_dx, excl_each, excl_any)
readr::write_csv(rem_out, int_csv)
chk <- suppressWarnings(system2("git", c("-C", shQuote(here::here()), "check-ignore", "-q", file.path("output", "internal", basename(int_csv)))))
message(glue("  internal list written: output/internal/{basename(int_csv)} ({supp_cell(nrow(rem_out))} rows); git-ignored: {identical(chk, 0L)}"))

# ---- workbook -------------------------------------------------------------------------------------------
key <- tibble(
  item = c("script", "run date", "switch state", "decisions", "rule", "both-drugs rule used for before/after", "both-drugs rules shown",
           "exposure", "diagnoses", "pairing", "cohort before", "switch (R/47, R/219)", "pin: gantt csv (ABVD/AVD rows)",
           "suppression", "colours", "assumptions"),
  value = c("R/219_2_mtx_rtx_exclusion_report.R", RUN_DATE,
            if (SW_ON) "exclusion switch ON (R2192_EXCLUSION=on): the group below is REMOVED from the cohort in R/47 and R/219" else "exclusion switch OFF (default since 2026-12-18): the group below is FLAGGED, NOT REMOVED; the cohort is unchanged",
            "D03 option C flag only, remove none (GG 2026-12-18; replaced option A remove all, 2026-12-10); D14 drug-matched defines who is flagged; D16 has no effect while the switch is off (GG 2026-12-10/11)",
            "group = patients with methotrexate or rituximab exposure and no diagnosis listed for the drug received; brentuximab and a TR-HL diagnosis do not exempt; they are removed only when the switch is on",
            glue("{MTX_RTX_BOTH_DRUGS_RULE} (working assumption: each = every received drug needs its own listed diagnosis)"), "each and any",
            "get_drug_exposure_ids(): PROCEDURES, PRESCRIBING, MED_ADMIN, DISPENSING, all dates; Gantt drug_names not used (cohort rule runs before the Gantt)",
            "build_autoimmune_dx_flags(): DIAGNOSIS, entire record, DX_TYPE gate, sentinel date handling as the existing flags (records need a valid DX_DATE/ADMIT_DATE)",
            paste(vapply(names(MTX_RTX_DRUG_DX_MAP), function(d) paste0(d, ": ", paste(MTX_RTX_DRUG_DX_MAP[[d]], collapse = ", ")), ""), collapse = " | "),
            "recomputed here with the R/47 inputs and functions (rule A + TR-HL - TR-NHL incl. Final.Decision NHL)",
            glue("MTX_RTX_EXCLUSION_SWITCH = {MTX_RTX_EXCLUSION_SWITCH}"), glue("{basename(gantt_path)}; pinned = {pins$gantt$pinned}; present = {have_gantt}"),
            "counts 1-10 shown <11; a cell hidden only to block derivation shown 'suppressed' (within a group only); totals of 11+ print; no IDs, dates or ZIPs",
            "UF blue #0021A5 headers, orange #FA4616 KEY header, Arial", "see 219.2-01-SUMMARY.md, Assumptions (headless run)"))
sheets <- list(KEY = key, cohort = sheet_cohort, sheet_drug, sheet_removed,
               comparison = sheet_cmp, drug_matching_effect = sheet_other)
names(sheets)[3:4] <- c(paste0(SHEET_PFX, "_by_drug"), paste0(SHEET_PFX, "_characteristics"))
wb <- openxlsx::createWorkbook()
hdr <- openxlsx::createStyle(fontName = "Arial", fontSize = 10, fontColour = "#FFFFFF", fgFill = "#0021A5", textDecoration = "bold")
acc <- openxlsx::createStyle(fontName = "Arial", fontSize = 10, fontColour = "#FFFFFF", fgFill = "#FA4616", textDecoration = "bold")
body <- openxlsx::createStyle(fontName = "Arial", fontSize = 10, wrapText = TRUE, valign = "top")
for (nm in names(sheets)) {
  openxlsx::addWorksheet(wb, nm)
  openxlsx::writeData(wb, nm, as.data.frame(sheets[[nm]]))
  if (nrow(sheets[[nm]]) > 0)
    openxlsx::addStyle(wb, nm, body, rows = 2:(nrow(sheets[[nm]]) + 1), cols = seq_len(ncol(sheets[[nm]])), gridExpand = TRUE)
  openxlsx::addStyle(wb, nm, if (nm == "KEY") acc else hdr, rows = 1, cols = seq_len(ncol(sheets[[nm]])), gridExpand = TRUE)
  openxlsx::setColWidths(wb, nm, cols = seq_len(ncol(sheets[[nm]])), widths = c(60, 40, 30, 30)[seq_len(ncol(sheets[[nm]]))])
}
dir.create(here::here("output"), showWarnings = FALSE)
out_xlsx <- here::here("output", glue("219_2_mtx_rtx_exclusion_{RUN_DATE}.xlsx"))
openxlsx::saveWorkbook(wb, out_xlsx, overwrite = TRUE)
message(glue("  workbook written: output/{basename(out_xlsx)} (sheets: {paste(names(sheets), collapse = ', ')})"))
message("=== R/219.2 done ===")
