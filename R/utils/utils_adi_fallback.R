# ==============================================================================
# utils_adi_fallback.R -- pure helpers for R/223 (ADI 5-digit fallback comparison, decision D10)
# ==============================================================================
# Auto-sourced by R/00_config.R. No I/O, no globals edited. Display values use supp_cell()
# (utils_complementary_suppression.R): counts of 1-10 print "<11".
# ==============================================================================

ADI_TIER4 <- "zip5_representative"   # .classify_zip9_source tier 4 (utils_address.R:321-387)
ADI_WEIGHTED_EXPECTED_COLS <- c("zip5", "state", "n_bg", "n_bg_usable", "n_zip9", "w_total", "w_usable", "coverage",
                                "adi_nat_wmean", "adi_nat_wmedian", "pop_share_d8_10", "adi_st_wmean", "method", "low_coverage")
ADI_STATS <- c(wmean = "adi_nat_wmean", wmedian = "adi_nat_wmedian")

#' ZIP5 as a 5-character string: digits only, left-padded with zeros; anything else NA.
adi_pad_zip5 <- function(x) {
  x <- gsub("[^0-9]", "", as.character(x))
  x[!nzchar(x) | nchar(x) > 5L] <- NA_character_
  ifelse(is.na(x), NA_character_, formatC(as.integer(x), width = 5L, flag = "0"))
}

#' Resolve the encounter-file column names at run time from candidates; stop listing what is available.
#' @return named list: id, enc, tier, zip5, adi, med
adi_resolve_cols <- function(nms) {
  cand <- list(id   = c("ID", "PATID"),
               enc  = c("ENCOUNTERID"),
               tier = c("zip9_source"),
               zip5 = c("ZIP5", "zip5"),
               adi  = c("adi_natrank", "ADI_NATRANK"),
               med  = c("adi_natrank_zip5_median"))
  hit <- lapply(cand, function(cn) { h <- intersect(cn, nms); if (length(h)) h[1L] else NA_character_ })
  miss <- names(hit)[is.na(unlist(hit))]
  if (length(miss))
    stop("[R223] cannot resolve encounter-file column(s) for: ", paste(miss, collapse = ", "),
         " (candidates tried: ", paste(unlist(cand[miss]), collapse = ", "), "). Available names: ",
         paste(nms, collapse = ", "), ". Do not guess: run probe_inputs() on the encounter_ses_index file.", call. = FALSE)
  hit
}

#' Stop with the columns found if the weighted file lacks an expected column.
adi_check_weighted_cols <- function(df, file_label = "zip5_weighted_adi_all_methods.csv") {
  miss <- setdiff(ADI_WEIGHTED_EXPECTED_COLS, names(df))
  if (length(miss))
    stop("[R223] ", file_label, " lacks expected column(s): ", paste(miss, collapse = ", "),
         ". Columns found: ", paste(names(df), collapse = ", "), call. = FALSE)
  invisible(TRUE)
}

#' Clean the all-methods table: padded ZIP5, numeric values, logical low_coverage; one row per zip5 x method
#' (stops on duplicates).
adi_clean_weighted <- function(df) {
  adi_check_weighted_cols(df)
  df$zip5 <- adi_pad_zip5(df$zip5)
  df$method <- as.character(df$method)
  for (cn in c(unname(ADI_STATS), "coverage")) df[[cn]] <- suppressWarnings(as.numeric(df[[cn]]))
  lc <- df$low_coverage
  df$low_coverage <- if (is.logical(lc)) lc else toupper(as.character(lc)) %in% c("TRUE", "T", "1", "YES")
  df <- df[!is.na(df$zip5), , drop = FALSE]
  if (anyDuplicated(df[, c("zip5", "method")]))
    stop("[R223] weighted file has more than one row for some zip5 x method; cannot join one value per ZIP5.", call. = FALSE)
  df
}

#' Current ADI per encounter: ZIP5 median for tier 4, the ZIP9-level rank otherwise.
adi_current_value <- function(tier, adi, med) ifelse(tier == ADI_TIER4 & !is.na(tier), med, adi)

#' Alternative ADI per encounter: only tier-4 encounters whose ZIP5 is in the weighted table (one method) with a
#' non-missing value are replaced; all other encounters keep their current value.
#' @param wtab data.frame for one method: zip5, <stat column>, low_coverage
adi_alt_value <- function(zip5, tier, current, wtab, stat_col) {
  idx <- match(zip5, wtab$zip5)
  w <- wtab[[stat_col]][idx]
  replace <- tier == ADI_TIER4 & !is.na(tier) & !is.na(w)
  list(value = ifelse(replace, w, current), replaced = replace)
}

#' Weighted quantile (type: first value whose cumulative weight reaches p).
adi_wquantile <- function(x, w, p) {
  ok <- !is.na(x) & !is.na(w) & w > 0
  x <- x[ok]; w <- w[ok]
  if (!length(x)) return(rep(NA_real_, length(p)))
  o <- order(x); x <- x[o]; cw <- cumsum(w[o]) / sum(w)
  vapply(p, function(pp) x[which(cw >= pp - 1e-12)[1L]], numeric(1L))
}

#' Distribution of differences (alternative minus current). One row: n shown as supp_cell, summaries
#' rounded; shares only when n >= 11. Optional weights.
adi_diff_summary <- function(d, w = NULL) {
  if (is.null(w)) w <- rep(1, length(d))
  ok <- !is.na(d) & !is.na(w)
  d <- d[ok]; w <- w[ok]
  n <- length(d)
  empty <- n < 11L
  q <- adi_wquantile(d, w, c(0.05, 0.25, 0.5, 0.75, 0.95))
  mn <- if (n) sum(d * w) / sum(w) else NA_real_
  sh <- function(th) if (empty) NA_real_ else sum(w[abs(d) >= th]) / sum(w)
  r <- function(x) if (empty) NA_real_ else round(x, 2)
  data.frame(n = supp_cell(n), mean_diff = r(mn), p5 = r(q[1]), p25 = r(q[2]), median_diff = r(q[3]),
             p75 = r(q[4]), p95 = r(q[5]),
             share_abs_diff_5_or_more = r(sh(5)), share_abs_diff_10_or_more = r(sh(10)),
             stringsAsFactors = FALSE)
}

#' Pearson and Spearman correlation of two vectors (complete pairs). NA below 11 pairs or zero variance.
adi_cor <- function(x, y) {
  ok <- !is.na(x) & !is.na(y)
  x <- x[ok]; y <- y[ok]
  f <- function(m) if (length(x) < 11L || stats::sd(x) == 0 || stats::sd(y) == 0) NA_real_
                   else round(suppressWarnings(stats::cor(x, y, method = m)), 4)
  c(pearson = f("pearson"), spearman = f("spearman"))
}

#' Per-patient mean of an encounter-level value (NA-ignoring; NaN -> NA). Returns data.frame id, value.
adi_patient_mean <- function(id, value) {
  ok <- !is.na(id) & !is.na(value)
  if (!any(ok)) return(data.frame(id = character(0), value = numeric(0), stringsAsFactors = FALSE))
  m <- tapply(value[ok], id[ok], mean)
  data.frame(id = names(m), value = as.numeric(m), stringsAsFactors = FALSE)
}

#' Mean, SD and quartiles of a vector (patients); only when 11 or more values.
adi_dist_summary <- function(v) {
  v <- v[!is.na(v)]
  if (length(v) < 11L) return(data.frame(n = supp_cell(length(v)), mean = NA_real_, sd = NA_real_, p25 = NA_real_,
                                          median = NA_real_, p75 = NA_real_))
  q <- unname(stats::quantile(v, c(0.25, 0.5, 0.75)))
  data.frame(n = supp_cell(length(v)), mean = round(mean(v), 2), sd = round(stats::sd(v), 2),
             p25 = round(q[1], 2), median = round(q[2], 2), p75 = round(q[3], 2))
}

#' Illustrative from-to table: cut points (k groups) come from the current distribution; the alternative is cut
#' with the same points. Complementary suppression on cells; totals print.
adi_from_to <- function(cur, alt, k) {
  ok <- !is.na(cur) & !is.na(alt)
  cur <- cur[ok]; alt <- alt[ok]
  br <- unique(unname(stats::quantile(cur, seq(0, 1, length.out = k + 1L))))
  if (length(br) < 3L) return(NULL)
  lv <- paste0("G", seq_len(length(br) - 1L))
  cutf <- function(v) factor(lv[pmin(pmax(findInterval(v, br, rightmost.closed = TRUE), 1L), length(lv))], levels = lv)
  tb <- unclass(table(from_current = cutf(cur), to_alternative = cutf(alt)))
  m <- tb; storage.mode(m) <- "double"
  cells <- suppress_table_complementary(m)
  df <- data.frame(from_current = lv, cells, check.names = FALSE, stringsAsFactors = FALSE)
  colnames(df) <- c("from_current", lv)
  df$row_total <- supp_cell(rowSums(m))
  df <- rbind(df, stats::setNames(as.list(c("column_total", supp_cell(colSums(m)), supp_cell(sum(m)))), names(df)))
  attr(df, "cut_points") <- round(br, 2)
  df
}
