# ==============================================================================
# utils_raw_text_gap.R -- Phase 219.7 helpers (read-only audit of information held in text but not in codes)
# ==============================================================================
# Pure functions plus one workbook writer. No database access, no pipeline behaviour change.
# Used by R/219_7_chemo_gap_profile.R, R/219_7_raw_text_gap_scan.R and tests/testthat/test-219-7-*.R.
# Plan: .planning/phases/219.7-raw-text-gap-audit/219.7-01-PLAN.md

RG_GROUPS <- c(G1 = "G1 name only, no code",
               G2 = "G2 name with a code for something else",
               G3 = "G3 name and matching code")

#' Classify name-identified MED_ADMIN rows into G1 / G2 / G3 (Phase 219.6 definitions).
#'
#' status      ua_code_status() result for the row (usable code / no code at all / code present, type not handled /
#'             code present, type handled, code not in lists)
#' canonical   the drug the name resolves to
#' code_drug   the drug the row's code stands for, from the project's own lookup (NA = code not in the lookup)
#' G1 = no code at all, or code present with a type the episode builder does not handle.
#' G2 = type handled and the code is not in the lists (the diluent pattern), or the code is in the lists but for a
#'      different drug than the name (code_drug known and different).
#' G3 = usable code, and the code's drug is the named drug (or the lookup has no drug for the code).
#' @return data.frame(group, g2_basis): group is one of names(RG_GROUPS); g2_basis explains G2 rows
rg_classify_group <- function(status, canonical, code_drug) {
  status <- as.character(status); canonical <- as.character(canonical); code_drug <- as.character(code_drug)
  usable <- status == UA_STATUS_LEVELS[1]
  other_drug <- usable & !is.na(code_drug) & nzchar(code_drug) & !is.na(canonical) & code_drug != canonical
  group <- ifelse(status %in% UA_STATUS_LEVELS[2:3], "G1",
           ifelse(status == UA_STATUS_LEVELS[4] | other_drug, "G2", "G3"))
  basis <- ifelse(group != "G2", NA_character_,
                  ifelse(other_drug, "code in the lists, for another drug", "code not in the lists"))
  data.frame(group = group, g2_basis = basis, stringsAsFactors = FALSE)
}

#' Drug a coded MED_ADMIN value stands for, from the project's lookup (type RX: the CUI; type ND: via the NDC crosswalk).
rg_code_drug <- function(type, code, lookup = MEDICATION_LOOKUP, ndc_xwalk = character(0)) {
  type <- toupper(trimws(ifelse(is.na(type), "", as.character(type))))
  code <- trimws(ifelse(is.na(code), "", as.character(code)))
  key <- code
  nd <- type == "ND" & nzchar(code)
  if (any(nd) && length(ndc_xwalk) > 0L) key[nd] <- unname(ndc_xwalk[normalize_ndc(code[nd])])
  nm <- unname(lookup[key])
  nm[!type %in% c("RX", "ND") | is.na(key) | !nzchar(key)] <- NA_character_
  ifelse(is.na(nm), NA_character_, canonicalize_drug_name(nm))
}

# ---- usable-code rule (Phase 219.7 raw text scan) ---------------------------------------------------------------------
RG_NO_INFO <- c("NI", "UN", "OT")

#' Is a coded value usable? Not empty, not NI / UN / OT and, when a type is given, of a type the project recognises.
#' @param code character; @param type character or NULL; @param recognised character vector of accepted types or NULL
rg_code_usable <- function(code, type = NULL, recognised = NULL) {
  code <- trimws(ifelse(is.na(code), "", as.character(code)))
  ok <- nzchar(code) & !toupper(code) %in% RG_NO_INFO
  if (!is.null(type) && !is.null(recognised)) {
    ty <- toupper(trimws(ifelse(is.na(type), "", as.character(type))))
    ok <- ok & ty %in% toupper(recognised)
  }
  ok
}

#' Is raw text present? Not empty and not NI / UN / OT.
rg_raw_present <- function(raw) {
  raw <- trimws(ifelse(is.na(raw), "", as.character(raw)))
  nzchar(raw) & !toupper(raw) %in% RG_NO_INFO
}

#' SQL boolean expressions for the same two rules (kept next to the R versions; tests compare them on a table).
rg_sql_raw_present <- function(raw_col) {
  x <- paste0("NULLIF(TRIM(CAST(t.\"", raw_col, "\" AS VARCHAR)), '')")
  paste0("(", x, " IS NOT NULL AND UPPER(", x, ") NOT IN ('NI','UN','OT'))")
}
rg_sql_code_usable <- function(code_col, type_col = NA_character_, recognised = NULL) {
  x <- paste0("NULLIF(TRIM(CAST(t.\"", code_col, "\" AS VARCHAR)), '')")
  s <- paste0("(", x, " IS NOT NULL AND UPPER(", x, ") NOT IN ('NI','UN','OT')")
  if (!is.na(type_col) && !is.null(recognised)) {
    lst <- paste0("'", gsub("'", "''", toupper(recognised)), "'", collapse = ",")
    s <- paste0(s, " AND COALESCE(UPPER(TRIM(CAST(t.\"", type_col, "\" AS VARCHAR))) IN (", lst, "), FALSE)")
  }
  paste0(s, ")")
}

# ---- column pairing -----------------------------------------------------------------------------------------------------
#' Pair raw / free-text columns with their coded counterparts.
#'
#' Rule 1: RAW_X pairs with X. Rule 2: X_DESCRIPTION, X_DESC and X_TEXT pair with X. Rule 3: the explicit map
#' (data.frame table, raw, coded, type; type may be NA), applied only when both columns exist in the table.
#' A raw column is any column whose name starts with RAW_ or ends with _DESCRIPTION, _DESC or _TEXT.
#' @param cols data.frame(table, column) from the catalogue
#' @param explicit_map data.frame(table, raw, coded, type)
#' @param type_map data.frame(table, coded, type, recognised): type column and recognised types for a coded column
#' @return list(pairs = data.frame(table, raw, coded, type, recognised, how), unpaired = data.frame(table, raw))
rg_pair_columns <- function(cols, explicit_map, type_map = NULL) {
  cols$table <- as.character(cols$table); cols$column <- as.character(cols$column)
  is_raw <- grepl("^RAW_", cols$column) | grepl("(_DESCRIPTION|_DESC|_TEXT)$", cols$column)
  pairs <- list()
  for (i in which(is_raw)) {
    tb <- cols$table[i]; rc <- cols$column[i]
    have <- cols$column[cols$table == tb]
    cd <- NA_character_; how <- NA_character_
    em <- explicit_map[explicit_map$table == tb & explicit_map$raw == rc & explicit_map$coded %in% have, , drop = FALSE]
    stem <- sub("^RAW_", "", rc)
    stem2 <- sub("(_DESCRIPTION|_DESC|_TEXT)$", "", rc)
    if (nrow(em)) { cd <- em$coded[1]; how <- "explicit map" }
    else if (grepl("^RAW_", rc) && stem %in% have) { cd <- stem; how <- "RAW_X with X" }
    else if (!grepl("^RAW_", rc) && stem2 != rc && stem2 %in% have) { cd <- stem2; how <- "X_DESCRIPTION with X" }
    if (!is.na(cd)) pairs[[length(pairs) + 1L]] <- data.frame(table = tb, raw = rc, coded = cd, how = how, stringsAsFactors = FALSE)
  }
  pr <- if (length(pairs)) do.call(rbind, pairs) else
    data.frame(table = character(0), raw = character(0), coded = character(0), how = character(0), stringsAsFactors = FALSE)
  pr$type <- rep(NA_character_, nrow(pr)); pr$recognised <- rep(NA_character_, nrow(pr))
  if (!is.null(type_map) && nrow(pr)) {
    for (k in seq_len(nrow(pr))) {
      m <- type_map[type_map$table == pr$table[k] & type_map$coded == pr$coded[k], , drop = FALSE]
      if (nrow(m) && m$type[1] %in% cols$column[cols$table == pr$table[k]]) { pr$type[k] <- m$type[1]; pr$recognised[k] <- m$recognised[1] }
    }
  }
  raw_all <- cols[is_raw, c("table", "column"), drop = FALSE]
  names(raw_all)[2] <- "raw"
  key_p <- paste(pr$table, pr$raw); key_a <- paste(raw_all$table, raw_all$raw)
  list(pairs = pr, unpaired = raw_all[!key_a %in% key_p, , drop = FALSE])
}

# ---- value-listing exclusion rule -----------------------------------------------------------------------------------------
# Raw values are never listed from columns that hold results, notes, names of people, addresses or identifiers.
RG_EXCLUDE_RX <- paste(c("RESULT", "NOTE", "COMMENT", "NARRATIVE", "FREE_?TEXT",
                         "(FIRST|LAST|MIDDLE|FULL|PATIENT|PERSON|PROVIDER|MAIDEN)_?NAME", "NAME_(FIRST|LAST|MIDDLE)",
                         "ADDRESS", "STREET", "CITY", "ZIP", "PHONE", "EMAIL", "SSN", "MRN", "BIRTH", "DOB",
                         "(^|_)ID($|_)", "IDENTIFIER", "(^|_)PAT(ID|IENT_?ID)", "NPI"), collapse = "|")

#' May raw values of this column be listed (only when carried by 11 or more patients)? FALSE = report counts only.
rg_value_listing_allowed <- function(column) !grepl(RG_EXCLUDE_RX, toupper(column))

# ---- display helpers --------------------------------------------------------------------------------------------------------
#' Percent for display: shown only when numerator, denominator and denominator minus numerator are not 1-10 and the
#' denominator is 11 or more; otherwise "<11". Zero numerator over a denominator of 11+ prints "0%".
rg_pct <- function(num, den, digits = 1) {
  num <- as.numeric(num); den <- as.numeric(den)
  small <- function(v) !is.na(v) & v >= 1 & v <= 10
  out <- ifelse(is.na(den) | den == 0, "", sprintf(paste0("%.", digits, "f%%"), 100 * num / den))
  out[small(num) | small(den) | small(den - num)] <- "<11"
  out
}

#' Complementary suppression for blocks of count columns. Each block is a character vector of column names that form
#' a partition table (rows x columns): cells 1-10 print "<11" and a row or column with exactly one hidden cell also
#' hides its smallest other positive cell ("suppressed"). Columns outside the blocks are left as they are.
#' @return data.frame with the block columns replaced by character cells
rg_supp_blocks <- function(df, blocks) {
  for (b in blocks) {
    b <- intersect(b, names(df))
    if (!length(b) || !nrow(df)) next
    m <- as.matrix(df[, b, drop = FALSE]); storage.mode(m) <- "double"
    m[is.na(m)] <- 0
    out <- suppress_table_complementary(m)
    for (j in seq_along(b)) df[[b[j]]] <- unname(out[, j])
  }
  df
}

#' Small-cell display for plain count columns (no partition): 1-10 -> "<11".
rg_supp_cols <- function(df, cols) {
  for (c in intersect(cols, names(df))) df[[c]] <- supp_cell(df[[c]])
  df
}

#' TRUE when a numeric cell of 1-10 is still visible in a data frame (numeric columns, or text that is just 1-10).
rg_has_small_cell <- function(df) {
  any(vapply(df, function(col) {
    if (is.numeric(col)) any(col >= 1 & col <= 10, na.rm = TRUE)
    else any(grepl("^\\s*([1-9]|10)\\s*$", as.character(col)))
  }, logical(1)))
}

#' Write a workbook with KEY leftmost. `sheets` is a named list; each element is a data.frame or a named list of
#' data.frames (blocks written one under another with the block name as a title). Reads the file back and stops when
#' KEY is not first or a sheet is empty. UF colours: #0021A5 headers, #FA4616 for KEY headers.
rg_write_workbook <- function(sheets, path, tag = "[219.7]") {
  stopifnot("KEY must be the first sheet" = identical(names(sheets)[1], "KEY"))
  wb <- openxlsx::createWorkbook()
  hdr  <- openxlsx::createStyle(fontName = "Arial", fontSize = 10, fontColour = "#FFFFFF", fgFill = "#0021A5", textDecoration = "bold")
  acc  <- openxlsx::createStyle(fontName = "Arial", fontSize = 10, fontColour = "#FFFFFF", fgFill = "#FA4616", textDecoration = "bold")
  ttl  <- openxlsx::createStyle(fontName = "Arial", fontSize = 10, textDecoration = "bold")
  body <- openxlsx::createStyle(fontName = "Arial", fontSize = 10, wrapText = TRUE, valign = "top")
  nrows <- integer(0)
  for (nm in names(sheets)) {
    openxlsx::addWorksheet(wb, nm)
    x <- sheets[[nm]]
    blocks <- if (is.data.frame(x)) list(x) else x
    bn <- names(blocks); if (is.null(bn)) bn <- rep("", length(blocks))
    r <- 1L; wmax <- 1L; n <- 0L
    for (i in seq_along(blocks)) {
      df <- as.data.frame(blocks[[i]], stringsAsFactors = FALSE)
      if (nzchar(bn[i])) { openxlsx::writeData(wb, nm, bn[i], startRow = r); openxlsx::addStyle(wb, nm, ttl, rows = r, cols = 1); r <- r + 1L }
      openxlsx::writeData(wb, nm, df, startRow = r)
      openxlsx::addStyle(wb, nm, if (nm == "KEY") acc else hdr, rows = r, cols = seq_len(max(1L, ncol(df))), gridExpand = TRUE)
      if (nrow(df)) openxlsx::addStyle(wb, nm, body, rows = (r + 1L):(r + nrow(df)), cols = seq_len(ncol(df)), gridExpand = TRUE)
      r <- r + nrow(df) + 3L; wmax <- max(wmax, ncol(df)); n <- n + nrow(df)
    }
    openxlsx::setColWidths(wb, nm, cols = seq_len(wmax), widths = c(60, rep(22, max(0, wmax - 1L)))[seq_len(wmax)])
    nrows[[nm]] <- n
  }
  empty <- names(nrows)[nrows < 1L]
  if (length(empty)) stop(tag, " sheet(s) with no data rows before saving: ", paste(empty, collapse = ", "))
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  openxlsx::saveWorkbook(wb, path, overwrite = TRUE)
  if (!identical(openxlsx::getSheetNames(path)[1], "KEY")) stop(tag, " KEY is not the leftmost sheet")
  back <- vapply(names(sheets), function(s) nrow(openxlsx::read.xlsx(path, sheet = s, colNames = FALSE, skipEmptyRows = FALSE)), integer(1))
  if (any(back < 1L)) stop(tag, " saved workbook has empty sheet(s): ", paste(names(back)[back < 1L], collapse = ", "))
  invisible(path)
}

# ---- name-text features (chemotherapy gap profile, sheet D) -----------------------------------------------------------------
RG_TEXT_FEATURES <- c(
  `dose or strength`        = "[0-9]+([.,][0-9]+)?[[:space:]]*(mg|mcg|ug|g|gm|units?|iu|meq|mmol|ml|l|%)([^a-z]|$)",
  `diluent or carrier`      = "sodium chloride|nacl|normal saline|0[.]9[[:space:]]*%|dextrose|d5w|d5[[:space:]]*w|water for injection|sterile water|wfi",
  `bag or volume`           = "(^|[^a-z])(bag|bottle|minibag|mini-bag|premix(ed)?)([^a-z]|$)|[0-9]+([.][0-9]+)?[[:space:]]*(ml|liter|litre)([^a-z]|$)",
  `route or form word`      = "(^|[^a-z])(ivpb|iv|infusion|injection|inj|syringe|tablet|tab|capsule|cap|solution|suspension|powder|oral)([^a-z]|$)",
  `trial or investigational` = "investigational|(^|[^a-z])(protocol|study|trial|blinded|placebo|research|irb)([^a-z]|$)|nct[0-9]{6,}")

#' Flag rows whose name text carries each feature. `brand_terms` = lower-case alias keys (not the generic name).
#' @param multi_n integer vector: number of treatment drugs the name resolves to (0/1/2+)
#' @return data.frame, one logical column per feature, plus brand name and more than one drug
rg_text_flags <- function(raw, brand_terms = character(0), multi_n = NULL) {
  low <- tolower(ifelse(is.na(raw), "", as.character(raw)))
  out <- lapply(RG_TEXT_FEATURES, function(rx) grepl(rx, low, perl = FALSE))
  names(out) <- names(RG_TEXT_FEATURES)
  bt <- unique(brand_terms[!is.na(brand_terms) & nchar(brand_terms) >= 4L])
  esc <- function(s) gsub("([.|()^{}+$*?]|\\[|\\]|\\\\)", "\\\\\\1", s)
  out[["brand name"]] <- if (length(bt)) grepl(paste0("(^|[^a-z0-9])(", paste(esc(bt), collapse = "|"), ")"), low) else rep(FALSE, length(low))
  out[["more than one treatment drug"]] <- if (is.null(multi_n)) rep(FALSE, length(low)) else multi_n >= 2L
  as.data.frame(out, check.names = FALSE, stringsAsFactors = FALSE)
}

# ---- unrecognised-name screen (sheet G) ---------------------------------------------------------------------------------------
RG_ONCOLOGY_ENDINGS <- c("mab", "nib", "platin", "rubicin", "taxel", "tecan", "bine", "mustine", "zomib", "ciclib",
                         "lisib", "parib", "limus", "tinib", "mycin", "stat")
# Obvious non-cancer drugs that share those endings (screen only; for the reviewer, not a classification).
RG_NON_CANCER_ENDING_WORDS <- c("adalimumab", "infliximab", "tocilizumab", "sarilumab", "omalizumab", "mepolizumab",
  "benralizumab", "dupilumab", "secukinumab", "ustekinumab", "vedolizumab", "natalizumab", "ocrelizumab", "evolocumab",
  "alirocumab", "denosumab", "palivizumab", "belimumab", "canakinumab", "tezepelumab", "golimumab", "abciximab",
  "tofacitinib", "baricitinib", "upadacitinib", "nintedanib", "tacrolimus", "sirolimus", "pimecrolimus",
  "azithromycin", "erythromycin", "clindamycin", "gentamicin", "tobramycin", "vancomycin", "neomycin", "streptomycin",
  "lincomycin", "clarithromycin", "tetracycline", "nystatin", "atorvastatin", "simvastatin", "rosuvastatin", "pravastatin",
  "lovastatin", "fluvastatin", "pitavastatin", "cilostatin", "ranitidine", "nicotine", "lamivudine", "zidovudine",
  "emtricitabine", "entecavir", "ribavirin", "acyclovir", "valacyclovir", "ganciclovir", "famciclovir", "tenofovir")

#' Does a name carry a common antineoplastic word ending that the project's name list does not already match?
#' Tokens of 7+ letters ending in one of `endings`, minus the obvious non-cancer words.
rg_ending_screen <- function(name_low, endings = RG_ONCOLOGY_ENDINGS, exclude = RG_NON_CANCER_ENDING_WORDS) {
  name_low <- ifelse(is.na(name_low), "", tolower(as.character(name_low)))
  toks <- strsplit(name_low, "[^a-z]+")
  rx <- paste0("(", paste(endings, collapse = "|"), ")$")
  vapply(toks, function(tk) {
    tk <- tk[nchar(tk) >= 7L & !tk %in% exclude]
    any(grepl(rx, tk))
  }, logical(1))
}

#' Near misses of listed drug terms: tokens within edit distance 2 of a term (term of 6+ letters), or a name that
#' contains a term once separators are removed ("cyclo-phosphamide"). Returns the nearest listed drug or NA.
#' @param name_low lower-case distinct names; @param vocab data.frame(term, canonical) from ua_name_vocab()
rg_near_miss <- function(name_low, vocab, max_dist = 2L, min_term = 6L) {
  name_low <- ifelse(is.na(name_low), "", tolower(as.character(name_low)))
  res <- rep(NA_character_, length(name_low)); how <- rep(NA_character_, length(name_low))
  v <- vocab[nchar(vocab$term) >= min_term & grepl("^[a-z]+$", vocab$term), , drop = FALSE]
  if (!nrow(v) || !length(name_low)) return(data.frame(near_drug = res, near_how = how, stringsAsFactors = FALSE))
  squashed <- gsub("[^a-z]", "", name_low)
  for (k in seq_len(nrow(v))) {
    hit <- is.na(res) & grepl(v$term[k], squashed, fixed = TRUE) & !grepl(v$term[k], name_low, fixed = TRUE)
    res[hit] <- v$canonical[k]; how[hit] <- "contains a listed term after removing separators"
  }
  toks <- strsplit(name_low, "[^a-z]+")
  tk_n <- lengths(toks)
  tk_all <- unlist(toks, use.names = FALSE); tk_owner <- rep(seq_along(toks), tk_n)
  keep <- nchar(tk_all) >= min_term
  tk_all <- tk_all[keep]; tk_owner <- tk_owner[keep]
  u <- unique(tk_all)
  best <- rep(NA_integer_, length(u)); best_k <- rep(NA_integer_, length(u))
  for (k in seq_len(nrow(v))) {
    cand <- which(abs(nchar(u) - nchar(v$term[k])) <= max_dist)
    if (!length(cand)) next
    d <- drop(utils::adist(u[cand], v$term[k]))
    ok <- d <= max_dist & (is.na(best[cand]) | d < best[cand])
    best[cand[ok]] <- d[ok]; best_k[cand[ok]] <- k
  }
  hit_tok <- which(!is.na(best_k) & best > 0L)      # distance 0 is an exact word, which the name matcher already finds
  if (length(hit_tok)) {
    owner_of <- split(tk_owner, match(tk_all, u))
    for (h in hit_tok) for (o in unique(owner_of[[as.character(h)]])) if (is.na(res[o])) {
      res[o] <- v$canonical[best_k[h]]; how[o] <- paste0("edit distance ", best[h], " to a listed term")
    }
  }
  data.frame(near_drug = res, near_how = how, stringsAsFactors = FALSE)
}
