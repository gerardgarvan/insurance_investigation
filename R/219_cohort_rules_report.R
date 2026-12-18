# ==============================================================================
# 219_cohort_rules_report.R -- Phase 219: cohort rules report (DX-01..DX-05)
# ==============================================================================
# Inputs: DIAGNOSIS, ENCOUNTER, DEMOGRAPHIC, TUMOR_REGISTRY1/2/3 (DuckDB); EMM workbook; single_source_care rds; gantt_episodes_180.csv (R219_* env vars; see Pinned inputs below).
# Read-only. Does NOT rerun the downstream chain (Phase 220) and does not write the cohort rds.
# Outputs
#   output/219_cohort_rules_<RUN_DATE>.xlsx   KEY sheet first; counts 1-10 -> "<11"; no patient IDs.
#       Sheets: KEY, derivation_sites, date_change_by_site, date_change_totals, earlier_date_basis,
#               pre_window_dates, nhl_decision, nhl_decision_crosstab, dx04_guard, waterfall_old_new,
#               dob_conflict_switch (D02 option B, switch off by default: confirmed dates that would change if tr_demo_dob_conflict patients used the first HL code date)
#       Complementary suppression (utils_complementary_suppression.R): within a table only; hidden-by-derivation cells print "suppressed"; totals of 11+ print.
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
# Switch (R/00_config.R): HL_DX_DATE_RULE (R219_HL_DX_DATE_RULE). The NHL decision (2026-12-10, analyst) has no
# switch: Final.Decision NHL = counted as NHL, excluded. The report shows the crosstab and the cohort before and
# after the decision; the 'before' cohort reproduces the earlier 9,179 for comparison.
#
# Phase 219.2: the methotrexate/rituximab exclusion (R2192_EXCLUSION, default OFF since am_R; R2192_BOTH_RULE) is applied
# after the NHL decision only when the switch is on; cohort_new below is the cohort after both. DX-03 permits Final.Decision
# NHL as the one reason to exclude a TR-HL patient, plus the MTX/RTX exclusion only while its switch is on.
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
# first encounter per patient: ENCOUNTER ADMIT_DATE, sentinel dates (< HL_DX_ENC_SENTINEL_CUTOFF) excluded
# (.planning/schemas/203_schema_inputs_20261114.md); no IN list, grouped in DuckDB.
first_enc <- get_pcornet_table("ENCOUNTER") |> select(all_of(c(C_ID, C_ADMIT))) |>
  filter(!is.na(ADMIT_DATE), ADMIT_DATE >= !!HL_DX_ENC_SENTINEL_CUTOFF) |>
  group_by(ID) |> summarise(first_enc = min(ADMIT_DATE, na.rm = TRUE)) |> collect()
first_enc <- first_enc |> mutate(ID = as.character(ID), first_enc = as.Date(first_enc))
tr_raw <- get_pcornet_table("TUMOR_REGISTRY_ALL") |> select(any_of(TR_COLS)) |> collect()
# registry vs DEMOGRAPHIC birth year (TR1 DATE_OF_BIRTH, TR2 recovered birth year; probe 218_tr_age_schema_20261209.md)
dob_rec <- hl_dx_dob_conflict_records()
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
ra_disp <- supp_cell(c(nrow(dx2), length(rule_a_demog), length(ids_demog)))   # totals always print
message(glue("  rule A {ra_disp[1]} (in DEMOGRAPHIC {ra_disp[2]} of {ra_disp[3]})"))

# ---- TR flags under old and new lists ------------------------------------------------------
tr_long <- bind_rows(
  if ("HISTOLOGICAL_TYPE" %in% names(tr_raw)) transmute(tr_raw, ID, raw_code = as.character(HISTOLOGICAL_TYPE)),
  if ("MORPH" %in% names(tr_raw)) transmute(tr_raw, ID, raw_code = as.character(MORPH)))
flags_old <- tr_flags_from_codes(tr_long, ICD_CODES$hl_histology, ICD_CODES$nhl_histology)
flags_new <- tr_flags_from_codes(tr_long, ICD_CODES$tr_hl_histology, ICD_CODES$tr_nhl_histology)
ids_hl_old <- flags_old$ID[flags_old$tr_hl_dx];  ids_nhl_old <- flags_old$ID[flags_old$tr_nhl_dx]
# Decision 2026-12-10: Final.Decision NHL = counted as NHL (tr_hl_dx FALSE, tr_nhl_dx TRUE). flags_new is
# BEFORE the decision, flags_dec AFTER it (same function the pipeline uses, build_tr_lymphoma_flags()).
flags_dec <- apply_nhl_decision_to_flags(flags_new, decisions)
nhl_dec_ids <- hl_dx_nhl_decision_ids(decisions)
ids_hl_pre <- flags_new$ID[flags_new$tr_hl_dx];  ids_nhl_pre <- flags_new$ID[flags_new$tr_nhl_dx]
ids_hl_new <- flags_dec$ID[flags_dec$tr_hl_dx];  ids_nhl_new <- flags_dec$ID[flags_dec$tr_nhl_dx]
ids_neither_new <- flags_dec$ID[!flags_dec$tr_hl_dx & !flags_dec$tr_nhl_dx]
ids_neither_old <- flags_old$ID[!flags_old$tr_hl_dx & !flags_old$tr_nhl_dx]

# ---- old cohort, cohort before the decision, cohort after it (same membership function) ----------
sets_old <- apply_cohort_rule_v315(dx2$ID, ids_hl_old, ids_nhl_old, character(0), ids_demog)
sets_pre <- apply_cohort_rule_v315(dx2$ID, ids_hl_pre, ids_nhl_pre, character(0), ids_demog)
sets_new <- apply_cohort_rule_v315(dx2$ID, ids_hl_new, ids_nhl_new, character(0), ids_demog)
cohort_old <- sets_old$new
cohort_pre <- sets_pre$new      # reproduces the earlier cohort (9,179 in the 2026-12-09 run) for comparison
cohort_post_dec <- sets_new$new # after the NHL decision, before the Phase 219.2 exclusion
# Phase 219.2 (D03/D14/D16): MTX/RTX exclusion is the last cohort step (same function as R/47). The connection is
# closed above; the helpers open and close their own.
mtx219 <- mtx_rtx_cohort_step(cohort_post_dec, label = "R/219")
cohort_new <- mtx219$cohort     # the cohort used downstream (after the decision and the exclusion)

# crosstab and cohort, before and after the decision; displays masked so the moved count is not derivable
dec_out <- hl_dx_nhl_decision_tables(flags_new, flags_dec, length(cohort_pre), length(cohort_post_dec))
for (i in seq_len(nrow(dec_out$crosstab)))
  message(glue("  TR crosstab HL={dec_out$crosstab[[1]][i]} NHL={dec_out$crosstab[[2]][i]}: ",
               "before decision {dec_out$crosstab$before[i]}; after {dec_out$crosstab$after[i]}"))
message(glue("  Final.Decision NHL patients reclassified as NHL only: {dec_out$moved_display}; ",
             "cohort old {supp_cell(length(cohort_old))}; before decision {dec_out$cohort$patients[1]}; ",
             "after decision {dec_out$cohort$patients[2]}"))

# ---- DX-03: the only permitted exclusion is a patient with Final.Decision NHL -----------------------
dx03 <- assert_tr_hl_not_excluded(cohort_new, ids_hl_pre, ids_demog, nhl_dec_ids,
                                  mtx_rtx_excluded_ids = mtx219$removed)
d3 <- c(supp_cell(dx03$n_tr_hl_in_demog),
        suppress_derived_total(dx03$n_in_cohort, dx03$n_excluded_by_decision + dx03$n_excluded_by_mtx_rtx))   # in cohort = total - excluded
message(glue("  DX-03 OK ({if (MTX_RTX_EXCLUSION_SWITCH) 'MTX/RTX exclusion switch ON: two permitted reasons' else 'MTX/RTX exclusion switch OFF: Final.Decision NHL is the only permitted reason'}): TR-HL (before decision) in DEMOGRAPHIC {d3[1]}; in cohort {d3[2]}; ",
             "excluded as Final.Decision NHL: {fmt_sup(dx03$n_excluded_by_decision)}; ",
             "excluded by MTX/RTX exclusion: {fmt_sup(dx03$n_excluded_by_mtx_rtx)}"))

# ---- DX-04 chemo-path guard (cohort after the decision; chemo ids from the gantt) -----------------
g4 <- assert_cohort_independent_of_chemo(cohort_new, dx2$ID, ids_hl_new, chemo_ids, ids_neither_new)
rule_a_all_demog <- length(rule_a_demog) == length(ids_demog)
g4_chemo <- supp_cell(c(g4$n_chemo_not_dx_based, g4$n_chemo_not_dx_in_cohort))
g4_nei   <- supp_cell(c(g4$n_neither, g4$n_neither_in_cohort, g4$n_neither_meet_rule_a))
message(glue("  DX-04 OK: chemo patients without rule A and without TR HL: {g4_chemo[1]}, of which in cohort {g4_chemo[2]}"))
message(glue("  DX-04 neither-HL-nor-NHL (new lists) {g4_nei[1]}: in cohort {g4_nei[2]}; meet rule A {g4_nei[3]}; ",
             "rule A holds for all DEMOGRAPHIC: {rule_a_all_demog}"))

# ---- DX-02: date old vs new -------------------------------------------------------------------
tr_rec <- hl_dx_tr_records(tr_raw, sentinel_cutoff = SENTINEL_CUTOFF)
dob_conf_ids <- age_tr_demo_dob_conflict_ids(dob_rec)
res <- resolve_hl_dx_date(dx_dates, tr_rec, ICD_CODES$tr_hl_histology, decisions = decisions, rule = "new",
                          dob_conflict_ids = dob_conf_ids, dob_conflict_switch = HL_DX_DOB_CONFLICT_SWITCH)
res_c <- res |> filter(ID %in% cohort_new)

# ---- tr_demo_dob_conflict: reported, no rule applied (D02 option B; switch off by default) -------------
# Confirmed dates with the switch off vs on, both computed here regardless of the config value.
res_sw_off <- resolve_hl_dx_date(dx_dates, tr_rec, ICD_CODES$tr_hl_histology, decisions = decisions, rule = "new",
                                 dob_conflict_ids = dob_conf_ids, dob_conflict_switch = FALSE) |> filter(ID %in% cohort_new)
res_sw_on  <- resolve_hl_dx_date(dx_dates, tr_rec, ICD_CODES$tr_hl_histology, decisions = decisions, rule = "new",
                                 dob_conflict_ids = dob_conf_ids, dob_conflict_switch = TRUE) |> filter(ID %in% cohort_new)
stopifnot(identical(res_sw_off$ID, res_sw_on$ID))
sw_cls <- hl_dx_date_change_class(data.frame(ID = res_sw_off$ID, date_old = res_sw_off$date_new, date_new = res_sw_on$date_new))
n_flag_all <- length(dob_conf_ids); n_flag_coh <- sum(res_sw_on$ID %in% dob_conf_ids)
n_sw_changed <- sum(!sw_cls$direction %in% c("unchanged", "no_date"))
sw_dir <- table(factor(sw_cls$direction[!sw_cls$direction %in% c("unchanged", "no_date")],
                       levels = c("earlier", "later", "gained", "lost")))
dob_conf_counts <- age_tr_demo_dob_conflict_counts(dob_rec)
dob_sw_tbl <- bind_rows(
  tibble(item = "patients flagged tr_demo_dob_conflict (all)", n = n_flag_all, n_display = fmt_sup(n_flag_all)),
  tibble(item = "  of which in the cohort (after the NHL decision)", n = n_flag_coh, n_display = fmt_sup(n_flag_coh)),
  tibble(item = "cohort patients whose confirmed date would change with the switch on (vs the default, off)", n = n_sw_changed, n_display = fmt_sup(n_sw_changed)),
  tibble(item = paste0("  direction: ", names(sw_dir)), n = as.integer(sw_dir),
         n_display = suppress_cells_complementary(as.integer(sw_dir))))
message(glue("  dob-conflict switch (config {HL_DX_DOB_CONFLICT_SWITCH}): flagged {fmt_sup(n_flag_all)}, in cohort {fmt_sup(n_flag_coh)}; ",
             "confirmed dates change {fmt_sup(n_sw_changed)} ({paste(names(sw_dir), dob_sw_tbl$n_display[-(1:3)], sep='=', collapse='; ')})"))
for (i in seq_len(nrow(dob_conf_counts)))
  message(glue("  dob-conflict {dob_conf_counts$table[i]}: compared {dob_conf_counts$records_compared_display[i]}; ",
               "conflict {dob_conf_counts$records_conflict_display[i]}; patients {dob_conf_counts$patients_conflict_display[i]}"))
chg <- hl_dx_date_change_by_site(res_c, site_map)
wf_inc <- hl_dx_cohort_date_waterfall(cohort_old, cohort_new, res, site_map)
tot_dir <- hl_dx_direction_totals(res_c, site_map)
# The console "changed" figure IS the waterfall dates_changed ALL display (one source); the directions
# come from tot_dir. ALL totals always print (Phase 219 fix 3).
message(glue("  dates: cohort {supp_cell(nrow(res_c))}; {hl_dx_dates_line(tot_dir, wf_inc)}"))
chg_masked <- tot_dir |> filter(site != "ALL", n_display %in% c("<11", SUPP_WORD)) |> nrow()
message(glue("  dates: site x direction cells hidden: {chg_masked} (site cells only; ALL totals print)"))
path_tab <- table(res_c$hl_dx_date_path)
message(glue("  new-rule paths: {paste(names(path_tab), vapply(as.integer(path_tab), fmt_sup, character(1)), sep='=', collapse='; ')}"))

# ---- why dates become earlier: basis of the new date for the 'earlier' patients ---------------------
# Old rule: min(DIAGNOSIS HL date, earliest TR1 DATE_OF_DIAGNOSIS of any record); no study-window floor,
# no validity flag, no 7-day logic (R/47 Section 5, pre Phase 219). The new rule also reads TR2/3 DXDATE.
# A new date earlier than the old one can only come from a date the old rule never read (DXDATE), or
# from a DATE_OF_DIAGNOSIS sentinel/validity difference. This table counts which.
res_early <- res_c |> mutate(dir = hl_dx_date_change_class(res_c)$direction) |> filter(dir == "earlier")
basis_tab <- table(factor(res_early$new_tr_basis, exclude = NULL), useNA = "always")
basis_lbl <- ifelse(is.na(names(basis_tab)), "not from a TR HL record", names(basis_tab))
early_basis <- tibble(`new date basis (earlier patients)` = basis_lbl, patients = suppress_cells_complementary(as.integer(basis_tab)))
message(glue("  earlier-date basis: {paste(early_basis[[1]], early_basis$patients, sep='=', collapse='; ')}"))

# ---- dates before the study window / first encounter (HL_DX_PRE_WINDOW) ------------------------------
pre_win <- if (HL_DX_PRE_WINDOW == "separate") hl_dx_pre_window_summary(res_c, first_enc, HL_DX_STUDY_START) else NULL
if (!is.null(pre_win)) {
  pw <- function(r, m) pre_win$n_display[pre_win$rule == r & pre_win$metric == m & pre_win$band == ""]
  message(glue("  before {HL_DX_STUDY_START}: old {pw('old','date before study start')}, new {pw('new','date before study start')}; ",
               "before first encounter: old {pw('old','date before first encounter in the data')}, ",
               "new {pw('new','date before first encounter in the data')}"))
}

# ---- DX-01: NHL decision counts, each way -------------------------------------------------------
dec_tbl <- tibble(`Final.Decision class` = names(dec_n), patients = vapply(as.integer(dec_n), fmt_sup, character(1)),
                  `date used` = c(both = "TR HL record date", first_code = "first HL diagnosis code date",
                                  nhl = "counted as NHL: excluded from the cohort (no date used)",
                                  none = "default rule")[names(dec_n)])

# ---- DX-05 waterfalls --------------------------------------------------------------------------------
wide <- function(w) w |> select(step, site, n_display) |>
  tidyr::pivot_wider(names_from = step, values_from = n_display) |> arrange(site != "ALL", site)
for (s in c("old", "gained", "lost", "new", "dates_changed"))
  message(glue("  waterfall (after NHL decision) {s}: ALL {wf_inc$n_display[wf_inc$step == s & wf_inc$site == 'ALL']}"))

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
  item = c("script", "run date", "HL_DX_DATE_RULE", "NHL decision", "NHL decision shown",
           "cohort old", "cohort new", "site", "suppression",
           "pin: EMM workbook", "pin: single-source-care rds", "pin: gantt csv", "assumptions"),
  value = c("R/219_cohort_rules_report.R", RUN_DATE, HL_DX_DATE_RULE, "Final.Decision NHL = counted as NHL (excluded); no switch", "before and after the decision",
            "TR flags from category_old lists; same membership function", "TR flags from category_new lists; NHL switch applied",
            "R/169 primary_source (as R/212)", "counts 1-10 shown <11; a cell hidden only to block derivation shown 'suppressed'; totals of 11+ always print",
            glue("{basename(p_emm)}; pinned = {pins$emm$pinned}"), glue("{basename(p_ssc)}; pinned = {pins$ssc$pinned}"),
            glue("{basename(p_gantt)}; pinned = {pins$gantt$pinned}"),
            "see 219-01-SUMMARY.md, Assumptions (headless run)"))
key <- bind_rows(key, tibble(
  item = c("HL_DX_DOB_CONFLICT_SWITCH", "HL_DX_PRE_WINDOW", "HL_DX_STUDY_START", "first encounter", "complementary suppression"),
  value = c(paste0(HL_DX_DOB_CONFLICT_SWITCH, " (D02 decided option B, 2026-12-18: default FALSE; conflict reported, no rule applied; sheet dob_conflict_switch shows the effect of TRUE)"), HL_DX_PRE_WINDOW, as.character(HL_DX_STUDY_START),
            glue("ENCOUNTER min(ADMIT_DATE) per ID, dates before {HL_DX_ENC_SENTINEL_CUTOFF} excluded"),
            "within a by-site table a row or column with exactly one small cell also hides its next-smallest cell ('suppressed'); row/column and overall totals print; cohort before the NHL decision 'suppressed' and crosstab 'after' cells masked when the change is 1-10 (R/utils/utils_complementary_suppression.R)")))
sheets <- list(KEY = key, derivation_sites = sites_tbl,
               date_change_by_site = chg |> transmute(direction, band, site, n_patients = n_display),
               date_change_totals = tot_dir |> transmute(direction, site, n_patients = n_display),
               earlier_date_basis = early_basis,
               pre_window_dates = if (!is.null(pre_win)) pre_win |> transmute(rule, metric, band, n_patients = n_display) else
                 tibble(note = "HL_DX_PRE_WINDOW = off"),
               nhl_decision = bind_rows(mutate(dec_tbl, table = "Final.Decision classes"),
                                        dec_out$cohort |> mutate(table = "Cohort before / after the NHL decision") ) |> select(table, everything()),
               nhl_decision_crosstab = dec_out$crosstab |> mutate(`patients moved` = c(dec_out$moved_display, rep("", n() - 1L))),
               dx04_guard = tibble(
                 item = c("chemo patients without rule A and without TR HL", "  of which in cohort",
                          "neither HL nor NHL in TR (new lists)", "  in cohort", "  meet rule A",
                          "rule A holds for every DEMOGRAPHIC patient"),
                 value = c(g4_chemo, g4_nei, as.character(rule_a_all_demog))),
               waterfall_old_new = wide(wf_inc),
               dob_conflict_switch = bind_rows(
                 tibble(item = "D02 decided option B (2026-12-18): conflict reported, no rule applied; switch off by default. Rows below show what the switch would change if turned on.", n_patients = ""),
                 dob_sw_tbl |> transmute(item, n_patients = n_display)))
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
