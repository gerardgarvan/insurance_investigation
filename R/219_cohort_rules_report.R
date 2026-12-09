# ==============================================================================
# 219_cohort_rules_report.R -- Phase 219: cohort rules report (DX-01..DX-05)
# ==============================================================================
# Read-only. Does NOT rerun the downstream chain (Phase 220) and does not write the cohort rds.
# Outputs
#   output/219_cohort_rules_<RUN_DATE>.xlsx   KEY sheet first; counts 1-10 -> "<11"; no patient IDs.
#       Sheets: KEY, derivation_sites, date_change_by_site, nhl_decision, dx04_guard,
#               waterfall_old_new, waterfall_nhl_exclude
#
# Compares OLD (HL date = earlier of DIAGNOSIS HL date and earliest TR DATE_OF_DIAGNOSIS of any
# record; TR flags from ICD_CODES$hl_histology / nhl_histology = category_old) with NEW (AM rule;
# TR flags from ICD_CODES$tr_hl_histology / tr_nhl_histology = category_new; EMM Final.Decision).
# Cohort membership code (rule A, TR-HL added, TR-NHL-only removed) is the same function for both.
#
# Input names: .planning/schemas/217_tr_histology_schema_20261209.md (TR columns, EMM sheet),
# .planning/schemas/216_am_audit_schema_20261209.md (gantt patient_id, treatment_type),
# .planning/schemas/212_schema_*.md (DIAGNOSIS ENCOUNTERID, DX_DATE, ADMIT_DATE; ENCOUNTER SOURCE).
#
# Pinned inputs (env var -> default; path and pinned TRUE/FALSE recorded in KEY; stop if missing):
#   R219_TR_BOTH_EMM   <tr_review_dir>/tr_both_hl_nhl_dx_EMM.xlsx   (CONFIG TR_BOTH_EMM_PATH)
#   R219_SSC_RDS       output/internal/single_source_care_20261117.rds   (site, as R/212)
#   R219_GANTT_CSV     output/gantt_episodes_180.csv                     (chemo designation, DX-04)
# Switches (R/00_config.R): HL_DX_DATE_RULE (R219_HL_DX_DATE_RULE), TR_NHL_DECISION (R219_NHL_DECISION).
# The report shows both NHL options regardless of the switch.
#
# Run interactively on HiPerGator:
#   module load R/4.5; R --no-save
#   source("R/219_cohort_rules_report.R", local = new.env(parent = globalenv()))
# ==============================================================================

suppressPackageStartupMessages({ library(dplyr); library(tidyr); library(glue); library(stringr) })
source("R/00_config.R")
message("=== R/219: cohort rules report (DX-01..DX-05) ===")
RUN_DATE <- Sys.getenv("RUN_DATE", format(Sys.Date(), "%Y%m%d"))

C_ID <- "ID"; C_ENC <- "ENCOUNTERID"; C_DXDATE <- "DX_DATE"; C_DX <- "DX"; C_ADMIT <- "ADMIT_DATE"
C_SRC <- "SOURCE"
GANTT_ID <- "patient_id"; GANTT_TYPE <- "treatment_type"; GANTT_CHEMO <- "Chemotherapy"
TR_COLS <- c("ID", "HISTOLOGICAL_TYPE", "MORPH", "DATE_OF_DIAGNOSIS", "DXDATE")

pins <- list()
pin_path <- function(key, env_var, default) {
  v <- Sys.getenv(env_var, "")
  p <- if (nzchar(v)) v else default
  if (is.null(p) || !file.exists(p)) stop("[R219] input missing (", env_var, "): ", p)
  pins[[key]] <<- list(env_var = env_var, path = p, pinned = nzchar(v))
  p
}
p_emm   <- pin_path("emm", "R219_TR_BOTH_EMM", TR_BOTH_EMM_PATH)
p_ssc   <- pin_path("ssc", "R219_SSC_RDS", here::here("output", "internal", "single_source_care_20261117.rds"))
p_gantt <- pin_path("gantt", "R219_GANTT_CSV", here::here("output", "gantt_episodes_180.csv"))

ssc <- readRDS(p_ssc)
if (!all(c("ID", "primary_source") %in% names(ssc))) stop("[R219] R/169 rds lacks ID / primary_source")
gantt <- readr::read_csv(p_gantt, col_select = all_of(c(GANTT_ID, GANTT_TYPE)),
                         col_types = readr::cols(.default = "c"), progress = FALSE)
chemo_ids <- unique(as.character(gantt[[GANTT_ID]][gantt[[GANTT_TYPE]] == GANTT_CHEMO]))
message(glue("  gantt chemotherapy patients: {format(length(chemo_ids), big.mark=',')}"))

emm_sheets <- openxlsx::getSheetNames(p_emm)
if (!HLDX_EMM_SHEET %in% emm_sheets)
  stop("[R219] EMM sheet not found: ", HLDX_EMM_SHEET, ". Available: ", paste(emm_sheets, collapse = ", "))
decisions <- hl_dx_decisions_from_emm(openxlsx::read.xlsx(p_emm, sheet = HLDX_EMM_SHEET))
dec_n <- table(decisions$decision_class)
message(glue("  EMM decisions: {nrow(decisions)} patients; ",
             "{paste(names(dec_n), vapply(as.integer(dec_n), fmt_sup, character(1)), sep='=', collapse='; ')}"))

# ---- one DuckDB block: open, pull, close (no IN lists) ---------------------------------
open_pcornet_con()
dx_tbl <- get_pcornet_table("DIAGNOSIS")
has_admit <- C_ADMIT %in% colnames(dx_tbl)
dx_hl <- dx_tbl |> select(all_of(c(C_ID, C_ENC, C_DX, C_DXDATE, if (has_admit) C_ADMIT))) |> collect() |>
  mutate(DX_norm = toupper(str_remove_all(.data[[C_DX]], "\\."))) |>
  filter(str_detect(DX_norm, "^C81") | str_detect(DX_norm, "^201")) |>
  select(-DX_norm, -all_of(C_DX))
demog <- get_pcornet_table("DEMOGRAPHIC") |> select(all_of(c(C_ID))) |> distinct() |> collect()
source_counts <- get_pcornet_table("ENCOUNTER") |> select(all_of(c(C_ID, C_SRC))) |>
  filter(!is.na(SOURCE)) |> count(ID, SOURCE, name = "n_enc_at_source") |> collect()
names(source_counts)[1:2] <- c("ID", "SOURCE")
tr_raw <- get_pcornet_table("TUMOR_REGISTRY_ALL") |> select(any_of(TR_COLS)) |> collect()
close_pcornet_con()

ids_demog <- unique(as.character(demog$ID))
ps <- assign_primary_source(ids_demog, ssc, source_counts)
site_map <- ps |> select(ID, site)
message(glue("  DEMOGRAPHIC {format(length(ids_demog), big.mark=',')}; HL dx rows {format(nrow(dx_hl), big.mark=',')}; ",
             "TR rows {format(nrow(tr_raw), big.mark=',')} ({format(n_distinct(tr_raw$ID), big.mark=',')} patients)"))

# ---- rule A, first HL-code date (same key as R/47: COALESCE(DX_DATE, ADMIT_DATE), sentinel-filtered)
dx2 <- hl_confirmed_two_encounters(dx_hl, id_col = C_ID, enc_col = C_ENC, date_col = C_DXDATE,
  require_diff_dates = DISTINCT_ENC_REQUIRE_DIFF_DATES, fallback_date_col = if (has_admit) C_ADMIT else NULL)
rule_a_demog <- intersect(as.character(dx2$ID), ids_demog)
dx_dates <- dx_hl |>
  mutate(ID = as.character(.data[[C_ID]]),
         dx_key = if (has_admit) coalesce(as.Date(.data[[C_DXDATE]]), as.Date(.data[[C_ADMIT]])) else as.Date(.data[[C_DXDATE]])) |>
  filter(!is.na(ID), !is.na(dx_key), dx_key >= SENTINEL_CUTOFF) |>
  group_by(ID) |> summarise(first_dx_date_diagnosis = min(dx_key), .groups = "drop")
message(glue("  rule A {format(nrow(dx2), big.mark=',')} (in DEMOGRAPHIC {format(length(rule_a_demog), big.mark=',')} of {format(length(ids_demog), big.mark=',')})"))

# ---- TR flags under old and new lists ------------------------------------------------------
tr_long <- bind_rows(
  if ("HISTOLOGICAL_TYPE" %in% names(tr_raw)) transmute(tr_raw, ID, raw_code = as.character(HISTOLOGICAL_TYPE)),
  if ("MORPH" %in% names(tr_raw)) transmute(tr_raw, ID, raw_code = as.character(MORPH)))
flags_old <- tr_flags_from_codes(tr_long, ICD_CODES$hl_histology, ICD_CODES$nhl_histology)
flags_new <- tr_flags_from_codes(tr_long, ICD_CODES$tr_hl_histology, ICD_CODES$tr_nhl_histology)
ids_hl_old <- flags_old$ID[flags_old$tr_hl_dx];  ids_nhl_old <- flags_old$ID[flags_old$tr_nhl_dx]
ids_hl_new <- flags_new$ID[flags_new$tr_hl_dx];  ids_nhl_new <- flags_new$ID[flags_new$tr_nhl_dx]
ids_neither_new <- flags_new$ID[!flags_new$tr_hl_dx & !flags_new$tr_nhl_dx]
ids_neither_old <- flags_old$ID[!flags_old$tr_hl_dx & !flags_old$tr_nhl_dx]
message(glue("  TR crosstab (new lists): HL only {fmt_sup(sum(flags_new$tr_hl_dx & !flags_new$tr_nhl_dx))}; ",
             "neither {fmt_sup(length(ids_neither_new))}; both {fmt_sup(sum(flags_new$tr_hl_dx & flags_new$tr_nhl_dx))}; ",
             "NHL only {fmt_sup(sum(!flags_new$tr_hl_dx & flags_new$tr_nhl_dx))}"))

# ---- old and new cohorts (same membership function; no pinned cohort rds read) ----------------
sets_old <- apply_cohort_rule_v315(dx2$ID, ids_hl_old, ids_nhl_old, character(0), ids_demog)
sets_new <- apply_cohort_rule_v315(dx2$ID, ids_hl_new, ids_nhl_new, character(0), ids_demog)
cohort_old <- sets_old$new
sw_inc <- apply_nhl_decision_switch(sets_new$new, decisions, "include")
sw_exc <- apply_nhl_decision_switch(sets_new$new, decisions, "exclude")
message(glue("  cohort old {format(length(cohort_old), big.mark=',')}; new (NHL include) {format(length(sw_inc$ids), big.mark=',')}; ",
             "new (NHL exclude) {format(length(sw_exc$ids), big.mark=',')}; removed by exclude {fmt_sup(length(sw_exc$excluded))}"))

# ---- DX-03 under each NHL option ----------------------------------------------------------------
dx03_inc <- assert_tr_hl_not_excluded(sw_inc$ids, ids_hl_new, ids_demog, sw_inc$excluded)
dx03_exc <- assert_tr_hl_not_excluded(sw_exc$ids, ids_hl_new, ids_demog, sw_exc$excluded)
message(glue("  DX-03 OK: TR-HL in DEMOGRAPHIC {fmt_sup(dx03_inc$n_tr_hl_in_demog)}; include: in cohort {fmt_sup(dx03_inc$n_in_cohort)}; ",
             "exclude: in cohort {fmt_sup(dx03_exc$n_in_cohort)}, removed by switch {fmt_sup(dx03_exc$n_excluded_by_switch)}"))

# ---- DX-04 chemo-path guard (cohort from sets_new$new; chemo ids from the gantt) -----------------
g4 <- assert_cohort_independent_of_chemo(sw_inc$ids, dx2$ID, ids_hl_new, chemo_ids, ids_neither_new)
rule_a_all_demog <- length(rule_a_demog) == length(ids_demog)
message(glue("  DX-04 OK: chemo patients without rule A and without TR HL: {fmt_sup(g4$n_chemo_not_dx_based)}, of which in cohort {fmt_sup(g4$n_chemo_not_dx_in_cohort)}"))
message(glue("  DX-04 neither-HL-nor-NHL (new lists) {fmt_sup(g4$n_neither)}: in cohort {fmt_sup(g4$n_neither_in_cohort)}; meet rule A {fmt_sup(g4$n_neither_meet_rule_a)}; ",
             "rule A holds for all DEMOGRAPHIC: {rule_a_all_demog}"))

# ---- DX-02: date old vs new -------------------------------------------------------------------
tr_rec <- hl_dx_tr_records(tr_raw, sentinel_cutoff = SENTINEL_CUTOFF)
res <- resolve_hl_dx_date(dx_dates, tr_rec, ICD_CODES$tr_hl_histology, decisions = decisions, rule = "new")
res_c <- res |> filter(ID %in% sw_inc$ids)
chg <- hl_dx_date_change_by_site(res_c, site_map)
cls <- hl_dx_date_change_class(res_c)
n_changed <- sum(!cls$direction %in% c("unchanged", "no_date"))
message(glue("  dates: cohort {format(nrow(res_c), big.mark=',')}; changed {fmt_sup(n_changed)}; ",
             "{paste(names(table(cls$direction)), vapply(as.integer(table(cls$direction)), fmt_sup, character(1)), sep='=', collapse='; ')}"))
path_tab <- table(res_c$hl_dx_date_path)
message(glue("  new-rule paths: {paste(names(path_tab), vapply(as.integer(path_tab), fmt_sup, character(1)), sep='=', collapse='; ')}"))

# ---- DX-01: NHL decision counts, each way -------------------------------------------------------
nhl_tbl <- tibble(
  option = c("include (default, current behaviour)", "exclude"),
  cohort_n = c(length(sw_inc$ids), length(sw_exc$ids)),
  removed_by_switch_n = c(length(sw_inc$excluded), length(sw_exc$excluded))) |>
  mutate(cohort = fmt_sup(cohort_n), removed_by_switch = fmt_sup(removed_by_switch_n)) |>
  select(option, cohort, removed_by_switch)
dec_tbl <- tibble(`Final.Decision class` = names(dec_n), patients = vapply(as.integer(dec_n), fmt_sup, character(1)),
                  `date used` = c(both = "TR HL record date", first_code = "first HL diagnosis code date",
                                  nhl = "default rule (TR HL record date); membership per TR_NHL_DECISION",
                                  none = "default rule")[names(dec_n)])

# ---- DX-05 waterfalls --------------------------------------------------------------------------------
wf_inc <- hl_dx_cohort_date_waterfall(cohort_old, sw_inc$ids, res, site_map)
wf_exc <- hl_dx_cohort_date_waterfall(cohort_old, sw_exc$ids, res, site_map)
wide <- function(w) w |> select(step, site, n_display) |>
  tidyr::pivot_wider(names_from = step, values_from = n_display) |> arrange(site != "ALL", site)
for (s in c("old", "gained", "lost", "new", "dates_changed"))
  message(glue("  waterfall (NHL include) {s}: ALL {wf_inc$n_display[wf_inc$step == s & wf_inc$site == 'ALL']}"))

# ---- derivation sites (static, from code reading 2026-12-09) ---------------------------------------------
sites_tbl <- tibble(
  script = c("R/47_cancer_summary_refined.R Section 5", "R/02_harmonize_payer.R (first_dx block)",
             "R/14_build_cohort.R Section 4", "R/142_gantt_180_export.R 4C; R/52_gantt_v2_export.R",
             "R/53, R/203, R/31, R/32, R/48, R/49, R/75, R/93 (and others reading the rds)",
             "R/34_hl_nhl_overlap_validation.R", "R/11_treatment_payer.R, R/111_doi_classification.R"),
  derives = c("yes: writes confirmed_hl_cohort.rds first_hl_dx_date", "yes: third variant (TR date preferred over DIAGNOSIS date)",
              "no: joins first_dx from R/02", "no: HL Diagnosis rows read first_hl_dx_date from the cohort rds",
              "no: consume first_hl_dx_date", "yes, diagnostic only: min DX_DATE of HL / NHL codes (overlap check)",
              "no: dates of other diagnosis sets (chemo dx codes, DoI)"),
  status = c("switched to resolve_hl_dx_date() (HL_DX_DATE_RULE)", "switched to resolve_hl_dx_date()",
             "inherits R/02", "inherit R/47 through the rds (rerun in Phase 220)", "inherit R/47 (Phase 220)",
             "left as is: code-only date by design (compares HL and NHL code dates)", "left as is: not an HL diagnosis date"))

# ---- workbook ---------------------------------------------------------------------------------------------
key <- tibble(
  item = c("script", "run date", "HL_DX_DATE_RULE", "TR_NHL_DECISION", "NHL options shown",
           "cohort old", "cohort new", "site", "suppression",
           "pin: EMM workbook", "pin: single-source-care rds", "pin: gantt csv", "assumptions"),
  value = c("R/219_cohort_rules_report.R", RUN_DATE, HL_DX_DATE_RULE, TR_NHL_DECISION, "include and exclude (both)",
            "TR flags from category_old lists; same membership function", "TR flags from category_new lists; NHL switch applied",
            "R/169 primary_source (as R/212)", "counts 1-10 shown <11; ALL row masked when a site cell of the group is masked",
            glue("{basename(p_emm)}; pinned = {pins$emm$pinned}"), glue("{basename(p_ssc)}; pinned = {pins$ssc$pinned}"),
            glue("{basename(p_gantt)}; pinned = {pins$gantt$pinned}"),
            "see 219-01-SUMMARY.md, Assumptions (headless run)"))
sheets <- list(KEY = key, derivation_sites = sites_tbl,
               date_change_by_site = chg |> transmute(direction, band, site, n_patients = n_display),
               nhl_decision = bind_rows(mutate(dec_tbl, table = "Final.Decision classes"),
                                        mutate(nhl_tbl, table = "NHL switch") ) |> select(table, everything()),
               dx04_guard = tibble(
                 item = c("chemo patients without rule A and without TR HL", "  of which in cohort",
                          "neither HL nor NHL in TR (new lists)", "  in cohort", "  meet rule A",
                          "rule A holds for every DEMOGRAPHIC patient"),
                 value = c(fmt_sup(g4$n_chemo_not_dx_based), fmt_sup(g4$n_chemo_not_dx_in_cohort), fmt_sup(g4$n_neither),
                           fmt_sup(g4$n_neither_in_cohort), fmt_sup(g4$n_neither_meet_rule_a), as.character(rule_a_all_demog))),
               waterfall_old_new = wide(wf_inc), waterfall_nhl_exclude = wide(wf_exc))
dir.create(here::here("output"), showWarnings = FALSE)
out_xlsx <- here::here("output", glue("219_cohort_rules_{RUN_DATE}.xlsx"))
wb <- openxlsx::createWorkbook()
hdr <- openxlsx::createStyle(fontName = "Arial", fontSize = 10, fontColour = "#FFFFFF", fgFill = "#0021A5", textDecoration = "bold")
acc <- openxlsx::createStyle(fontName = "Arial", fontSize = 10, fontColour = "#FFFFFF", fgFill = "#FA4616", textDecoration = "bold")
for (nm in names(sheets)) {
  openxlsx::addWorksheet(wb, nm)
  openxlsx::writeData(wb, nm, as.data.frame(sheets[[nm]]))
  openxlsx::addStyle(wb, nm, hdr, rows = 1, cols = seq_len(ncol(sheets[[nm]])), gridExpand = TRUE)
  openxlsx::setColWidths(wb, nm, cols = seq_len(ncol(sheets[[nm]])), widths = "auto")
}
openxlsx::addStyle(wb, "KEY", acc, rows = 1, cols = 1)
openxlsx::saveWorkbook(wb, out_xlsx, overwrite = TRUE)
message(glue("  wrote {basename(out_xlsx)} ({length(sheets)} sheets, KEY first)"))
message("=== R/219 done ===")
