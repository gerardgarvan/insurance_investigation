# ==============================================================================
# utils_adi_weighted.R -- population-weighted ZIP5 ADI (Phase 219.4, decision D10 = A)
# ==============================================================================
# Auto-sourced by R/00_config.R. No globals edited, no I/O except through the DuckDB connection handed in.
# Two parts:
#   1. Builder helpers used by R/118_1_build_zip5_adi_weighted.R: column resolution, NHGIS GEOID construction,
#      and adi_build_zip5_weighted() (all heavy work in DuckDB SQL).
#   2. Consumer helper used by R/116_encounter_ses_index.R: adi_zip5_fallback_lookup() -- the ONE place that turns
#      (median file, weighted file, method, low-coverage rule) into the tier-4 ADI value and its provenance.
# Weighted mean of percentile ranks is a summary value, not itself a percentile.
# ==============================================================================

ADI_WEIGHT_METHODS <- c("pop_whole", "addresses", "pop_apport")

# config method name -> (weight_method label in the reference file, value column)
ADI_METHOD_SPEC <- list(
  pop_whole_wmean  = c("pop_whole",  "adi_natrank_wmean"),
  pop_apport_wmean = c("pop_apport", "adi_natrank_wmean"),
  addresses_wmean  = c("addresses",  "adi_natrank_wmean")
)

# Provenance labels written to adi_zip5_source (tier-4 encounters only)
ADI_SRC_WEIGHTED    <- "zip5_weighted"
ADI_SRC_MED_LOWCOV  <- "zip5_median_lowcov"
ADI_SRC_MED_NOWT    <- "zip5_median_no_weighted"
ADI_SRC_NA_LOWCOV   <- "zip5_na_lowcov"
ADI_SRC_NA_NOWT     <- "zip5_na_no_weighted"
ADI_SRC_MED_CONFIG  <- "zip5_median_configured"   # method = "median": the Phase 148 behaviour

#' SQL literal escape.
adi_sql_str <- function(x) gsub("'", "''", x, fixed = TRUE)

#' Resolve a set of required columns from candidate lists (case-insensitive); env-style overrides win.
#' Stops listing the available names when a column is missing or ambiguous. Never guesses.
#' @param cand named list: role -> candidate names; @param overrides named character: role -> forced name
adi_resolve_cols_ci <- function(nms, cand, overrides = character(), label = "input") {
  out <- list()
  for (role in names(cand)) {
    ov <- overrides[role]
    if (!is.na(ov) && nzchar(ov)) {
      if (!ov %in% nms) stop("[R/118.1] ", label, ": override for ", role, " = '", ov, "' is not a column. Available: ",
                             paste(nms, collapse = ", "), call. = FALSE)
      out[[role]] <- ov; next
    }
    hit <- nms[tolower(nms) %in% tolower(cand[[role]])]
    if (length(hit) != 1L)
      stop("[R/118.1] ", label, ": cannot resolve a unique column for ", role, " (candidates: ",
           paste(cand[[role]], collapse = ", "), "; matched: ", if (length(hit)) paste(hit, collapse = ", ") else "none",
           "). Available: ", paste(nms, collapse = ", "), ". Set the override env var.", call. = FALSE)
    out[[role]] <- hit
  }
  out
}

#' Columns of the ADI ZIP+4 parquet. Candidate names are plausible spellings only; the script stops if unresolved.
adi_resolve_parquet_cols <- function(nms, overrides = character()) {
  adi_resolve_cols_ci(nms, list(
    zip9    = c("zip9", "zip_9", "zipplus4", "zip_plus4", "zip4", "zip"),
    geoid   = c("bg_geoid", "geoid", "geoid20", "geoid_bg", "blockgroup", "block_group", "bg"),
    natrank = c("adi_natrank", "adi_nat", "adi_national", "adi_nat_rank", "natrank", "adi_natl")
  ), overrides, "ADI parquet")
}

#' Population column of the NHGIS block-group CSV: every column that is not an NHGIS geography / identifier column.
#' Stops listing the candidates if there is not exactly one (env R2194_NHGIS_POP_COL overrides).
adi_resolve_nhgis_pop_col <- function(nms, override = "") {
  if (nzchar(override)) {
    if (!override %in% nms) stop("[R/118.1] R2194_NHGIS_POP_COL = '", override, "' is not a column. Available: ",
                                 paste(nms, collapse = ", "), call. = FALSE)
    return(override)
  }
  id_cols <- c("GISJOIN", "YEAR", "REGIONA", "DIVISIONA", "STATE", "STATEA", "COUNTY", "COUNTYA", "COUSUBA", "PLACEA",
               "TRACTA", "BLKGRPA", "CONCITA", "AIANHHA", "RES_ONLYA", "TRUSTA", "AITSCEA", "ANRCA", "CBSAA", "CSAA",
               "METDIVA", "NECTAA", "CNECTAA", "NECTADIVA", "UAA", "CDCURRA", "SLDUA", "SLDLA", "ZCTA5A", "SUBMCDA",
               "SDELMA", "SDSECA", "SDUNIA", "PUMAA", "BTTRA", "BTBGA", "NAME_E", "NAME_M", "GEOID", "GEO_ID")
  cand <- nms[!toupper(nms) %in% id_cols & !grepl("_M$", nms)]
  # NHGIS 2020 P1 race table: U7B001 is total population (U7B002 + U7B009 = not Hispanic + Hispanic)
  if (length(cand) != 1L && "U7B001" %in% nms && sum(grepl("^U7B[0-9]{3}$", nms)) > 1L) return("U7B001")
  if (length(cand) != 1L)
    stop("[R/118.1] NHGIS block-group file: expected exactly one population column, found ", length(cand),
         if (length(cand)) paste0(" (", paste(cand, collapse = ", "), ")") else "",
         ". Set R2194_NHGIS_POP_COL. All columns: ", paste(nms, collapse = ", "), call. = FALSE)
  cand
}

#' 12-digit block-group GEOID from NHGIS parts: STATEA (2) + COUNTYA (3) + TRACTA (6) + BLKGRPA (1).
#' @return data.frame(geoid, pop); rows with unusable parts or non-numeric population are dropped; stops on duplicate GEOIDs
adi_nhgis_geoid_pop <- function(df, pop_col) {
  need <- c("STATEA", "COUNTYA", "TRACTA", "BLKGRPA", pop_col)
  miss <- setdiff(need, names(df))
  if (length(miss))
    stop("[R/118.1] NHGIS block-group file lacks column(s): ", paste(miss, collapse = ", "),
         ". Columns found: ", paste(names(df), collapse = ", "), call. = FALSE)
  pad <- function(x, w) {
    x <- gsub("[^0-9]", "", as.character(x))
    ifelse(nzchar(x) & nchar(x) <= w, paste0(strrep("0", pmax(0L, w - nchar(x))), x), NA_character_)
  }
  geoid <- paste0(pad(df$STATEA, 2L), pad(df$COUNTYA, 3L), pad(df$TRACTA, 6L), pad(df$BLKGRPA, 1L))
  geoid[!grepl("^[0-9]{12}$", geoid)] <- NA_character_
  pop <- suppressWarnings(as.numeric(gsub(",", "", as.character(df[[pop_col]]))))
  out <- data.frame(geoid = geoid, pop = pop, stringsAsFactors = FALSE)
  out <- out[!is.na(out$geoid) & !is.na(out$pop) & out$pop >= 0, , drop = FALSE]
  if (anyDuplicated(out$geoid))
    stop("[R/118.1] NHGIS block-group file has more than one row for some 12-digit GEOID.", call. = FALSE)
  out
}

# digits-only expression of a column, zero-padded to `width`; NULL unless exactly `width` digits remain
.adi_digits_sql <- function(col, width, is_char) {
  q <- paste0('"', gsub('"', '""', col), '"')
  d <- sprintf("regexp_replace(CAST(%s AS VARCHAR), '[^0-9]', '', 'g')", q)
  if (is_char) sprintf("CASE WHEN regexp_matches(%s, '^[0-9]{%d}$') THEN %s END", d, width, d)
  else sprintf("CASE WHEN length(%s) BETWEEN 1 AND %d THEN lpad(%s, %d, '0') END", d, width, d, width)
}

#' Build the national ZIP5 weighted-ADI table in DuckDB.
#' @param con open DBI/duckdb connection (caller opens and closes it)
#' @param from_sql  table name or read_parquet('...') expression holding ZIP+4 records
#' @param cols      list(zip9, geoid, natrank) column names in from_sql
#' @param bgpop     data.frame(geoid, pop) from adi_nhgis_geoid_pop()
#' @param floor     coverage floor for low_coverage
#' @return data.frame, one row per ZIP5 x weight_method (pop_whole, addresses, pop_apport):
#'   ZIP5, weight_method, n_bg, n_bg_usable, n_zip9, w_total, w_usable, coverage, adi_natrank_wmean,
#'   adi_natrank_wmedian, low_coverage
adi_build_zip5_weighted <- function(con, from_sql, cols, bgpop, floor = 0.80) {
  desc <- DBI::dbGetQuery(con, sprintf("DESCRIBE SELECT * FROM %s", from_sql))
  is_char <- function(cn) {
    ty <- desc$column_type[match(cn, desc$column_name)]
    if (is.na(ty)) stop("[R/118.1] column not in source: ", cn, call. = FALSE)
    grepl("VARCHAR|CHAR|TEXT|STRING", toupper(ty))
  }
  rk <- sprintf("TRY_CAST(trim(CAST(\"%s\" AS VARCHAR)) AS DOUBLE)", cols$natrank)
  DBI::dbExecute(con, sprintf("
    CREATE OR REPLACE TEMP TABLE adi_rec AS
    SELECT substr(z, 1, 5) AS zip5, g AS geoid, r AS rank_num
    FROM (SELECT %s AS z, %s AS g, CASE WHEN %s BETWEEN 1 AND 100 THEN %s END AS r FROM %s)
    WHERE z IS NOT NULL",
    .adi_digits_sql(cols$zip9, 9L, is_char(cols$zip9)), .adi_digits_sql(cols$geoid, 12L, is_char(cols$geoid)),
    rk, rk, from_sql))
  # one row per ZIP5 x block group; a block group's rank is constant, so max() keeps the numeric rank where codes are mixed in
  DBI::dbExecute(con, "
    CREATE OR REPLACE TEMP TABLE adi_cells AS
    SELECT zip5, geoid, max(rank_num) AS rank_num, count(*) AS n_rec FROM adi_rec GROUP BY zip5, geoid")
  DBI::dbExecute(con, "CREATE OR REPLACE TEMP TABLE adi_bgtot AS
    SELECT geoid, sum(n_rec) AS n_bg_rec FROM adi_cells WHERE geoid IS NOT NULL GROUP BY geoid")
  DBI::dbWriteTable(con, "adi_bgpop", bgpop, temporary = TRUE, overwrite = TRUE)
  DBI::dbExecute(con, "
    CREATE OR REPLACE TEMP TABLE adi_wl AS
    SELECT c.zip5, 'pop_whole' AS weight_method, c.geoid, c.rank_num, CAST(p.pop AS DOUBLE) AS w
      FROM adi_cells c JOIN adi_bgpop p ON c.geoid = p.geoid
    UNION ALL
    SELECT zip5, 'addresses', geoid, rank_num, CAST(n_rec AS DOUBLE) FROM adi_cells
    UNION ALL
    SELECT c.zip5, 'pop_apport', c.geoid, c.rank_num, CAST(p.pop AS DOUBLE) * c.n_rec / t.n_bg_rec
      FROM adi_cells c JOIN adi_bgpop p ON c.geoid = p.geoid JOIN adi_bgtot t ON c.geoid = t.geoid
      WHERE t.n_bg_rec > 0")
  res <- DBI::dbGetQuery(con, "
    WITH zips AS (
      SELECT zip5, count(DISTINCT geoid) AS n_bg,
             count(DISTINCT CASE WHEN rank_num IS NOT NULL THEN geoid END) AS n_bg_usable,
             sum(n_rec) AS n_zip9
      FROM adi_cells GROUP BY zip5),
    meths AS (SELECT * FROM (VALUES ('pop_whole'), ('addresses'), ('pop_apport')) AS m(weight_method)),
    agg AS (
      SELECT zip5, weight_method, sum(w) AS w_total,
             sum(CASE WHEN rank_num IS NOT NULL THEN w ELSE 0 END) AS w_usable,
             sum(CASE WHEN rank_num IS NOT NULL THEN w * rank_num END) AS wsum
      FROM adi_wl GROUP BY zip5, weight_method),
    ranked AS (
      SELECT zip5, weight_method, rank_num,
             sum(wr) OVER (PARTITION BY zip5, weight_method ORDER BY rank_num)
               / sum(wr) OVER (PARTITION BY zip5, weight_method) AS cw
      FROM (SELECT zip5, weight_method, rank_num, sum(w) AS wr FROM adi_wl
            WHERE rank_num IS NOT NULL AND w > 0 GROUP BY zip5, weight_method, rank_num)),
    med AS (SELECT zip5, weight_method, min(rank_num) AS wmedian FROM ranked WHERE cw >= 0.5 - 1e-9
            GROUP BY zip5, weight_method)
    SELECT z.zip5 AS ZIP5, m.weight_method, z.n_bg, z.n_bg_usable, z.n_zip9,
           coalesce(a.w_total, 0) AS w_total, coalesce(a.w_usable, 0) AS w_usable,
           CASE WHEN a.w_total > 0 THEN a.w_usable / a.w_total END AS coverage,
           CASE WHEN a.w_usable > 0 THEN a.wsum / a.w_usable END AS adi_natrank_wmean,
           d.wmedian AS adi_natrank_wmedian
    FROM zips z CROSS JOIN meths m
    LEFT JOIN agg a ON a.zip5 = z.zip5 AND a.weight_method = m.weight_method
    LEFT JOIN med d ON d.zip5 = z.zip5 AND d.weight_method = m.weight_method
    ORDER BY z.zip5, m.weight_method")
  res$low_coverage <- is.na(res$coverage) | res$coverage < floor
  res
}

#' Tier-4 ZIP5 ADI value and provenance (the single place that applies the method and the low-coverage rule).
#' @param med_df    data.frame(ZIP5, adi_natrank_median) from zip5_adi_summary.csv
#' @param wtd_df    data.frame(ZIP5, weight_method, adi_natrank_wmean, adi_natrank_wmedian, low_coverage) or NULL
#' @param method    "median" or a name in ADI_METHOD_SPEC; @param lowcov_rule "median" or "na"
#' @return data.frame, one row per ZIP5 of med_df:
#'   ZIP5, adi_natrank_zip5_median (the unweighted median, unchanged), adi_natrank_zip5 (value for the configured method),
#'   adi_zip5_source (provenance label)
adi_zip5_fallback_lookup <- function(med_df, wtd_df, method = "pop_whole_wmean", lowcov_rule = "median") {
  stopifnot(method %in% c("median", names(ADI_METHOD_SPEC)), lowcov_rule %in% c("median", "na"),
            !anyDuplicated(med_df$ZIP5))
  out <- data.frame(ZIP5 = med_df$ZIP5, adi_natrank_zip5_median = med_df$adi_natrank_median, stringsAsFactors = FALSE)
  if (method == "median") {
    out$adi_natrank_zip5 <- out$adi_natrank_zip5_median
    out$adi_zip5_source  <- ADI_SRC_MED_CONFIG
    return(out)
  }
  spec <- ADI_METHOD_SPEC[[method]]
  w <- if (is.null(wtd_df)) NULL else wtd_df[wtd_df$weight_method == spec[1], , drop = FALSE]
  if (!is.null(w) && anyDuplicated(w$ZIP5)) stop("weighted file has more than one row for some ZIP5 x weight_method", call. = FALSE)
  idx <- if (is.null(w)) rep(NA_integer_, nrow(out)) else match(out$ZIP5, w$ZIP5)
  wv  <- if (is.null(w)) rep(NA_real_, nrow(out)) else suppressWarnings(as.numeric(w[[spec[2]]][idx]))
  lc  <- if (is.null(w)) rep(NA, nrow(out)) else as.logical(w$low_coverage[idx])
  have <- !is.na(wv)
  usable <- have & !is.na(lc) & !lc
  med <- lowcov_rule == "median"
  out$adi_natrank_zip5 <- ifelse(usable, wv, if (med) out$adi_natrank_zip5_median else NA_real_)
  out$adi_zip5_source <- ifelse(usable, ADI_SRC_WEIGHTED,
                          ifelse(have, if (med) ADI_SRC_MED_LOWCOV else ADI_SRC_NA_LOWCOV,
                                       if (med) ADI_SRC_MED_NOWT   else ADI_SRC_NA_NOWT))
  out
}

#' Sanity check for the NHGIS U7B series: U7B001 should equal U7B002 + U7B009 on every row.
#' Skipped (returns NULL) when any of the three columns is absent or pop_col is not U7B001.
#' @return list(n, n_mismatch) invisibly; warns with counts when any row differs
adi_check_nhgis_u7b <- function(df, pop_col) {
  if (!identical(pop_col, "U7B001") || !all(c("U7B001", "U7B002", "U7B009") %in% names(df))) return(invisible(NULL))
  num <- function(x) suppressWarnings(as.numeric(gsub(",", "", as.character(x))))
  a <- num(df$U7B001); b <- num(df$U7B002) + num(df$U7B009)
  bad <- is.na(a) | is.na(b) | a != b
  res <- list(n = length(a), n_mismatch = sum(bad))
  if (res$n_mismatch > 0L)
    warning("[R/118.1] U7B001 differs from U7B002 + U7B009 on ", format(res$n_mismatch, big.mark = ","), " of ",
            format(res$n, big.mark = ","), " NHGIS rows", call. = FALSE)
  else message("[R/118.1] NHGIS check: U7B001 = U7B002 + U7B009 on all ", format(res$n, big.mark = ","), " rows")
  invisible(res)
}

#' Summary statistic over non-missing values; NA when fewer than 11 values remain (small-cell rule).
adi_stat_ok <- function(x, f, digits = 2) {
  x <- x[!is.na(x)]
  if (length(x) >= 11L) round(f(x), digits) else NA_real_
}

#' Tier-4 encounters with no value under either method (new and old both missing).
adi_n_no_value_either <- function(new, old) sum(is.na(new) & is.na(old))
