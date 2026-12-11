# ==============================================================================
# utils_insurance_scenarios.R -- pure helpers for R/222_insurance_decision_scenarios.R
# ==============================================================================
# Phase 222 (decision support D07, D08, D09). Read-only: nothing here edits
# AMC_PAYER_LOOKUP, PAYER_MAPPING or TIER_MAPPING. Scenarios are built as copies and passed to
# classify_payer_tier_dt(amc_lookup =, category_recode =). No data access, no I/O.
# Auto-sourced by R/00_config.R (R/utils/*.R).

# Code whose existing lookup label says TRICARE / CHAMPUS: R/00_config.R, AMC_PAYER_LOOKUP entry "311".
INS_LOOKUP_MILITARY_LABELLED <- "311"
# "31x family" named in the milestone brief (INS-01). Applied to codes observed in the data.
INS_MILITARY_PREFIX <- "31"
# Same-day overrides, copied from R/60_tiered_same_day_payer.R:238-253.
INS_SPECIAL_MEDICAID_CODES <- c("93", "14")

#' Self-pay codes = every code the lookup currently assigns to the Self-pay category.
ins_selfpay_codes <- function(lookup = AMC_PAYER_LOOKUP) {
  sort(names(lookup)[lookup == "Self-pay"])
}

#' Military codes for S3, from the data and the lookup (not a hard-coded list).
#' @param observed_codes character vector of effective payer codes seen in the data
#' @return list(all = family-31 prefix codes observed + lookup-labelled codes,
#'              family31 = prefix codes observed only,
#'              differs = whether the two sets differ)
ins_military_codes <- function(observed_codes, lookup = AMC_PAYER_LOOKUP,
                               prefix = INS_MILITARY_PREFIX,
                               labelled = INS_LOOKUP_MILITARY_LABELLED) {
  obs <- unique(stats::na.omit(as.character(observed_codes)))
  fam <- sort(obs[startsWith(obs, prefix)])
  lab <- sort(intersect(labelled, names(lookup)))
  all <- sort(unique(c(fam, lab)))
  list(all = all, family31 = fam, differs = !setequal(all, fam))
}

#' Scenario definitions S0..S4 (and S3b when the 31x-only variant differs).
#' Each element: label, amc_lookup (named vector), category_recode (NULL or named vector).
ins_scenarios <- function(military, lookup = AMC_PAYER_LOOKUP) {
  with_mil <- function(codes) { l <- lookup; l[codes] <- "Private"; l }
  rc_sp  <- c("Self-pay" = "Uninsured")
  rc_og  <- c("Other govt" = "Other")
  sc <- list(
    S0 = list(label = "S0 current", amc_lookup = lookup, category_recode = NULL),
    S1 = list(label = "S1 D07 alternative: Self-pay merged into Uninsured",
              amc_lookup = lookup, category_recode = rc_sp),
    S2 = list(label = "S2 D08 alternative: Other govt folded into Other",
              amc_lookup = lookup, category_recode = rc_og),
    S3 = list(label = "S3 D09 alternative: military codes mapped to Private",
              amc_lookup = with_mil(military$all), category_recode = NULL)
  )
  if (isTRUE(military$differs)) {
    sc$S3b <- list(label = "S3b D09 variant: 31x family only mapped to Private",
                   amc_lookup = with_mil(military$family31), category_recode = NULL)
  }
  sc$S4 <- list(label = "S4 all three alternatives (manual scheme as written)",
                amc_lookup = with_mil(military$all), category_recode = c(rc_sp, rc_og))
  sc
}

#' Classify encounters under one scenario with the pipeline's own function.
ins_classify <- function(enc, scn) {
  classify_payer_tier_dt(enc, include_dual = FALSE, flm_override = FALSE,
                         amc_lookup = scn$amc_lookup, category_recode = scn$category_recode)
}

#' Same-day resolution, one row per ID x date. Same rule as R/60_tiered_same_day_payer.R:238-253
#' (any FLM source -> Medicaid; any 93/14 in primary or secondary -> Medicaid; else the tier with the
#' lowest tier_rank), written as grouped aggregates. Equivalence with the R/60 expression is tested.
#' @param enc classified encounters with ID, admit_date_parsed, SOURCE, PAYER_TYPE_PRIMARY,
#'   PAYER_TYPE_SECONDARY, tier, tier_rank. Rows with NA admit_date_parsed are dropped (as in R/60).
#' @return data.frame: ID, ADMIT_DATE, n_encounters, n_distinct_tiers, original_tiers, resolved_payer
ins_resolve_same_day <- function(enc, tier_mapping = TIER_MAPPING) {
  d <- data.table::as.data.table(enc)[!is.na(admit_date_parsed)]
  d[, `:=`(
    .flm = !is.na(SOURCE) & SOURCE == "FLM",
    .spc = (PAYER_TYPE_PRIMARY %in% INS_SPECIAL_MEDICAID_CODES) |
      (PAYER_TYPE_SECONDARY %in% INS_SPECIAL_MEDICAID_CODES)
  )]
  out <- d[, .(
    n_encounters = .N,
    n_distinct_tiers = data.table::uniqueN(tier),
    original_tiers = paste(sort(unique(tier)), collapse = "+"),
    .any_override = any(.flm) | any(.spc),
    .min_rank = min(tier_rank)
  ), by = .(ID, ADMIT_DATE = admit_date_parsed)]
  rank_tier <- names(tier_mapping)[match(out$.min_rank, unlist(tier_mapping))]
  rank_tier[is.na(rank_tier)] <- "Missing"
  out[, resolved_payer := data.table::fifelse(.any_override, "Medicaid", rank_tier)]
  out[, c(".any_override", ".min_rank") := NULL]
  as.data.frame(out)
}

#' Mode of payer_category per patient: highest encounter count, ties alphabetical on category
#' (same ordering as R/02_harmonize_payer.R section 4b/4c and R/11 compute_payer_mode_in_window).
#' @param enc_valid encounters with a valid effective payer: ID, admit_date_parsed, payer_category
#' @param anchors NULL (all valid encounters) or data.frame ID, anchor_date
#' @param window_days +/- days around the anchor (used only when anchors is given)
ins_anchor_mode <- function(enc_valid, anchors = NULL, window_days = NULL) {
  d <- data.table::as.data.table(enc_valid)[, .(ID, admit_date_parsed, payer_category)]
  if (!is.null(anchors)) {
    a <- data.table::as.data.table(anchors)[, .(ID, anchor_date)]
    d <- merge(d, a, by = "ID")
    d[, .dd := as.numeric(admit_date_parsed - anchor_date)]
    d <- d[!is.na(.dd) & abs(.dd) <= window_days]
  }
  cnt <- d[, .(n = .N), by = .(ID, payer_category)]
  data.table::setorder(cnt, ID, -n, payer_category)
  as.data.frame(cnt[, .SD[1L], by = ID][, .(ID, payer = payer_category)])
}

#' Insurance change per patient, project definition (R/02_harmonize_payer.R 4e): number of distinct
#' payer categories over valid encounters; PAYER_TRANSITION = 1 when there are two or more.
#' n_changes = n_categories - 1 (same convention as R/106 for ZIP changes).
ins_patient_changes <- function(enc_valid) {
  d <- data.table::as.data.table(enc_valid)[, .(n_categories = data.table::uniqueN(payer_category)), by = ID]
  d[, `:=`(PAYER_TRANSITION = as.integer(n_categories > 1L), n_changes = n_categories - 1L)]
  as.data.frame(d)
}

#' From-to table of resolved tiers between two day-level resolutions (same ID x date rows).
ins_from_to <- function(base, scen) {
  j <- merge(base[, c("ID", "ADMIT_DATE", "resolved_payer")],
             scen[, c("ID", "ADMIT_DATE", "resolved_payer")],
             by = c("ID", "ADMIT_DATE"), suffixes = c("_from", "_to"))
  stopifnot(nrow(j) == nrow(base), nrow(j) == nrow(scen))
  j
}

#' Display a signed difference: 0 prints 0, |d| of 11 or more prints with sign, 1-10 prints "<11" with direction.
ins_fmt_diff <- function(d) {
  vapply(as.numeric(d), function(x) {
    if (is.na(x)) "" else if (x == 0) "0"
    else if (abs(x) <= 10) paste0("<11 (", if (x > 0) "increase" else "decrease", ")")
    else paste0(if (x > 0) "+" else "-", formatC(abs(x), format = "d", big.mark = ","))
  }, character(1L))
}

#' Option-B count for a decision sheet. A count shown beside a "<11" difference lets the difference be
#' derived, so when both counts are 11+ and differ by 1-10 the words replace the number.
ins_option_b_count_text <- function(count_a, count_b) {
  if (!is.na(count_a) && !is.na(count_b) && count_a >= 11 && count_b >= 11 &&
      count_a != count_b && abs(count_b - count_a) <= 10) "about the same (difference <11)"
  else supp_cell(count_b)
}

#' Cross-tab (from x to) as a data.frame with complementary suppression on the cells; row and column
#' totals are shown when 11 or more (Rule 3 of utils_complementary_suppression.R).
ins_supp_crosstab <- function(from, to, from_levels, to_levels) {
  tb <- table(factor(from, levels = from_levels), factor(to, levels = to_levels))
  m <- unclass(tb); storage.mode(m) <- "double"
  cells <- suppress_table_complementary(m)
  rt <- rowSums(m); ct <- colSums(m)
  df <- data.frame(from_tier = from_levels, cells, check.names = FALSE, stringsAsFactors = FALSE)
  colnames(df) <- c("from_tier", to_levels)
  df$row_total <- supp_cell(rt)
  tot <- c("column_total", supp_cell(ct), supp_cell(sum(m)))
  df[] <- lapply(df, as.character)
  rbind(df, stats::setNames(as.list(tot), names(df)))
}

#' Descriptions of payer codes, read from the comments on the AMC_PAYER_LOOKUP entries in R/00_config.R
#' (the only description text the existing lookup carries). Named character vector code -> description.
ins_lookup_descriptions <- function(config_path = here::here("R", "00_config.R")) {
  ln <- readLines(config_path, warn = FALSE, encoding = "UTF-8")
  start <- grep("^AMC_PAYER_LOOKUP <- c\\(", ln)
  if (length(start) != 1L) stop("[ins_lookup_descriptions] AMC_PAYER_LOOKUP block not found once in ", config_path)
  end <- start + which(grepl("^\\)", ln[(start + 1L):length(ln)]))[1L]
  blk <- ln[(start + 1L):end]
  m <- regmatches(blk, regexec("^\\s*\"([^\"]+)\"\\s*=\\s*\"([^\"]+)\"\\s*,?\\s*#\\s*(.*)$", blk))
  m <- m[lengths(m) == 4L]
  stats::setNames(trimws(vapply(m, `[`, "", 4L)), vapply(m, `[`, "", 2L))
}

#' Codes whose lookup description labels them military / TRICARE / Department of Defense.
ins_lookup_military_labelled <- function(desc, pattern = "tricare|champus|military|defense") {
  sort(names(desc)[grepl(pattern, desc, ignore.case = TRUE)])
}

#' Population counts for the anchor analyses (Phase 222, 2026-12-11).
#' Anchors that need hl_cohort.csv run on the overlap; stops only when the overlap is empty or below `min_overlap`
#' of the confirmed cohort. Returns counts and the overlap IDs.
ins_population_overlap <- function(cohort_ids, hl_ids, min_overlap = 0.5) {
  cohort_ids <- unique(as.character(cohort_ids)); hl_ids <- unique(as.character(hl_ids))
  ov <- intersect(cohort_ids, hl_ids)
  if (length(ov) == 0L || length(ov) / length(cohort_ids) < min_overlap)
    stop("[R222] only ", length(ov), " of ", length(cohort_ids), " confirmed-cohort patients are in hl_cohort.csv (minimum share ",
         min_overlap, ", env R222_MIN_OVERLAP). Pin R222_HL_COHORT_CSV to the matching file.", call. = FALSE)
  list(n_cohort = length(cohort_ids), n_hl = length(hl_ids), n_overlap = length(ov),
       n_not_covered = length(cohort_ids) - length(ov), n_hl_not_in_cohort = length(setdiff(hl_ids, cohort_ids)),
       overlap_ids = ov)
}

#' Count cells (patient, encounter, patient-day counts) of an R/222 decision or scenario sheet, for the R/88 small-cell check.
#' Tier counts ("6: Private, ..."), "-1 tier(s)", plain sentences, titles, headers, row labels and payer codes are not returned.
#' @param m data.frame/matrix read with colNames = FALSE (row 1 = first sheet row), cells as stored in the workbook
#' @param sheet "D07", "D08", "D09" or "INS03_scenarios"
#' @return character vector of the count cells (NA and empty cells dropped)
ins_count_cells <- function(m, sheet) {
  m <- as.data.frame(m, stringsAsFactors = FALSE); m[] <- lapply(m, as.character)
  lab <- trimws(m[[1]])
  keep <- function(rows, cols) { cols <- cols[cols <= ncol(m)]; if (!length(rows) || !length(cols)) character() else unlist(m[rows, cols, drop = FALSE], use.names = FALSE) }
  # rows after a header row (label in col 1 equal to `hdr`) until a row whose col 2 is empty (title / gap)
  block_rows <- function(hdr) {
    out <- integer()
    for (h in which(lab %in% hdr)) {
      r <- h + 1L
      while (r <= nrow(m) && !is.na(lab[r]) && !lab[r] %in% c("scenario", "from_tier", "code", "item") && !is.na(m[[2]][r]) && nzchar(m[[2]][r])) { out <- c(out, r); r <- r + 1L }
    }
    out
  }
  cells <- switch(sheet,
    INS03_scenarios = c(keep(block_rows("scenario"), 2:4), keep(block_rows("from_tier"), 2:ncol(m))),
    D07 = , D08 = , D09 = {
      items <- c("Patients with an encounter in an affected code", "Patients whose tier at first HL diagnosis changes",
                 "Patients with at least one insurance change (PAYER_TRANSITION)")
      c(keep(which(lab %in% items), 2:4), if (sheet == "D09") keep(block_rows("code"), 4:6))
    },
    stop("[ins_count_cells] unknown sheet: ", sheet))
  cells <- cells[!is.na(cells) & nzchar(trimws(cells))]
  cells
}
