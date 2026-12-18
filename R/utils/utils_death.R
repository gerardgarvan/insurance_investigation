# ==============================================================================
# utils/utils_death.R -- Credible death-date resolution per patient (Phase 161)
# ==============================================================================
#
# Purpose:
#   Defines resolve_death_date() and death_sensitivity_table(), the single
#   canonical source for death dates in person-time and survival analyses (D4).
#   Implements D1 (grace period), D2 (implausible -> NA, not censored at last
#   contact), and D3 (source-priority then earliest among consistent dates).
#
# Inputs:
#   - death_tbl    tibble: ID, DEATH_DATE, DEATH_SOURCE (one row per DEATH record)
#   - activity_tbl output of get_last_activity(); defines cohort IDs + last_observed
#   - grace_days   integer; D1 threshold (default 30L)
#
# Outputs:
#   - resolve_death_date():      tibble, one row per cohort ID
#   - death_sensitivity_table(): tibble, one row per grace_days value
#
# Dependencies:
#   - dplyr, tibble, purrr
#
# Requirements: N/A (utility module)
#
# ==============================================================================

library(dplyr)
library(tibble)
library(purrr)

#' PCORnet DEATH_SOURCE priority (lower = more credible). Codes not listed
#' (NI, UN, OT, missing) rank last. Confirm codes against 161-02 source distribution.
DEATH_SOURCE_PRIORITY <- c(N = 1L, S = 2L, D = 3L, L = 4L, T = 5L)

#' Resolve one credible death date per patient (Phase 161, D1-D3)
#'
#' @param death_tbl    tibble: ID, DEATH_DATE (Date), DEATH_SOURCE (optional),
#'                     one row per DEATH record
#' @param activity_tbl output of get_last_activity(); defines the cohort (its IDs)
#' @param grace_days   grace period in days; NULL reads config DEATH_RULE_GRACE_DAYS (D05: 14)
#' @param source_priority named integer vector; lower = more credible
#' @return one row per cohort ID:
#'   death_date_raw           earliest recorded DEATH_DATE (NA if none)
#'   n_death_dates            distinct recorded dates
#'   death_date_resolved      credible death date, or NA (D2: no credible date)
#'   death_source_resolved    DEATH_SOURCE of the resolved date
#'   death_flag               plausible | conflicting_resolved |
#'                            implausible_post_activity | conflicting_unresolved |
#'                            no_death_record
#'   post_death_activity_days days from death_date_raw to last_observed (0 if none)
#'   death_to_basis_days      days from death_date_raw to the rule's basis date (NA if none)
#' @param treatment_tbl tibble ID, last_treatment_date (see load_last_treatment_dates());
#'                     required when basis = "last_treatment"
#' @param basis        "last_treatment" (D05 default) or "any_activity" (Phase 161);
#'                     NULL reads config DEATH_RULE_BASIS
#' @param inclusive    TRUE: ignore death when gap >= grace_days; FALSE: gap > grace_days;
#'                     NULL reads config DEATH_RULE_INCLUSIVE
resolve_death_date <- function(death_tbl, activity_tbl, grace_days = NULL,
                               source_priority = DEATH_SOURCE_PRIORITY,
                               treatment_tbl = NULL, basis = NULL, inclusive = NULL) {
  # Phase 219.3 (D05): rule parameters default to the config values; the Phase 161
  # rule is basis = "any_activity", grace_days = 30, inclusive = FALSE.
  if (is.null(grace_days)) grace_days <- get0("DEATH_RULE_GRACE_DAYS", ifnotfound = 14L)
  if (is.null(basis))      basis      <- get0("DEATH_RULE_BASIS",      ifnotfound = "last_treatment")
  if (is.null(inclusive))  inclusive  <- get0("DEATH_RULE_INCLUSIVE",  ifnotfound = TRUE)
  stopifnot(all(c("ID", "DEATH_DATE") %in% names(death_tbl)),
            all(c("ID", "last_observed") %in% names(activity_tbl)),
            basis %in% c("last_treatment", "any_activity"),
            is.logical(inclusive), length(inclusive) == 1L, !is.na(inclusive))
  activity_tbl <- dplyr::distinct(activity_tbl, ID, last_observed)
  if (basis == "last_treatment") {
    if (is.null(treatment_tbl) || !all(c("ID", "last_treatment_date") %in% names(treatment_tbl)))
      stop("[219.3] basis 'last_treatment' needs treatment_tbl with ID, last_treatment_date ",
           "(see load_last_treatment_dates()); pass basis = 'any_activity' for the Phase 161 rule")
    last_trt <- treatment_tbl |>
      dplyr::filter(!is.na(last_treatment_date)) |>
      dplyr::group_by(ID = as.character(ID)) |>
      dplyr::summarise(last_basis = suppressWarnings(max(as.Date(last_treatment_date))), .groups = "drop")
    activity_tbl <- dplyr::left_join(activity_tbl, last_trt, by = "ID")
  } else {
    activity_tbl <- dplyr::mutate(activity_tbl, last_basis = last_observed)
  }
  if (!"DEATH_SOURCE" %in% names(death_tbl)) death_tbl$DEATH_SOURCE <- NA_character_

  cohort <- dplyr::distinct(activity_tbl, ID, last_observed, last_basis)

  rows <- death_tbl |>
    dplyr::semi_join(cohort, by = "ID") |>
    dplyr::filter(!is.na(DEATH_DATE)) |>
    dplyr::mutate(DEATH_DATE = as.Date(DEATH_DATE),
                  src_code   = toupper(trimws(as.character(DEATH_SOURCE))),
                  src_rank   = dplyr::coalesce(unname(source_priority[src_code]), 99L)) |>
    dplyr::left_join(cohort, by = "ID") |>
    # D1 / D05: gap = days from death to the basis date (last treatment encounter, or
    # last recorded activity under basis "any_activity"). The death is ignored when
    # gap >= grace_days (inclusive) or gap > grace_days (not inclusive).
    # No basis date on record (NA) is treated as consistent: nothing shows the patient
    # was alive after the recorded death.
    dplyr::mutate(basis_gap = as.integer(last_basis - DEATH_DATE),
                  consistent = is.na(basis_gap) |
                    (if (inclusive) basis_gap < grace_days else basis_gap <= grace_days))

  per_id <- rows |>
    dplyr::group_by(ID) |>
    dplyr::summarise(death_date_raw = min(DEATH_DATE),
                     n_death_dates  = dplyr::n_distinct(DEATH_DATE),
                     last_observed  = dplyr::first(last_observed),
                     last_basis     = dplyr::first(last_basis),
                     any_consistent = any(consistent),
                     .groups = "drop")

  # D3: among consistent dates, highest-priority source first, then earliest date.
  # arrange() on src_rank then DEATH_DATE guarantees the right row is first
  # so distinct(ID, .keep_all = TRUE) picks it without any further tie-breaking.
  chosen <- rows |>
    dplyr::filter(consistent) |>
    dplyr::arrange(ID, src_rank, DEATH_DATE) |>
    dplyr::distinct(ID, .keep_all = TRUE) |>
    dplyr::transmute(ID, death_date_consistent = DEATH_DATE,
                     death_source_resolved = src_code)

  resolved <- per_id |>
    dplyr::left_join(chosen, by = "ID") |>
    dplyr::mutate(
      death_flag = dplyr::case_when(
        n_death_dates == 1 &  any_consistent ~ "plausible",
        n_death_dates == 1 & !any_consistent ~ "implausible_post_activity",
        n_death_dates  > 1 &  any_consistent ~ "conflicting_resolved",
        TRUE                                 ~ "conflicting_unresolved"),
      # D2: no credible date -> NA; patient is censored at last_observed, not dead
      death_date_resolved   = dplyr::if_else(any_consistent, death_date_consistent, as.Date(NA)),
      death_source_resolved = dplyr::if_else(any_consistent, death_source_resolved, NA_character_),
      # descriptive only (any activity after death); does not drive validity under any basis
      post_death_activity_days = dplyr::coalesce(
        pmax(0L, as.integer(last_observed - death_date_raw)), 0L),
      # days from death_date_raw to the rule's basis date (NA if no basis date); integers only
      death_to_basis_days = as.integer(last_basis - death_date_raw))

  no_rec <- cohort |>
    dplyr::anti_join(per_id, by = "ID") |>
    dplyr::transmute(ID,
                     death_date_raw           = as.Date(NA),
                     n_death_dates            = 0L,
                     death_date_resolved      = as.Date(NA),
                     death_source_resolved    = NA_character_,
                     death_flag               = "no_death_record",
                     post_death_activity_days = 0L,
                     death_to_basis_days      = NA_integer_)

  dplyr::bind_rows(
    dplyr::select(resolved, ID, death_date_raw, n_death_dates, death_date_resolved,
                  death_source_resolved, death_flag, post_death_activity_days,
                  death_to_basis_days),
    no_rec)
}

#' Flag counts across grace periods (documents the D1 choice)
#'
#' @param death_tbl    See resolve_death_date()
#' @param activity_tbl See resolve_death_date()
#' @param grace_values integer vector of grace-period thresholds to evaluate
#' @return tibble, one row per grace_days with counts by death_flag
death_sensitivity_table <- function(death_tbl, activity_tbl,
                                    grace_values = c(0L, 30L, 60L, 90L, 365L),
                                    treatment_tbl = NULL, basis = "any_activity",
                                    inclusive = FALSE) {
  levels_ <- c("plausible", "conflicting_resolved", "implausible_post_activity",
                "conflicting_unresolved", "no_death_record")
  purrr::map_dfr(grace_values, function(g) {
    r   <- resolve_death_date(death_tbl, activity_tbl, grace_days = g,
                          treatment_tbl = treatment_tbl, basis = basis, inclusive = inclusive)
    cnt <- table(factor(r$death_flag, levels = levels_))
    tibble::tibble(grace_days                  = g,
                   n_plausible                 = cnt[["plausible"]],
                   n_conflicting_resolved      = cnt[["conflicting_resolved"]],
                   n_implausible_post_activity = cnt[["implausible_post_activity"]],
                   n_conflicting_unresolved    = cnt[["conflicting_unresolved"]],
                   # n_no_credible_death = patients whose death_date_resolved is NA
                   n_no_credible_death         = cnt[["implausible_post_activity"]] +
                                                 cnt[["conflicting_unresolved"]],
                   n_no_death_record           = cnt[["no_death_record"]])
  })
}

#' Last treatment date per patient from the treatment episode detail (Phase 219.3, D05)
#'
#' "Treatment encounter" = any treatment_date in the Gantt's treatment episode detail
#' for the five treatment types. Death and HL-diagnosis pseudo-rows are not treatment.
#' Column names and type labels: .planning/schemas/187_schema_20261022.md.
#' @param detail     optional data frame (patient_id, treatment_type, treatment_date);
#'                   read from detail_rds when NULL
#' @param detail_rds pinned path (config DEATH_RULE_DETAIL_RDS); stops if missing
#' @param types      treatment types counted (config DEATH_RULE_TREATMENT_TYPES)
#' @param cutoff     optional Date; later treatment dates are ignored
#' @return tibble ID, last_treatment_date (one row per patient with any treatment)
load_last_treatment_dates <- function(detail = NULL,
                                      detail_rds = get0("DEATH_RULE_DETAIL_RDS", ifnotfound = NA_character_),
                                      types = get0("DEATH_RULE_TREATMENT_TYPES",
                                                   ifnotfound = c("Chemotherapy", "Immunotherapy", "Radiation",
                                                                  "Proton Therapy", "SCT",
                                                                  "Brentuximab Vedotin", "Nivolumab", "Pembrolizumab")),
                                      cutoff = NULL) {
  if (is.null(detail)) {
    if (is.na(detail_rds) || !file.exists(detail_rds))
      stop("[219.3] treatment episode detail missing (env R2193_DETAIL_RDS): ", detail_rds)
    detail <- readRDS(detail_rds)
  }
  need <- c("patient_id", "treatment_type", "treatment_date")
  if (!all(need %in% names(detail)))
    stop("[219.3] detail lacks ", paste(setdiff(need, names(detail)), collapse = ", "),
         ". Available: ", paste(names(detail), collapse = ", "))
  out <- detail |>
    dplyr::filter(treatment_type %in% types, !is.na(treatment_date))
  if (!is.null(cutoff)) out <- dplyr::filter(out, as.Date(treatment_date) <= as.Date(cutoff))
  out |>
    dplyr::group_by(ID = as.character(patient_id)) |>
    dplyr::summarise(last_treatment_date = max(as.Date(treatment_date)), .groups = "drop")
}
