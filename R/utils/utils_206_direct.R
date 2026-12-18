# ==============================================================================
# R/utils/utils_206_direct.R
# Phase 213 (DEC-213-01): pure helpers for R/206 R206_MODE = "direct".
# Verify the decision rules on a gantt_episodes_180 file produced by R/142 at HEAD.
# No file I/O, no patient data in messages. Needs split_drug_names(),
# classify_abvd_set() and compute_abvd_avd_flags() (utils loaded by R/00_config.R).
# ==============================================================================

# Own-drug re-check of D-201-01. Returns the row indices of ABVD_PLUS Chemotherapy
# rows where (a) the row's own drug_names contain a supportive agent and (b) the
# row, with supportive agents removed, is NOT ABVD_PLUS under classify_abvd_set().
# Such a row was made "plus" by a supportive agent alone. Rows made "plus" by
# agents pooled from other rows within the concurrency window cannot be re-derived
# from drug_names alone and are not tested here.
direct_supportive_plus_rows <- function(abvd_class, drug_names, treatment_type,
                                        supportive = if (exists("SUPPORTIVE_AGENTS")) SUPPORTIVE_AGENTS else
                                          c("Leuprolide", "Goserelin", "Triptorelin", "Histrelin", "Nafarelin", "Buserelin")) {
  cand <- which(!is.na(abvd_class) & abvd_class == "ABVD_PLUS" &
                  !is.na(treatment_type) & treatment_type == "Chemotherapy")
  sup_l <- tolower(supportive)
  bad <- integer(0)
  for (i in cand) {
    tok <- split_drug_names(drug_names[i])
    if (!any(tolower(tok) %in% sup_l)) next
    if (!classify_abvd_set(tok, supportive = supportive)$label %in% "ABVD_PLUS") bad <- c(bad, i)
  }
  bad
}

# Returns a named list of TRUE/FALSE results for the direct-mode checks on a
# character-typed gantt data frame `d` (as read by R/206 read_chr()).
# `schema` = expected column vector; `expected_hl` = HL Diagnosis row count.
direct_mode_checks <- function(d, schema, expected_hl, flags = NULL) {
  chemo <- !is.na(d$treatment_type) & d$treatment_type == "Chemotherapy"
  if (is.null(flags)) {
    flags <- compute_abvd_avd_flags(d$drug_names, d$treatment_type,
                                    abvd_class = d$abvd_class, code_text = d$triggering_codes)
  }
  tf <- function(x) ifelse(x, "TRUE", "FALSE")
  const_in_pt <- function(col) !any(tapply(d[[col]], d$patient_id, function(x) length(unique(x))) != 1L)
  list(
    schema_in_order      = identical(names(d), schema),
    hl_diagnosis_rows    = sum(!is.na(d$treatment_type) & d$treatment_type == "HL Diagnosis") == expected_hl,
    abvd_flag_matches    = identical(d$abvd_episode, tf(flags$abvd_episode)),
    avd_flag_matches     = identical(d$avd_episode,  tf(flags$avd_episode)),
    ever_abvd_matches    = identical(d$ever_abvd, tf(patient_ever_flag(d$patient_id, flags$abvd_episode))),
    ever_avd_matches     = identical(d$ever_avd,  tf(patient_ever_flag(d$patient_id, flags$avd_episode))),
    no_row_both_flags    = !any(d$abvd_episode == "TRUE" & d$avd_episode == "TRUE"),
    flags_only_on_chemo  = !any((d$abvd_episode == "TRUE" | d$avd_episode == "TRUE") & !chemo),
    ever_constant_in_pt  = const_in_pt("ever_abvd") && const_in_pt("ever_avd"),
    no_supportive_only_plus = length(direct_supportive_plus_rows(d$abvd_class, d$drug_names, d$treatment_type)) == 0L
  )
}

# ---- Phase 219.5 (am_N): schema from R/142, patient-level flag carry -------------------------
# EPISODES_SCHEMA lives in R/142 (a script that cannot be sourced from R/206). Read the
# `EPISODES_SCHEMA <- c(...)` assignment out of that file by parsing it, so every column count and
# name in R/206 comes from the one definition and never from a literal. Only the `c(...)` of string
# constants is evaluated.
episodes_schema_from_r142 <- function(path = here::here("R", "142_gantt_180_export.R")) {
  if (!file.exists(path)) stop("R/142 not found: ", path, call. = FALSE)
  for (e in parse(path, keep.source = FALSE)) {
    if (is.call(e) && identical(e[[1]], as.name("<-")) && identical(e[[2]], as.name("EPISODES_SCHEMA"))) {
      v <- eval(e[[3]], envir = baseenv())
      if (!is.character(v) || anyDuplicated(v)) stop("EPISODES_SCHEMA in R/142 is not a unique character vector", call. = FALSE)
      return(v)
    }
  }
  stop("EPISODES_SCHEMA not found in ", path, call. = FALSE)
}

# Prefix of a schema up to and including column `last_col` (e.g. the 32- and 34-column schemas
# of earlier phases are prefixes of the current one).
schema_prefix <- function(schema, last_col) {
  i <- match(last_col, schema)
  if (is.na(i)) stop("column not in schema: ", last_col, call. = FALSE)
  schema[seq_len(i)]
}

# Carry patient-level columns from `live` onto `out` by patient_id. Stops if a column is missing
# in `live`, varies within a patient, or a patient of `out` is absent from `live`. Messages carry
# counts only (never IDs).
carry_patient_flags <- function(out, live, cols) {
  for (cn in cols) {
    if (!cn %in% names(live)) stop("live file lacks column ", cn, call. = FALSE)
    n_vals <- tapply(live[[cn]], live$patient_id, function(x) length(unique(x)))
    if (any(n_vals != 1L)) stop(cn, " varies within patient in the live file", call. = FALSE)
    idx <- match(out$patient_id, live$patient_id)
    n_missing <- length(unique(out$patient_id[is.na(idx)]))
    if (n_missing > 0L) stop(n_missing, " patients of the base file are absent from the live file (", cn, ")", call. = FALSE)
    out[[cn]] <- live[[cn]][idx]
  }
  out
}
