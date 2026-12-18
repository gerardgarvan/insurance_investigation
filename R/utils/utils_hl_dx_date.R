# ==============================================================================
# utils_hl_dx_date.R -- Phase 219: confirmed HL diagnosis date (DX-01, DX-02) and cohort guards
# ==============================================================================
# Pure functions: no file I/O, no DuckDB, no patient-level output. Auto-sourced by R/00_config.R.
#
# Analytic Manual rule (AM-R06): the confirmed HL diagnosis date is the TR diagnosis date of the
# HL-histology record when the patient has one; otherwise the first date with an HL diagnosis code
# (DIAGNOSIS C81 / 201.x). The old R/47 rule took the earlier of the DIAGNOSIS HL date and the
# earliest TR DATE_OF_DIAGNOSIS of ANY TR record (any cancer, TR1 only).
#
# TR columns (probe .planning/schemas/217_tr_histology_schema_20261209.md; TR1 vs TR2/TR3):
#   TUMOR_REGISTRY1: HISTOLOGICAL_TYPE, DATE_OF_DIAGNOSIS
#   TUMOR_REGISTRY2/3: MORPH, BEHAV, DXDATE      (TUMOR_REGISTRY_ALL is the row-bind of the three)
#
# EMM Final.Decision (tr_both_hl_nhl_dx_EMM.xlsx, 11 patients with HL and NHL; values from the
# 217 HiPerGator run, 2026-12-09). Held as constants; any other non-blank value stops the run.
# Decision closed 2026-12-10 (analyst): Final.Decision "NHL" = counted as NHL: tumor registry NHL only
# (tr_hl_dx FALSE, tr_nhl_dx TRUE), so the existing rule (registry NHL without registry HL is excluded)
# removes the patient from the cohort. "Both": include, registry HL record date. "Include, but don't use
# TR diagnosis date": include, first HL diagnosis-code date. See apply_nhl_decision_to_flags().
# ==============================================================================

HLDX_EMM_ID       <- "ID"
HLDX_EMM_DECISION <- "Final.Decision"
HLDX_EMM_SHEET    <- "tr_both_hl_nhl_dx"
HLDX_DEC_BOTH     <- "Both"
HLDX_DEC_FIRSTCODE <- "Include, but don't use TR diagnosis date"
HLDX_DEC_NHL      <- "NHL"
HLDX_DAY_BANDS    <- c("1-30 days", "31-180 days", "181-365 days", ">365 days")

#' Normalise Final.Decision labels (trim, collapse spaces, curly apostrophes, case) to a class.
#' @return character: "both" | "first_code" | "nhl" | "none" (NA/blank). Unknown labels stop.
hl_dx_decision_class <- function(x) {
  norm <- function(s) {
    s <- as.character(s)
    s <- gsub("[‘’ʼ]", "'", s)
    s <- gsub("\\s+", " ", trimws(s))
    tolower(s)
  }
  v <- norm(x)
  blank <- is.na(v) | !nzchar(v)
  cls <- rep("none", length(v))
  cls[!blank & v == norm(HLDX_DEC_BOTH)]      <- "both"
  cls[!blank & v == norm(HLDX_DEC_FIRSTCODE)] <- "first_code"
  cls[!blank & v == norm(HLDX_DEC_NHL)]       <- "nhl"
  unknown <- !blank & cls == "none"
  if (any(unknown))
    stop("hl_dx_decision_class: unrecognised Final.Decision label(s): ",
         paste(sort(unique(as.character(x)[unknown])), collapse = " | "),
         ". Known: ", paste(c(HLDX_DEC_BOTH, HLDX_DEC_FIRSTCODE, HLDX_DEC_NHL), collapse = " | "))
  cls
}

#' Per-patient decision table from the EMM sheet (one row per ID).
#' @param emm data frame with ID and Final.Decision columns
#' @return tibble(ID, decision_class). A patient with conflicting decisions stops the run.
hl_dx_decisions_from_emm <- function(emm) {
  if (!all(c(HLDX_EMM_ID, HLDX_EMM_DECISION) %in% names(emm)))
    stop("EMM sheet lacks ", paste(setdiff(c(HLDX_EMM_ID, HLDX_EMM_DECISION), names(emm)), collapse = ", "),
         ". Available: ", paste(names(emm), collapse = ", "))
  d <- dplyr::tibble(ID = as.character(emm[[HLDX_EMM_ID]]),
                     decision_class = hl_dx_decision_class(emm[[HLDX_EMM_DECISION]]))
  d <- d[!is.na(d$ID) & nzchar(d$ID), , drop = FALSE]
  d <- dplyr::distinct(d)
  dup <- d$ID[duplicated(d$ID)]
  if (length(dup) > 0L)
    stop("EMM has ", length(unique(dup)), " patient(s) with more than one distinct Final.Decision")
  d
}

#' Long TR record table: one row per registry row per histology column.
#' @param tr data frame with ID and any of HISTOLOGICAL_TYPE, MORPH, DATE_OF_DIAGNOSIS, DXDATE
#' @param sentinel_cutoff dates before this are treated as missing for date_tr
#' @return tibble(ID, hist4, date_legacy, date_tr). date_legacy = DATE_OF_DIAGNOSIS as is (old R/47
#'   rule); date_tr = coalesce(DATE_OF_DIAGNOSIS, DXDATE), sentinel dates set to NA.
hl_dx_tr_records <- function(tr, sentinel_cutoff = as.Date("1910-01-01")) {
  stopifnot(is.data.frame(tr), "ID" %in% names(tr))
  n <- nrow(tr)
  col <- function(nm) if (nm %in% names(tr)) tr[[nm]] else rep(NA, n)
  d_doi <- as.Date(col("DATE_OF_DIAGNOSIS"))
  d_dx  <- as.Date(col("DXDATE"))
  d_tr  <- dplyr::coalesce(d_doi, d_dx)
  d_tr[!is.na(d_tr) & d_tr < sentinel_cutoff] <- as.Date(NA)
  # basis: which column supplied date_tr (TR1 DATE_OF_DIAGNOSIS vs TR2/3 DXDATE). The old rule read
  # DATE_OF_DIAGNOSIS only, so a DXDATE-only date can make the new date earlier than the old one.
  basis <- ifelse(is.na(d_tr), NA_character_, ifelse(!is.na(d_doi) & d_doi >= sentinel_cutoff, "DATE_OF_DIAGNOSIS", "DXDATE"))
  one <- function(codes) dplyr::tibble(
    ID = as.character(tr$ID),
    hist4 = normalize_tr_histology_code(codes)$hist4,
    date_legacy = d_doi, date_tr = d_tr, date_basis = basis)
  has_h <- "HISTOLOGICAL_TYPE" %in% names(tr); has_m <- "MORPH" %in% names(tr)
  out <- dplyr::bind_rows(
    if (has_h) one(tr$HISTOLOGICAL_TYPE),
    if (has_m) one(tr$MORPH),
    if (!has_h && !has_m) one(rep(NA_character_, n)))
  out[!is.na(out$ID), , drop = FALSE]
}

#' Resolve the HL diagnosis date per patient under the old and the new rule.
#' @param dx_dates tibble(ID, first_dx_date_diagnosis): first HL-code date (already sentinel-filtered)
#' @param tr_rec output of hl_dx_tr_records()
#' @param hl_codes 4-digit TR HL histology codes (ICD_CODES$tr_hl_histology)
#' @param decisions NULL or tibble(ID, decision_class) from hl_dx_decisions_from_emm()
#' @param rule "new" (AM-R06) or "old" (R/47 pre-Phase 219): which rule fills first_hl_dx_date
#' @return tibble(ID, first_hl_dx_date, first_hl_dx_source, hl_dx_date_path, date_old, source_old,
#'   date_new, source_new). Sources: "TUMOR_REGISTRY" | "DIAGNOSIS" | "Both" | NA.
#'   Paths (new rule): tr_hl_record | code_first | emm_both_tr_hl | emm_first_code |
#'   dob_conflict_first_code | none.
#' @param dob_conflict_ids IDs flagged tr_demo_dob_conflict (age_tr_demo_dob_conflict_ids()); NULL = none.
#' @param dob_conflict_switch config HL_DX_DOB_CONFLICT_SWITCH; FALSE by default (D02 decided option B,
#'   2026-12-18: the conflict is reported, no rule applied; flagged patients take the registry HL date like
#'   any other registry patient). TRUE (kept, Phase 219 behaviour): a flagged patient does not take a
#'   registry diagnosis date and uses the first HL diagnosis-code date (path "dob_conflict_first_code").
#'   Cohort membership is not touched here. The EMM "first_code" decision keeps its own path label.
#'   Applies to rule "new" only.
resolve_hl_dx_date <- function(dx_dates, tr_rec, hl_codes, decisions = NULL, rule = c("new", "old"),
                               dob_conflict_ids = NULL,
                               dob_conflict_switch = get0("HL_DX_DOB_CONFLICT_SWITCH", ifnotfound = FALSE)) {
  rule <- match.arg(rule)
  stopifnot(all(c("ID", "first_dx_date_diagnosis") %in% names(dx_dates)),
            all(c("ID", "hist4", "date_legacy", "date_tr") %in% names(tr_rec)))
  dx <- dplyr::tibble(ID = as.character(dx_dates$ID), code_date = as.Date(dx_dates$first_dx_date_diagnosis))
  tr_any <- tr_rec |>
    dplyr::group_by(ID) |>
    dplyr::summarise(tr_any_date = if (all(is.na(date_legacy))) as.Date(NA) else min(date_legacy, na.rm = TRUE),
                     .groups = "drop")
  if (!"date_basis" %in% names(tr_rec)) tr_rec$date_basis <- NA_character_
  tr_hl <- tr_rec |>
    dplyr::filter(hist4 %in% hl_codes, !is.na(date_tr)) |>
    dplyr::group_by(ID) |>
    dplyr::summarise(tr_hl_date = min(date_tr),
                     # basis of the earliest HL record date: DATE_OF_DIAGNOSIS if any record on that
                     # date has one, else DXDATE
                     tr_hl_basis = if (any(date_basis[date_tr == min(date_tr)] %in% "DATE_OF_DIAGNOSIS"))
                       "DATE_OF_DIAGNOSIS" else "DXDATE",
                     .groups = "drop")
  dec <- if (is.null(decisions)) dplyr::tibble(ID = character(), decision_class = character()) else
    dplyr::transmute(decisions, ID = as.character(ID), decision_class)
  d <- dx |>
    dplyr::full_join(tr_any, by = "ID") |>
    dplyr::full_join(tr_hl, by = "ID") |>
    dplyr::left_join(dec, by = "ID") |>
    dplyr::mutate(decision_class = dplyr::coalesce(decision_class, "none"))

  # old rule: earlier of DIAGNOSIS HL date and earliest DATE_OF_DIAGNOSIS of any TR record
  d$date_old <- pmin(d$code_date, d$tr_any_date, na.rm = TRUE)
  d$source_old <- dplyr::case_when(
    is.na(d$code_date) & !is.na(d$tr_any_date) ~ "TUMOR_REGISTRY",
    !is.na(d$code_date) & is.na(d$tr_any_date) ~ "DIAGNOSIS",
    !is.na(d$code_date) & !is.na(d$tr_any_date) & d$code_date == d$tr_any_date ~ "Both",
    !is.na(d$code_date) & !is.na(d$tr_any_date) & d$code_date < d$tr_any_date ~ "DIAGNOSIS",
    !is.na(d$code_date) & !is.na(d$tr_any_date) & d$tr_any_date < d$code_date ~ "TUMOR_REGISTRY",
    TRUE ~ NA_character_)

  # new rule
  emm_first_code <- d$decision_class == "first_code"
  conflict <- isTRUE(dob_conflict_switch) & d$ID %in% as.character(dob_conflict_ids) & !emm_first_code &
    !is.na(d$tr_hl_date)   # only a patient who would take a registry date is re-routed
  use_first_code <- emm_first_code | conflict
  use_tr <- !use_first_code & !is.na(d$tr_hl_date)
  d$date_new <- dplyr::case_when(use_first_code ~ d$code_date,
                                 use_tr ~ d$tr_hl_date,
                                 TRUE ~ d$code_date)
  d$source_new <- dplyr::case_when(is.na(d$date_new) ~ NA_character_,
                                   use_first_code ~ "DIAGNOSIS",
                                   use_tr ~ "TUMOR_REGISTRY",
                                   TRUE ~ "DIAGNOSIS")
  d$path_new <- dplyr::case_when(emm_first_code & !is.na(d$date_new) ~ "emm_first_code",
                                 conflict & !is.na(d$date_new) ~ "dob_conflict_first_code",
                                 use_first_code ~ "none",
                                 use_tr & d$decision_class == "both" ~ "emm_both_tr_hl",
                                 use_tr ~ "tr_hl_record",
                                 !is.na(d$code_date) ~ "code_first",
                                 TRUE ~ "none")
  d$use_tr <- use_tr
  d <- d[!is.na(d$ID), , drop = FALSE]
  sel_new <- rule == "new"
  dplyr::tibble(
    ID = d$ID,
    first_hl_dx_date = if (sel_new) d$date_new else d$date_old,
    first_hl_dx_source = if (sel_new) d$source_new else d$source_old,
    hl_dx_date_path = if (sel_new) d$path_new else "old_min_any_tr",
    date_old = d$date_old, source_old = d$source_old,
    date_new = d$date_new, source_new = d$source_new,
    new_tr_basis = ifelse(d$use_tr, d$tr_hl_basis, NA_character_))
}

#' Direction and size band of the date change (new minus old, days).
#' @return tibble(ID, direction, band). direction: unchanged | earlier | later | gained | lost | no_date.
hl_dx_date_change_class <- function(res) {
  o <- as.Date(res$date_old); n <- as.Date(res$date_new)
  diff <- as.numeric(n - o)
  direction <- dplyr::case_when(is.na(o) & is.na(n) ~ "no_date",
                                is.na(o) & !is.na(n) ~ "gained",
                                !is.na(o) & is.na(n) ~ "lost",
                                diff == 0 ~ "unchanged",
                                diff < 0 ~ "earlier",
                                TRUE ~ "later")
  a <- abs(diff)
  band <- dplyr::case_when(!direction %in% c("earlier", "later") ~ NA_character_,
                           a <= 30 ~ HLDX_DAY_BANDS[1], a <= 180 ~ HLDX_DAY_BANDS[2],
                           a <= 365 ~ HLDX_DAY_BANDS[3], TRUE ~ HLDX_DAY_BANDS[4])
  dplyr::tibble(ID = as.character(res$ID), direction = direction, band = band)
}

#' Direction x band x site counts of date changes. 1-10 -> "<11". If a site row or a (direction, band)
#' column has exactly one hidden cell, its next-smallest cell prints "suppressed". ALL totals always print.
#' @param site_map data frame ID, site
#' @return tibble(direction, band, site, n, n_display); band NA for non-band directions (shown "")
hl_dx_date_change_by_site <- function(res, site_map) {
  cls <- hl_dx_date_change_class(res)
  sm <- site_map |> dplyr::mutate(ID = as.character(ID), site = as.character(site)) |>
    dplyr::distinct(ID, .keep_all = TRUE)
  cls$site <- sm$site[match(cls$ID, sm$ID)]
  cls$site[is.na(cls$site)] <- "Not in DEMOGRAPHIC"
  cls$band[is.na(cls$band)] <- ""
  by_site <- cls |> dplyr::count(direction, band, site, name = "n")
  all_row <- cls |> dplyr::count(direction, band, name = "n") |> dplyr::mutate(site = "ALL")
  out <- dplyr::bind_rows(all_row, by_site)
  out$n_display <- supp_cell(out$n)
  # complementary suppression only inside the site x (direction, band) table; ALL totals always print
  key <- paste(by_site$direction, by_site$band, sep = "|")
  cols <- unique(key); sites <- unique(by_site$site)
  m <- matrix(0, length(sites), length(cols), dimnames = list(sites, cols))
  m[cbind(match(by_site$site, sites), match(key, cols))] <- by_site$n
  disp <- suppress_table_complementary(m)
  is_site <- out$site != "ALL"
  out$n_display[is_site] <- disp[cbind(match(out$site[is_site], sites),
                                       match(paste(out$direction[is_site], out$band[is_site], sep = "|"), cols))]
  out$n_display[!is_site] <- suppress_cells_complementary(out$n[!is_site])
  out[order(out$direction, out$band, out$site != "ALL", out$site), ]
}

#' Read the EMM Final.Decision table from the workbook at its config path (never hard-coded IDs).
#' Stops if the path is unset, the file is missing, or the sheet is absent.
#' @param path workbook path (default CONFIG TR_BOTH_EMM_PATH, env R219_TR_BOTH_EMM)
#' @return tibble(ID, decision_class) from hl_dx_decisions_from_emm()
hl_dx_load_decisions <- function(path = get0("TR_BOTH_EMM_PATH", ifnotfound = NULL)) {
  if (is.null(path) || !file.exists(path))
    stop("EMM workbook missing (R219_TR_BOTH_EMM / CONFIG$tr_review_dir): ", path)
  sheets <- openxlsx::getSheetNames(path)
  if (!HLDX_EMM_SHEET %in% sheets)
    stop("EMM sheet not found: ", HLDX_EMM_SHEET, ". Available: ", paste(sheets, collapse = ", "))
  hl_dx_decisions_from_emm(openxlsx::read.xlsx(path, sheet = HLDX_EMM_SHEET))
}

#' IDs whose Final.Decision is NHL (counted as NHL; decision by the analyst 2026-12-10).
hl_dx_nhl_decision_ids <- function(decisions) {
  if (is.null(decisions)) return(character(0))
  as.character(decisions$ID[decisions$decision_class == "nhl"])
}

#' Reclassify patients whose Final.Decision is NHL as tumor registry NHL only (tr_hl_dx FALSE,
#' tr_nhl_dx TRUE). The existing cohort rule (registry NHL without registry HL is excluded) then removes
#' them. Single place for the reclassification: build_tr_lymphoma_flags() (gantt flags, R/47, R/212,
#' R/216, R/193), R/217 and R/219 all call it. Patients not in the registry (flag NA) are left alone.
#' @param flags data frame with tr_hl_dx and tr_nhl_dx (logical, NA = not in TR) and an id column
#' @param decisions NULL or tibble(ID, decision_class)
#' @param id_col "ID" (tr_flags_from_codes) or "patient_id" (build_tr_lymphoma_flags)
#' @return flags with the reclassification applied; attribute "nhl_decision_moved_ids" = IDs whose
#'   tr_hl_dx changed from TRUE to FALSE (in memory only; never written out)
apply_nhl_decision_to_flags <- function(flags, decisions, id_col = "ID") {
  stopifnot(is.data.frame(flags), all(c(id_col, "tr_hl_dx", "tr_nhl_dx") %in% names(flags)))
  nhl_ids <- hl_dx_nhl_decision_ids(decisions)
  hit <- as.character(flags[[id_col]]) %in% nhl_ids & !is.na(flags$tr_hl_dx) & !is.na(flags$tr_nhl_dx)
  moved <- hit & flags$tr_hl_dx %in% TRUE
  out <- flags
  out$tr_hl_dx[hit]  <- FALSE
  out$tr_nhl_dx[hit] <- TRUE
  attr(out, "nhl_decision_moved_ids") <- as.character(flags[[id_col]][moved])
  # keep attributes set by the caller (e.g. tr_hl_ids_all)
  for (a in setdiff(names(attributes(flags)), c("names", "row.names", "class", "nhl_decision_moved_ids")))
    attr(out, a) <- attr(flags, a)
  out
}

#' DX-03: no patient with a TR HL diagnosis (new lists, BEFORE the NHL decision) in DEMOGRAPHIC is
#' missing from the cohort, except a patient whose Final.Decision is NHL; and no patient whose
#' Final.Decision is NHL is in the cohort. Stops on violation (counts only in the message).
#' @param tr_hl_ids TR HL IDs before the NHL decision reclassification
#' @param nhl_decision_ids IDs with Final.Decision NHL (hl_dx_nhl_decision_ids())
#' Phase 219.2 (D16): a second permitted reason exists only while the methotrexate/rituximab exclusion
#' switch is on (`mtx_rtx_excluded_ids`; default none, which is the case with the switch off since am_R,
#' so Final.Decision NHL is then the only permitted reason). A patient with both reasons counts as
#' excluded by the decision. No other reason is permitted.
#' @return invisible list(n_tr_hl_in_demog, n_in_cohort, n_excluded_by_decision, n_excluded_by_mtx_rtx)
assert_tr_hl_not_excluded <- function(cohort_ids, tr_hl_ids, demog_ids, nhl_decision_ids = character(0),
                                      mtx_rtx_excluded_ids = character(0)) {
  tr_hl <- intersect(unique(as.character(tr_hl_ids)), unique(as.character(demog_ids)))
  nhl <- as.character(nhl_decision_ids)
  mtx <- as.character(mtx_rtx_excluded_ids)
  missing <- setdiff(tr_hl, c(as.character(cohort_ids), nhl, mtx))
  if (length(missing) > 0L)
    stop("DX-03 violated: ", length(missing), " TR-HL patient(s) in DEMOGRAPHIC are not in the cohort ",
         "and are neither Final.Decision NHL nor removed by the methotrexate/rituximab exclusion")
  kept <- intersect(nhl, as.character(cohort_ids))
  if (length(kept) > 0L)
    stop("DX-03 violated: ", length(kept), " patient(s) with Final.Decision NHL are in the cohort")
  kept_m <- intersect(mtx, as.character(cohort_ids))
  if (length(kept_m) > 0L)
    stop("DX-03 violated: ", length(kept_m), " patient(s) removed by the methotrexate/rituximab exclusion are in the cohort")
  invisible(list(n_tr_hl_in_demog = length(tr_hl),
                 n_in_cohort = length(intersect(tr_hl, as.character(cohort_ids))),
                 n_excluded_by_decision = length(intersect(tr_hl, nhl)),
                 n_excluded_by_mtx_rtx = length(setdiff(intersect(tr_hl, mtx), nhl))))
}

#' Disclosure-safe before/after table of the NHL decision. Cells are the HL x NHL crosstab and the
#' cohort size. A crosstab cell that changes by 1-10 prints "suppressed (change <11)" in the after column
#' (disclose_after_counts, with its singleton complement rule); the cohort before total prints "suppressed"
#' when the removed count is 1-10 (suppress_derived_total). So the number of patients moved cannot be
#' derived from before - after, and the moved count itself prints "<11" when it is 1-10.
#' @param flags_before,flags_after flags with tr_hl_dx / tr_nhl_dx
#' @param cohort_before,cohort_after integer cohort sizes
#' @return list(crosstab = tibble(TR HL, TR NHL, before, after), cohort = tibble(stage, patients),
#'   moved_display = character(1))
hl_dx_nhl_decision_tables <- function(flags_before, flags_after, cohort_before, cohort_after) {
  xb <- am_tr_crosstab(flags_before); xa <- am_tr_crosstab(flags_after)
  cells <- dplyr::distinct(dplyr::bind_rows(xb[, c("TR HL", "TR NHL")], xa[, c("TR HL", "TR NHL")]))
  pick <- function(x) {
    v <- x$n[match(paste(cells$`TR HL`, cells$`TR NHL`), paste(x$`TR HL`, x$`TR NHL`))]
    v[is.na(v)] <- 0L; v
  }
  nb <- pick(xb); na_ <- pick(xa)
  moved <- sum(pmax(na_ - nb, 0))
  cross <- dplyr::tibble(`TR HL` = cells$`TR HL`, `TR NHL` = cells$`TR NHL`,
                         before = am_fmt_n(nb), after = disclose_after_counts(nb, na_))
  # the cohort after the decision is the delivered total and always prints (rule 3); the before total is
  # the derived one (after + removed), so it prints "suppressed" when the removed count is 1-10
  cohort <- dplyr::tibble(stage = c("cohort before decision", "cohort after decision"),
                          patients = c(suppress_derived_total(cohort_before, cohort_before - cohort_after),
                                       supp_cell(cohort_after)))
  list(crosstab = cross, cohort = cohort, moved_display = supp_cell(moved))
}

#' DX-04: chemo-path guard. Membership is a function of (rule A ids, TR flags, DEMOGRAPHIC, NHL
#' decisions) only. Re-derives the cohort from those inputs and stops if a chemo-designated ID that
#' is in none of the diagnosis-based sets (rule A, TR-HL) appears in the cohort.
#' @param cohort_ids cohort IDs
#' @param rule_a_ids IDs meeting rule A (>= 2 HL diagnosis encounters)
#' @param tr_hl_ids TR HL IDs
#' @param chemo_ids IDs designated by any chemo path (ever_abvd / ever_avd / any chemo flag)
#' @param neither_ids IDs with neither HL nor NHL in the TR (the 127 under the new lists)
#' @return list(n_chemo_not_dx_based, n_chemo_not_dx_in_cohort, n_neither, n_neither_in_cohort,
#'   n_neither_meet_rule_a)
assert_cohort_independent_of_chemo <- function(cohort_ids, rule_a_ids, tr_hl_ids, chemo_ids, neither_ids) {
  cohort_ids <- as.character(cohort_ids)
  dx_based <- union(as.character(rule_a_ids), as.character(tr_hl_ids))
  chemo_only <- setdiff(unique(as.character(chemo_ids)), dx_based)
  entered <- intersect(chemo_only, cohort_ids)
  if (length(entered) > 0L)
    stop("DX-04 violated: ", length(entered), " patient(s) in the cohort have a chemo designation but ",
         "neither rule A nor a TR HL diagnosis")
  neither <- unique(as.character(neither_ids))
  list(n_chemo_not_dx_based = length(chemo_only),
       n_chemo_not_dx_in_cohort = length(entered),
       n_neither = length(neither),
       n_neither_in_cohort = length(intersect(neither, cohort_ids)),
       n_neither_meet_rule_a = length(intersect(neither, as.character(rule_a_ids))))
}

#' Old vs new cohort and date waterfall by site (DX-05).
#' @param old_ids,new_ids cohort IDs before / after
#' @param res output of resolve_hl_dx_date() (date_old, date_new)
#' @param site_map data frame ID, site
#' @return tibble(step, site, n, n_display): old, gained, lost, new, dates_changed (patients in both
#'   cohorts whose date_old != date_new, incl. gained/lost dates). ALL row masked when any site
#'   cell of the step is masked and ALL > 10.
hl_dx_cohort_date_waterfall <- function(old_ids, new_ids, res, site_map) {
  old_ids <- unique(as.character(old_ids)); new_ids <- unique(as.character(new_ids))
  cls <- hl_dx_date_change_class(res)
  changed <- cls$ID[!cls$direction %in% c("unchanged", "no_date")]
  sets <- list(old = old_ids, gained = setdiff(new_ids, old_ids), lost = setdiff(old_ids, new_ids),
               new = new_ids, dates_changed = intersect(intersect(old_ids, new_ids), changed))
  sm <- site_map |> dplyr::mutate(ID = as.character(ID), site = as.character(site)) |>
    dplyr::distinct(ID, .keep_all = TRUE)
  rows <- lapply(names(sets), function(s) {
    ids <- sets[[s]]
    site <- sm$site[match(ids, sm$ID)]; site[is.na(site)] <- "Not in DEMOGRAPHIC"
    bs <- as.data.frame(table(site), stringsAsFactors = FALSE)
    dplyr::bind_rows(dplyr::tibble(site = "ALL", n = length(ids)),
                     dplyr::tibble(site = as.character(bs$site), n = as.numeric(bs$Freq))) |>
      dplyr::mutate(step = s)
  })
  out <- dplyr::bind_rows(rows)
  out$n_display <- supp_cell(out$n)
  # ALL totals always print. Complementary suppression only inside one step: the site cells that add
  # up to the ALL total (one small site cell hides the next-smallest site cell of that step).
  for (s in unique(out$step)) {
    ix <- which(out$step == s & out$site != "ALL")
    if (length(ix) > 0L) out$n_display[ix] <- suppress_cells_complementary(out$n[ix])
  }
  out |> dplyr::select(step, site, n, n_display)
}

#' Direction x site totals of date changes (no bands). Same masking as hl_dx_date_change_by_site(),
#' plus complementary suppression of "unchanged": it is masked when the patients not unchanged in
#' that site number 1-10, and when any other direction of that site (or ALL) is hidden
#' (otherwise total - unchanged reveals it).
#' @return tibble(direction, site, n, n_display)
hl_dx_direction_totals <- function(res, site_map) {
  cls <- hl_dx_date_change_class(res)
  sm <- site_map |> dplyr::mutate(ID = as.character(ID), site = as.character(site)) |>
    dplyr::distinct(ID, .keep_all = TRUE)
  cls$site <- sm$site[match(cls$ID, sm$ID)]
  cls$site[is.na(cls$site)] <- "Not in DEMOGRAPHIC"
  by_site <- cls |> dplyr::count(direction, site, name = "n")
  all_row <- cls |> dplyr::count(direction, name = "n") |> dplyr::mutate(site = "ALL")
  out <- dplyr::bind_rows(all_row, by_site)
  out$n_display <- supp_cell(out$n)
  # site x direction table: complementary suppression by row and column; ALL row/column totals print
  dirs <- unique(by_site$direction); sites <- unique(by_site$site)
  m <- matrix(0, length(sites), length(dirs), dimnames = list(sites, dirs))
  m[cbind(match(by_site$site, sites), match(by_site$direction, dirs))] <- by_site$n
  disp <- suppress_table_complementary(m)
  is_site <- out$site != "ALL"
  out$n_display[is_site] <- disp[cbind(match(out$site[is_site], sites), match(out$direction[is_site], dirs))]
  out$n_display[!is_site] <- suppress_cells_complementary(out$n[!is_site])
  out[order(out$site != "ALL", out$site, out$direction), ]
}

#' Console line for the date comparison, built from the same objects the workbook uses, so the
#' "changed" figure is the waterfall dates_changed ALL display (not a separate count).
#' @param tot output of hl_dx_direction_totals()
#' @param wf output of hl_dx_cohort_date_waterfall()
hl_dx_dates_line <- function(tot, wf) {
  a <- tot[tot$site == "ALL", ]
  ch <- wf$n_display[wf$step == "dates_changed" & wf$site == "ALL"]
  paste0("changed ", ch, "; ", paste(a$direction, a$n_display, sep = "=", collapse = "; "))
}

HLDX_PRE_BANDS <- c("<1 year", "1-<2 years", "2-<5 years", "5-<10 years", ">=10 years")

#' Dates before the study window and before the patient's first encounter, old rule vs new rule.
#' Reporting only: the rule is not changed (config HL_DX_PRE_WINDOW).
#' @param res resolve_hl_dx_date() output, restricted to the cohort
#' @param first_enc data frame ID, first_enc (earliest non-sentinel ENCOUNTER ADMIT_DATE per patient)
#' @param study_start Date
#' @return tibble(rule, metric, band, n, n_display)
hl_dx_pre_window_summary <- function(res, first_enc, study_start = as.Date("2012-01-01")) {
  fe <- as.Date(first_enc$first_enc[match(as.character(res$ID), as.character(first_enc$ID))])
  count_rule <- function(d, rule) {
    d <- as.Date(d); has <- !is.na(d)
    before <- has & d < study_start
    yrs <- as.numeric(study_start - d) / 365.25
    bnd <- dplyr::case_when(!before ~ NA_character_, yrs < 1 ~ HLDX_PRE_BANDS[1], yrs < 2 ~ HLDX_PRE_BANDS[2],
                             yrs < 5 ~ HLDX_PRE_BANDS[3], yrs < 10 ~ HLDX_PRE_BANDS[4], TRUE ~ HLDX_PRE_BANDS[5])
    dplyr::bind_rows(
      dplyr::tibble(rule = rule, metric = "patients with a date", band = "", n = sum(has)),
      dplyr::tibble(rule = rule, metric = "date before study start", band = "", n = sum(before)),
      dplyr::tibble(rule = rule, metric = "date before study start", band = HLDX_PRE_BANDS,
                    n = vapply(HLDX_PRE_BANDS, function(b) sum(bnd %in% b), numeric(1))),
      dplyr::tibble(rule = rule, metric = "patients with a first encounter date", band = "",
                    n = sum(has & !is.na(fe))),
      dplyr::tibble(rule = rule, metric = "date before first encounter in the data", band = "",
                    n = sum(has & !is.na(fe) & d < fe)))
  }
  out <- dplyr::bind_rows(count_rule(res$date_old, "old"), count_rule(res$date_new, "new"))
  out$n_display <- supp_cell(out$n)   # totals always print
  # bands of one rule add up to the shown total: one small band hides the next-smallest band
  for (r in c("old", "new")) {
    ib <- which(out$rule == r & out$metric == "date before study start" & out$band != "")
    out$n_display[ib] <- suppress_cells_complementary(out$n[ib])
  }
  out
}

#' Collect registry and DEMOGRAPHIC birth columns and return the per-record comparison
#' (age_tr_demo_dob_records()). `get_tbl` is get_pcornet_table (lazy table, collected here; no new
#' connection is opened). Columns per probe 218_tr_age_schema_20261209.md: TR1 DATE_OF_BIRTH, TR2 BDATE,
#' DEMOGRAPHIC BIRTH_DATE. A missing registry table is skipped.
hl_dx_dob_conflict_records <- function(get_tbl = get_pcornet_table) {
  specs <- list(TUMOR_REGISTRY1 = "DATE_OF_BIRTH", TUMOR_REGISTRY2 = "BDATE")
  dem <- dplyr::collect(dplyr::select(get_tbl("DEMOGRAPHIC"), dplyr::all_of(c("ID", "BIRTH_DATE"))))
  recs <- lapply(names(specs), function(tb) {
    t <- tryCatch(get_tbl(tb), error = function(e) NULL)
    if (is.null(t)) return(NULL)
    r <- dplyr::collect(dplyr::select(t, dplyr::all_of(c("ID", specs[[tb]]))))
    age_tr_demo_dob_records(r$ID, rep(tb, nrow(r)), r[[specs[[tb]]]], dem$ID, dem$BIRTH_DATE)
  })
  recs <- recs[!vapply(recs, is.null, logical(1))]
  if (length(recs) == 0L) return(age_tr_demo_dob_records(character(), character(), character(), character(), character()))
  do.call(rbind, recs)
}
