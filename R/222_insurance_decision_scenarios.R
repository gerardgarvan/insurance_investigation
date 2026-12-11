# R/222_insurance_decision_scenarios.R
# ==============================================================================
# Phase 222 (milestone v3.17, brief phase A): decision support for D07, D08, D09.
# Read-only. Computes payer tiers in memory under alternative mappings and reports what each
# option changes. Nothing delivered changes; AMC_PAYER_LOOKUP, PAYER_MAPPING, TIER_MAPPING are not edited.
#
#   D07  Self-pay (code 81): own tier (S0) or merged into Uninsured (S1)
#   D08  "Other government" tier: keep (S0) or fold into Other (S2)
#   D09  Military codes: only 311 is Private today (S0); all military codes found in the data -> Private (S3)
#   S4   all three alternatives together (the manual's scheme as written)
#
# Inputs (each pinned by env var, path and pinned TRUE/FALSE recorded on the KEY sheet; script stops if missing):
#   R222_COHORT_RDS    output/confirmed_hl_cohort.rds          (cohort IDs; column ID)
#   R222_R60_DETAIL    output/tables/payer_resolved_detail_all.csv   (R/60 same-day output, S0 reproduction)
#   R222_R60_IMPACT    output/tables/payer_resolved_impact_all.csv   (R/60 tier counts, S0 reproduction)
#   R222_HL_COHORT_CSV output/cohort/hl_cohort.csv             (R/14 anchors, S0 reproduction; anchor dates)
#   DuckDB ENCOUNTER   (ID, ADMIT_DATE, SOURCE, PAYER_TYPE_PRIMARY, PAYER_TYPE_SECONDARY; as in R/60, R/191)
# Output: output/222_insurance_decision_scenarios_<date>.xlsx
#   (KEY, INS01_inventory, INS02_hierarchy, INS03_scenarios, INS04_effect, D07, D08, D09, QC).
#   No patient-level data is written anywhere.
# Dependencies: 00_config (AMC_PAYER_LOOKUP, TIER_MAPPING, CONFIG), utils/utils_insurance_scenarios, utils/utils_payer,
#   utils/utils_complementary_suppression; delivered output of R/60 and R/14 (read only)
# Requirements: INS-01, INS-02, INS-03, INS-04, INS-05
# Run (interactive R on HiPerGator): source("R/222_insurance_decision_scenarios.R", local = new.env(parent = globalenv()))
# Probe for the delivered inputs: see .planning/phases/222-insurance-scenarios-d07-d09/222-SUMMARY.md.
# ==============================================================================

source(here::here("R/00_config.R"))
suppressPackageStartupMessages({
  library(dplyr); library(glue); library(openxlsx); library(data.table)
})

lookup_snapshot <- AMC_PAYER_LOOKUP; tier_snapshot <- TIER_MAPPING   # QC: must be identical at the end
run_date <- Sys.getenv("R222_DATE", unset = format(Sys.Date(), "%Y%m%d"))
if (!grepl("^[0-9]{8}$", run_date)) stop("[R222] R222_DATE must be YYYYMMDD, got: ", run_date)
message(glue("R/222 insurance decision scenarios, run_date = {run_date}"))

# ------------------------------------------------------------------------------
# SECTION 1: pinned inputs ----
# ------------------------------------------------------------------------------
pin <- function(env, default) {
  v <- Sys.getenv(env, unset = "")
  list(env = env, path = if (nzchar(v)) v else default, pinned = nzchar(v))
}
must_exist <- function(p) {
  if (!file.exists(p$path))
    stop("[R222] input not found for ", p$env, ": ", p$path, ". Set ", p$env, " to an existing file.")
  p
}
pin_cohort <- must_exist(pin("R222_COHORT_RDS", file.path(CONFIG$output_dir, "confirmed_hl_cohort.rds")))
pin_r60    <- must_exist(pin("R222_R60_DETAIL", file.path(CONFIG$output_dir, "tables", "payer_resolved_detail_all.csv")))
pin_impact <- must_exist(pin("R222_R60_IMPACT", file.path(CONFIG$output_dir, "tables", "payer_resolved_impact_all.csv")))
pin_hl     <- must_exist(pin("R222_HL_COHORT_CSV", file.path(CONFIG$output_dir, "cohort", "hl_cohort.csv")))
pins <- list(pin_cohort, pin_r60, pin_impact, pin_hl)

# Column names. Source of each: code that already runs in production (no schema probe covers these files yet).
COL_ENC <- c("ID", "ADMIT_DATE", "SOURCE", "PAYER_TYPE_PRIMARY", "PAYER_TYPE_SECONDARY")   # R/60:84-93, R/191:60-65
COL_R60_DETAIL <- c("ID", "ADMIT_DATE", "resolved_payer")                                   # R/60:238-262
COL_R60_IMPACT <- c("category", "n_patient_dates_after")                                    # R/60:318-323
ANCHORS <- tibble::tribble(                                                                  # R/14:560-590, R/02:300-331, R/11
  ~anchor,                      ~date_col,              ~window_days,                              ~definition,
  "PAYER_CATEGORY_PRIMARY",     NA_character_,          NA_real_,                                  "mode payer category over all valid encounters (R/02 4b)",
  "PAYER_CATEGORY_AT_FIRST_DX", "first_hl_dx_date",     CONFIG$analysis$dx_window_days,            "mode payer category within +/- window days of first HL diagnosis (R/02 4c)",
  "PAYER_AT_CHEMO",             "FIRST_CHEMO_DATE",     CONFIG$analysis$treatment_window_days,     "mode payer category within +/- window days of first chemotherapy (R/11)",
  "PAYER_AT_RADIATION",         "FIRST_RADIATION_DATE", CONFIG$analysis$treatment_window_days,     "mode payer category within +/- window days of first radiation (R/11)",
  "PAYER_AT_SCT",               "FIRST_SCT_DATE",       CONFIG$analysis$treatment_window_days,     "mode payer category within +/- window days of first stem cell transplant (R/11)"
)
COL_HL <- c("ID", "PAYER_TRANSITION", ANCHORS$anchor, stats::na.omit(ANCHORS$date_col))

probe_hint <- function(f, cols)
  stop("[R222] ", f, " lacks required column(s): ", paste(cols, collapse = ", "),
       ". Do not guess names: run probe_inputs(\"222\", files = c(\"", f, "\")) on HiPerGator ",
       "and compare with the constants at the top of Section 1.", call. = FALSE)

# ------------------------------------------------------------------------------
# SECTION 2: load ----
# ------------------------------------------------------------------------------
cohort_obj <- readRDS(pin_cohort$path)
if (!"ID" %in% names(cohort_obj)) probe_hint(pin_cohort$path, "ID")
cohort_ids <- unique(as.character(cohort_obj$ID))
N_COHORT <- length(cohort_ids)
message(glue("[R222] confirmed cohort N = {format(N_COHORT, big.mark = ',')}"))

load_encounters <- function() {
  open_pcornet_con()
  on.exit(close_pcornet_con(), add = TRUE)
  tb <- get_pcornet_table("ENCOUNTER") %>% select(all_of(COL_ENC)) %>% collect()
  tb %>% mutate(ID = as.character(ID), SOURCE = as.character(SOURCE),
                PAYER_TYPE_PRIMARY = as.character(PAYER_TYPE_PRIMARY),
                PAYER_TYPE_SECONDARY = as.character(PAYER_TYPE_SECONDARY),
                admit_date_parsed = as.Date(substr(as.character(ADMIT_DATE), 1, 10))) %>%
    select(-ADMIT_DATE)
}
enc_all <- data.table::as.data.table(load_encounters())
message(glue("[R222] ENCOUNTER rows loaded: {format(nrow(enc_all), big.mark = ',')}"))

# ------------------------------------------------------------------------------
# SECTION 3: S0 reproduction against delivered R/60 output (all encounters) ----
# ------------------------------------------------------------------------------
scn_s0 <- list(label = "S0 current", amc_lookup = AMC_PAYER_LOOKUP, category_recode = NULL)
cl_all <- data.table::as.data.table(ins_classify(enc_all, scn_s0))
res0_all <- data.table::as.data.table(ins_resolve_same_day(cl_all))

r60 <- readr::read_csv(pin_r60$path, col_types = readr::cols(.default = readr::col_character()), show_col_types = FALSE)
if (!all(COL_R60_DETAIL %in% names(r60))) probe_hint(pin_r60$path, setdiff(COL_R60_DETAIL, names(r60)))
b <- data.table::as.data.table(r60)[, .(ID = as.character(ID), ADMIT_DATE = substr(ADMIT_DATE, 1, 10), r60 = resolved_payer)]
a <- res0_all[, .(ID = as.character(ID), ADMIT_DATE = as.character(ADMIT_DATE), mine = resolved_payer)]
jj <- merge(a, b, by = c("ID", "ADMIT_DATE"), all = TRUE)
n_only_mine <- sum(is.na(jj$r60)); n_only_r60 <- sum(is.na(jj$mine))
n_diff <- sum(!is.na(jj$r60) & !is.na(jj$mine) & jj$r60 != jj$mine)
rm(jj, a, b, r60)
imp <- readr::read_csv(pin_impact$path, col_types = readr::cols(.default = readr::col_character()), show_col_types = FALSE)
if (!all(COL_R60_IMPACT %in% names(imp))) probe_hint(pin_impact$path, setdiff(COL_R60_IMPACT, names(imp)))
mine_cnt <- res0_all[, .N, by = resolved_payer]
imp_chk <- merge(mine_cnt, data.table::as.data.table(imp)[, .(resolved_payer = category, r60_n = as.numeric(n_patient_dates_after))],
                 by = "resolved_payer", all = TRUE)
imp_chk[is.na(N), N := 0L]; imp_chk[is.na(r60_n), r60_n := 0]
n_tier_diff <- sum(imp_chk$N != imp_chk$r60_n)
repro_day_ok <- n_only_mine == 0L && n_only_r60 == 0L && n_diff == 0L && n_tier_diff == 0L
message(glue("[R222] S0 reproduction vs R/60: patient-days {format(nrow(res0_all), big.mark = ',')}; ",
             "only-in-mine {supp_cell(n_only_mine)}, only-in-R/60 {supp_cell(n_only_r60)}, ",
             "tier differs {supp_cell(n_diff)}, tier-count rows differing {n_tier_diff}"))
if (!repro_day_ok)
  stop("[R222] S0 does not reproduce delivered R/60 output (see counts above). Stopping: delivered R/60 files and the ",
       "current ENCOUNTER table or mapping are out of step. Rerun R/60 on the current inputs, or pin R222_R60_DETAIL / ",
       "R222_R60_IMPACT to the matching files.", call. = FALSE)

# ------------------------------------------------------------------------------
# SECTION 4: INS-01 discovery of codes; scenarios ----
# ------------------------------------------------------------------------------
desc <- ins_lookup_descriptions()
labelled <- ins_lookup_military_labelled(desc)
if (!length(labelled)) stop("[R222] no lookup entry is labelled military/TRICARE; check ins_lookup_military_labelled().")
observed_codes <- unique(cl_all$effective_payer[!is.na(cl_all$effective_payer)])
military <- ins_military_codes(observed_codes, lookup = AMC_PAYER_LOOKUP, labelled = labelled)
selfpay_codes <- ins_selfpay_codes()
scn <- ins_scenarios(military)
message("[R222] military codes used for S3 (observed 31x family + lookup-labelled): ", paste(military$all, collapse = ", "))
message("[R222] 31x family only (variant): ", paste(military$family31, collapse = ", "),
        if (military$differs) "  -> differs, S3b is computed" else "  -> same set, no S3b")
message("[R222] self-pay codes in lookup: ", paste(selfpay_codes, collapse = ", "))

# Restrict to the confirmed cohort from here on (raw encounter columns; each scenario reclassifies them)
enc_raw <- cl_all[ID %in% cohort_ids, .(ID, admit_date_parsed, SOURCE, PAYER_TYPE_PRIMARY, PAYER_TYPE_SECONDARY)]
rm(cl_all, res0_all, enc_all); invisible(gc())
message(glue("[R222] cohort encounters: {format(nrow(enc_raw), big.mark = ',')}; patients with encounters ",
             "{format(data.table::uniqueN(enc_raw$ID), big.mark = ',')} of {format(N_COHORT, big.mark = ',')}"))

# ------------------------------------------------------------------------------
# SECTION 5: scenario runs on the cohort ----
# ------------------------------------------------------------------------------
tier_levels <- names(TIER_MAPPING)
hl <- readr::read_csv(pin_hl$path, col_types = readr::cols(.default = readr::col_character()),
                      na = c("", "NA"), show_col_types = FALSE)
if (!all(COL_HL %in% names(hl))) probe_hint(pin_hl$path, setdiff(COL_HL, names(hl)))
hl <- hl %>% mutate(ID = as.character(ID))
# Population rule (2026-12-11): patient-day analyses and encounter-only measures use the full confirmed cohort.
# Anchors that need hl_cohort.csv dates, and the S0 check against its stored anchors, use the overlap only.
MIN_OVERLAP <- suppressWarnings(as.numeric(Sys.getenv("R222_MIN_OVERLAP", unset = "0.5")))
if (is.na(MIN_OVERLAP) || MIN_OVERLAP < 0 || MIN_OVERLAP > 1) stop("[R222] R222_MIN_OVERLAP must be a number in [0, 1].")
pop <- ins_population_overlap(cohort_ids, hl$ID, MIN_OVERLAP)   # stops on zero or too-small overlap
N_HL_FILE <- pop$n_hl; ov_ids <- pop$overlap_ids; N_OVERLAP <- pop$n_overlap
N_NOT_COVERED <- pop$n_not_covered; N_HL_NOT_IN_COHORT <- pop$n_hl_not_in_cohort
message(glue("[R222] population: confirmed cohort {N_COHORT}; hl_cohort.csv {N_HL_FILE}; in both {N_OVERLAP}; ",
             "cohort patients not covered by hl_cohort.csv {N_NOT_COVERED}; hl_cohort.csv patients not in cohort {N_HL_NOT_IN_COHORT}"))
if (N_NOT_COVERED > 0L)
  message("[R222] WARNING: hl_cohort.csv covers an older cohort. Date-based anchors and the S0 anchor check use the ",
          N_OVERLAP, " patients present in both files; patient-day analyses and the insurance-change measure use all ", N_COHORT, ".")
hl <- hl %>% filter(ID %in% ov_ids)
anchor_ids <- function(an) if (is.na(ANCHORS$date_col[match(an, ANCHORS$anchor)])) cohort_ids else ov_ids
anchor_n   <- function(an) length(anchor_ids(an))
anchor_basis <- function(an) {
  if (anchor_n(an) == N_COHORT) sprintf("full confirmed cohort, N = %s", format(N_COHORT, big.mark = ","))
  else sprintf("patients in both confirmed cohort and hl_cohort.csv, N = %s", format(N_OVERLAP, big.mark = ","))
}
anchor_vec <- function(a, an) a[[an]][a$ID %in% anchor_ids(an)]
for (dc in stats::na.omit(ANCHORS$date_col)) hl[[dc]] <- as.Date(hl[[dc]])
hl$PAYER_TRANSITION <- as.integer(hl$PAYER_TRANSITION)

#' Valid-payer encounter rows as in R/02 (valid effective payer, 1900 sentinel dates removed).
valid_rows <- function(cl) {
  yr <- as.integer(format(cl$admit_date_parsed, "%Y"))
  cl[!is.na(effective_payer) & (is.na(yr) | yr != 1900L), .(ID, admit_date_parsed, payer_category)]
}
compute_anchors <- function(valid) {
  out <- data.frame(ID = cohort_ids, stringsAsFactors = FALSE)
  for (i in seq_len(nrow(ANCHORS))) {
    an <- ANCHORS[i, ]
    if (is.na(an$date_col)) {
      m <- ins_anchor_mode(valid)
    } else {
      anc <- hl[!is.na(hl[[an$date_col]]), ]
      anc <- data.frame(ID = anc$ID, anchor_date = anc[[an$date_col]])
      m <- ins_anchor_mode(valid, anc, an$window_days)
    }
    v <- m$payer[match(out$ID, m$ID)]
    if (!is.na(an$date_col)) v[!out$ID %in% ov_ids] <- NA_character_   # not computable without hl_cohort.csv dates
    out[[an$anchor]] <- v
  }
  ch <- ins_patient_changes(valid)
  out$n_changes <- ch$n_changes[match(out$ID, ch$ID)]
  out$n_changes[is.na(out$n_changes)] <- 0L
  out$PAYER_TRANSITION <- as.integer(out$n_changes > 0L)
  out
}

run <- list()   # per scenario: day (resolved patient-days), anchors
cl0 <- NULL
for (s in names(scn)) {
  t0 <- Sys.time()
  cl <- data.table::as.data.table(ins_classify(enc_raw, scn[[s]]))
  run[[s]] <- list(day = data.table::as.data.table(ins_resolve_same_day(cl)), anchors = compute_anchors(valid_rows(cl)))
  if (s == "S0") cl0 <- cl
  rm(cl); invisible(gc())
  message(glue("[R222] {s}: patient-days {format(nrow(run[[s]]$day), big.mark = ',')}, distinct day tiers ",
               "{length(unique(run[[s]]$day$resolved_payer))} ({round(as.numeric(difftime(Sys.time(), t0, units = 'secs')))}s)"))
}

# S0 anchor reproduction against delivered hl_cohort.csv (NA-safe)
same_na <- function(x, y) (is.na(x) & is.na(y)) | (!is.na(x) & !is.na(y) & x == y)
a0 <- run$S0$anchors[run$S0$anchors$ID %in% ov_ids, ]
hl_m <- hl[match(a0$ID, hl$ID), ]
anchor_repro <- tibble::tibble(
  column = c(ANCHORS$anchor, "PAYER_TRANSITION"),
  n_differs = vapply(c(ANCHORS$anchor, "PAYER_TRANSITION"), function(cn) sum(!same_na(a0[[cn]], hl_m[[cn]])), numeric(1L))
)
message("[R222] S0 anchor comparison vs hl_cohort.csv on ", N_OVERLAP, " overlap patients, patients differing: ",
        paste(anchor_repro$column, supp_cell(anchor_repro$n_differs), sep = "=", collapse = "; "))
repro_anchor_ok <- all(anchor_repro$n_differs == 0)
if (!repro_anchor_ok)
  message("[R222] WARNING (not a stop): S0 anchors differ from the stored hl_cohort.csv for some overlap patients (counts above). ",
          "The stored file predates recent upstream fixes; the patient-day reproduction against R/60 is the hard check.")

# ------------------------------------------------------------------------------
# SECTION 6: INS-01 inventory ----
# ------------------------------------------------------------------------------
cat_by_code <- unique(cl0[!is.na(effective_payer), .(code = effective_payer, payer_category, tier)])
cat_by_code <- cat_by_code[!duplicated(code)]
all_lookup_codes <- names(AMC_PAYER_LOOKUP)
touch_codes <- sort(unique(c(
  selfpay_codes,
  all_lookup_codes[AMC_PAYER_LOOKUP == "Other govt"],
  cat_by_code$code[cat_by_code$payer_category == "Other govt"],
  military$all)))
code_row <- function(cd) {
  cat0 <- if (cd %in% cat_by_code$code) cat_by_code$payer_category[match(cd, cat_by_code$code)] else
    if (cd %in% all_lookup_codes) unname(AMC_PAYER_LOOKUP[cd]) else NA_character_
  data.frame(
    touched_by = paste(c(if (cd %in% selfpay_codes) "D07", if (cd %in% cat_by_code$code[cat_by_code$payer_category == "Other govt"] ||
                                                                 cd %in% all_lookup_codes[AMC_PAYER_LOOKUP == "Other govt"]) "D08",
                        if (cd %in% military$all) "D09"), collapse = "+"),
    code = cd,
    description = if (cd %in% names(desc)) unname(desc[cd]) else "no description in the lookup (mapped by prefix rule)",
    mapping_route = if (cd %in% all_lookup_codes) "AMC_PAYER_LOOKUP" else "prefix fallback",
    current_category_and_tier = cat0,
    stringsAsFactors = FALSE)
}
count_block <- function(cd) {
  d <- cl0[effective_payer == cd]
  by_src <- d[, .(encounters = .N, patient_days = data.table::uniqueN(paste(ID, admit_date_parsed)[!is.na(admit_date_parsed)]),
                  patients = data.table::uniqueN(ID)), by = SOURCE]
  data.table::setorder(by_src, SOURCE)
  all_row <- data.frame(SOURCE = "ALL", encounters = nrow(d),
                        patient_days = data.table::uniqueN(paste(d$ID, d$admit_date_parsed)[!is.na(d$admit_date_parsed)]),
                        patients = data.table::uniqueN(d$ID))
  src_df <- as.data.frame(by_src)
  if (nrow(src_df)) {
    m <- suppress_table_complementary(as.matrix(src_df[, c("encounters", "patient_days", "patients")]))
    src_out <- data.frame(SOURCE = src_df$SOURCE, m, check.names = FALSE, stringsAsFactors = FALSE)
  } else src_out <- data.frame(SOURCE = character(), encounters = character(), patient_days = character(), patients = character())
  all_out <- data.frame(SOURCE = "ALL", encounters = supp_cell(all_row$encounters), patient_days = supp_cell(all_row$patient_days),
                        patients = supp_cell(all_row$patients), stringsAsFactors = FALSE)
  rbind(all_out, src_out)
}
sheet_inventory <- do.call(rbind, lapply(touch_codes, function(cd) {
  counts <- count_block(cd)
  cbind(code_row(cd)[rep(1L, nrow(counts)), ], counts, row.names = NULL)
}))
sheet_inventory$current_category_and_tier[is.na(sheet_inventory$current_category_and_tier)] <- "(not seen)"
message(glue("[R222] INS-01 inventory: {length(touch_codes)} codes, {nrow(sheet_inventory)} rows"))

# ------------------------------------------------------------------------------
# SECTION 7: INS-02 hierarchy position and day-level exposure ----
# ------------------------------------------------------------------------------
rk <- unlist(TIER_MAPPING)
hier_text <- tibble::tribble(
  ~topic, ~answer,
  "Same-day hierarchy (TIER_MAPPING, R/00_config.R)",
  paste0("Lower rank wins the day: ", paste(sprintf("%s %d", names(rk), rk), collapse = " > "), "."),
  "Where the affected tiers rank",
  sprintf("Self-pay rank %d (just above Uninsured %d, below Other %d). Other govt rank %d (below Private %d, above Other %d). Code 311 already maps to Private (rank %d); other 31x codes reach Other govt through the prefix rule.",
          rk[["Self-pay"]], rk[["Uninsured"]], rk[["Other"]], rk[["Other govt"]], rk[["Private"]], rk[["Other"]], rk[["Private"]]),
  "Order of operations",
  "Per encounter (classify_payer_tier_dt, R/utils/utils_payer.R): effective payer (primary, else secondary when primary is empty or NI/UN/OT) -> AMC_PAYER_LOOKUP, else first-digit prefix rule -> payer category -> tier (one-to-one) -> codes 93/14 set to Medicaid -> tier rank. Per patient-day (R/60 resolve_same_day_payer): any FLM source or any 93/14 code gives Medicaid; otherwise the encounter tier with the lowest rank. Remapping therefore happens BEFORE the same-day choice, so an alternative mapping can change which tier wins a day.",
  "What each alternative can change on a day",
  "D07: Self-pay and Uninsured are adjacent ranks, so merging them changes the label of a day won by either, not which other tier wins. D08: Other govt and Other are adjacent, same logic. D09: Private (rank 3) outranks Other govt, Other, Self-pay, Uninsured and Missing, so moving a military code to Private can change the winner on a day that has no Medicaid, Medicare or Private encounter.",
  "Anchors do not use the same-day hierarchy",
  "PAYER_CATEGORY_PRIMARY, PAYER_CATEGORY_AT_FIRST_DX, PAYER_AT_CHEMO/RADIATION/SCT and PAYER_TRANSITION (R/02, R/11) take the most frequent payer category per patient (ties: alphabetical) over encounters, without the same-day step. A remap therefore changes them through encounter counts and through the alphabetical tie-break.",
  "Scope",
  sprintf("Confirmed HL cohort (N = %s) encounters. S0 patient-days were reproduced against delivered R/60 output on all encounters before any scenario was run; S0 anchors were compared with hl_cohort.csv on the %s patients present in both files (QC sheet).",
          format(N_COHORT, big.mark = ","), format(N_OVERLAP, big.mark = ","))
)

aff <- cl0[, .(ID, admit_date_parsed, effective_payer, payer_category, tier)]
aff[, `:=`(a07 = effective_payer %in% selfpay_codes,
           a08 = payer_category == "Other govt",
           a09 = effective_payer %in% military$all & payer_category != "Private")]
aff[is.na(a07), a07 := FALSE]; aff[is.na(a08), a08 := FALSE]; aff[is.na(a09), a09 := FALSE]
day_exp <- aff[!is.na(admit_date_parsed), .(
  a07 = any(a07), a08 = any(a08), a09 = any(a09), ntier = data.table::uniqueN(tier)),
  by = .(ID, ADMIT_DATE = admit_date_parsed)]
day_exp <- merge(day_exp, run$S0$day[, .(ID, ADMIT_DATE, resolved_payer)], by = c("ID", "ADMIT_DATE"))
aff_tier <- c(D07 = "Self-pay", D08 = "Other govt", D09 = "Other govt")
expo <- lapply(c("D07", "D08", "D09"), function(dn) {
  f <- day_exp[[paste0("a", substr(dn, 2, 3))]]
  inv <- day_exp[f]
  multi <- inv[ntier >= 2L]
  outr <- multi[resolved_payer != aff_tier[[dn]]]
  list(decision = dn,
       affected_encounter_patients = data.table::uniqueN(aff$ID[aff[[paste0("a", substr(dn, 2, 3))]]]),
       n_days = nrow(inv), n_multi = nrow(multi), n_outranked = nrow(outr))
})
sheet_hier_nums <- do.call(rbind, lapply(expo, function(e) {
  # n_days is the group total (prints when 11 or more); the two nested subsets get complementary suppression
  cells <- suppress_cells_complementary(c(e$n_multi, e$n_outranked))
  data.frame(decision = e$decision,
             affected_tier_in_S0 = aff_tier[[e$decision]],
             tier_rank = rk[[aff_tier[[e$decision]]]],
             patients_with_an_affected_encounter = supp_cell(e$affected_encounter_patients),
             patient_days_with_an_affected_encounter = supp_cell(e$n_days),
             `of_which_two_or_more_tiers_that_day` = cells[1],
             `of_which_affected_encounter_outranked_by_another_tier` = cells[2],
             stringsAsFactors = FALSE, check.names = FALSE)
}))
rm(aff, day_exp); invisible(gc())

# ------------------------------------------------------------------------------
# SECTION 8: INS-03 from-to tables and summary ----
# ------------------------------------------------------------------------------
sc_names <- setdiff(names(scn), "S0")
ft <- list(); sum03 <- list()
for (s in sc_names) {
  j <- ins_from_to(run$S0$day, run[[s]]$day)
  changed <- j$resolved_payer_from != j$resolved_payer_to
  to_levels <- tier_levels[tier_levels %in% unique(j$resolved_payer_to)]
  from_levels <- tier_levels[tier_levels %in% unique(j$resolved_payer_from)]
  ft[[s]] <- ins_supp_crosstab(j$resolved_payer_from, j$resolved_payer_to, from_levels, to_levels)
  sum03[[s]] <- list(scenario = scn[[s]]$label, days = nrow(j), days_changed = sum(changed),
                     patients_any_changed_day = data.table::uniqueN(j$ID[changed]))
  rm(j, changed); invisible(gc())
}
sheet_03_summary <- do.call(rbind, lapply(sum03, function(x) {
  data.frame(scenario = x$scenario,
             patient_days_total = supp_cell(x$days),
             patient_days_whose_tier_changes = supp_cell(x$days_changed),
             patients_with_any_changed_day = supp_cell(x$patients_any_changed_day),
             stringsAsFactors = FALSE)
}))

# ------------------------------------------------------------------------------
# SECTION 9: INS-04 effect on what is analysed ----
# ------------------------------------------------------------------------------
NO_REC <- "(no payer record in window)"
anchor_dist <- function(v) { v[is.na(v)] <- NO_REC; table(v) }
tier_order_all <- c(tier_levels, NO_REC)
eff_anchor <- list()
for (s in sc_names) for (an in ANCHORS$anchor) {
  t0 <- anchor_dist(anchor_vec(run$S0$anchors, an)); t1 <- anchor_dist(anchor_vec(run[[s]]$anchors, an))
  lv <- tier_order_all[tier_order_all %in% union(names(t0), names(t1))]
  m <- cbind(S0 = as.numeric(t0[lv]), scen = as.numeric(t1[lv])); m[is.na(m)] <- 0
  sm <- suppress_table_complementary(m)
  shown0 <- grepl("^[0-9,]+$", sm[, 1]); shown1 <- grepl("^[0-9,]+$", sm[, 2])
  d <- ifelse(shown0 & shown1, ins_fmt_diff(m[, 2] - m[, 1]), "suppressed")
  d[m[, 1] == m[, 2]] <- "0"
  eff_anchor[[length(eff_anchor) + 1L]] <- data.frame(
    scenario = scn[[s]]$label, anchor = an, population = anchor_basis(an), tier = lv, S0 = sm[, 1], scenario_count = sm[, 2], difference = d,
    stringsAsFactors = FALSE)
}
sheet_04a <- do.call(rbind, eff_anchor)

chg_bucket <- function(n) cut(n, c(-Inf, 0, 1, 2, 3, Inf), labels = c("0 changes", "1 change", "2 changes", "3 changes", "4 or more changes"))
eff_chg <- list(); eff_tot <- list()
for (s in sc_names) {
  b0 <- table(chg_bucket(run$S0$anchors$n_changes)); b1 <- table(chg_bucket(run[[s]]$anchors$n_changes))
  m <- cbind(S0 = as.numeric(b0), scen = as.numeric(b1))
  sm <- suppress_table_complementary(m)
  d <- ifelse(grepl("^[0-9,]+$", sm[, 1]) & grepl("^[0-9,]+$", sm[, 2]), ins_fmt_diff(m[, 2] - m[, 1]), "suppressed")
  d[m[, 1] == m[, 2]] <- "0"
  eff_chg[[s]] <- data.frame(scenario = scn[[s]]$label, number_of_changes = names(b0), S0 = sm[, 1],
                             scenario_count = sm[, 2], difference = d, stringsAsFactors = FALSE)
  n0 <- sum(run$S0$anchors$n_changes > 0); n1 <- sum(run[[s]]$anchors$n_changes > 0)
  eff_tot[[s]] <- data.frame(scenario = scn[[s]]$label, patients_with_at_least_one_insurance_change_S0 = supp_cell(n0),
                             patients_with_at_least_one_insurance_change_scenario = supp_cell(n1),
                             difference = if (n0 >= 11 && n1 >= 11) ins_fmt_diff(n1 - n0) else "suppressed",
                             stringsAsFactors = FALSE)
}
sheet_04b <- do.call(rbind, eff_chg); sheet_04b_tot <- do.call(rbind, eff_tot)

n_tiers <- function(v) length(unique(stats::na.omit(v)))
eff_k <- list()
for (s in c("S0", sc_names)) {
  eff_k[[s]] <- data.frame(
    scenario = scn[[s]]$label,
    distinct_tiers_patient_days = n_tiers(run[[s]]$day$resolved_payer),
    stats::setNames(lapply(ANCHORS$anchor, function(an) n_tiers(anchor_vec(run[[s]]$anchors, an))), paste0("distinct_tiers_", ANCHORS$anchor)),
    tiers_present_patient_days = paste(tier_levels[tier_levels %in% run[[s]]$day$resolved_payer], collapse = ", "),
    stringsAsFactors = FALSE, check.names = FALSE)
}
sheet_04c <- do.call(rbind, eff_k)

# ------------------------------------------------------------------------------
# SECTION 10: INS-05 decision sheets ----
# ------------------------------------------------------------------------------
decision_sheet <- function(dn, s, label_alt, text_alt_what) {
  e <- expo[[match(dn, c("D07", "D08", "D09"))]]
  n_aff_pat <- e$affected_encounter_patients
  sm <- sum03[[s]]
  a0 <- run$S0$anchors; a1 <- run[[s]]$anchors
  n_dx <- sum(!same_na(anchor_vec(a0, "PAYER_CATEGORY_AT_FIRST_DX"), anchor_vec(a1, "PAYER_CATEGORY_AT_FIRST_DX")))
  c0 <- sum(a0$n_changes > 0); c1 <- sum(a1$n_changes > 0)
  k0 <- n_tiers(run$S0$day$resolved_payer); k1 <- n_tiers(run[[s]]$day$resolved_payer)
  tiers1 <- paste(tier_levels[tier_levels %in% run[[s]]$day$resolved_payer], collapse = ", ")
  tiers0 <- paste(tier_levels[tier_levels %in% run$S0$day$resolved_payer], collapse = ", ")
  basis_dx <- anchor_basis("PAYER_CATEGORY_AT_FIRST_DX")
  chg_txt <- if (c0 == c1) "no change" else if (c0 >= 11 && c1 >= 11) ins_fmt_diff(c1 - c0) else "suppressed"
  # Option-B count next to a difference of 1-10 would let the difference be derived: show words instead (A count kept).
  c1_txt <- ins_option_b_count_text(c0, c1)
  tab <- data.frame(
    item = c("Patients with an encounter in an affected code",
             "Patients whose tier at first HL diagnosis changes",
             "Patients with at least one insurance change (PAYER_TRANSITION)",
             "Tiers in the output tables (patient-day level)"),
    `Option A: keep current (S0)` = c(supp_cell(n_aff_pat), "not applicable", supp_cell(c0), paste0(k0, ": ", tiers0)),
    `Option B: alternative` = c(supp_cell(n_aff_pat), supp_cell(n_dx), c1_txt, paste0(k1, ": ", tiers1)),
    `Change` = c("not applicable", supp_cell(n_dx), chg_txt,
                 if (k1 == k0) "no change in number of tiers" else paste0(k1 - k0, " tier(s)")),
    stringsAsFactors = FALSE, check.names = FALSE)
  none <- sm$days_changed == 0 && n_dx == 0 && c0 == c1
  sA <- glue("Keep the current rule. {supp_cell(n_aff_pat)} patients have an encounter in an affected code. The output tables show {k0} tiers ({tiers0}).")
  sB <- if (none) {
    glue("{text_alt_what} In this cohort no patient-day changes tier, no tier at first diagnosis changes and the count of patients with an insurance change is unchanged.")
  } else {
    glue("{text_alt_what} {supp_cell(sm$days_changed)} patient-days and {supp_cell(sm$patients_any_changed_day)} patients have at least one day that changes tier; ",
         "the tier at first HL diagnosis changes for {supp_cell(n_dx)} patients ({basis_dx}); patients with an insurance change move from {supp_cell(c0)} to {c1_txt} ({chg_txt}); ",
         "the output tables show {k1} tiers ({tiers1}).")
  }
  tab <- rbind(tab, data.frame(
    item = "N each number is based on",
    `Option A: keep current (S0)` = sprintf("Affected-code patients, insurance change, tiers: full confirmed cohort, N = %s (tiers: patient-days of that cohort). Tier at first diagnosis: %s.",
                                            format(N_COHORT, big.mark = ","), anchor_basis("PAYER_CATEGORY_AT_FIRST_DX")),
    `Option B: alternative` = "same as option A", Change = "", stringsAsFactors = FALSE, check.names = FALSE))
  tab <- rbind(tab, data.frame(item = "Plain sentence", `Option A: keep current (S0)` = as.character(sA),
                               `Option B: alternative` = as.character(sB), Change = "", stringsAsFactors = FALSE, check.names = FALSE))
  names(tab)[3] <- paste0("Option B: ", label_alt)
  tab
}
sheet_D07 <- decision_sheet("D07", "S1", "self-pay merged into Uninsured (S1)", "Merging Self-pay into Uninsured.")
sheet_D08 <- decision_sheet("D08", "S2", "Other govt folded into Other (S2)", "Folding Other govt into Other.")
sheet_D09 <- decision_sheet("D09", "S3", "military codes mapped to Private (S3)",
                            glue("Mapping the military codes found in the data ({paste(military$all, collapse = ', ')}) to Private."))
s3_same_as_s0 <- !any(cl0$effective_payer %in% military$all & cl0$payer_category != "Private", na.rm = TRUE)
codes3x <- sort(setdiff(unique(cl0$effective_payer[!is.na(cl0$effective_payer) & startsWith(cl0$effective_payer, "3")]), military$all))
sheet_D09_other <- if (length(codes3x)) do.call(rbind, lapply(codes3x, function(cd) {
  cnt <- count_block(cd)[1, ]
  data.frame(code = cd,
             description = if (cd %in% names(desc)) unname(desc[cd]) else "no description in the lookup (mapped by prefix rule)",
             current_category_and_tier = cat_by_code$payer_category[match(cd, cat_by_code$code)],
             encounters = cnt$encounters, patient_days = cnt$patient_days, patients = cnt$patients, stringsAsFactors = FALSE)
})) else data.frame(code = "(none)", description = "No other 3x code is observed", current_category_and_tier = "",
                    encounters = "", patient_days = "", patients = "", stringsAsFactors = FALSE)
sheet_D09_plain <- data.frame(item = "What option A (military codes to Private) changes",
  detail = if (s3_same_as_s0) {
    if (identical(military$all, "311")) "No military payer code other than 311 appears in the data, so option A changes nothing. Other 3x codes observed (and so sitting in Other government today) are listed below."
    else "Every military code found in the data already maps to Private, so option A changes nothing. Other 3x codes observed are listed below."
  } else "Option A moves at least one military code from Other government to Private; see the table above. Other 3x codes observed are listed below.",
  stringsAsFactors = FALSE)
sheet_D09_note <- if (military$differs) {
  data.frame(item = "Variant S3b (31x family only)", detail = sprintf("S3b changes %s patient-days and %s patients.",
             supp_cell(sum03$S3b$days_changed), supp_cell(sum03$S3b$patients_any_changed_day)), stringsAsFactors = FALSE)
} else {
  data.frame(item = "Variant S3b (31x family only)", detail = "Identical to S3: every military code found is in the 31x family, so no separate variant is reported.", stringsAsFactors = FALSE)
}
s4 <- sum03$S4
sheet_S4_note <- data.frame(item = "All three alternatives together (S4)",
  detail = sprintf("%s patient-days and %s patients have at least one day that changes tier (INS03_scenarios sheet).",
                   supp_cell(s4$days_changed), supp_cell(s4$patients_any_changed_day)), stringsAsFactors = FALSE)

# ------------------------------------------------------------------------------
# SECTION 11: workbook ----
# ------------------------------------------------------------------------------
UF_BLUE <- "#0021A5"; UF_ORANGE <- "#FA4616"
wb <- createWorkbook()
modifyBaseFont(wb, fontName = "Arial", fontSize = 10)
hdr <- createStyle(fgFill = UF_BLUE, fontColour = "white", textDecoration = "bold", fontName = "Arial", fontSize = 10, wrapText = TRUE)
ttl <- createStyle(fontColour = UF_ORANGE, textDecoration = "bold", fontName = "Arial", fontSize = 12)
wrap <- createStyle(wrapText = TRUE, valign = "top", fontName = "Arial", fontSize = 10)
add_sheet <- function(name, blocks, widths = 24) {
  addWorksheet(wb, name)
  r <- 1L
  for (b in blocks) {
    if (!is.null(b$title)) { writeData(wb, name, b$title, startRow = r); addStyle(wb, name, ttl, rows = r, cols = 1); r <- r + 1L }
    df <- as.data.frame(b$df, stringsAsFactors = FALSE)
    writeData(wb, name, df, startRow = r, headerStyle = hdr)
    if (nrow(df)) addStyle(wb, name, wrap, rows = (r + 1L):(r + nrow(df)), cols = seq_len(ncol(df)), gridExpand = TRUE, stack = TRUE)
    r <- r + nrow(df) + 3L
  }
  setColWidths(wb, name, cols = if (length(widths) == 1L) 1:12 else seq_along(widths), widths = widths)
}
blk <- function(title, df) list(title = title, df = df)

key <- tibble::tribble(
  ~item, ~value,
  "Workbook", "Insurance tier scenarios for decisions D07, D08, D09 (decision support; nothing delivered changes)",
  "Run date", run_date,
  "Cohort", sprintf("Confirmed HL cohort, N = %s (%s)", format(N_COHORT, big.mark = ","), pin_cohort$path),
  "Cohort encounters used", sprintf("%s encounters of %s cohort patients with at least one encounter",
                                    format(nrow(enc_raw), big.mark = ","), format(data.table::uniqueN(enc_raw$ID), big.mark = ",")),
  "Scenarios", paste(vapply(scn, `[[`, "", "label"), collapse = " | "),
  "Self-pay codes (from the lookup)", paste(selfpay_codes, collapse = ", "),
  "Military codes used for S3 (31x family observed in ENCOUNTER, plus lookup-labelled)", paste(military$all, collapse = ", "),
  "Military codes labelled in the lookup", paste(labelled, collapse = ", "),
  "Population: confirmed cohort N", format(N_COHORT, big.mark = ","),
  "Population: patients in hl_cohort.csv", format(N_HL_FILE, big.mark = ","),
  "Population: patients in both", format(N_OVERLAP, big.mark = ","),
  "Population: confirmed-cohort patients not covered by hl_cohort.csv", format(N_NOT_COVERED, big.mark = ","),
  "Population: hl_cohort.csv patients no longer in the confirmed cohort", format(N_HL_NOT_IN_COHORT, big.mark = ","),
  "Population rule", sprintf("Patient-day analyses (INS-01 to INS-03), the insurance-change measure and PAYER_CATEGORY_PRIMARY use the full confirmed cohort (N = %s). PAYER_CATEGORY_AT_FIRST_DX, PAYER_AT_CHEMO/RADIATION/SCT need dates from hl_cohort.csv and use the %s patients in both files. Minimum overlap share to continue: %s (env R222_MIN_OVERLAP).",
                              format(N_COHORT, big.mark = ","), format(N_OVERLAP, big.mark = ","), MIN_OVERLAP),
  "Insurance change definition", "PAYER_TRANSITION (R/02 4e): two or more distinct payer categories across valid encounters, computed from encounters alone for the full confirmed cohort under every scenario. Number of changes = distinct categories minus 1. Patients with no valid payer record count as 0. hl_cohort.csv is used only to check S0 on the overlap.",
  "Anchors used", paste(sprintf("%s: %s", ANCHORS$anchor, ANCHORS$definition), collapse = " || "),
  "Tier counting unit", "INS-03 and the tier-count columns use patient-days resolved by the R/60 same-day rule; INS-04 anchors use encounter-count modes (no same-day step).",
  "Small-cell rule", "Counts of 1 to 10 print as <11; a value hidden only to protect a small count prints as suppressed; totals of 11 or more always print. Differences of 1 to 10 print as <11 with direction.",
  "S0 reproduction", sprintf("R/60 patient-days: reproduced (%s); hl_cohort.csv anchors on the %s overlap patients: %s",
                              if (repro_day_ok) "yes" else "NO", format(N_OVERLAP, big.mark = ","),
                              if (repro_anchor_ok) "identical" else "differ for some patients (warning, see QC)"),
  "Colours and font", "UF blue #0021A5, UF orange #FA4616, Arial"
)
for (p in pins) key <- bind_rows(key, tibble::tibble(item = paste0("Input: ", p$env),
                                                    value = sprintf("%s | pinned: %s", p$path, if (p$pinned) "TRUE" else "FALSE (default path)")))
key <- bind_rows(key, tibble::tibble(item = "Input: DuckDB ENCOUNTER", value = CONFIG$cache$duckdb_path))
add_sheet("KEY", list(blk(NULL, key)), widths = c(44, 120, rep(20, 10)))

add_sheet("INS01_inventory", list(blk("INS-01 Inventory of payer codes touched by D07, D08, D09 (cohort encounters, effective payer code)", sheet_inventory)), 22)
add_sheet("INS02_hierarchy", list(blk("INS-02 Where the affected tiers sit in the same-day hierarchy", hier_text),
                                  blk("Patient-days that can change through the hierarchy (S0 tiers)", sheet_hier_nums)), c(46, 110, rep(26, 8)))
ft_blocks <- c(list(blk("Summary versus S0 (patient-day level)", sheet_03_summary), blk("S3b / S4 notes", rbind(sheet_D09_note, sheet_S4_note))),
               lapply(sc_names, function(s) blk(paste0(scn[[s]]$label, ": from (rows, S0) to (columns, scenario), patient-days"), ft[[s]])))
add_sheet("INS03_scenarios", ft_blocks, 20)
add_sheet("INS04_effect", list(
  blk("INS-04(a) Tier distribution of patients at each anchor, S0 next to scenario (patients; confirmed cohort)", sheet_04a),
  blk("INS-04(b) Patients with an insurance change", sheet_04b_tot),
  blk("INS-04(b) Distribution of number of insurance changes", sheet_04b),
  blk("INS-04(c) Distinct tiers in the output tables", sheet_04c)), 24)
add_sheet("D07", list(blk("D07 Self-pay (code 81): own tier or merged with Uninsured", sheet_D07)), c(52, 60, 60, 28))
add_sheet("D08", list(blk("D08 Other government: keep as a tier or fold into Other", sheet_D08)), c(52, 60, 60, 28))
add_sheet("D09", list(blk("D09 Military (Tricare) codes: which count as Private", sheet_D09), blk(NULL, sheet_D09_plain), blk(NULL, sheet_D09_note),
                      blk("Other 3x payer codes observed in the confirmed-cohort encounters (not treated as military in option A); counts suppressed below 11", sheet_D09_other)), c(52, 60, 60, 28, 14, 14))

leak_cells <- function(df, skip = character()) {
  cols <- setdiff(names(df), skip)
  sum(unlist(lapply(df[cols], function(x) grepl("^([1-9]|10)$", trimws(as.character(x))))))
}
leak_n <- leak_cells(sheet_inventory, c("code", "touched_by")) +
  leak_cells(sheet_hier_nums, c("tier_rank")) + leak_cells(sheet_03_summary) +
  sum(vapply(ft, function(d) leak_cells(d, "from_tier"), numeric(1L))) +
  leak_cells(sheet_04a) + leak_cells(sheet_04b) + leak_cells(sheet_04b_tot) +
  leak_cells(sheet_D09_other, c("code")) + leak_cells(sheet_D07[, 2:4]) + leak_cells(sheet_D08[, 2:4]) + leak_cells(sheet_D09[, 2:4])
qc <- tibble::tribble(
  ~check, ~result, ~detail,
  "S0 patient-days equal R/60 payer_resolved_detail_all.csv", if (repro_day_ok) "PASS" else "FAIL",
  sprintf("only in recomputation: %s; only in R/60: %s; tier differs: %s", supp_cell(n_only_mine), supp_cell(n_only_r60), supp_cell(n_diff)),
  "S0 tier counts equal R/60 payer_resolved_impact_all.csv", if (n_tier_diff == 0) "PASS" else "FAIL",
  sprintf("tier rows differing: %d", n_tier_diff),
  "Population overlap: confirmed cohort vs hl_cohort.csv", if (N_NOT_COVERED == 0L) "PASS" else "WARN",
  sprintf("confirmed cohort %s; hl_cohort.csv %s; in both %s; cohort not covered %s; hl_cohort.csv not in cohort %s; minimum share %s",
          supp_cell(N_COHORT), supp_cell(N_HL_FILE), supp_cell(N_OVERLAP), supp_cell(N_NOT_COVERED), supp_cell(N_HL_NOT_IN_COHORT), MIN_OVERLAP),
  "S0 anchors equal stored hl_cohort.csv (overlap patients only; differences are a warning, not a stop)", if (repro_anchor_ok) "PASS" else "WARN",
  paste0("overlap N = ", supp_cell(N_OVERLAP), "; patients differing: ",
         paste(anchor_repro$column, supp_cell(anchor_repro$n_differs), sep = " = ", collapse = "; ")),
  "Global mapping objects unchanged during the run",
  if (identical(AMC_PAYER_LOOKUP, lookup_snapshot) && identical(TIER_MAPPING, tier_snapshot)) "PASS" else "FAIL",
  "AMC_PAYER_LOOKUP and TIER_MAPPING compared with copies taken at the start; scenarios are built as copies",
  "No count of 1-10 shown as a number (count cells of the sheets in this workbook)", if (leak_n == 0L) "PASS" else "FAIL",
  sprintf("cells matching a bare 1-10 in count columns: %d", leak_n)
)
add_sheet("QC", list(blk(NULL, qc)), c(60, 20, 100))

stopifnot(names(wb)[1] == "KEY")
out_path <- file.path(CONFIG$output_dir, sprintf("222_insurance_decision_scenarios_%s.xlsx", run_date))
saveWorkbook(wb, out_path, overwrite = TRUE)
message("[R222] workbook written: ", out_path, " (", length(names(wb)), " sheets, KEY first)")

# ------------------------------------------------------------------------------
# SECTION 12: console print of the decision sheets (paste back) ----
# ------------------------------------------------------------------------------
op <- options(width = 250)
for (nm in c("D07", "D08", "D09")) {
  cat("\n==== ", nm, " ====\n", sep = "")
  print(get(paste0("sheet_", nm)), right = FALSE, row.names = FALSE)
}
cat("\n==== D09 plain statement and other 3x codes ====\n"); print(sheet_D09_plain, right = FALSE, row.names = FALSE)
print(sheet_D09_other, right = FALSE, row.names = FALSE)
cat("\n==== population ====\n")
cat("confirmed cohort", N_COHORT, "| hl_cohort.csv", N_HL_FILE, "| both", N_OVERLAP, "| not covered", N_NOT_COVERED, "| hl only", N_HL_NOT_IN_COHORT, "\n")
cat("\n==== QC ====\n"); print(as.data.frame(qc), right = FALSE, row.names = FALSE)
cat("\n==== D09 variant / S4 ====\n"); print(rbind(sheet_D09_note, sheet_S4_note), right = FALSE, row.names = FALSE)
cat("\n==== military codes used for S3 ====\n", paste(military$all, collapse = ", "), "\n", sep = "")
options(op)
invisible(NULL)
