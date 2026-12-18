# ==============================================================================
# utils_mtx_rtx_exclusion.R -- Phase 219.2: methotrexate / rituximab exclusion (drug-matched)
# ==============================================================================
# Decisions D03 (option C since 2026-12-18: flag only, remove none; the switch MTX_RTX_EXCLUSION_SWITCH is
# OFF by default and turns the original "remove all" back on), D14 (drug-matched diagnoses; defines who is
# flagged), D16 (no registry exemption; no effect while the switch is off).
# Pure functions except mtx_rtx_build_table(), which reads DuckDB through the existing helpers
# get_drug_exposure_ids() and build_autoimmune_dx_flags() (utils_doi.R). No patient-level output.
# Config: MTX_RTX_DRUG_DX_MAP, MTX_RTX_DX_LABEL_KEYS, MTX_RTX_EXCLUSION_SWITCH, MTX_RTX_BOTH_DRUGS_RULE.
# ==============================================================================

#' Decide exclusion for one rule. Vectorised.
#' "each": every received drug needs a listed diagnosis for that drug.
#' "any":  at least one received drug needs a listed diagnosis for that drug.
#' Unexposed patients are never excluded.
mtx_rtx_decide <- function(ever_rtx, ever_mtx, rtx_ok, mtx_ok, rule = MTX_RTX_BOTH_DRUGS_RULE) {
  stopifnot(length(rule) == 1L, rule %in% c("each", "any"))
  exposed <- ever_rtx | ever_mtx
  if (rule == "each") exposed & ((ever_rtx & !rtx_ok) | (ever_mtx & !mtx_ok))
  else                exposed & !((ever_rtx & rtx_ok) | (ever_mtx & mtx_ok))
}

#' One row per exposed patient (received rituximab or methotrexate; any date).
#'
#' @param exposure data frame ID, drug (output of get_drug_exposure_ids(); drug labels as IMMUNE_DRUG_DEFS).
#' @param dx_records data frame ID, matched_key (qualifying, validly dated rows; build_autoimmune_dx_flags(
#'   return_records = TRUE)$records computed with AUTOIMMUNE_DX_CODES).
#' @return tibble: ID, ever_rituximab, ever_methotrexate, ever_brentuximab (information only),
#'   rtx_matched_dx, mtx_matched_dx (logical: a diagnosis listed for that drug), rtx_matched_labels,
#'   mtx_matched_labels (semicolon-joined), listed_dx_any_drug (a diagnosis listed for either drug),
#'   excl_each, excl_any, mtx_rtx_excluded (under `rule`).
mtx_rtx_exclusion_table <- function(exposure, dx_records,
                                    drug_dx_map = MTX_RTX_DRUG_DX_MAP,
                                    label_keys  = MTX_RTX_DX_LABEL_KEYS,
                                    rtx = IMMUNE_FLAG_DRUGS[1], mtx = IMMUNE_FLAG_DRUGS[2],
                                    brentuximab = BRENTUXIMAB_DRUG,
                                    rule = MTX_RTX_BOTH_DRUGS_RULE) {
  stopifnot(all(c("ID", "drug") %in% names(exposure)),
            all(c("ID", "matched_key") %in% names(dx_records)),
            all(c(rtx, mtx) %in% names(drug_dx_map)),
            all(unlist(drug_dx_map) %in% names(label_keys)))
  exposure <- dplyr::mutate(exposure, ID = as.character(ID))
  dx_records <- dplyr::mutate(dx_records, ID = as.character(ID), matched_key = as.character(matched_key))
  ids <- sort(unique(exposure$ID[exposure$drug %in% c(rtx, mtx)]))

  labels_for <- function(drug) {
    labs <- drug_dx_map[[drug]]
    hit <- lapply(labs, function(l) unique(dx_records$ID[dx_records$matched_key %in% label_keys[[l]]]))
    names(hit) <- labs
    hit
  }
  join_labels <- function(hit) vapply(ids, function(i) {
    l <- names(hit)[vapply(hit, function(x) i %in% x, logical(1))]
    paste(l, collapse = "; ")
  }, character(1), USE.NAMES = FALSE)
  h_r <- labels_for(rtx); h_m <- labels_for(mtx)
  lab_r <- join_labels(h_r); lab_m <- join_labels(h_m)
  all_listed <- unique(unlist(c(h_r, h_m)))

  out <- dplyr::tibble(
    ID = ids,
    ever_rituximab    = ids %in% exposure$ID[exposure$drug == rtx],
    ever_methotrexate = ids %in% exposure$ID[exposure$drug == mtx],
    ever_brentuximab  = ids %in% exposure$ID[exposure$drug == brentuximab],
    rtx_matched_dx = nzchar(lab_r), mtx_matched_dx = nzchar(lab_m),
    rtx_matched_labels = lab_r, mtx_matched_labels = lab_m,
    listed_dx_any_drug = ids %in% all_listed)
  out$excl_each <- mtx_rtx_decide(out$ever_rituximab, out$ever_methotrexate,
                                  out$rtx_matched_dx, out$mtx_matched_dx, "each")
  out$excl_any  <- mtx_rtx_decide(out$ever_rituximab, out$ever_methotrexate,
                                  out$rtx_matched_dx, out$mtx_matched_dx, "any")
  out$mtx_rtx_excluded <- if (rule == "each") out$excl_each else out$excl_any
  out
}

#' Apply the exclusion to a cohort. With enabled = FALSE the cohort is returned unchanged.
#' Removed IDs are always a subset of the cohort and of the exposed patients.
#' @return list(cohort, removed, enabled)
mtx_rtx_apply_exclusion <- function(cohort_ids, excl_table, enabled = MTX_RTX_EXCLUSION_SWITCH) {
  cohort_ids <- unique(as.character(cohort_ids))
  if (!isTRUE(enabled))
    return(list(cohort = cohort_ids, removed = character(0), enabled = FALSE))
  removed <- intersect(cohort_ids, as.character(excl_table$ID[excl_table$mtx_rtx_excluded %in% TRUE]))
  list(cohort = setdiff(cohort_ids, removed), removed = removed, enabled = TRUE)
}

#' Guards for the exclusion step (stop on violation; counts only in messages).
#' (1) removed patients are exposed; (2) rule "each": no removed patient has a matched diagnosis for every
#' received drug; (3) removed + kept = before; (4) switch off: cohort unchanged.
#' @param cohort_before,cohort_after cohort IDs around the step
#' @param excl_table output of mtx_rtx_exclusion_table() for (at least) the cohort
mtx_rtx_assert_guards <- function(cohort_before, cohort_after, excl_table, enabled = MTX_RTX_EXCLUSION_SWITCH,
                                  rule = MTX_RTX_BOTH_DRUGS_RULE) {
  b <- unique(as.character(cohort_before)); a <- unique(as.character(cohort_after))
  removed <- setdiff(b, a)
  if (length(setdiff(a, b)) > 0L) stop("MTX-RTX guard: the exclusion step added patients to the cohort")
  if (!isTRUE(enabled)) {
    if (length(removed) > 0L) stop("MTX-RTX guard: switch off but ", length(removed), " patient(s) were removed")
    return(invisible(list(n_removed = 0L)))
  }
  ex <- excl_table[match(removed, excl_table$ID), , drop = FALSE]
  if (length(removed) > 0L && (anyNA(ex$ID) || !all(ex$ever_rituximab | ex$ever_methotrexate)))
    stop("MTX-RTX guard: ", sum(is.na(ex$ID) | !(ex$ever_rituximab | ex$ever_methotrexate)),
         " removed patient(s) are not exposed to methotrexate or rituximab")
  if (rule == "each" && length(removed) > 0L) {
    full <- (!ex$ever_rituximab | ex$rtx_matched_dx) & (!ex$ever_methotrexate | ex$mtx_matched_dx)
    if (any(full)) stop("MTX-RTX guard: ", sum(full), " removed patient(s) have a matched diagnosis for every received drug")
  }
  # every exposed cohort patient meeting the exclusion is gone
  due <- intersect(b, as.character(excl_table$ID[excl_table$mtx_rtx_excluded %in% TRUE]))
  if (length(intersect(due, a)) > 0L)
    stop("MTX-RTX guard: ", length(intersect(due, a)), " patient(s) meeting the exclusion remain in the cohort")
  invisible(list(n_removed = length(removed)))
}

#' Pull exposure and diagnoses from DuckDB for a cohort and build the table. Uses the existing helpers
#' (full-history exposure over PROCEDURES, PRESCRIBING, MED_ADMIN, DISPENSING; DIAGNOSIS with the existing
#' DX_TYPE gate and sentinel-date handling). Gantt drug_names are NOT used: this runs before the Gantt exists.
#' Each helper opens its own connection only if none is open and closes only what it opened.
#' @return tibble from mtx_rtx_exclusion_table(); attribute `dx_records_n_patients`
mtx_rtx_build_table <- function(cohort_ids, rule = MTX_RTX_BOTH_DRUGS_RULE) {
  cohort_ids <- unique(as.character(cohort_ids))
  exposure <- get_drug_exposure_ids(cohort_ids, defs = IMMUNE_DRUG_DEFS)
  exposed <- unique(as.character(exposure$ID[exposure$drug %in% IMMUNE_FLAG_DRUGS]))
  recs <- if (length(exposed) > 0L)
    build_autoimmune_dx_flags(exposed, sentinel = SENTINEL_CUTOFF, codes = AUTOIMMUNE_DX_CODES,
                              return_records = TRUE)$records
  else dplyr::tibble(ID = character(0), matched_key = character(0))
  mtx_rtx_exclusion_table(exposure, recs, rule = rule)
}

#' Cohort step used by R/47 and R/219: build the table, apply, guard, print compact counts.
#' @return list(cohort, removed, table, enabled)
mtx_rtx_cohort_step <- function(cohort_ids, enabled = MTX_RTX_EXCLUSION_SWITCH,
                                rule = MTX_RTX_BOTH_DRUGS_RULE, label = "219.2") {
  if (!isTRUE(enabled)) {
    message(sprintf("  [%s] methotrexate/rituximab exclusion OFF (default; D03 flag only, R2192_EXCLUSION=on applies it): cohort unchanged, none removed", label))
    return(list(cohort = unique(as.character(cohort_ids)), removed = character(0),
                table = NULL, enabled = FALSE))
  }
  tbl <- mtx_rtx_build_table(cohort_ids, rule = rule)
  st <- mtx_rtx_apply_exclusion(cohort_ids, tbl, enabled = TRUE)
  mtx_rtx_assert_guards(cohort_ids, st$cohort, tbl, enabled = TRUE, rule = rule)
  n_exp <- length(intersect(as.character(cohort_ids), tbl$ID))
  message(sprintf("  [%s] MTX/RTX exclusion (rule '%s'): cohort before %s; exposed %s; removed %s; cohort after %s",
                  label, rule,
                  suppress_derived_total(length(unique(cohort_ids)), length(st$removed)), supp_cell(n_exp),
                  supp_cell(length(st$removed)), supp_cell(length(st$cohort))))
  c(st, list(table = tbl))
}
