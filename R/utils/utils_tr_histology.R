# ==============================================================================
# R/utils/utils_tr_histology.R -- Phase 217: tumor-registry histology classification
# ==============================================================================
# Pure helpers (no file access, no DuckDB) so tests can pass in-test vectors.
# Category lists come from reference/tr_histology_categories.csv (see R/00_config.R,
# ICD_CODES$tr_hl_histology / tr_nhl_histology); R/217 reads the CSV as `ref`.
#
# Code shapes seen in the staged TR review files (217 schema probe):
#   five-digit morphology+behavior ("96503"), four-digit morphology ("9650"), blank.
#   Slash forms ("9650/3") are accepted too. Anything else is "invalid".
# ==============================================================================

TR_HODGKIN_RANGE <- c(9650L, 9667L)   # ICD-O-3 Hodgkin lymphoma block (brief TR-03)
TR_LYMPHOID_RANGE <- c(9590L, 9999L)  # same bounds as build_tr_lymphoma_flags() unlisted_lymphoid

#' Normalize registry histology codes.
#' @param x character vector (NA, "", "96503", "9650", "9650/3", " 96503 ", "96503.0")
#' @return tibble: raw_code, hist4, behavior, code_shape (5digit | 4digit | blank | invalid)
normalize_tr_histology_code <- function(x) {
  raw <- as.character(x)
  v <- trimws(raw)
  v <- gsub("/", "", v, fixed = TRUE)
  v <- sub("\\.0+$", "", v)                       # numeric round-trips such as "9650.0"
  shape <- ifelse(is.na(v) | !nzchar(v), "blank",
           ifelse(grepl("^[0-9]{5}$", v), "5digit",
           ifelse(grepl("^[0-9]{4}$", v), "4digit", "invalid")))
  dplyr::tibble(
    raw_code  = raw,
    hist4     = ifelse(shape %in% c("5digit", "4digit"), substr(v, 1L, 4L), NA_character_),
    behavior  = ifelse(shape == "5digit", substr(v, 5L, 5L), NA_character_),
    code_shape = shape
  )
}

#' Classify registry histology codes against the reference category table.
#' @param code character vector of raw codes
#' @param ref data frame with hist4 and the category column named by `category_col`
#'   (values "HL" / "NHL")
#' @param category_col "category_new" (default) or "category_old"
#' @return tibble: normalize_tr_histology_code() columns plus
#'   category ("HL" | "NHL" | "other" | NA for blank/invalid),
#'   in_hodgkin_range (9650-9667), range_unlisted (in range, category not HL),
#'   lymphoid_unlisted (9590-9999, category "other")
classify_tr_histology <- function(code, ref, category_col = "category_new") {
  stopifnot(is.data.frame(ref), all(c("hist4", category_col) %in% names(ref)))
  dup <- ref$hist4[duplicated(ref$hist4)]
  if (length(dup)) stop("classify_tr_histology: duplicate hist4 in reference: ",
                        paste(utils::head(unique(dup), 5L), collapse = ", "))
  nm <- normalize_tr_histology_code(code)
  h4n <- suppressWarnings(as.integer(nm$hist4))
  ref_cat <- ref[[category_col]][match(nm$hist4, ref$hist4)]
  cat <- ifelse(is.na(nm$hist4), NA_character_,
         ifelse(!is.na(ref_cat) & ref_cat %in% c("HL", "NHL"), ref_cat, "other"))
  in_rng <- !is.na(h4n) & h4n >= TR_HODGKIN_RANGE[1] & h4n <= TR_HODGKIN_RANGE[2]
  in_lym <- !is.na(h4n) & h4n >= TR_LYMPHOID_RANGE[1] & h4n <= TR_LYMPHOID_RANGE[2]
  dplyr::mutate(nm,
    category = cat,
    in_hodgkin_range = in_rng,
    range_unlisted   = in_rng & !(cat %in% "HL"),
    lymphoid_unlisted = in_lym & (cat %in% "other"))
}

#' Per-patient TR flags from stacked code rows (same semantics as build_tr_lymphoma_flags):
#' tr_present = ID has any row; tr_hl_dx / tr_nhl_dx = any row with a listed 4-digit code.
#' @param long data frame with ID and raw_code (one row per registry row per code column;
#'   blank codes keep the row so the patient counts as present)
#' @param hl_codes,nhl_codes character vectors of 4-digit codes
#' @return tibble ID, tr_present, tr_hl_dx, tr_nhl_dx (logical; never NA here: all IDs are in the TR)
tr_flags_from_codes <- function(long, hl_codes, nhl_codes) {
  stopifnot(is.data.frame(long), all(c("ID", "raw_code") %in% names(long)))
  nm <- normalize_tr_histology_code(long$raw_code)
  d <- dplyr::tibble(ID = as.character(long$ID), hist4 = nm$hist4)
  d |>
    dplyr::group_by(ID) |>
    dplyr::summarise(tr_present = TRUE,
                     tr_hl_dx  = any(hist4 %in% hl_codes,  na.rm = TRUE),
                     tr_nhl_dx = any(hist4 %in% nhl_codes, na.rm = TRUE),
                     .groups = "drop")
}

#' Prepare the sitetype lookup (ICD-O-3 site/type table, sitetype.icdo3.d20220429.xlsx).
#' File format (217 probe + 2026-12-09 HiPerGator run): `Histology` holds a THREE-digit group code
#' (e.g. 965) with `Histology.Description` the group label; the full code is in `Histology/Behavior`
#' as text ("9650/3") with `Histology/Behavior.Description`; rows repeat per Site.recode.
#' The key is built from `Histology/Behavior` with the slash removed (five-digit "96503",
#' four-digit "9650"). The three-digit group description is kept as a fallback.
#' @param df sitetype sheet as read by openxlsx::read.xlsx
#' @param cols named list: grp3 (Histology), desc3 (Histology.Description), key5 (Histology/Behavior),
#'   desc5 (Histology/Behavior.Description); optional site (Site.recode), site_desc (Site.Description)
#' @return list(l5, l4, l3, sites):
#'   l5 hist4/behavior/desc5 (one row per five-digit key); l4 hist4/desc4 (one row per four-digit
#'   code: description of the lowest-behavior-digit key, behavior 3 preferred); l3 grp3/desc3;
#'   sites hist4/behavior/site_recode/site_desc (distinct; empty if the site columns are not given)
prep_sitetype_lookup <- function(df, cols) {
  need <- unlist(cols[c("grp3", "desc3", "key5", "desc5")])
  miss <- setdiff(need, names(df))
  if (length(miss)) stop("prep_sitetype_lookup: sitetype lacks columns: ", paste(miss, collapse = ", "),
                         ". Available: ", paste(names(df), collapse = ", "))
  k5 <- normalize_tr_histology_code(df[[cols$key5]])
  d5 <- trimws(as.character(df[[cols$desc5]]))
  g3 <- sub("\\.0+$", "", trimws(as.character(df[[cols$grp3]])))
  d3 <- trimws(as.character(df[[cols$desc3]]))
  l5 <- dplyr::tibble(hist4 = k5$hist4, behavior = k5$behavior, desc5 = d5) |>
    dplyr::filter(!is.na(hist4), !is.na(behavior), !is.na(desc5), nzchar(desc5)) |>
    dplyr::distinct(hist4, behavior, .keep_all = TRUE)
  l4 <- l5 |>
    dplyr::mutate(pref = ifelse(behavior == "3", "0", behavior)) |>
    dplyr::arrange(hist4, pref) |>
    dplyr::distinct(hist4, .keep_all = TRUE) |>
    dplyr::transmute(hist4, desc4 = desc5)
  l3 <- dplyr::tibble(grp3 = g3, desc3 = d3) |>
    dplyr::filter(grepl("^[0-9]{3}$", grp3), !is.na(desc3), nzchar(desc3)) |>
    dplyr::distinct(grp3, .keep_all = TRUE)
  sites <- if (!is.null(cols$site) && !is.null(cols$site_desc) && all(c(cols$site, cols$site_desc) %in% names(df))) {
    dplyr::tibble(hist4 = k5$hist4, behavior = k5$behavior,
                  site_recode = trimws(as.character(df[[cols$site]])),
                  site_desc = trimws(as.character(df[[cols$site_desc]]))) |>
      dplyr::filter(!is.na(hist4), !is.na(behavior)) |> dplyr::distinct()
  } else dplyr::tibble(hist4 = character(), behavior = character(), site_recode = character(), site_desc = character())
  list(l5 = l5, l4 = l4, l3 = l3, sites = sites)
}

#' Describe codes with the sitetype lookup. Primary label: the five-digit description when the
#' behavior digit is present and listed, else the four-digit description (Histology/Behavior
#' description of the lowest listed behavior), else the three-digit group description (fallback).
#' @return tibble: raw_code, hist4, behavior, code_shape, sitetype_desc4, sitetype_desc5,
#'   sitetype_desc3, sitetype_match ("5digit" | "4digit" | "group3" | "none")
describe_with_sitetype <- function(code, lookup) {
  nm <- normalize_tr_histology_code(code)
  d4 <- lookup$l4$desc4[match(nm$hist4, lookup$l4$hist4)]
  k  <- paste0(nm$hist4, nm$behavior)
  d5 <- lookup$l5$desc5[match(k, paste0(lookup$l5$hist4, lookup$l5$behavior))]
  d5[is.na(nm$behavior)] <- NA_character_
  d3 <- lookup$l3$desc3[match(substr(nm$hist4, 1L, 3L), lookup$l3$grp3)]
  dplyr::mutate(nm, sitetype_desc4 = d4, sitetype_desc5 = d5, sitetype_desc3 = d3,
                sitetype_match = ifelse(!is.na(d5), "5digit", ifelse(!is.na(d4), "4digit",
                                 ifelse(!is.na(d3), "group3", "none"))))
}

#' Stop when sitetype matches fewer than `min_frac` of the registry codes (guards against a
#' key/format mismatch that would silently describe nothing, as on 2026-12-09).
#' @param hist4 distinct four-digit registry codes
#' @return list(n_codes, n_matched, frac), invisibly; stops if frac < min_frac
assert_sitetype_coverage <- function(hist4, lookup, min_frac = 0.5) {
  h <- unique(stats::na.omit(hist4))
  n <- length(h)
  m <- sum(h %in% lookup$l4$hist4)
  frac <- if (n) m / n else 0
  if (n == 0L || frac < min_frac)
    stop("[R217] sitetype matches ", m, " of ", n, " registry codes (< ", min_frac * 100,
         "%). Check the sitetype key format (Histology/Behavior, slash removed).")
  invisible(list(n_codes = n, n_matched = m, frac = frac))
}

#' Complementary disclosure for a before/after count pair. Where after - before is 1..max_diff in
#' absolute value, the exact change would be derivable, so the "after" display is replaced by a
#' note. Because the cells of a column sum to a fixed total, if exactly one cell is masked the
#' unmasked cell with the smallest count is masked as well. Unchanged cells (difference 0) and
#' changes of 11 or more are shown as counts (am_fmt_n applies the 1-10 rule).
#' @return character vector, the display for `after`
disclose_after_counts <- function(before, after, max_diff = 10L,
                                  label = "suppressed (change <11)") {
  stopifnot(length(before) == length(after))
  d <- abs(after - before)
  mask <- !is.na(d) & d >= 1 & d <= max_diff
  if (sum(mask) == 1L) {
    cand <- which(!mask)
    if (length(cand)) mask[cand[which.min(after[cand])]] <- TRUE
  }
  out <- am_fmt_n(after)
  out[mask] <- label
  out
}

#' Every 4-digit code in the Hodgkin block 9650-9667: in sitetype?, description, category,
#' patients seen. Codes absent from all registry rows get n_patients = 0.
#' @param lookup prep_sitetype_lookup() result (in_sitetype = four-digit key listed in Histology/Behavior)
#' @param ref reference table (hist4, category_col)
#' @param patients data frame hist4, n_patients (distinct IDs per 4-digit code)
hodgkin_range_table <- function(lookup, ref, patients, category_col = "category_new") {
  codes <- sprintf("%04d", TR_HODGKIN_RANGE[1]:TR_HODGKIN_RANGE[2])
  dplyr::tibble(hist4 = codes) |>
    dplyr::mutate(
      in_sitetype     = hist4 %in% lookup$l4$hist4,
      sitetype_desc4  = lookup$l4$desc4[match(hist4, lookup$l4$hist4)],
      category_in_ref = dplyr::coalesce(ref[[category_col]][match(hist4, ref$hist4)], "other"),
      n_patients      = dplyr::coalesce(patients$n_patients[match(hist4, patients$hist4)], 0L))
}

#' Proposed HL additions: range codes present in sitetype whose description says Hodgkin
#' (and not "non-Hodgkin") but which the reference does not list as HL. A proposal only:
#' it is reported as a count, never applied to the reference automatically.
propose_hodgkin_range_additions <- function(range_tbl) {
  txt <- tolower(dplyr::coalesce(range_tbl$sitetype_desc4, ""))
  hodg <- grepl("hodgkin", txt) & !grepl("non-hodgkin|non hodgkin", txt)
  range_tbl$hist4[range_tbl$in_sitetype & hodg & range_tbl$category_in_ref != "HL"]
}

#' Frequency of mapped diagnoses for a set of codes: one row per sitetype description,
#' patient counts suppressed (1-10 -> "<11"), raw counts kept in n_patients_raw for sorting.
#' @param df data frame ID, raw_code (all rows for the patients of interest)
#' @param lookup prep_sitetype_lookup() result
#' @return tibble: mapped_diagnosis, match_level, n_rows, n_patients, n_patients_raw
mapped_diagnosis_frequency <- function(df, lookup) {
  d <- describe_with_sitetype(df$raw_code, lookup)
  d$ID <- as.character(df$ID)
  d$mapped_diagnosis <- dplyr::case_when(
    d$code_shape == "blank"   ~ "(blank code)",
    d$code_shape == "invalid" ~ "(unrecognised code format)",
    !is.na(d$sitetype_desc5)  ~ d$sitetype_desc5,
    !is.na(d$sitetype_desc4)  ~ d$sitetype_desc4,
    !is.na(d$sitetype_desc3)  ~ paste0(d$sitetype_desc3, " [group]"),
    TRUE                      ~ "(not in sitetype)")
  d |>
    dplyr::group_by(mapped_diagnosis) |>
    dplyr::summarise(n_rows = dplyr::n(), n_patients_raw = dplyr::n_distinct(ID), .groups = "drop") |>
    dplyr::arrange(dplyr::desc(n_patients_raw), mapped_diagnosis) |>
    dplyr::mutate(n_rows_raw = n_rows,
                  n_rows = am_fmt_n(n_rows_raw),
                  n_patients = am_fmt_n(n_patients_raw)) |>
    dplyr::select(mapped_diagnosis, n_rows, n_patients, n_patients_raw, n_rows_raw)
}
