# ==============================================================================
# 147_surveillance_modality_frequency.R -- Surveillance Modality Frequency
# ==============================================================================
# [161-07 audit] Updated in Phase 161-05 (compute_followup uses death_date_resolved).
# Purpose:  For every patient with >= 1 HL diagnosis code, count how often each
#           audited Surveillance Strategy modality appears in the extract.
#           Per-code presence (A, A2) is reviewed by the team before the
#           frequency sheets (B/C/D) circulate. Phase 159 adds the BMP, CMP,
#           LIPID, LFT and KIDNEY lab modalities (analyte rules) and a
#           per-patient table of unique post-anchor dates per modality.
#           Phase 160 adds the missing-analyte diagnostic (A3), female-denominator
#           columns for breast imaging, and a generated Codeset_summary sheet.
#
# Inputs:   data/reference/surveillance_codeset.xlsx (sheets Analysis_Codeset,
#           Lab_Analytes, Modalities)
#           DuckDB: DIAGNOSIS, PROCEDURES, LAB_RESULT_CM, ENCOUNTER, DEATH
#
# Outputs (CONFIG$cache$outputs_dir):
#   surveillance_modality_frequency_INTERNAL_<date>.xlsx  unsuppressed; stays on HiPerGator
#   surveillance_modality_frequency_<date>.xlsx           release; cells 1-10 -> "<11"
#   surveillance_modality_patient_<date>.rds              ID x modality (SURV-06); stays on HiPerGator
#   surveillance_patient_modality_dates_<date>.rds/.csv   one row per ID (LAB-06); stays on HiPerGator
#
# Requirements: SURV-01..SURV-06, LAB-01..LAB-07
# Decisions:    158-CONTEXT.md D-01..D-30; 159-CONTEXT.md D-01..D-27;
#               160-CONTEXT.md D-01..D-13
# All counting logic lives in R/utils/utils_surveillance.R (unit-tested).
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(tidyr)
  library(glue)
  library(openxlsx)
  library(readr)
})

source("R/00_config.R")
if (!exists("load_surveillance_codeset")) source("R/utils/utils_surveillance.R")
if (!exists("get_hl_any_dx_ids"))         source("R/utils/utils_treatment.R")
if (!exists("get_last_activity"))         source("R/utils/utils_activity.R")   # 161-05
if (!exists("resolve_death_date"))        source("R/utils/utils_death.R")       # 161-05

message("DEBUG: pcornet_con exists before open: ", exists("pcornet_con", envir = .GlobalEnv))
if (!exists("pcornet_con", envir = .GlobalEnv)) open_pcornet_con()
message("DEBUG: pcornet_con exists after open:  ", exists("pcornet_con", envir = .GlobalEnv))
if (exists("pcornet_con", envir = .GlobalEnv)) {
  message("DEBUG: USE_DUCKDB = ", get("USE_DUCKDB", envir = .GlobalEnv))
  message("DEBUG: tables = ", paste(DBI::dbListTables(pcornet_con), collapse = ", "))
}

# ---- Run constants (all reported on the KEY sheet) ----
EXTRACT_CUTOFF     <- as.Date(EXTRACT_DATE)          # D-09; from CONFIG (R/00_config.R line 84)
ANCHOR_DAY_IS_POST <- FALSE                          # D-25: anchor-day events count as pre-anchor
SUPPRESS_THRESHOLD <- 10L                            # D-27
A3_SEED            <- 2026L                          # 160 D-03: fixed sampling seed
A3_MAX_DAYS        <- 5000L                          # 160 D-03: max sampled days per A3 group
A3_TOP_N           <- 25L                            # 160 D-08: candidates kept per rule x missing analyte
CODESET_PATH       <- file.path("data", "reference", "surveillance_codeset.xlsx")
CROSSWALK_PATH     <- file.path("data", "reference", "lab_code_crosswalk.xlsx")
EXCLUDED_CDM_TABLES <- c("DIAGNOSIS")               # 163 D-01: surveillance-event collection skips these tables
run_date <- Sys.getenv("RUN_DATE", format(Sys.Date(), "%Y%m%d"))
out_dir  <- CONFIG$cache$outputs_dir

message(glue("=== Surveillance modality frequency (run {run_date}) ==="))

# ==============================================================================
# SECTION 1: CODESET AND DENOMINATOR ----
# ==============================================================================

codeset_full <- load_surveillance_codeset()

# 163 D-01: split out excluded CDM tables before any counting
codeset_excluded <- codeset_full |> dplyr::filter(cdm_table %in% EXCLUDED_CDM_TABLES)
codeset          <- codeset_full |> dplyr::filter(!cdm_table %in% EXCLUDED_CDM_TABLES)
if (nrow(codeset_excluded) > 0)
  message(glue("  Codeset: {nrow(codeset_excluded)} rows excluded ",
               "(cdm_table in {paste(EXCLUDED_CDM_TABLES, collapse=', ')}): ",
               "IDs ", paste(codeset_excluded$codeset_row_id, collapse = ", ")))

analytes   <- load_lab_analytes(codeset = codeset)       # Phase 159 LAB-01
mod_lookup <- load_modality_lookup(codeset = codeset)    # Phase 159 LAB-06
elig       <- modality_eligible_sex(mod_lookup)          # Phase 160 IMP-04
message(glue("  Codeset: {nrow(codeset)} rows used ({nrow(codeset_excluded)} excluded), ",
             "{n_distinct(codeset$modality)} modalities; ",
             "Lab_Analytes: {nrow(analytes)} codes for {n_distinct(analytes$analyte)} analytes"))

denom_all <- get_hl_any_dx_ids()
confirmed_ids <- get_hl_patient_ids()

stopifnot(
  "HL any-dx denominator is empty (D-24)" = nrow(denom_all) > 0,
  "get_hl_patient_ids() returned no IDs (D-24)" = length(confirmed_ids) > 0,
  "Every confirmed-cohort ID must be in the HL any-dx set (success criterion 2)" =
    all(confirmed_ids %in% denom_all$ID),
  "HL any-dx N must be >= confirmed-cohort N" =
    nrow(denom_all) >= length(unique(confirmed_ids))
)

n_no_anchor <- sum(is.na(denom_all$hl_anchor_date))
denominator <- denom_all |> filter(!is.na(hl_anchor_date))
message(glue("  Denominator: {nrow(denominator)} HL any-dx patients ",
             "({n_no_anchor} dropped: no usable HL diagnosis date); ",
             "{sum(denominator$in_confirmed_cohort)} in confirmed cohort"))

# ==============================================================================
# SECTION 2: DUCKDB HANDLES AND HL ID TEMP TABLE ----
# ==============================================================================

lazy_table <- function(name) {
  t <- get_pcornet_table(name)
  if (!inherits(t, "tbl_lazy"))
    stop(glue("get_pcornet_table('{name}') is not a lazy DuckDB tbl (L-5)"))
  t
}

proc_tbl  <- lazy_table("PROCEDURES")
lab_tbl   <- lazy_table("LAB_RESULT_CM")
dx_tbl    <- lazy_table("DIAGNOSIS")
enc_tbl   <- lazy_table("ENCOUNTER")
death_tbl <- lazy_table("DEATH")
demo_tbl  <- lazy_table("DEMOGRAPHIC")                   # Phase 160 IMP-04

con <- dbplyr::remote_con(proc_tbl)
hl_ids_tbl <- dplyr::copy_to(con, tibble(ID = denominator$ID),
                             name = "tmp_surv_hl_ids",
                             temporary = TRUE, overwrite = TRUE)

# Parse whichever date columns exist, coalescing in the given order
pick_date <- function(df, cols) {
  out <- rep(as.Date(NA), nrow(df))
  for (cl in intersect(cols, names(df)))
    out <- dplyr::coalesce(out, parse_pcornet_date(df[[cl]]))
  out
}

pull_codes <- function(tbl, cols, where) {
  tbl |>
    semi_join(hl_ids_tbl, by = "ID") |>
    filter(dplyr::sql(where)) |>
    select(any_of(cols)) |>
    collect()
}

codes_for <- function(table, match_type) {
  codeset$code_norm[codeset$cdm_table == table & codeset$match == match_type]
}

# ==============================================================================
# SECTION 3: PROCEDURES (no PX_TYPE filter in SQL; type checked in R for QC) ----
# ==============================================================================

proc_raw <- pull_codes(
  proc_tbl, c("ID", "PX", "PX_TYPE", "PX_DATE", "ADMIT_DATE"),
  surv_code_where("PX", codes_for("PROCEDURES", "exact"),
                  codes_for("PROCEDURES", "prefix")))
proc_events_in <- tibble(
  ID = proc_raw$ID, code_raw = proc_raw$PX, type_val = proc_raw$PX_TYPE,
  event_date = pick_date(proc_raw, c("PX_DATE", "ADMIT_DATE")),
  source_table = "PROCEDURES")
message(glue("  PROCEDURES rows collected: {nrow(proc_raw)}"))

# ==============================================================================
# SECTION 4: LAB_RESULT_CM (LAB_LOINC, then LAB_PX where LAB_PX_TYPE = 'LC') ----
# ==============================================================================

lab_exact <- codes_for("LAB_RESULT_CM", "exact")
lab_comp  <- unlist(lapply(codeset$code_norm[codeset$match == "component_all_same_day"],
                           surv_components))
lab_codes <- unique(c(lab_exact, lab_comp))
has_lab_px <- all(c("LAB_PX", "LAB_PX_TYPE") %in% colnames(lab_tbl))

lab_where <- surv_code_where("LAB_LOINC", lab_codes, codes_for("LAB_RESULT_CM", "prefix"))
if (has_lab_px)
  lab_where <- paste0("(", lab_where, " OR (TRIM(LAB_PX_TYPE) = 'LC' AND ",
                      surv_code_where("LAB_PX", lab_codes,
                                      codes_for("LAB_RESULT_CM", "prefix")), "))")

lab_raw <- pull_codes(
  lab_tbl, c("ID", "LAB_LOINC", "LAB_PX", "LAB_PX_TYPE",
             "RESULT_DATE", "SPECIMEN_DATE", "LAB_ORDER_DATE"),
  lab_where)
lab_date <- pick_date(lab_raw, c("RESULT_DATE", "SPECIMEN_DATE", "LAB_ORDER_DATE"))
loinc_hit <- normalize_surv_code(dplyr::coalesce(lab_raw$LAB_LOINC, "")) %in% lab_codes |
  Reduce(`|`, lapply(codes_for("LAB_RESULT_CM", "prefix"), function(p)
    startsWith(normalize_surv_code(dplyr::coalesce(lab_raw$LAB_LOINC, "")), p)), FALSE)
lab_code_raw <- as.character(if (has_lab_px) ifelse(loinc_hit, lab_raw$LAB_LOINC, lab_raw$LAB_PX) else lab_raw$LAB_LOINC)
lab_events_in <- tibble(ID = lab_raw$ID, code_raw = lab_code_raw, type_val = "",
                        event_date = lab_date, source_table = "LAB_RESULT_CM")
message(glue("  LAB_RESULT_CM rows collected: {nrow(lab_raw)}"))

# ==============================================================================
# SECTION 4B: ANALYTE PULL FOR LAB RULES (Phase 159 LAB-01..LAB-03, L-6) ----
# ==============================================================================
# DISTINCT ID x code x raw date inside DuckDB, HL IDs via the temp table, then
# dates parsed after collect (158 D-28). Codes map to analytes via Lab_Analytes.

la_lab  <- analytes$code_norm[analytes$cdm_table == "LAB_RESULT_CM"]
la_proc <- analytes$code_norm[analytes$cdm_table == "PROCEDURES"]

an_lab_where <- surv_code_where("LAB_LOINC", la_lab)
if (has_lab_px)
  an_lab_where <- paste0("(", an_lab_where, " OR (TRIM(LAB_PX_TYPE) = 'LC' AND ",
                         surv_code_where("LAB_PX", la_lab), "))")
an_lab_raw <- lab_tbl |>
  semi_join(hl_ids_tbl, by = "ID") |>
  filter(dplyr::sql(an_lab_where)) |>
  select(any_of(c("ID", "LAB_LOINC", "LAB_PX", "LAB_PX_TYPE",
                  "RESULT_DATE", "SPECIMEN_DATE", "LAB_ORDER_DATE"))) |>
  distinct() |>
  collect()
an_loinc <- normalize_surv_code(dplyr::coalesce(an_lab_raw$LAB_LOINC, ""))
an_lab_code <- as.character(if (has_lab_px) ifelse(an_loinc %in% la_lab, an_lab_raw$LAB_LOINC, an_lab_raw$LAB_PX) else an_lab_raw$LAB_LOINC)

an_proc_raw <- proc_tbl |>
  semi_join(hl_ids_tbl, by = "ID") |>
  filter(dplyr::sql(surv_code_where("PX", la_proc))) |>
  select(any_of(c("ID", "PX", "PX_TYPE", "PX_DATE", "ADMIT_DATE"))) |>
  distinct() |>
  collect()

analyte_hits <- map_analyte_hits(
  bind_rows(
    tibble(ID = an_lab_raw$ID, code_raw = an_lab_code, type_val = "",
           event_date = pick_date(an_lab_raw, c("RESULT_DATE", "SPECIMEN_DATE", "LAB_ORDER_DATE")),
           cdm_table = "LAB_RESULT_CM"),
    tibble(ID = an_proc_raw$ID, code_raw = an_proc_raw$PX, type_val = an_proc_raw$PX_TYPE,
           event_date = pick_date(an_proc_raw, c("PX_DATE", "ADMIT_DATE")),
           cdm_table = "PROCEDURES")) |>
    filter(!is.na(event_date)),
  analytes)
message(glue("  Analyte rows collected: LAB_RESULT_CM {nrow(an_lab_raw)}, ",
             "PROCEDURES {nrow(an_proc_raw)}; mapped hits {nrow(analyte_hits)}"))

# ==============================================================================
# SECTION 5: DIAGNOSIS (surveillance collector removed — 163 D-01) ----
# ==============================================================================
# DIAGNOSIS is listed in EXCLUDED_CDM_TABLES.  The HL denominator and anchor
# reads (C81*/201* codes) in SECTION 1 are NOT affected — only the surveillance-
# event collector is removed here.

# ==============================================================================
# SECTION 6: FOLLOW-UP (D-09, D-10, D-26, D-28; updated Phase 161-05) ----
# ==============================================================================
# 161-05: use shared activity and death definitions (D1-D4).
# get_last_activity() queries nine CDM tables for last clinical contact.
# resolve_death_date() applies grace-period plausibility check (D1) and
# source-priority resolution (D3); implausible dates -> NA (D2).
# compute_followup() consumes these outputs directly (new signature).

activity       <- get_last_activity(con, denominator, EXTRACT_CUTOFF)   # D4

death_raw <- death_tbl |>
  semi_join(hl_ids_tbl, by = "ID") |>
  select(any_of(c("ID", "DEATH_DATE", "DEATH_SOURCE"))) |>
  collect()
death_rows <- tibble(
  ID           = death_raw$ID,
  DEATH_DATE   = parse_pcornet_date(death_raw$DEATH_DATE),
  DEATH_SOURCE = if ("DEATH_SOURCE" %in% names(death_raw)) death_raw$DEATH_SOURCE
                 else NA_character_)

death_resolved <- resolve_death_date(death_rows, activity,
                                  treatment_tbl = load_last_treatment_dates(cutoff = EXTRACT_CUTOFF))  # 219.3 D05 rule from config

followup <- compute_followup(denominator, activity, death_resolved, EXTRACT_CUTOFF)

# ---- 161-05: flag summary (aggregate only; never patient-level) ----
flag_summary <- dplyr::count(followup, death_flag, fu_status, fu_reason)
message("[161-05] death_flag x fu_status x fu_reason:")
print(flag_summary, n = Inf)
readr::write_csv(flag_summary, file.path(out_dir, "161_flag_summary.csv"))
message(glue("  Wrote output/161_flag_summary.csv ({nrow(flag_summary)} flag combinations)"))

# D2: confirm no patient with NA death_date_resolved is counted as deceased
n_na_death <- sum(is.na(followup$death_date_resolved))
n_flagged_not_dead <- followup |>
  dplyr::filter(death_flag %in% c("implausible_post_activity", "conflicting_unresolved")) |>
  nrow()
message(glue("  [161-05] {n_na_death} patients with NA death_date_resolved ",
             "(censored at obs_end, not counted as deceased); ",
             "{n_flagged_not_dead} flagged as implausible/conflicting_unresolved"))

# Sex for the eligible-sex views (160 IMP-04); missing or non-F/M -> "UN" downstream
demo_raw <- demo_tbl |>
  semi_join(hl_ids_tbl, by = "ID") |>
  select(ID, SEX) |>
  distinct() |>
  collect()
sex_lookup <- tibble(ID = demo_raw$ID, sex = as.character(demo_raw$SEX)) |>
  filter(ID %in% followup$ID)

# ==============================================================================
# SECTION 7: MATCH, COMPONENT RULE, WINDOW ----
# ==============================================================================

# 163 D-01: assert no excluded rows slipped into the codeset used for matching
stopifnot(!any(codeset$cdm_table %in% EXCLUDED_CDM_TABLES))

matched_coded <- match_coded_events(
  bind_rows(proc_events_in, lab_events_in) |> filter(!is.na(event_date)),
  codeset)
comp <- build_component_events(lab_events_in |> select(ID, code_raw, event_date), codeset)
an_rules <- build_analyte_events(analyte_hits, codeset)          # Phase 159 LAB-03
matched_all <- bind_rows(matched_coded, comp$events, an_rules$events)

events_win <- classify_event_window(matched_all, followup,
                                    anchor_day_is_post = ANCHOR_DAY_IS_POST)

# D-05 grain, used for all frequency outputs
event_dedup <- events_win |>
  filter(type_ok) |>
  distinct(ID, modality, event_date, window)
stopifnot("Event table must have no duplicate ID x modality x date rows" =
            !anyDuplicated(event_dedup[, c("ID", "modality", "event_date")]))

# ==============================================================================
# SECTION 8: OUTPUT TABLES ----
# ==============================================================================

A_code_presence <- build_code_presence(codeset, matched_all) |>
  select(codeset_row_id, modality, submodality, code_system, code, code_norm,
         cdm_table, type_filter, match, tier, plausibility, present, n_records,
         n_patients, n_patient_dates, first_date, last_date,
         n_records_other_type, other_types)

A2_analyte_presence <- build_analyte_presence(analytes, analyte_hits)   # LAB-04

mod_keys <- tibble(modality = names(mod_lookup))   # display order from the Modalities sheet
sub_keys <- codeset |> filter(submodality != "") |>
  distinct(modality, submodality) |> arrange(modality, submodality)

# Modality-level rows get the eligible-sex view where the Modalities sheet asks
# for it (160 IMP-04); all-patient columns are unchanged (L-5).
mod_stats <- function(tiers) {
  bind_rows(lapply(mod_keys$modality, function(m)
    compute_eligible_modality_stats(events_win, followup, tibble(modality = m), tiers,
                                    sex_lookup, elig[[m]])))
}
stats_for <- function(tiers) {
  bind_rows(
    mod_stats(tiers) |>
      mutate(submodality = "(all)"),
    compute_modality_stats(events_win, followup, sub_keys, tiers,
                           by = c("modality", "submodality"))) |>
    relocate(modality, submodality) |>
    arrange(modality, submodality != "(all)", submodality)
}

B_primary <- stats_for("primary")
S_sens    <- stats_for("sensitivity")
S_any     <- stats_for(c("primary", "sensitivity"))

plain_B <- compute_modality_stats(events_win, followup, mod_keys, "primary") |> arrange(modality)
chk_B   <- B_primary |> filter(submodality == "(all)") |> select(all_of(names(plain_B))) |> arrange(modality)
stopifnot("L-5: eligibility must not change the all-patient B columns" =
            isTRUE(all.equal(as.data.frame(chk_B), as.data.frame(plain_B), check.attributes = FALSE)))

prefix_cols <- function(df, p) rename_with(df, ~ paste0(p, .x), -c(modality, submodality))
C_with_sensitivity <- prefix_cols(B_primary, "primary_") |>
  left_join(prefix_cols(S_sens, "sensitivity_"), by = c("modality", "submodality")) |>
  left_join(prefix_cols(S_any,  "any_"),         by = c("modality", "submodality"))

stopifnot(
  "primary <= primary-or-sensitivity patients for every modality" =
    all(C_with_sensitivity$primary_n_patients <= C_with_sensitivity$any_n_patients),
  "sensitivity <= primary-or-sensitivity patients for every modality" =
    all(C_with_sensitivity$sensitivity_n_patients <= C_with_sensitivity$any_n_patients),
  "primary-or-sensitivity patients <= denominator" =
    all(C_with_sensitivity$any_n_patients <= nrow(denominator)),
  "Total person-years must be positive" = sum(followup$person_years) > 0
)

D_pre_vs_post <- events_win |>
  filter(type_ok) |>
  mutate(tier_scope = "any") |>
  bind_rows(events_win |> filter(type_ok, tier == "primary") |> mutate(tier_scope = "primary")) |>
  distinct(tier_scope, ID, modality, event_date, window) |>
  group_by(modality, tier_scope, window) |>
  summarise(n_patients = n_distinct(ID), n_event_dates = n(), .groups = "drop") |>
  complete(modality = mod_keys$modality, tier_scope = c("primary", "any"),
           window = c("pre", "post", "after_followup"),
           fill = list(n_patients = 0L, n_event_dates = 0L)) |>
  pivot_wider(names_from = window, values_from = c(n_patients, n_event_dates)) |>
  select(modality, tier_scope,
         n_patients_pre, n_patients_post, n_patients_after_followup,
         n_event_dates_pre, n_event_dates_post, n_event_dates_after_followup) |>
  arrange(modality, desc(tier_scope))

pt_modality <- build_patient_modality(events_win, followup)

# ---- LAB-06: one row per denominator ID, unique post-anchor dates per modality ----
patient_wide <- build_patient_modality_dates(events_win, followup, mod_lookup)

pw_all_B <- filter(B_primary, submodality == "(all)")
pw_all_C <- filter(S_any, submodality == "(all)")
n_pos <- function(col) sum(patient_wide[[col]] > 0)
sc4_ok <- vapply(names(mod_lookup), function(m) {
  p <- mod_lookup[[m]]
  n_pos(paste0("n_dates_", p))     == pw_all_B$n_patients[pw_all_B$modality == m] &&
  n_pos(paste0("n_dates_", p, "_any")) == pw_all_C$n_patients[pw_all_C$modality == m]
}, logical(1))
sc5_ok <- vapply(mod_lookup, function(p)
  all(patient_wide[[paste0("n_dates_", p)]] <= patient_wide[[paste0("n_dates_", p, "_any")]]),
  logical(1))
nest_le <- function(a, b) {   # a's primary dates <= b's primary dates, per ID (159 D-01)
  if (!all(c(a, b) %in% names(mod_lookup))) return(TRUE)
  all(patient_wide[[paste0("n_dates_", mod_lookup[[a]])]] <=
        patient_wide[[paste0("n_dates_", mod_lookup[[b]])]])
}
stopifnot(
  "LAB-06: one row per denominator ID" = nrow(patient_wide) == nrow(followup),
  "SC-4: per-patient positives must equal B/C n_patients for every modality" = all(sc4_ok),
  "SC-5: primary dates <= primary-or-sensitivity dates for every ID x modality" = all(sc5_ok),
  "SC-6 nesting: CMP <= BMP per ID" = nest_le("CMP", "BMP"),
  "SC-6 nesting: CMP <= LFT per ID" = nest_le("CMP", "LFT"),
  "SC-6 nesting: BMP <= KIDNEY per ID" = nest_le("BMP", "KIDNEY")
)

# ---- A3: missing-analyte diagnostic (160 IMP-02; report only, L-2) ----
a3 <- summarise_missing_analyte(analyte_hits, codeset)
a3_chk <- full_join(
  an_rules$near_miss |>
    filter(match == "analyte_all_same_day", n_listed >= 2, n_analytes_present == n_listed - 1L) |>
    select(codeset_row_id, n_near = n_id_dates),
  a3$overall |> group_by(codeset_row_id) |> summarise(n_a3 = sum(n_id_dates), .groups = "drop"),
  by = "codeset_row_id") |>
  mutate(across(c(n_near, n_a3), ~ coalesce(as.integer(.x), 0L)))
stopifnot("A3 block 1 must reconcile with the near-miss table at n_listed - 1" =
            all(a3_chk$n_near == a3_chk$n_a3))

a3_sample <- select_a3_sample(a3$days, n_max = A3_MAX_DAYS, seed = A3_SEED)
a3_days   <- distinct(a3_sample, ID, event_date)
a3_date_cols <- intersect(c("RESULT_DATE", "SPECIMEN_DATE", "LAB_ORDER_DATE"), colnames(lab_tbl))
a3_dialect <- if (inherits(con, "duckdb_connection")) "duckdb" else "sqlite"
a3_cand <- tibble(ID = character(), event_date = as.Date(character()))
if (nrow(a3_days) > 0) {
  # 160 D-09: join sampled ID x dates inside the database (L-4), then re-parse
  # and keep exact matches in R. Lab_Analytes LOINCs are excluded in SQL.
  a3_days_tbl <- dplyr::copy_to(
    con, transmute(a3_days, ID, a3_date = if (a3_dialect == "duckdb") event_date else format(event_date)),
    name = "tmp_surv_a3_days", temporary = TRUE, overwrite = TRUE)
  known_loinc <- analytes$code_norm[analytes$cdm_table == "LAB_RESULT_CM"]
  a3_raw <- lab_tbl |>
    mutate(a3_date = dplyr::sql(surv_sql_date_expr(a3_date_cols, a3_dialect))) |>
    inner_join(a3_days_tbl, by = c("ID", "a3_date")) |>
    filter(dplyr::sql(paste0("(LAB_LOINC IS NULL OR TRIM(LAB_LOINC) = '' OR NOT ",
                             surv_code_where("LAB_LOINC", known_loinc), ")"))) |>
    select(any_of(c("ID", "LAB_LOINC", "LAB_PX", "LAB_PX_TYPE", "RAW_LAB_CODE",
                    "RAW_LAB_NAME", "RESULT_UNIT", a3_date_cols))) |>
    distinct() |>
    collect()
  a3_cand <- a3_raw |>
    mutate(event_date = pick_date(a3_raw, a3_date_cols)) |>
    semi_join(a3_days, by = c("ID", "event_date"))
}
a3_day_cover <- if (nrow(a3_days)) nrow(distinct(a3_cand, ID, event_date)) / nrow(a3_days) else NA_real_
if (!is.na(a3_day_cover) && a3_day_cover < 0.5)
  message(glue("  WARNING A3: only {round(100 * a3_day_cover)}% of sampled days returned lab rows; ",
               "check the date format behind surv_sql_date_expr() before trusting block 2"))

a3_excluded <- readxl::read_excel(CODESET_PATH, sheet = "Lab_Analytes_Excluded", col_types = "text")
a3_master <- character()
if (file.exists(CROSSWALK_PATH)) {
  a3_master <- normalize_surv_code(readxl::read_excel(CROSSWALK_PATH, sheet = "MASTER", col_types = "text")$code)
} else {
  message("  A3: crosswalk not found at ", CROSSWALK_PATH, "; in_master will be FALSE")
}
a3_rank <- rank_candidate_codes(a3_cand, a3_sample, analytes, a3_excluded, a3_master, top_n = A3_TOP_N)
a3_raw_top <- any(a3_rank$code_source == "RAW" & a3_rank$rank <= 5)
if (a3_raw_top)
  message("  A3: a top-5 candidate exists only as RAW_LAB_CODE (no LOINC). Adding it needs a new ",
          "Lab_Analytes match column - flag at checkpoint 1, do not improvise.")

codeset_summary <- build_codeset_summary(codeset, analytes, A2_analyte_presence)   # 163 D-02

# ---- QC ----
count_by <- function(df, col) if (nrow(df)) paste(names(table(df[[col]])), table(df[[col]]), sep = "=", collapse = "; ") else ""
qc <- tibble::tribble(
  ~check, ~value, ~note,
  "HL any-dx patients (before date filter)", nrow(denom_all), "",
  "Dropped: no usable HL diagnosis date", n_no_anchor, "",
  "Denominator N", nrow(denominator), "",
  "Confirmed-cohort IDs (get_hl_patient_ids)", length(unique(confirmed_ids)), "all contained in any-dx set",
  "Follow-up positive", sum(followup$fu_status == "positive"), "",
  "Follow-up zero (0 person-years; same-day last contact)", sum(followup$fu_status == "zero"), "161-05: reported separately from negative",
  "Follow-up negative (should be 0 after D6)", sum(followup$fu_status == "negative"), "161-05: reported separately; D6 fixes posthumous dx",
  "Total person-years", round(sum(followup$person_years), 1), "",
  "PROCEDURES rows collected", nrow(proc_raw), count_by(proc_raw, "PX_TYPE"),
  "LAB_RESULT_CM rows collected", nrow(lab_raw), if (has_lab_px) "LAB_LOINC + LAB_PX(LC)" else "LAB_LOINC only",
  "Codeset rows excluded (DIAGNOSIS)", nrow(codeset_excluded), glue("163 D-01; IDs: {paste(codeset_excluded$codeset_row_id, collapse=', ')}"),
  "Matched rows, type ok", sum(matched_all$type_ok), "",
  "Matched rows, other PX_TYPE/DX_TYPE (not counted)", sum(!matched_all$type_ok), count_by(filter(matched_all, !type_ok), "type_val"),
  "Matched events: pre-anchor", sum(events_win$type_ok & events_win$window == "pre"), glue("anchor day counted as {if (ANCHOR_DAY_IS_POST) 'post' else 'pre'}"),
  "Matched events: post-anchor", sum(events_win$type_ok & events_win$window == "post"), "",
  "Matched events: after follow-up end (excluded)", sum(events_win$type_ok & events_win$window == "after_followup"), "",
  "De-duplicated ID x modality x date rows", nrow(event_dedup), glue("collapsed from {sum(events_win$type_ok)} matched rows"),
  "CBC component days with some but not all components", sum(comp$near_miss$n_partial_id_dates), "D-22 near-miss",
  "Analyte rows collected: LAB_RESULT_CM (distinct ID x code x date)", nrow(an_lab_raw), if (has_lab_px) "LAB_LOINC + LAB_PX(LC)" else "LAB_LOINC only",
  "Analyte rows collected: PROCEDURES (distinct ID x code x date)", nrow(an_proc_raw), count_by(an_proc_raw, "PX_TYPE"),
  "Analyte hits, other PX_TYPE (not counted)", sum(!analyte_hits$type_ok), count_by(filter(analyte_hits, !type_ok), "type_val"),
  "Analyte rule events (all rule rows, all windows)", nrow(an_rules$events), "159 D-08..D-10; near-miss table below",
  "Lab_Analytes codes present", sum(A2_analyte_presence$present), glue("of {nrow(analytes)}"),
  "A2 rows minus Lab_Analytes rows", nrow(A2_analyte_presence) - nrow(analytes), "must be 0",
  "Per-patient table rows minus denominator N", nrow(patient_wide) - nrow(denominator), "must be 0",
  "A_code_presence rows minus codeset rows", nrow(A_code_presence) - nrow(codeset), "must be 0",
  "Denominator by DEMOGRAPHIC.SEX", nrow(followup), count_by(left_join(select(followup, ID), sex_lookup, by = "ID") |> mutate(sex = coalesce(sex, "missing")), "sex"),
  "A3 sampled days (near-miss + comparison)", nrow(a3_days), glue("seed {A3_SEED}; max {A3_MAX_DAYS} per group; one day per patient per group"),
  "A3 candidate lab rows on sampled days", nrow(a3_cand), glue("{round(100 * coalesce(a3_day_cover, 0))}% of sampled days returned rows"),
  "A3 top-5 candidate only as RAW_LAB_CODE", as.integer(a3_raw_top), "1 = needs a new match column (flag at checkpoint)"
)

# ==============================================================================
# SECTION 9: WRITE OUTPUTS ----
# ==============================================================================

verify_rows <- codeset |> filter(plausibility == "verify")
rule_rows_key <- codeset |> filter(match %in% SURV_ANALYTE_MATCHES)
rule_text <- paste0(rule_rows_key$modality, " ",
                    ifelse(rule_rows_key$match == "analyte_all_same_day", "primary: all of ",
                           paste0("sensitivity: >= ", rule_rows_key$min_analyte_count, " of ")),
                    gsub(";", ", ", rule_rows_key$code_norm), collapse = "; ")
key <- tibble::tribble(
  ~item, ~value,
  "Denominator", "Distinct IDs with >= 1 HL diagnosis code: ICD-10 C81* (DX_TYPE 10) or ICD-9 201* (DX_TYPE 09); NLPHL included.",
  "Denominator N", format(nrow(denominator), big.mark = ","),
  "Confirmed-cohort N (in_confirmed_cohort)", format(sum(denominator$in_confirmed_cohort), big.mark = ","),
  "Anchor date", "Earliest HL diagnosis date (DX_DATE, falling back to ADMIT_DATE).",
  "Anchor-day events", if (ANCHOR_DAY_IS_POST) "Counted as post-anchor." else "Counted as pre-anchor (staging workup) (D-25).",
  "Follow-up end", glue("min(death date, last encounter of any type), capped at {EXTRACT_CUTOFF} (D-09/D-10). Events after follow-up end are excluded (D-25)."),
  "Person-years", "Pooled: post-anchor event dates / total person-years of the whole denominator. Zero-follow-up patients contribute 0 person-years (D-26).",
  "Event grain", "Distinct ID x modality x date; add-on and professional/technical codes on the same day count once (D-05).",
  "Codeset", glue("surveillance_codeset.xlsx, {nrow(codeset_full)} rows loaded; {nrow(codeset_excluded)} excluded (163 D-01); {nrow(codeset)} rows used. Tiers and modalities come only from the kept codeset (L-4)."),
  "Tiers", "primary = code documents the test was done; sensitivity = suggestive only (ICD screening Z-codes). C sheet shows primary, sensitivity and primary-or-sensitivity side by side; never pooled into primary.",
  "Diagnosis codes (163 D-01)", glue("Four codeset rows with cdm_table = DIAGNOSIS are excluded from surveillance-event collection: {paste(codeset_excluded$codeset_row_id, collapse=', ')} ({paste(codeset_excluded$modality, codeset_excluded$code, sep=' ', collapse='; ')}). These were the only sensitivity-tier codes for Echocardiogram, Electrocardiogram, Mammogram and Pulmonary function test; those four modalities now have an empty sensitivity tier (any = primary). The HL denominator and anchor reads (C81*/201* codes) are unaffected."),
  "Stress echo (D-06)", "93350/93351/93352 count under both Echocardiogram and Stress test.",
  "Non-additive", "Modality counts are not additive - a single encounter may contribute to more than one modality (e.g., stress echocardiogram counted under both Echocardiogram and Stress test). Sub-counts are not additive to each other or to the parent.",
  "Thyroid function (D-08)", "Modality renamed from TSH; TSH and Free T4 sub-counts via the codeset submodality column.",
  "CBC fallback (D-22)", "WBC 6690-2 + Hgb 718-7 + PLT 777-3 resulted the same day = one CBC event; sensitivity tier only.",
  "Plausibility: verify (D-12)", paste(verify_rows$code, collapse = ", "),
  "Presence (A sheet)", "Built before de-duplication: each codeset row's own hits. Rows with present = FALSE are highlighted. Matches under a different PX_TYPE/DX_TYPE are shown but not counted.",
  "Lab modalities (Phase 159)", paste0("BMP, CMP, LIPID, LFT, KIDNEY. Primary = a panel code, or every listed analyte resulted the same day. Sensitivity = at least min_analyte_count listed analytes the same day. Rules: ", rule_text, "."),
  "Lab nesting (159 D-01)", "Nested: a CMP day also counts as a BMP, LFT and KIDNEY day, because those analytes were resulted. BMP/CMP/LFT/KIDNEY counts are not additive. KIDNEY primary is creatinine alone, so KIDNEY counts run at least as high as BMP.",
  "Lab analyte codes", "Lab_Analytes sheet: codes chosen from lab_code_crosswalk.xlsx by exact LOINC component and specimen (blood: Ser/Plas, Ser, Plas, Ser/Plas/Bld, Bld, BldV; urine only for the urine kidney markers), plus single-analyte CPT codes. Fingerstick/test-strip, blood-gas pCO2, electrophoresis and qualitative codes are excluded (Lab_Analytes_Excluded).",
  "A2_analyte_presence", "One row per Lab_Analytes code: results (distinct ID x code x date), patients, first/last date. Review rows with a review_note (possible blood-gas or urinalysis source) and glucose first.",
  "E_patient_modality_dates", "INTERNAL only. One row per denominator patient; n_dates_<modality> = distinct post-anchor dates within follow-up (primary); n_dates_<modality>_any = primary or sensitivity. Zeros, never blank.",
  "A3_missing_analyte (Phase 160)", "Report only - never changes any count (L-2). Block 1: days with exactly one listed analyte missing, by missing analyte, overall and by year. Block 2: lab codes not in Lab_Analytes, ranked by lift = share of sampled near-miss days with the code minus share of sampled complete days with it; a replacement for the missing analyte scores near 1, routine labs near 0. Sampled: one day per patient, up to A3_MAX_DAYS days per group, fixed seed. Release copy: LOINC-level only.",
  "Breast imaging denominators (160 D-04)", paste0("All-patient columns measure any breast imaging across the full cohort; female columns measure screening-population uptake (guideline-style) among women (N = ",
    format(sum(left_join(select(followup, ID), sex_lookup, by = "ID")$sex %in% "F"), big.mark = ","), "). Male and unknown-sex patients with a breast imaging event are shown in *_other_sex columns. Release: if either the female or the other-sex count is 1-10, both are withheld, because all-patient = female + other-sex."),
  "Codeset_summary (163 D-02)", "Generated from the kept codeset on every run. One block per modality in sort order, separated by blank rows. Each block: codes table (tier / match / code_system / n_codes / n_codes_present / codes / threshold); followed by analyte table for BMP, CMP, LIPID, LFT and KIDNEY. Analytes per modality come from that modality's own rule rows — shared analytes (e.g., CREATININE) repeat across blocks. No cross-modality analyte block."
)

write_workbook <- function(path, release) {
  sup <- function(df, rules) if (release) suppress_table(df, rules, SUPPRESS_THRESHOLD) else df
  sup_elig <- function(df, prefixes = "") {   # 160 D-11 complementary suppression
    if (release) for (p in prefixes) df <- suppress_eligible_columns(df, p, SUPPRESS_THRESHOLD)
    df
  }
  stat_rules <- function(p = "") setNames(list(
    paste0(p, c("pct_of_denominator", "dates_per_pt_median", "dates_per_pt_q1",
                "dates_per_pt_q3", "dates_per_pt_max")),
    paste0(p, "events_per_person_year")),
    paste0(p, c("n_patients", "total_event_dates")))
  n_cols_D <- grep("^n_", names(D_pre_vs_post), value = TRUE)
  sheets <- list(
    KEY = bind_rows(key, tibble(item = "Suppression",
      value = if (release) as.character(glue("Counts 1-{SUPPRESS_THRESHOLD} shown as <11; derived values blanked."))
              else "INTERNAL - unsuppressed. Do not distribute outside HiPerGator.")),
    A_code_presence = sup(A_code_presence, list(n_records = character(), n_patients = character(),
                                                n_patient_dates = character(),
                                                n_records_other_type = character())),
    A2_analyte_presence = sup(A2_analyte_presence, list(n_results = character(), n_patients = character(),
                                                        n_patient_dates = character(),
                                                        n_results_other_type = character())),
    A3_missing_analyte = sup(a3$overall, list(n_id_dates = character())),
    B_modality_primary = sup(sup_elig(B_primary), stat_rules()),
    C_modality_with_sensitivity = sup(sup_elig(C_with_sensitivity, c("primary_", "sensitivity_", "any_")),
      c(stat_rules("primary_"), stat_rules("sensitivity_"), stat_rules("any_"))),
    D_pre_vs_post_anchor = sup(D_pre_vs_post, setNames(rep(list(character()), length(n_cols_D)), n_cols_D)),
    E_patient_modality_dates = if (release) NULL else patient_wide,   # patient rows: INTERNAL only
    QC = if (release) mutate(qc, value = suppress_small(value, SUPPRESS_THRESHOLD)) else qc,
    # 163 D-02: Codeset_summary is now a flat stacked-block tibble; row_type
    # column is used for bold styling below, then stripped before writeData.
    Codeset_summary = dplyr::select(codeset_summary, -row_type)
  )
  sheets <- sheets[!vapply(sheets, is.null, logical(1))]
  near_miss_out <- if (release)
    mutate(an_rules$near_miss, n_id_dates = suppress_small(n_id_dates, SUPPRESS_THRESHOLD))
  else an_rules$near_miss
  wb <- createWorkbook()
  hdr  <- createStyle(fgFill = "#0021A5", fontColour = "#FFFFFF", textDecoration = "bold",
                      fontName = "Arial", wrapText = TRUE)
  hdr_mod <- createStyle(textDecoration = "bold", fontName = "Arial")   # 163 D-02 modality headers
  flag <- createStyle(fgFill = "#FA4616", fontColour = "#FFFFFF", fontName = "Arial")
  for (nm in names(sheets)) {
    addWorksheet(wb, nm)
    writeData(wb, nm, sheets[[nm]], headerStyle = hdr)
    freezePane(wb, nm, firstRow = TRUE)
    setColWidths(wb, nm, cols = seq_along(sheets[[nm]]), widths = if (nm == "KEY") c(34, 120) else "auto")
  }
  # 163 D-02: bold modality and analyte-header rows in Codeset_summary
  cs_row_types <- codeset_summary$row_type
  bold_data_rows <- which(cs_row_types %in% c("header", "analyte_header")) + 1L  # +1 for the header row written by writeData
  if (length(bold_data_rows))
    addStyle(wb, "Codeset_summary", hdr_mod, rows = bold_data_rows,
             cols = seq_len(ncol(sheets$Codeset_summary)), gridExpand = TRUE)
  # Analyte near-miss block under the QC table (159 D-09 thresholds)
  nm_row <- nrow(sheets$QC) + 4L
  writeData(wb, "QC", "Lab analyte rules: ID x dates by number of listed analytes present (qualifies = met the rule)",
            startRow = nm_row - 1L)
  writeData(wb, "QC", near_miss_out, startRow = nm_row, headerStyle = hdr)
  # A3 blocks 2-3
  a3_year_out <- sup(a3$by_year, list(n_id_dates = character()))
  a3_rank_out <- if (release)
    a3_rank |> filter(code_source != "RAW") |> select(-top_raw_code, -top_raw_name) |>
      (\(d) sup(d, list(n_near_days = c("coverage_near", "lift"),
                         n_control_days = c("coverage_control", "lift"),
                         n_near_sampled = character(), n_control_sampled = character())))()
  else a3_rank
  r <- nrow(sheets$A3_missing_analyte) + 4L
  writeData(wb, "A3_missing_analyte", "Block 1b: near-miss days by missing analyte and calendar year", startRow = r - 1L)
  writeData(wb, "A3_missing_analyte", a3_year_out, startRow = r, headerStyle = hdr)
  r <- r + nrow(a3_year_out) + 4L
  writeData(wb, "A3_missing_analyte", paste0("Block 2: candidate codes not in Lab_Analytes, ranked by lift within rule x missing analyte",
                                             if (release) " (LOINC-level only)" else ""), startRow = r - 1L)
  writeData(wb, "A3_missing_analyte", a3_rank_out, startRow = r, headerStyle = hdr)
  absent <- which(!A_code_presence$present) + 1L
  if (length(absent))
    addStyle(wb, "A_code_presence", flag, rows = absent,
             cols = seq_along(sheets$A_code_presence), gridExpand = TRUE)
  saveWorkbook(wb, path, overwrite = TRUE)
  message(glue("  Wrote {path}"))
}

write_workbook(versioned_output_path(out_dir, "surveillance_modality_frequency_INTERNAL",
                                     ".xlsx", run_date = run_date), release = FALSE)
write_workbook(versioned_output_path(out_dir, "surveillance_modality_frequency",
                                     ".xlsx", run_date = run_date), release = TRUE)

# ==============================================================================
# SENSITIVITY ANALYSIS: exclude implausible / conflicting-unresolved deaths ----
# (161-05 D2 sensitivity; does not change main tables)
# ==============================================================================
# Patients with death_flag in {implausible_post_activity, conflicting_unresolved}
# have death_date_resolved = NA and are censored at obs_end in the main analysis.
# This sensitivity cohort simply removes them to check robustness.

excl_flags <- c("implausible_post_activity", "conflicting_unresolved")
followup_sensitivity <- dplyr::filter(followup, !death_flag %in% excl_flags)

n_excl_sens <- nrow(followup) - nrow(followup_sensitivity)
py_main <- sum(followup$person_years)
py_sens <- sum(followup_sensitivity$person_years)

message(glue("[161-05] Sensitivity exclusion: removing {n_excl_sens} patients ",
             "with death_flag in {{implausible_post_activity, conflicting_unresolved}}"))
message(glue("  Main cohort: N = {nrow(followup)}, person-years = {round(py_main, 1)}"))
message(glue("  Sensitivity cohort: N = {nrow(followup_sensitivity)}, ",
             "person-years = {round(py_sens, 1)}"))

# Re-run per-modality primary-tier stats on the sensitivity cohort
events_win_sens <- dplyr::filter(events_win, ID %in% followup_sensitivity$ID)
sens_stats <- compute_modality_stats(
  events_win_sens, followup_sensitivity, mod_keys, "primary") |>
  dplyr::arrange(modality)

main_stats <- compute_modality_stats(
  events_win, followup, mod_keys, "primary") |>
  dplyr::arrange(modality)

sens_comparison <- dplyr::left_join(
  main_stats |> dplyr::select(modality, n_patients_main = n_patients,
                               total_event_dates_main = total_event_dates,
                               events_per_py_main = events_per_person_year),
  sens_stats |> dplyr::select(modality, n_patients_sens = n_patients,
                               total_event_dates_sens = total_event_dates,
                               events_per_py_sens = events_per_person_year),
  by = "modality") |>
  dplyr::mutate(
    delta_n_patients        = n_patients_sens - n_patients_main,
    delta_total_event_dates = total_event_dates_sens - total_event_dates_main,
    person_years_main = py_main,
    person_years_sens = py_sens,
    n_cohort_main = nrow(followup),
    n_cohort_sens = nrow(followup_sensitivity))

sens_path <- file.path(out_dir, "147_surveillance_sensitivity_excl_no_credible_death.csv")
readr::write_csv(sens_comparison, sens_path)
message(glue("  Wrote {sens_path}"))

message("[161-05] Modality rate differences (main vs sensitivity; primary tier):")
sens_comparison |>
  dplyr::mutate(
    rate_diff = round(events_per_py_sens - events_per_py_main, 4),
    pct_change_n = round(100 * delta_n_patients / pmax(n_patients_main, 1), 1)) |>
  dplyr::select(modality, n_patients_main, n_patients_sens, pct_change_n,
                events_per_py_main, events_per_py_sens, rate_diff) |>
  print(n = Inf)

rds_pt_mod  <- versioned_output_path(out_dir, "surveillance_modality_patient",       ".rds", run_date = run_date)
rds_pt_wide <- versioned_output_path(out_dir, "surveillance_patient_modality_dates", ".rds", run_date = run_date)
csv_pt_wide <- versioned_output_path(out_dir, "surveillance_patient_modality_dates", ".csv", run_date = run_date)
saveRDS(pt_modality, rds_pt_mod)
saveRDS(patient_wide, rds_pt_wide)
utils::write.csv(patient_wide, csv_pt_wide, row.names = FALSE, na = "")
message("[R/147] output: ", basename(rds_pt_wide), "/.csv (", nrow(patient_wide), " patients)")
message("[R/147] output: ", basename(rds_pt_mod), " (", nrow(pt_modality), " ID x modality rows)")
message("=== Surveillance modality frequency complete ===")
