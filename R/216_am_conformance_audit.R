# ==============================================================================
# Script:  216_am_conformance_audit.R
# Phase:   216 (AUDIT-01..04) -- v3.16 Analytic Manual conformance audit, READ-ONLY
# Purpose: Reproduce every count stated in AnalyticManual_2026.11.24 (8,420; 543; 76; 14;
#          16; 710; 129; 30; 215), the TR HL x TR NHL crosstab, and the counts under each
#          reading for AM-R04, AM-R05, AM-R17. Writes am_conformance_<date>.xlsx with sheets
#          KEY, rule_matrix, gg_tasks, am_ambiguities. Changes no pipeline behaviour and
#          writes no rds.
#
# Modes:
#   R216_STATIC_ONLY=TRUE   code-reading tables only (works without data; statuses that
#                           need a count stay "Pending HiPerGator"). Used locally.
#   default                 full run on HiPerGator.
#
# Inputs (full run; each pinned by env var, stop if missing; probe file in brackets):
#   R216_GANTT_CSV    default output/gantt_episodes_180.csv                [203 probe s.2]
#   R216_COHORT_RDS   default output/internal/pre_v315_backup/confirmed_hl_cohort_pre212_20261117_133152.rds
#                     (same pin as R/212)                                  [203 probe s.1]
#   R216_TRFLAGS_RDS  default output/internal/tr_lymphoma_flags_all_patients_20261113.rds [203 probe s.4]
#   R216_WF212_XLSX   optional: R/212 workbook; if set, 'waterfall_all' row labelled
#                     "New cohort" is compared with the recomputed cohort
#   DuckDB: DIAGNOSIS, ENCOUNTER(not used), DEMOGRAPHIC, TUMOR_REGISTRY_ALL  [184 probe: DEMOGRAPHIC.BIRTH_DATE]
#   validated_death_dates.rds (CONFIG$cache$outputs_dir), as read by R/142 lines 364-389.
# Output:  output/internal/am_conformance_<RUN_DATE>.xlsx (aggregate counts only; 1-10 as
#          "<11"; no IDs, dates or ZIPs anywhere).
# Run:     module load R/4.5; R --no-save
#          source("R/216_am_conformance_audit.R", local = new.env(parent = globalenv()))
# ==============================================================================

STATIC_ONLY <- identical(toupper(Sys.getenv("R216_STATIC_ONLY", "FALSE")), "TRUE")
suppressPackageStartupMessages({
  library(dplyr); library(glue); library(here); library(openxlsx); library(stringr)
})
if (STATIC_ONLY) {
  source(here::here("R", "utils", "utils_am_audit.R"), local = FALSE)
} else {
  source(here::here("R", "00_config.R"), local = FALSE)   # also auto-sources R/utils/*
}

RUN_DATE <- Sys.getenv("RUN_DATE", format(Sys.Date(), "%Y%m%d"))
message(glue("==== R/216 am_conformance_audit -- RUN DATE {RUN_DATE}; static_only = {STATIC_ONLY} ===="))

# Schema probe files that back the column names below (CLAUDE.md: names come from probes).
PROBE_FILES <- c("216_am_audit_schema_20261209.md", "203_schema_inputs_20261114.md", "184_schema_20261016.md")
for (pf in PROBE_FILES)
  if (!file.exists(here::here(".planning", "schemas", pf))) stop("[R216] probe file missing: ", pf)

# Column-name constants.
#  - gantt (incl. ever_avd) and validated_death_dates.rds (ID, DEATH_DATE, DEATH_SOURCE, death_valid,
#    post_death_activity), chemo-combos workbook sheets/columns: 216 probe (2026-12-09).
#  - TR flags / cohort rds: 203 probe. DEMOGRAPHIC BIRTH_DATE: 184 probe.
G <- list(id = "patient_id", tr_hl = "tr_hl_dx", tr_nhl = "tr_nhl_dx", immune = "immune_flag",
          bv = "ever_brentuximab", dx_broad = "has_autoimmune_dx", abvd = "ever_abvd",
          avd = "ever_avd")

# Chemo-combos workbook (216 probe s.3): sheet 'Just Chemo', column B = Definitely.HL.
COMBOS_SHEET <- "Just Chemo"
COMBOS_COLS  <- c("Drug.Names", "Definitely.HL", "Initial", "Relapse", "Definitely.NHL",
                  "Look.for.additional.Diagnoses", "Notes")
GANTT_DRUG_COL <- "drug_names"

rm_tbl  <- am_rule_matrix_static()
amb_tbl <- am_ambiguities_static()
gg_tbl  <- am_gg_tasks()
stated  <- am_stated_counts()
counts  <- list()          # all computed counts (named); filled below
inputs  <- tibble::tibble(item = character(), value = character())
add_input <- function(item, value) inputs <<- bind_rows(inputs, tibble::tibble(item = item, value = as.character(value)))

if (!STATIC_ONLY) {
  # Copied verbatim from R/211_abvd_impact_table.R:25-30 (prefix changed to R216)
  pin_input <- function(env_var, default_rel) {
    v <- Sys.getenv(env_var, "")
    p <- if (nzchar(v)) v else here::here(default_rel)
    if (!file.exists(p)) stop("[R216] input missing: ", p)
    list(path = p, pinned = nzchar(v))
  }
  pin_gantt  <- pin_input("R216_GANTT_CSV", "output/gantt_episodes_180.csv")
  pin_old    <- pin_input("R216_COHORT_RDS", file.path("output", "internal", "pre_v315_backup", "confirmed_hl_cohort_pre212_20261117_133152.rds"))
  pin_trf    <- pin_input("R216_TRFLAGS_RDS", file.path("output", "internal", "tr_lymphoma_flags_all_patients_20261113.rds"))
  pin_combos <- list(path = Sys.getenv("R216_COMBOS_XLSX", "/blue/erin.mobley-hl.bcu/chemo_combos_6mo_amc090826-smc.xlsx"),
                     pinned = nzchar(Sys.getenv("R216_COMBOS_XLSX", "")))
  if (!file.exists(pin_combos$path)) stop("[R216] input missing: ", pin_combos$path)
  for (p in list(c("gantt_csv", "pin_gantt"), c("cohort_rds", "pin_old"), c("tr_flags_rds", "pin_trf"), c("combos_xlsx", "pin_combos"))) {
    x <- get(p[2]); add_input(p[1], x$path); add_input(paste0(p[1], "_pinned"), x$pinned)
  }

  # ---- Gantt: one row per patient --------------------------------------------------
  g <- vroom::vroom(pin_gantt$path, col_types = vroom::cols(.default = "c"), show_col_types = FALSE)
  miss <- setdiff(unlist(G), names(g))
  if (length(miss) > 0L)
    stop("[R216] gantt missing columns ", paste(miss, collapse = ", "),
         ". Available: ", paste(sort(names(g)), collapse = ", "))
  as_flag <- function(x) toupper(trimws(x)) == "TRUE"
  gp <- g |>
    transmute(ID = .data[[G$id]], tr_hl = as_flag(.data[[G$tr_hl]]), tr_nhl = as_flag(.data[[G$tr_nhl]]),
              immune_flag = as_flag(.data[[G$immune]]), ever_bv = as_flag(.data[[G$bv]]),
              has_dx_broad = as_flag(.data[[G$dx_broad]]), ever_abvd = as_flag(.data[[G$abvd]]),
              ever_avd = as_flag(.data[[G$avd]])) |>
    group_by(ID) |>
    summarise(across(everything(), ~ any(.x, na.rm = TRUE)), .groups = "drop")
  gantt_drugs <- unique(trimws(g[[GANTT_DRUG_COL]][nzchar(g[[GANTT_DRUG_COL]])]))
  rm(g)
  counts$r05_gantt <- nrow(gp)
  message(glue("  gantt patients: {am_fmt_n(counts$r05_gantt)}"))

  # ---- AM-R02: chemo-combos workbook, 'Just Chemo' (216 probe columns) ----------------------
  cmb <- openxlsx::read.xlsx(pin_combos$path, sheet = COMBOS_SHEET)
  if (!all(COMBOS_COLS %in% names(cmb)))
    stop("[R216] combos sheet lacks columns: ", paste(setdiff(COMBOS_COLS, names(cmb)), collapse = ", "),
         ". Available: ", paste(names(cmb), collapse = ", "))
  counts$r02_combo_rows <- nrow(cmb)
  counts$r02_gantt_drugs_in_combos <- sum(gantt_drugs %in% trimws(cmb$Drug.Names))
  counts$r02_gantt_drugs_distinct  <- length(gantt_drugs)
  lv <- table(cmb$Definitely.HL, useNA = "ifany")
  message(glue("  R02 combos rows {format(nrow(cmb), big.mark=',')}; Definitely.HL labels (n={length(lv)}): {paste(ifelse(lv >= 1 & lv <= 10, '<11', as.character(lv)), names(lv), sep=' x ', collapse='; ')}"))
  message(glue("  R02 distinct gantt drug_names {format(counts$r02_gantt_drugs_distinct, big.mark=',')}; found in Drug.Names {format(counts$r02_gantt_drugs_in_combos, big.mark=',')}"))
  rm(cmb, lv, gantt_drugs)

  # ---- Pinned old cohort and TR flags --------------------------------------------------
  old_cohort <- readRDS(pin_old$path)
  if (!"ID" %in% names(old_cohort)) stop("[R216] cohort rds has no ID column")
  ids_old <- unique(as.character(old_cohort$ID)); rm(old_cohort)
  counts$r05_old <- length(ids_old)
  trf_pin <- readRDS(pin_trf$path)
  if (!all(c("ID", "tr_hl_dx", "tr_nhl_dx") %in% names(trf_pin)))
    stop("[R216] TR flags rds lacks ID / tr_hl_dx / tr_nhl_dx. Available: ", paste(names(trf_pin), collapse = ", "))
  xt <- am_tr_crosstab(trf_pin)
  cell <- function(h, n) { v <- xt$n[xt$`TR HL` == h & xt$`TR NHL` == n]; if (length(v)) sum(v) else 0L }
  counts$r03_crosstab <- NULL
  counts$tr_hl_only   <- cell("TRUE", "FALSE")
  counts$tr_neither   <- cell("FALSE", "FALSE")
  counts$tr_both      <- cell("TRUE", "TRUE")
  counts$tr_nhl_only  <- cell("FALSE", "TRUE")
  counts$tr_in_tr     <- sum(!is.na(trf_pin$tr_hl_dx) | !is.na(trf_pin$tr_nhl_dx))
  message(glue("  TR crosstab (pinned flags): HL only {am_fmt_n(counts$tr_hl_only)}; neither {am_fmt_n(counts$tr_neither)}; both {am_fmt_n(counts$tr_both)}; NHL only {am_fmt_n(counts$tr_nhl_only)}; in TR {am_fmt_n(counts$tr_in_tr)}"))
  rm(trf_pin)

  # ---- DuckDB pulls: one open/close block, no IN lists (as R/212:62-90) ------------------
  C_ID <- "ID"; C_ENC <- "ENCOUNTERID"; C_DXDATE <- "DX_DATE"; C_DX <- "DX"; C_ADMIT <- "ADMIT_DATE"
  open_pcornet_con()
  dx_tbl <- get_pcornet_table("DIAGNOSIS")
  has_admit <- C_ADMIT %in% colnames(dx_tbl)
  dx_cols <- c(C_ID, C_ENC, C_DX, C_DXDATE, if (has_admit) C_ADMIT)
  dx_hl <- dx_tbl |> select(all_of(dx_cols)) |> collect() |>
    mutate(DX_norm = toupper(str_remove_all(.data[[C_DX]], "\\."))) |>
    filter(str_detect(DX_norm, "^C81") | str_detect(DX_norm, "^201")) |>
    select(-DX_norm, -all_of(C_DX))
  ids_demog <- unique(as.character(get_pcornet_table("DEMOGRAPHIC") |> select(all_of(C_ID)) |> collect() |> pull(1)))
  tr_ids <- get_pcornet_table("TUMOR_REGISTRY_ALL") |> select(all_of(C_ID)) |> distinct() |> collect() |> pull(1)
  # AM-R25 / C09: masked BIRTH_DATE (year 1900), aggregate in DuckDB
  counts$c09_dob1900 <- DBI::dbGetQuery(pcornet_con,
    "SELECT COUNT(DISTINCT ID) AS n FROM DEMOGRAPHIC WHERE YEAR(BIRTH_DATE) = 1900")$n
  close_pcornet_con()
  message(glue("  DEMOGRAPHIC {am_fmt_n(length(ids_demog))}; HL dx rows {format(nrow(dx_hl), big.mark=',')}; BIRTH_DATE year 1900: {am_fmt_n(counts$c09_dob1900)}"))

  # ---- Rule A, TR flags (recomputed), v3.15 sets (as R/212:106-123) ------------------------
  dx2 <- hl_confirmed_two_encounters(dx_hl, id_col = C_ID, enc_col = C_ENC, date_col = C_DXDATE,
                                     require_diff_dates = DISTINCT_ENC_REQUIRE_DIFF_DATES,
                                     fallback_date_col = if (has_admit) C_ADMIT else NULL)
  all_ids <- unique(c(ids_demog, as.character(tr_ids)))
  trf <- build_tr_lymphoma_flags(all_ids)
  ids_tr_hl  <- trf$patient_id[trf$tr_hl_dx  %in% TRUE]
  ids_tr_nhl <- trf$patient_id[trf$tr_nhl_dx %in% TRUE]
  sets <- apply_cohort_rule_v315(dx2$ID, ids_tr_hl, ids_tr_nhl, ids_old, ids_demog)
  counts$r05_new <- length(sets$new)
  counts$r05_gained_drop7 <- length(sets$gained_drop7); counts$r05_gained_trhl <- length(sets$gained_trhl)
  counts$r05_lost_2enc <- length(sets$lost_2enc);       counts$r05_lost_trnhl <- length(sets$lost_trnhl)
  counts$r01_ruleA <- nrow(dx2)
  # HL 7-day span as in R/49:128-135 (>= 2 distinct dates spanning >= 7 days), same date key as rule A
  d7 <- dx_hl |>
    transmute(ID = as.character(.data[[C_ID]]),
              d = if (has_admit) coalesce(as.Date(.data[[C_DXDATE]]), as.Date(.data[[C_ADMIT]])) else as.Date(.data[[C_DXDATE]])) |>
    filter(!is.na(ID), !is.na(d), d >= SENTINEL_CUTOFF) |> distinct(ID, d) |>
    group_by(ID) |> filter(n() >= 2, as.numeric(max(d) - min(d)) >= 7) |> ungroup() |> distinct(ID)
  counts$r01_span7 <- nrow(d7)
  # Rule A reliability check (216 close-out): HL dx dates per patient, same date key as rule A (no sentinel filter)
  prof <- am_hl_date_profile(dx_hl |>
    transmute(ID = as.character(.data[[C_ID]]),
              d = if (has_admit) coalesce(as.Date(.data[[C_DXDATE]]), as.Date(.data[[C_ADMIT]])) else as.Date(.data[[C_DXDATE]])))
  counts$r01_hl_ids <- prof$n_ids; counts$r01_one_date <- prof$n_one_date; counts$r01_two_plus_dates <- prof$n_two_plus
  counts$r01_ruleA_in_demog <- length(intersect(dx2$ID, ids_demog))
  counts$r01_demog_no_hl <- length(setdiff(ids_demog, as.character(dx_hl[[C_ID]])))
  message(glue("  rule A check: patients with HL dx date {am_fmt_n(prof$n_ids)}; exactly one HL dx date {am_fmt_n(prof$n_one_date)}; two or more {am_fmt_n(prof$n_two_plus)}; rule A in DEMOGRAPHIC {am_fmt_n(counts$r01_ruleA_in_demog)}; DEMOGRAPHIC with no HL dx row {am_fmt_n(counts$r01_demog_no_hl)}"))
  # TR-HL (no TR-NHL) patients in DEMOGRAPHIC; of those, how many meet rule A without the TR force-include
  tr_hl_only_ids <- setdiff(ids_tr_hl, ids_tr_nhl)
  tr_hl_only_in  <- intersect(tr_hl_only_ids, ids_demog)
  counts$r21_trhl_only <- length(tr_hl_only_in)
  counts$r21_trhl_only_ruleA <- length(intersect(tr_hl_only_in, dx2$ID))
  counts$tr_hl_recomputed <- length(ids_tr_hl)
  message(glue("  rule A {am_fmt_n(counts$r01_ruleA)}; 7-day span {am_fmt_n(counts$r01_span7)}; old {am_fmt_n(counts$r05_old)}; new {am_fmt_n(counts$r05_new)}"))
  message(glue("  TR-HL only in DEMOGRAPHIC {am_fmt_n(counts$r21_trhl_only)}; of those meeting rule A {am_fmt_n(counts$r21_trhl_only_ruleA)}"))
  wf212 <- NA_character_
  v <- Sys.getenv("R216_WF212_XLSX", "")
  if (nzchar(v)) {
    if (!file.exists(v)) stop("[R216] R216_WF212_XLSX missing: ", v)
    w <- openxlsx::read.xlsx(v, sheet = "waterfall_all")
    hit <- w$n_patients[w$label == "New cohort"]
    if (length(hit) != 1L) stop("[R216] R/212 workbook: expected one 'New cohort' row; labels: ", paste(w$label, collapse = " | "))
    wf212 <- hit; add_input("wf212_xlsx", v)
  }
  add_input("wf212_new_cohort", wf212)
  counts$r05_overlap_gantt_old <- length(intersect(gp$ID, ids_old))
  counts$r05_overlap_gantt_new <- length(intersect(gp$ID, sets$new))
  counts$r05_new_not_gantt <- length(setdiff(sets$new, gp$ID))
  counts$r05_gantt_not_new <- length(setdiff(gp$ID, sets$new))
  counts$r05_gantt_not_old <- length(setdiff(gp$ID, ids_old))

  # ---- AM-R04: MTX / rituximab exposure (raw history, as R/142 + utils_doi) -----------------
  if (!all(IMMUNE_FLAG_DRUGS %in% names(IMMUNE_DRUG_DEFS)))
    stop("[R216] IMMUNE_FLAG_DRUGS labels not all in IMMUNE_DRUG_DEFS names")
  drx <- get_drug_exposure_ids(unique(c(gp$ID, sets$new)), IMMUNE_DRUG_DEFS)  # opens/closes its own con
  mtx_rtx_ids <- unique(as.character(drx$ID[drx$drug %in% IMMUNE_FLAG_DRUGS]))
  pt <- gp |> transmute(ID, drug_mtx_rtx = ID %in% mtx_rtx_ids, has_dx_broad, immune_flag,
                        ever_bv, ever_abvd, ever_avd)
  rd_g <- am_immune_readings(mutate(pt, in_scope = TRUE))
  rd_n <- am_immune_readings(mutate(pt, in_scope = ID %in% sets$new))
  for (nm in names(rd_g)) counts[[nm]] <- rd_g[[nm]]
  for (nm in names(rd_n)) counts[[paste0("newcoh_", nm)]] <- rd_n[[nm]]
  counts$r04_n_drug_all_exposed <- length(mtx_rtx_ids)
  message(glue("  R04 (gantt scope): without dx broad {am_fmt_n(rd_g$r04_without_broad)} / narrow {am_fmt_n(rd_g$r04_without_narrow)}; with BV {am_fmt_n(rd_g$r04_bv_broad)} / {am_fmt_n(rd_g$r04_bv_narrow)}"))
  message(glue("  R04 ABVD {am_fmt_n(rd_g$r04_bv_abvd_broad)} / AVD {am_fmt_n(rd_g$r04_bv_avd_broad)} (broad); {am_fmt_n(rd_g$r04_bv_abvd_narrow)} / {am_fmt_n(rd_g$r04_bv_avd_narrow)} (narrow)"))

  # ---- AM-R17: death gap readings (on the recomputed v3.15 cohort) ---------------------------
  VALIDATED_DEATHS_RDS <- file.path(CONFIG$cache$outputs_dir, "validated_death_dates.rds")
  if (!file.exists(VALIDATED_DEATHS_RDS)) stop("[R216] input missing: ", VALIDATED_DEATHS_RDS)
  add_input("validated_deaths_rds", VALIDATED_DEATHS_RDS)
  vd <- readRDS(VALIDATED_DEATHS_RDS)
  if (!all(c("ID", "DEATH_DATE") %in% names(vd)))
    stop("[R216] validated deaths lacks ID / DEATH_DATE. Available: ", paste(names(vd), collapse = ", "))
  cutoff <- as.Date(Sys.getenv("HL_CUTOFF_DATE", "2025-12-31"))  # as R/142:70
  con_d <- DBI::dbConnect(duckdb::duckdb(), dbdir = CONFIG$cache$duckdb_path, read_only = TRUE)
  act <- tryCatch(get_last_activity(con_d, tibble::tibble(ID = sets$new), cutoff),
                  finally = DBI::dbDisconnect(con_d, shutdown = TRUE))
  dth <- vd |> filter(!is.na(DEATH_DATE)) |> select(any_of(c("ID", "DEATH_DATE", "DEATH_SOURCE")))
  rd <- resolve_death_date(dth, act, grace_days = 30L, basis = "any_activity", inclusive = FALSE)  # 219.3: audit keeps the Phase 161 basis
  gap <- rd$post_death_activity_days[rd$death_flag != "no_death_record"]
  for (nm in names(a <- am_death_gap_readings(gap))) counts[[nm]] <- a[[nm]]
  message(glue("  R17: patients with death record {am_fmt_n(counts$r17_n_with_death)}; gap>=14 {am_fmt_n(counts$r17_ge14)}; >14 {am_fmt_n(counts$r17_gt14)}; 1..14 {am_fmt_n(counts$r17_within14)}; >30 (code) {am_fmt_n(counts$r17_gt30)}"))

  # ---- Fill matrix --------------------------------------------------------------------------
  eqs <- function(a, b) !is.na(a) && !is.na(b) && a == b
  cc <- list(
    "AM-R01" = list(code_count = glue("rule A = {am_fmt_n(counts$r01_ruleA)} (in DEMOGRAPHIC {am_fmt_n(counts$r01_ruleA_in_demog)}); HL 7-day span = {am_fmt_n(counts$r01_span7)}; exactly one HL dx date = {am_fmt_n(counts$r01_one_date)}; two or more = {am_fmt_n(counts$r01_two_plus_dates)}; DEMOGRAPHIC with no HL dx row = {am_fmt_n(counts$r01_demog_no_hl)}")),
    "AM-R03" = list(
      code_count = glue("HL only = {am_fmt_n(counts$tr_hl_only)}; neither = {am_fmt_n(counts$tr_neither)}; both = {am_fmt_n(counts$tr_both)}; NHL only = {am_fmt_n(counts$tr_nhl_only)}"),
      status = if (eqs(counts$tr_hl_only, 710L) && eqs(counts$tr_neither, 129L)) "Confirmed" else "Differs"),
    "AM-R03b" = list(code_count = glue("TRUE/FALSE = {am_fmt_n(counts$tr_hl_only)}; FALSE/TRUE = {am_fmt_n(counts$tr_nhl_only)}; TRUE/TRUE = {am_fmt_n(counts$tr_both)}")),
    "AM-R04" = list(code_count = glue(
      "without dx (broad / narrow) = {am_fmt_n(counts$r04_without_broad)} / {am_fmt_n(counts$r04_without_narrow)}; ever BV = {am_fmt_n(counts$r04_bv_broad)} / {am_fmt_n(counts$r04_bv_narrow)}; ABVD = {am_fmt_n(counts$r04_bv_abvd_broad)} / {am_fmt_n(counts$r04_bv_abvd_narrow)}; AVD = {am_fmt_n(counts$r04_bv_avd_broad)} / {am_fmt_n(counts$r04_bv_avd_narrow)}; ABVD or AVD = {am_fmt_n(counts$r04_bv_abvd_or_avd_broad)} / {am_fmt_n(counts$r04_bv_abvd_or_avd_narrow)} (scope: Gantt patients)")),
    "AM-R02" = list(code_count = glue("combos 'Just Chemo' rows = {am_fmt_n(counts$r02_combo_rows)}; distinct gantt drug_names found in Drug.Names = {am_fmt_n(counts$r02_gantt_drugs_in_combos)} of {am_fmt_n(counts$r02_gantt_drugs_distinct)}")),
    "AM-R05" = list(
      code_count = glue("Gantt = {am_fmt_n(counts$r05_gantt)}; old cohort = {am_fmt_n(counts$r05_old)}; v3.15 cohort = {am_fmt_n(counts$r05_new)} (R/212 workbook: {wf212})"),
      status = if (eqs(counts$r05_gantt, 8420L) && eqs(counts$r05_new, 8420L)) "Confirmed" else "Differs",  # 8,420 is outdated: gantt = 9,179 (probe 216)
      evidence = glue("Overlaps: Gantt and old = {am_fmt_n(counts$r05_overlap_gantt_old)}; Gantt and new = {am_fmt_n(counts$r05_overlap_gantt_new)}; new not in Gantt = {am_fmt_n(counts$r05_new_not_gantt)}; Gantt not in new = {am_fmt_n(counts$r05_gantt_not_new)}. Waterfall old -> new: lost 2-enc {am_fmt_n(counts$r05_lost_2enc)}, gained drop-7 {am_fmt_n(counts$r05_gained_drop7)}, gained TR-HL {am_fmt_n(counts$r05_gained_trhl)}, lost TR-NHL {am_fmt_n(counts$r05_lost_trnhl)}.")),
    "AM-R17" = list(code_count = glue("with death record = {am_fmt_n(counts$r17_n_with_death)}; gap >= 14 = {am_fmt_n(counts$r17_ge14)}; > 14 = {am_fmt_n(counts$r17_gt14)}; 1..14 = {am_fmt_n(counts$r17_within14)}; > 30 (code) = {am_fmt_n(counts$r17_gt30)}")),
    "AM-R21" = list(code_count = glue("TR-HL without TR-NHL in DEMOGRAPHIC = {am_fmt_n(counts$r21_trhl_only)}; meeting rule A without TR force-include = {am_fmt_n(counts$r21_trhl_only_ruleA)}")),
    "AM-R25" = list(code_count = am_fmt_n(counts$c09_dob1900),
                    status = if (eqs(counts$c09_dob1900, 215L)) "Confirmed" else "Differs")
  )
  cc <- lapply(cc, function(x) { x$code_count <- as.character(x$code_count); if (!is.null(x$evidence)) x$evidence <- as.character(x$evidence); x })
  rm_tbl  <- am_apply_counts(rm_tbl, cc)
  counts$r03_crosstab <- NULL
  amb_tbl <- am_fill_ambiguity_counts(mutate(amb_tbl, count_key = ifelse(count_key == "r03_crosstab", NA_character_, count_key)), counts)
  crosstab_rows <- xt |> transmute(amb_id = "A05", rule_id = "AM-R03", am_text = "129 F/F; 11 T/F",
                                   option = paste0("HL=", `TR HL`, " / NHL=", `TR NHL`),
                                   meaning = "TR HL x TR NHL cell", count = n_display)
  amb_tbl <- bind_rows(amb_tbl, crosstab_rows)
} else {
  amb_tbl <- am_fill_ambiguity_counts(amb_tbl, list())
}

# ---- Stated-count check list (AUDIT-02): AM value beside reproduced value ---------------------
code_for <- function(id) switch(id,
  C01 = counts$r05_gantt, C02 = counts$r04_without_broad, C03 = counts$r04_bv_broad,
  C04 = counts$r04_bv_abvd_broad, C05 = counts$r04_bv_avd_broad, C06 = counts$tr_hl_only,
  C07 = counts$tr_neither, C08 = counts$r04_bv_abvd_or_avd_broad, C09 = counts$c09_dob1900)
stated_out <- stated |>
  rowwise() |>
  mutate(code_value = { v <- code_for(count_id); if (is.null(v)) "Pending HiPerGator" else am_fmt_n(v) },
         am_value = am_fmt_n(am_value)) |>
  ungroup() |>
  transmute(amb_id = paste0("COUNT-", count_id), rule_id, am_text = paste0(what, " [", stated_in, "]"),
            option = paste0("AM states ", am_value), meaning = "reproduced by this script (see rule_matrix for the other reading)",
            count = code_value)
amb_tbl <- bind_rows(amb_tbl, stated_out)

key <- bind_rows(
  tibble::tibble(item = c("run_date", "script", "mode", "analytic_manual", "brief",
                          "probe_files", "suppression", "status_vocabulary"),
                 value = c(RUN_DATE, "R/216_am_conformance_audit.R",
                           if (STATIC_ONLY) "STATIC ONLY (code reading; no data): count-dependent statuses stay 'Pending HiPerGator'; code counts blank"
                           else "FULL RUN (read-only; no rds written)",
                           "AnalyticManual_2026.11.24.docx",
                           ".planning/prompts/MILESTONE_am_conformance_tr_dx.md",
                           paste(PROBE_FILES, collapse = "; "),
                           "Counts 1-10 shown as <11; no patient-level values in this workbook",
                           paste(AM_STATUS_VOCAB, collapse = ", "))),
  inputs,
  tibble::tibble(item = c("sheets", "notes"),
                 value = c("KEY, rule_matrix, gg_tasks, am_ambiguities",
                           paste("AM-R04 'without dx' is shown under a broad (has_autoimmune_dx) and a narrow (immune_flag dx list) definition.",
                                 "'ABVD or AVD' (C08) is the union; AM gives 14 and 16 separately.",
                                 "Line ranges are from code read 2026-12-09; rules AM-R02b, R03b, R20-R25 were added to the brief's inventory.")))
)

sheets <- list(KEY = key, rule_matrix = rm_tbl, gg_tasks = gg_tbl, am_ambiguities = amb_tbl)
dir.create(here::here("output", "internal"), recursive = TRUE, showWarnings = FALSE)
out_path <- here::here("output", "internal", glue("am_conformance_{RUN_DATE}.xlsx"))
am_write_workbook(sheets, out_path)

st <- table(factor(rm_tbl$status, levels = AM_STATUS_VOCAB))
message(glue("  rules: {nrow(rm_tbl)}; statuses: {paste(names(st), st, sep='=', collapse=', ')}"))
message(glue("  gg_tasks: {nrow(gg_tbl)}; ambiguity rows: {nrow(amb_tbl)}"))
message(glue("  output: {out_path}"))
message("==== R/216 complete (read-only; no rds written) ====")
