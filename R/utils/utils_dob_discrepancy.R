# ==============================================================================
# utils_dob_discrepancy.R -- Phase 218.1: DOB discrepancy and negative-age helpers
# ==============================================================================
# Pure functions (base R + dplyr-free): no file I/O, no DuckDB. Auto-sourced by R/00_config.R.
# Builds on utils_age_masking.R (age_dob_year, age_dob_to_date, age_tr_birth_year,
# age_tr_demo_dob_records, age_suppress_block, age_fmt_n) -- those must be sourced first.
#
# DOB sources (one entry = one distinct value of one source for one patient):
#   DEMOGRAPHIC      BIRTH_DATE (full date; 1900 = masked)
#   TUMOR_REGISTRY1  DATE_OF_BIRTH (full date; 1900 = masked)
#   TUMOR_REGISTRY2  BDATE, ALWAYS a birth year stored as a day count (Phase 218-03); year only
#   TUMOR_REGISTRY3  BDATE, "auto": stored year 1905 = day-count birth year (year only), anything
#                    else = a real date. ASSUMPTION, confirm from the first run (console prints the split).
# value_type: "full date" | "year only" | "masked". A masked value never takes part in a comparison.
# ==============================================================================

DOBD_SRC_DEM <- "DEMOGRAPHIC"
DOBD_SRC_TR1 <- "TUMOR_REGISTRY1"
DOBD_SRC_TR2 <- "TUMOR_REGISTRY2"
DOBD_SRC_TR3 <- "TUMOR_REGISTRY3"
DOBD_SOURCES <- c(DOBD_SRC_DEM, DOBD_SRC_TR1, DOBD_SRC_TR2, DOBD_SRC_TR3)
DOBD_TR_SOURCES <- DOBD_SOURCES[2:4]
DOBD_STORED_YEAR_DAYCOUNT <- 1905L   # year of a birth year that was read as a day count (Phase 218-03)
DOBD_BANDS <- c("0", "1", "2 to 5", "6 to 20", "more than 20")
DOBD_DX_KINDS <- c("TR HL record", "TR earliest any record", "First HL diagnosis code", "Confirmed HL date")
DOBD_REG_AGE_KIND <- "Registry-recorded age < 0"

#' One entry per distinct (ID, source, value). Columns: ID, dob_source, value_type, dob_date (Date,
#' NA unless full date), dob_year (integer, NA when masked / unparseable), value_chr (display).
#' @param raw data.frame(ID, dob_source, value) with value as stored (Date, or character/numeric)
dobd_entries <- function(raw, tr3_mode = c("auto", "year", "date")) {
  tr3_mode <- match.arg(tr3_mode)
  stopifnot(is.data.frame(raw), all(c("ID", "dob_source", "value") %in% names(raw)))
  raw <- raw[!is.na(raw$ID) & !is.na(raw$value), , drop = FALSE]
  n <- nrow(raw)
  empty <- data.frame(ID = character(), dob_source = character(), value_type = character(),
                      dob_date = as.Date(character()), dob_year = integer(), value_chr = character(),
                      stringsAsFactors = FALSE)
  if (n == 0L) return(empty)
  v <- raw$value
  src <- as.character(raw$dob_source)
  stored_year <- if (inherits(v, "Date")) as.integer(format(v, "%Y")) else rep(NA_integer_, n)
  as_year_only <- src == DOBD_SRC_TR2 |
    (src == DOBD_SRC_TR3 & (tr3_mode == "year" | (tr3_mode == "auto" & stored_year %in% DOBD_STORED_YEAR_DAYCOUNT)))
  vt <- rep("full date", n); dd <- as.Date(rep(NA_character_, n)); yr <- rep(NA_integer_, n)
  if (any(!as_year_only)) {
    k <- !as_year_only
    masked <- age_dob_masked(v[k])
    dd_k <- age_dob_to_date(v[k]); yr_k <- age_dob_year(v[k])
    vt[k] <- ifelse(masked, "masked", ifelse(is.na(yr_k), "unparseable", "full date"))
    dd[k] <- dd_k; yr[k] <- ifelse(masked, NA_integer_, yr_k)
  }
  if (any(as_year_only)) {
    k <- as_year_only
    by <- age_tr_birth_year(v[k])
    vt[k] <- ifelse(by$birth_year_masked, "masked", ifelse(is.na(by$birth_year), "unparseable", "year only"))
    yr[k] <- by$birth_year
  }
  chr <- ifelse(vt == "full date", format(dd, "%Y-%m-%d"),
         ifelse(vt == "year only", as.character(yr),
         ifelse(vt == "masked", "1900 (masked)", "unparseable")))
  out <- data.frame(ID = as.character(raw$ID), dob_source = src, value_type = vt, dob_date = dd,
                    dob_year = yr, value_chr = chr, stringsAsFactors = FALSE)
  out <- out[vt != "unparseable", , drop = FALSE]
  out <- out[!duplicated(out[c("ID", "dob_source", "value_chr")]), , drop = FALSE]
  # DEMOGRAPHIC: first row per ID only (same rule as Phase 218)
  dem <- out$dob_source == DOBD_SRC_DEM
  out <- out[!(dem & duplicated(out[c("ID", "dob_source")])), , drop = FALSE]
  rownames(out) <- NULL
  out
}

#' Pair group label: "DEMOGRAPHIC vs TUMOR_REGISTRYn" or "TR vs TR" (includes two values in one table).
dobd_pair_group <- function(a, b) {
  both_tr <- a %in% DOBD_TR_SOURCES & b %in% DOBD_TR_SOURCES
  other <- ifelse(a == DOBD_SRC_DEM, b, a)
  ifelse(both_tr, "TR vs TR", paste(DOBD_SRC_DEM, "vs", other))
}

#' All pairs of unmasked entries of one patient (different source, or different value in one TR table).
#' @return data.frame(ID, src_a, val_a, type_a, src_b, val_b, type_b, pair_group, full_diff, year_diff,
#'   earlier_source). full_diff TRUE only when both are full dates and differ. year_diff = abs year gap.
dobd_pairs <- function(entries) {
  e <- entries[entries$value_type %in% c("full date", "year only") & !is.na(entries$dob_year), , drop = FALSE]
  cols <- c("ID", "src_a", "val_a", "type_a", "src_b", "val_b", "type_b", "pair_group", "full_diff",
            "year_diff", "earlier_source")
  empty <- data.frame(ID = character(), src_a = character(), val_a = character(), type_a = character(),
                      src_b = character(), val_b = character(), type_b = character(), pair_group = character(),
                      full_diff = logical(), year_diff = integer(), earlier_source = character(),
                      stringsAsFactors = FALSE)
  if (nrow(e) < 2L) return(empty)
  e$eid <- seq_len(nrow(e))
  m <- merge(e, e, by = "ID", suffixes = c(".a", ".b"))
  m <- m[m$eid.a < m$eid.b, , drop = FALSE]
  if (nrow(m) == 0L) return(empty)
  # order each pair so DEMOGRAPHIC is always source a
  sw <- m$dob_source.b == DOBD_SRC_DEM
  pick <- function(f) ifelse(sw, m[[paste0(f, ".b")]], m[[paste0(f, ".a")]])
  pickb <- function(f) ifelse(sw, m[[paste0(f, ".a")]], m[[paste0(f, ".b")]])
  src_a <- pick("dob_source"); src_b <- pickb("dob_source")
  ya <- pick("dob_year"); yb <- pickb("dob_year")
  ta <- pick("value_type"); tb <- pickb("value_type")
  da <- as.Date(ifelse(sw, m$dob_date.b, m$dob_date.a), origin = "1970-01-01")
  db <- as.Date(ifelse(sw, m$dob_date.a, m$dob_date.b), origin = "1970-01-01")
  full <- ta == "full date" & tb == "full date"
  earlier <- ifelse(ya < yb, src_a, ifelse(yb < ya, src_b, "same year"))
  out <- data.frame(ID = m$ID, src_a = src_a, val_a = pick("value_chr"), type_a = ta,
                    src_b = src_b, val_b = pickb("value_chr"), type_b = tb,
                    pair_group = dobd_pair_group(src_a, src_b),
                    full_diff = full & !is.na(da) & !is.na(db) & da != db,
                    year_diff = as.integer(abs(ya - yb)), earlier_source = earlier,
                    stringsAsFactors = FALSE)
  out[cols]
}

#' Patient-level discrepancy flags from pairs. A patient is only in the result when it has a pair.
#' p218_conflict reproduces the Phase 218 flag: DEMOGRAPHIC vs TR1 / TR2, year gap above AGE_DOB_CONFLICT_YEARS.
#' @return data.frame(ID, dob_diff_any, birth_year_diff, birth_year_diff_gt1, p218_conflict,
#'   max_year_diff, max_diff_pair, max_diff_earlier_source)
dobd_patient_flags <- function(pairs) {
  if (nrow(pairs) == 0L)
    return(data.frame(ID = character(), dob_diff_any = logical(), birth_year_diff = logical(),
                      birth_year_diff_gt1 = logical(), p218_conflict = logical(), max_year_diff = integer(),
                      max_diff_pair = character(), max_diff_earlier_source = character(),
                      stringsAsFactors = FALSE))
  p218_grp <- paste(DOBD_SRC_DEM, "vs", c(DOBD_SRC_TR1, DOBD_SRC_TR2))
  pairs$p218 <- pairs$pair_group %in% p218_grp & pairs$year_diff > AGE_DOB_CONFLICT_YEARS
  ids <- unique(pairs$ID)
  ix <- split(seq_len(nrow(pairs)), factor(pairs$ID, levels = ids))
  rows <- lapply(ids, function(i) {
    p <- pairs[ix[[i]], , drop = FALSE]
    k <- which.max(p$year_diff)
    data.frame(ID = i, dob_diff_any = any(p$full_diff), birth_year_diff = any(p$year_diff > 0L),
               birth_year_diff_gt1 = any(p$year_diff > 1L), p218_conflict = any(p$p218),
               max_year_diff = p$year_diff[k],
               max_diff_pair = paste(p$src_a[k], p$val_a[k], "vs", p$src_b[k], p$val_b[k]),
               max_diff_earlier_source = p$earlier_source[k], stringsAsFactors = FALSE)
  })
  do.call(rbind, rows)
}

#' Negative-age rows: a diagnosis date before an unmasked DOB (by date when the DOB is a full date,
#' by year when year only), plus registry ages below zero.
#' @param entries dobd_entries() output
#' @param dx data.frame(ID, dx_kind, dx_source, dx_date): the four diagnosis-date kinds (DOBD_DX_KINDS)
#' @param reg_age data.frame(ID, table, age): raw registry ages (999 = missing, 200 kept)
#' @return data.frame(ID, dob_source, dob_value, dx_kind, dx_source, dx_date (chr), reason)
dobd_negative_rows <- function(entries, dx, reg_age = NULL) {
  out0 <- data.frame(ID = character(), dob_source = character(), dob_value = character(),
                     dx_kind = character(), dx_source = character(), dx_date = character(),
                     reason = character(), stringsAsFactors = FALSE)
  e <- entries[entries$value_type %in% c("full date", "year only") & !is.na(entries$dob_year), , drop = FALSE]
  dx <- dx[!is.na(dx$dx_date), , drop = FALSE]
  res <- out0
  if (nrow(e) > 0L && nrow(dx) > 0L) {
    m <- merge(e, dx, by = "ID")
    dxd <- as.Date(m$dx_date)
    dx_year <- as.integer(format(dxd, "%Y"))
    neg <- ifelse(m$value_type == "full date", !is.na(m$dob_date) & dxd < m$dob_date, dx_year < m$dob_year)
    m <- m[neg %in% TRUE, , drop = FALSE]
    if (nrow(m) > 0L)
      res <- data.frame(ID = m$ID, dob_source = m$dob_source, dob_value = m$value_chr, dx_kind = m$dx_kind,
                        dx_source = m$dx_source, dx_date = format(as.Date(m$dx_date), "%Y-%m-%d"),
                        reason = "diagnosis date before birth date", stringsAsFactors = FALSE)
  }
  if (!is.null(reg_age) && nrow(reg_age) > 0L) {
    a <- suppressWarnings(as.numeric(reg_age$age))
    k <- !is.na(a) & a < 0
    if (any(k))
      res <- rbind(res, data.frame(ID = as.character(reg_age$ID[k]), dob_source = "n/a (registry age)",
                                   dob_value = "", dx_kind = DOBD_REG_AGE_KIND,
                                   dx_source = as.character(reg_age$table[k]), dx_date = "",
                                   reason = "registry-recorded age below zero", stringsAsFactors = FALSE))
  }
  unique(res)
}

#' Distinct values of one column per ID, pasted with "; " (NA dropped, sorted).
dobd_paste_by_id <- function(id, x, ids) {
  ok <- !is.na(x) & nzchar(as.character(x))
  s <- tapply(as.character(x[ok]), factor(id[ok], levels = ids),
              function(z) paste(sort(unique(z)), collapse = "; "))
  out <- as.character(s[match(ids, names(s))]); out[is.na(out)] <- ""
  out
}

#' Birth-year-difference band label.
dobd_band <- function(d) {
  b <- rep(NA_character_, length(d))
  b[!is.na(d) & d == 0] <- DOBD_BANDS[1]; b[!is.na(d) & d == 1] <- DOBD_BANDS[2]
  b[!is.na(d) & d >= 2 & d <= 5] <- DOBD_BANDS[3]; b[!is.na(d) & d >= 6 & d <= 20] <- DOBD_BANDS[4]
  b[!is.na(d) & d > 20] <- DOBD_BANDS[5]
  b
}

#' Distinct-patient count with 1-10 -> "<11"; totals of 11 or more always print.
dobd_n <- function(ids) age_fmt_n(length(unique(ids)))

#' Aggregate tables (counts only, suppression applied) for all patients and for the cohort.
#' @param entries dobd_entries(); @param pat data.frame(ID, in_cohort, dob_discrepancy flags..., negative_age)
#' @param pairs dobd_pairs(); @param flags dobd_patient_flags(); @param neg dobd_negative_rows()
#' @param all_ids all patient IDs in scope; @param cohort_ids IDs in the cohort
#' @return named list of data.frames, each with columns for "All patients" and "Cohort"
dobd_aggregate <- function(entries, pairs, flags, neg, all_ids, cohort_ids) {
  scopes <- list(`All patients` = unique(as.character(all_ids)),
                 Cohort = intersect(unique(as.character(all_ids)), as.character(cohort_ids)))
  per_scope <- function(f) {
    cols <- lapply(scopes, f)
    list(cols = cols)
  }
  tab <- function(rows, f) {   # rows: character labels; f(scope_ids, row) -> numeric count
    d <- data.frame(row = rows, stringsAsFactors = FALSE)
    for (s in names(scopes)) d[[s]] <- vapply(rows, function(r) f(scopes[[s]], r), numeric(1))
    d
  }
  show <- function(d, block = NULL) {   # supp_cell display; optional complementary block of rows
    out <- d
    for (s in names(scopes)) {
      out[[s]] <- age_fmt_n(d[[s]])
      if (!is.null(block)) out[[s]][block] <- age_suppress_block(d[[s]][block])
    }
    out
  }
  ids_with <- function(src, scope) {
    e <- entries[entries$dob_source == src & entries$ID %in% scope, ]
    unique(e$ID)
  }
  unm <- entries[entries$value_type %in% c("full date", "year only"), ]
  # 1. availability
  rows1 <- c(paste("Patients with", DOBD_SOURCES, "value (any, incl. masked)"),
             paste("Patients with unmasked", DOBD_SOURCES, "value"),
             "Patients with two or more unmasked DOB sources",
             "Patients with a registry DOB with more than one distinct value (tr_dob_multiple)")
  f1 <- function(scope, r) {
    k <- match(sub("^Patients with unmasked ", "", sub(" value$", "", r)), DOBD_SOURCES)
    if (grepl("^Patients with [A-Z_0-9]+ value \\(any", r)) {
      s <- sub(" value \\(any.*$", "", sub("^Patients with ", "", r))
      return(length(unique(entries$ID[entries$dob_source == s & entries$ID %in% scope])))
    }
    if (grepl("^Patients with unmasked", r))
      return(length(unique(unm$ID[unm$dob_source == DOBD_SOURCES[k] & unm$ID %in% scope])))
    if (grepl("two or more", r)) {
      u <- unique(unm[unm$ID %in% scope, c("ID", "dob_source")])
      return(sum(table(u$ID) >= 2L))
    }
    tr <- entries[entries$dob_source %in% DOBD_TR_SOURCES & entries$ID %in% scope &
                    entries$value_type != "masked", ]
    t <- table(paste(tr$ID, tr$dob_source)); multi <- names(t)[t > 1L]
    length(unique(sub(" .*$", "", multi)))
  }
  sources_tbl <- show(tab(rows1, f1))
  # 2. pairs x levels
  groups <- c(paste(DOBD_SRC_DEM, "vs", DOBD_TR_SOURCES), "TR vs TR")
  rows2 <- unlist(lapply(groups, function(g) paste(g, c("| patients with a comparable pair",
                  "| full dates differ (dob_diff_any)", "| birth years differ (birth_year_diff)",
                  "| birth years differ by more than 1 (birth_year_diff_gt1)"))))
  f2 <- function(scope, r) {
    g <- trimws(sub(" \\|.*$", "", r)); lvl <- sub("^.*\\| ", "", r)
    p <- pairs[pairs$pair_group == g & pairs$ID %in% scope, ]
    p <- switch(lvl,
      "patients with a comparable pair" = p,
      "full dates differ (dob_diff_any)" = p[p$full_diff, ],
      "birth years differ (birth_year_diff)" = p[p$year_diff > 0L, ],
      p[p$year_diff > 1L, ])
    length(unique(p$ID))
  }
  pairs_tbl <- show(tab(rows2, f2))
  # 3. distribution of max birth-year difference + earlier source
  fl <- flags
  fl$band <- dobd_band(fl$max_year_diff)
  earlier_levels <- c(DOBD_SOURCES, "same year")
  rows3 <- unlist(lapply(DOBD_BANDS, function(b) c(paste(b, "| all patients with a pair"),
                                                  paste(b, "| earlier year from", earlier_levels))))
  f3 <- function(scope, r) {
    b <- sub(" \\|.*$", "", r); rest <- sub("^.*\\| ", "", r)
    x <- fl[fl$ID %in% scope & fl$band %in% b, ]
    if (rest == "all patients with a pair") return(nrow(x))
    sum(x$max_diff_earlier_source == sub("^earlier year from ", "", rest))
  }
  dist <- tab(rows3, f3)
  dist_tbl <- show(dist)
  for (b in DOBD_BANDS) {   # cells of one band add up to the band total (always printed)
    ix <- which(startsWith(dist$row, paste(b, "| earlier year from")))
    for (s in names(scopes)) dist_tbl[[s]][ix] <- age_suppress_block(dist[[s]][ix])
  }
  # 4. negative ages
  kinds <- c(DOBD_DX_KINDS, DOBD_REG_AGE_KIND)
  rows4 <- unlist(lapply(kinds, function(k) {
    if (k == DOBD_REG_AGE_KIND) return(paste("registry age | any"))
    paste(c(DOBD_SOURCES, "any DOB source"), "x", k)
  }))
  disc_ids <- unique(flags$ID[flags$birth_year_diff | flags$dob_diff_any])
  f4 <- function(scope, r) {
    if (r == "registry age | any") {
      x <- neg[neg$dx_kind == DOBD_REG_AGE_KIND & neg$ID %in% scope, ]
      return(length(unique(x$ID)))
    }
    k <- sub("^.* x ", "", r); s <- sub(" x .*$", "", r)
    x <- neg[neg$dx_kind == k & neg$ID %in% scope, ]
    if (s != "any DOB source") x <- x[x$dob_source == s, ]
    length(unique(x$ID))
  }
  neg_tbl <- tab(rows4, f4)
  neg_tbl$of_which_with_dob_discrepancy <- NA_real_
  for (s in names(scopes)) {
    neg_tbl[[paste0(s, " | also with a birth-year difference or full-date difference")]] <- vapply(rows4, function(r) {
      scope <- scopes[[s]]
      if (r == "registry age | any") { x <- neg[neg$dx_kind == DOBD_REG_AGE_KIND & neg$ID %in% scope, ] }
      else {
        k <- sub("^.* x ", "", r); sd <- sub(" x .*$", "", r)
        x <- neg[neg$dx_kind == k & neg$ID %in% scope, ]
        if (sd != "any DOB source") x <- x[x$dob_source == sd, ]
      }
      length(unique(x$ID[x$ID %in% disc_ids]))
    }, numeric(1))
  }
  neg_tbl$of_which_with_dob_discrepancy <- NULL
  neg_all <- data.frame(row = "Patients with any negative age (any source)", stringsAsFactors = FALSE)
  for (s in names(scopes)) {
    ids <- unique(neg$ID[neg$ID %in% scopes[[s]]])
    neg_all[[s]] <- length(ids)
    neg_all[[paste0(s, " | also with a birth-year difference or full-date difference")]] <- sum(ids %in% disc_ids)
  }
  neg_tbl <- rbind(neg_tbl, neg_all)
  neg_disp <- neg_tbl
  for (cn in setdiff(names(neg_tbl), "row")) neg_disp[[cn]] <- age_fmt_n(neg_tbl[[cn]])
  # listed patients (discrepancy or negative age)
  listed <- unique(c(flags$ID[flags$birth_year_diff | flags$dob_diff_any], neg$ID))
  lst <- data.frame(row = c("Patients listed in the patient-level table (discrepancy or negative age)",
                            "  with a DOB discrepancy (any level)", "  with a negative age"),
                    stringsAsFactors = FALSE)
  for (s in names(scopes)) {
    sc <- scopes[[s]]
    lst[[s]] <- age_fmt_n(c(sum(listed %in% sc), sum(disc_ids %in% sc), length(unique(neg$ID[neg$ID %in% sc]))))
  }
  list(sources = sources_tbl, pairs = pairs_tbl, year_diff_distribution = dist_tbl,
       negative_ages = neg_disp, listed = lst)
}

#' Earliest date per ID and the label(s) of the record(s) on that date (ties pasted with "; ").
#' @return data.frame(ID, date (Date), label) for the IDs in `ids` (NA / "" when no date)
dobd_min_by_id <- function(id, date, label, ids) {
  d <- data.frame(ID = as.character(id), date = as.Date(date), label = as.character(label),
                  stringsAsFactors = FALSE)
  d <- d[!is.na(d$ID) & !is.na(d$date), , drop = FALSE]
  out <- data.frame(ID = ids, date = as.Date(NA), label = "", stringsAsFactors = FALSE)
  if (nrow(d) == 0L) return(out)
  mn <- tapply(as.numeric(d$date), d$ID, min)
  d <- d[as.numeric(d$date) == mn[d$ID], , drop = FALSE]
  lab <- tapply(d$label, d$ID, function(z) paste(sort(unique(z)), collapse = "; "))
  k <- match(ids, names(mn))
  out$date <- as.Date(as.numeric(mn[k]), origin = "1970-01-01")
  out$label[!is.na(k)] <- as.character(lab[names(mn)[k[!is.na(k)]]])
  out
}

# ---- DOB_long with data-partner SOURCE (am_H2, 2026-12-11) ---------------------------------------------
#' Blank or missing SOURCE -> NA (never an empty string).
dobd_clean_source <- function(x) {
  x <- trimws(as.character(x)); x[!nzchar(x)] <- NA_character_; x
}

#' DOB_long rows with the SOURCE of the record each birth value came from.
#' One row per distinct (ID, dob_source, source, dob_value); the same value under two SOURCE values is two rows.
#' @param raw data.frame(ID, dob_source, value, source); `source` may be absent (table has no SOURCE column)
#'   -> source NA for every row of that table.
#' @return data.frame(ID, dob_source, source, dob_value, value_type), sorted by ID, dob_source in DOBD_SOURCES
#'   order, source (NA last), dob_value.
dobd_long_with_source <- function(raw, tr3_mode = c("auto", "year", "date")) {
  tr3_mode <- match.arg(tr3_mode)
  stopifnot(is.data.frame(raw), all(c("ID", "dob_source", "value") %in% names(raw)))
  raw$source <- if ("source" %in% names(raw)) dobd_clean_source(raw$source) else rep(NA_character_, nrow(raw))
  key <- ifelse(is.na(raw$source), "\001NA", raw$source)
  parts <- lapply(split(seq_len(nrow(raw)), key), function(ix) {
    e <- dobd_entries(raw[ix, c("ID", "dob_source", "value"), drop = FALSE], tr3_mode)
    if (nrow(e)) e$source <- raw$source[ix[1]]
    e
  })
  e <- do.call(rbind, c(list(data.frame(ID = character(), dob_source = character(), value_type = character(),
        dob_date = as.Date(character()), dob_year = integer(), value_chr = character(), source = character(),
        stringsAsFactors = FALSE)), parts))
  out <- data.frame(ID = e$ID, dob_source = e$dob_source, source = e$source, dob_value = e$value_chr,
                    value_type = e$value_type, stringsAsFactors = FALSE)
  out <- out[!duplicated(out[c("ID", "dob_source", "source", "dob_value")]), , drop = FALSE]
  o <- order(out$ID, match(out$dob_source, DOBD_SOURCES), is.na(out$source), out$source, out$dob_value,
             method = "radix")
  out <- out[o, , drop = FALSE]; rownames(out) <- NULL
  out
}

#' Rows by dob_source x source for the console / aggregate workbook. 1-10 -> "<11" with complementary
#' suppression inside each dob_source block (age_suppress_block); the block total prints when >= 11.
#' @return data.frame(dob_source, source, rows) with display strings; source NA shown as "(missing)".
dobd_source_counts <- function(long) {
  stopifnot(all(c("dob_source", "source") %in% names(long)))
  src <- ifelse(is.na(long$source), "(missing)", long$source)
  rows <- list()
  for (ds in DOBD_SOURCES) {
    s <- src[long$dob_source == ds]
    if (!length(s)) next
    t <- table(s); n <- as.integer(t); nm <- names(t)
    shown <- age_suppress_block(n)
    rows[[length(rows) + 1L]] <- data.frame(dob_source = ds, source = c(nm, "All SOURCE values"),
                                            rows = c(shown, age_fmt_n(sum(n))), stringsAsFactors = FALSE)
  }
  if (!length(rows)) return(data.frame(dob_source = character(), source = character(), rows = character()))
  do.call(rbind, rows)
}

#' Stop when SOURCE changed the number of distinct (ID, dob_source, dob_value) combinations.
dobd_check_long_rows <- function(long, entries_subset) {
  a <- nrow(unique(long[c("ID", "dob_source", "dob_value")]))
  b <- nrow(unique(data.frame(ID = entries_subset$ID, dob_source = entries_subset$dob_source,
                              dob_value = entries_subset$value_chr, stringsAsFactors = FALSE)))
  if (a != b) stop("[R218.1] DOB_long distinct (ID, dob_source, dob_value) combinations changed by adding SOURCE: ",
                   b, " before, ", a, " after. Check dobd_long_with_source().")
  invisible(a)
}
