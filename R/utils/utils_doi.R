# ==============================================================================
# utils/utils_doi.R -- Diagnosis-of-Interest (DoI) classification utilities
# ==============================================================================
#
# Purpose:
#   is_doi_code(dx, dx_type)  -- DX_TYPE-gated detector for non-malignant
#     rituximab/methotrexate indication codes (autoimmune/inflammatory/
#     hematologic). Prefix-matches against DOI_CODE_MAP from R/00_config.R.
#   classify_doi_codes(codes) -- maps ICD-10/ICD-9 codes to DoI categories via
#     the 4-char-before-3-char prefix cascade over DOI_CODE_MAP.
#
#   WHY parallel to utils_cancer.R but NOT merged: classify_codes() has 10+
#   consumers that assume cancer-site output; merging would corrupt them.
#   Auto-sourced via the R/utils/*.R glob at the end of R/00_config.R.
#
#   WHY is_doi_code() is DX_TYPE-gated (unlike is_cancer_code()): ICD-9 RA is
#   "714" and there is no ICD-10 code beginning "714", but bare-numeric prefix
#   keys (714, 710, 446, 287, 283, 341, 358, 696, 555, 556) MUST only match
#   ICD-9 records. Gating on dx_type ("09"/"10", NA/SNOMED -> FALSE) mirrors
#   is_hl_diagnosis() and prevents ICD-9/ICD-10 numeric collision (PITFALLS 1).
#
# Dependencies: DOI_CODE_MAP from R/00_config.R; normalize_icd() from
#   utils_icd.R; stringr.
# ==============================================================================

library(stringr)

# DOI_CODE_MAP key sets are split at first call, not at source time, because
# utils_doi.R is auto-sourced before DOI_CODE_MAP is defined in R/00_config.R.
.doi_keys_icd9  <- NULL
.doi_keys_icd10 <- NULL

.doi_init_keys <- function() {
  if (is.null(.doi_keys_icd9)) {
    .doi_keys_icd9  <<- grep("^[0-9]", names(DOI_CODE_MAP), value = TRUE)
    .doi_keys_icd10 <<- grep("^[0-9]", names(DOI_CODE_MAP), value = TRUE, invert = TRUE)
  }
}

#' Detect whether diagnosis codes are non-malignant DoI codes (DX_TYPE-gated)
#'
#' Prefix-matches against DOI_CODE_MAP from R/00_config.R, gated on DX_TYPE so
#' that numeric ICD-9 keys (714, 710, 446, ...) only match ICD-9 records and
#' alpha-leading ICD-10 keys (M05, D692, ...) only match ICD-10 records.
#' NA or non-"09"/"10" DX_TYPE values (e.g. "SM" for SNOMED) return FALSE.
#'
#' @param dx      Character vector of diagnosis codes (dotted or undotted)
#' @param dx_type Character vector of DX_TYPE values ("09" ICD-9, "10" ICD-10;
#'   NA / "SM" / anything else -> FALSE)
#' @return Logical vector; TRUE only when the code's prefix is in DOI_CODE_MAP
#'   AND dx_type matches the coding system that key belongs to.
#'
#' @examples
#' is_doi_code(c("M05.9", "714.0", "714.0", "C81.90"), c("10", "09", "10", "10"))
#' # Returns: c(TRUE, TRUE, FALSE, FALSE)
#'
#' is_doi_code(c("M05.9", "M05.9"), c(NA, "SM"))
#' # Returns: c(FALSE, FALSE)
is_doi_code <- function(dx, dx_type) {
  .doi_init_keys()
  if (length(dx) == 0) return(logical(0))
  result <- rep(FALSE, length(dx))

  # Gate: both values present AND dx_type is a recognized ICD coding system
  valid <- !is.na(dx) & !is.na(dx_type) & dx_type %in% c("09", "10")
  if (!any(valid)) return(result)

  dx_clean <- normalize_icd(dx)          # reuse: uppercase + strip dots
  p4 <- substr(dx_clean, 1, 4)
  p3 <- substr(dx_clean, 1, 3)

  is10 <- valid & dx_type == "10"
  is09 <- valid & dx_type == "09"

  # ICD-10 records: match against alpha-leading DOI_CODE_MAP keys only
  result[is10] <- (p4[is10] %in% .doi_keys_icd10) | (p3[is10] %in% .doi_keys_icd10)

  # ICD-9 records: match against numeric DOI_CODE_MAP keys only
  result[is09] <- (p4[is09] %in% .doi_keys_icd9) | (p3[is09] %in% .doi_keys_icd9)

  result
}

#' Classify ICD-10/ICD-9 codes into DoI categories (4-char before 3-char)
#'
#' Mirrors classify_codes() from utils_cancer.R: normalizes codes (dots
#' stripped), tries the 4-character prefix against DOI_CODE_MAP first (so
#' D692 -> "Vasculitis" and D693 -> "Hematologic Autoimmune" resolve before
#' the 3-char "D69" prefix would be attempted), then falls back to the
#' 3-character prefix, and returns NA for codes with no map entry.
#'
#' NOT DX_TYPE-gated -- callers that need gating should filter rows with
#' is_doi_code() first, matching the contract of classify_codes() which
#' classifies only codes already known to be in scope.
#'
#' @param codes Character vector of diagnosis codes (dotted or undotted)
#' @return Character vector of DoI category names (NA if no map entry)
#'
#' @examples
#' classify_doi_codes(c("M05.9", "D69.2", "D69.3", "K50.90"))
#' # Returns: c("Rheumatoid Arthritis", "Vasculitis",
#' #            "Hematologic Autoimmune", "Inflammatory Bowel Disease")
#'
#' classify_doi_codes("C81.90")
#' # Returns: NA  (HL code, no DOI_CODE_MAP entry)
classify_doi_codes <- function(codes) {
  # Normalize: strip ALL dots + toupper — delegates to .normalize_code() from
  # utils_cancer.R (sourced before this file via the R/utils/*.R glob).
  # Replaces str_remove() which stripped only the first dot and skipped toupper.
  codes_clean <- .normalize_code(codes)
  p4 <- substr(codes_clean, 1, 4)
  p3 <- substr(codes_clean, 1, 3)

  # 4-char lookup (most specific -- disambiguates D692/D693, H460/H461/H468/H469)
  m4 <- DOI_CODE_MAP[p4]

  # 3-char fallback (catches M05, M06, K50, K51, L40, M30, M31, etc.)
  m3 <- DOI_CODE_MAP[p3]

  # Apply 4-char-before-3-char priority; return unnamed vector
  unname(ifelse(!is.na(m4), m4, ifelse(!is.na(m3), m3, NA_character_)))
}

# ==============================================================================
# Phase 192.1: Autoimmune diagnosis helpers (AUTOIMMUNE-FLAG-02)
# ==============================================================================
# Three functions mirroring the HL flag/date pattern in R/52 and R/142 but
# sourcing data from DuckDB DIAGNOSIS rather than a pre-built cohort RDS.
#
# is_autoimmune_code()      — vectorised, DX_TYPE-gated prefix match
# summarise_autoimmune_dx() — pure (in-memory) per-patient aggregation
# build_autoimmune_dx_flags() — DuckDB wrapper (calls the two above)
#
# Dependencies: AUTOIMMUNE_DX_CODES, AUTOIMMUNE_DX_TYPE_ACCEPT, SENTINEL_CUTOFF
#   from R/00_config.R; normalize_icd() from utils_icd.R (auto-sourced before
#   this file via the R/utils/*.R glob).
# ==============================================================================

#' Detect autoimmune diagnosis codes (DX_TYPE-gated prefix match)
#'
#' Prefix-matches dx against AUTOIMMUNE_DX_CODES, gated on DX_TYPE so that
#' numeric ICD-9 keys only match ICD-9 records and alpha-leading ICD-10 keys
#' only match ICD-10 records. NA or unrecognised DX_TYPE values return FALSE.
#' Tolerates dotted codes (normalize_icd strips dots before matching).
#'
#' @param dx      Character vector of diagnosis codes (dotted or undotted)
#' @param dx_type Character vector of DX_TYPE values
#' @param codes   Named list with \code{$icd10} and \code{$icd9} named character
#'   vectors (default: \code{AUTOIMMUNE_DX_CODES} from config)
#' @param accept  Named list with \code{$icd10} and \code{$icd9} character
#'   vectors of accepted DX_TYPE values (default: \code{AUTOIMMUNE_DX_TYPE_ACCEPT})
#' @return Logical vector; TRUE only when the code's prefix is in the
#'   appropriate sub-list and dx_type is in the matching accepted set.
#'
#' @examples
#' is_autoimmune_code(c("M05.79", "714.0", "C81.90"), c("10", "09", "10"))
#' # Returns: c(TRUE, TRUE, FALSE)
is_autoimmune_code <- function(dx, dx_type,
                               codes  = AUTOIMMUNE_DX_CODES,
                               accept = AUTOIMMUNE_DX_TYPE_ACCEPT) {
  n <- length(dx)
  if (n == 0) return(logical(0))

  dx_clean <- normalize_icd(trimws(dx))          # strip dots, uppercase
  dt       <- as.character(dx_type)              # exact match — no trimming (real values are clean)

  # Helper: TRUE where x starts with any key in `keys`
  match_any <- function(x, keys) {
    if (!length(keys)) return(rep(FALSE, length(x)))
    Reduce(`|`, lapply(keys, function(k) startsWith(x, k)))
  }

  out <- rep(FALSE, n)

  i10 <- !is.na(dx_clean) & !is.na(dt) & dt %in% accept$icd10
  i09 <- !is.na(dx_clean) & !is.na(dt) & dt %in% accept$icd9

  if (any(i10)) out[i10] <- match_any(dx_clean[i10], names(codes$icd10))
  if (any(i09)) out[i09] <- match_any(dx_clean[i09], names(codes$icd9))

  out
}


#' Aggregate per-patient autoimmune flags from in-memory diagnosis rows (pure)
#'
#' Returns one row per unique cohort ID with:
#'   \itemize{
#'     \item \code{has_autoimmune_dx} - logical, TRUE iff first_autoimmune_dx_date is non-NA
#'     \item \code{first_autoimmune_dx_date} - Date, earliest valid date across
#'       qualifying records (NA if none)
#'     \item \code{qc_qualifying_no_valid_date} - logical, TRUE only for patients
#'       who have a qualifying code but no valid date at all
#'   }
#'
#' Date priority per record: DX_DATE if non-NA and after sentinel, else ADMIT_DATE
#' if non-NA and after sentinel, else no valid date. Mirrors the sentinel usage in
#' R/47, R/48, R/49 (SENTINEL_CUTOFF = 1910-01-01).
#'
#' @param dx          data.frame with columns ID, DX, DX_TYPE, DX_DATE, ADMIT_DATE
#' @param cohort_ids  character vector of patient IDs (defines output row set)
#' @param sentinel    Date; records with all dates on or before this are invalid
#' @param codes       Named list ($icd10, $icd9) passed to is_autoimmune_code()
#'   (default AUTOIMMUNE_DX_CODES). Phase 192.2: lets sensitivity runs drop keys
#'   without mutating the global config constant.
#' @return tibble; nrow == n_distinct(cohort_ids); asserted on exit. Columns:
#'   \itemize{
#'     \item \code{ID} - patient identifier
#'     \item \code{first_autoimmune_dx_date} - Date; NA when has_autoimmune_dx is FALSE
#'     \item \code{has_autoimmune_dx} - logical
#'     \item \code{qc_qualifying_no_valid_date} - logical
#'     \item \code{autoimmune_dx_code_system} - character; "ICD-9", "ICD-10", "Both",
#'       or NA (NA iff has_autoimmune_dx is FALSE). Derived from validly-dated qualifying
#'       records only (same subset that drives first_autoimmune_dx_date).
#'   }
summarise_autoimmune_dx <- function(dx, cohort_ids, sentinel,
                                    codes = AUTOIMMUNE_DX_CODES) {
  # Phase 192.2: fail fast on a malformed input (a missing column silently
  # becomes NULL via $ on a tibble and surfaces later as a 0-row recycle error)
  req_cols <- c("ID", "DX", "DX_TYPE", "DX_DATE", "ADMIT_DATE")
  miss <- setdiff(req_cols, names(dx))
  if (length(miss)) {
    stop("summarise_autoimmune_dx(): dx is missing column(s): ",
         paste(miss, collapse = ", "), call. = FALSE)
  }
  dx <- as.data.frame(dx)

  # Filter to qualifying codes only
  q <- dx[is_autoimmune_code(dx$DX, dx$DX_TYPE, codes = codes), , drop = FALSE]

  if (nrow(q) > 0) {
    d1  <- as.Date(q$DX_DATE)
    d2  <- as.Date(q$ADMIT_DATE)
    ok1 <- !is.na(d1) & d1 > sentinel
    ok2 <- !is.na(d2) & d2 > sentinel
    # Valid date: DX_DATE if usable, else ADMIT_DATE if usable, else NA
    q$valid_date <- as.Date(
      ifelse(ok1, as.character(d1),
             ifelse(ok2, as.character(d2), NA_character_))
    )

    # Per-record code system label (NA when valid_date is NA)
    # DX_TYPE "09" -> ICD-9; "10" -> ICD-10. Only values in AUTOIMMUNE_DX_TYPE_ACCEPT
    # appear in qualifying records (is_autoimmune_code() already gates on accept).
    q$code_system <- ifelse(
      q$DX_TYPE %in% AUTOIMMUNE_DX_TYPE_ACCEPT$icd9,  "ICD-9",
      ifelse(q$DX_TYPE %in% AUTOIMMUNE_DX_TYPE_ACCEPT$icd10, "ICD-10",
             NA_character_)
    )

    per_id <- q |>
      dplyr::group_by(ID) |>
      dplyr::summarise(
        first_autoimmune_dx_date = if (all(is.na(valid_date))) as.Date(NA) else min(valid_date, na.rm = TRUE),
        any_qualifying            = TRUE,
        any_valid_date            = any(!is.na(valid_date)),
        autoimmune_dx_code_system = {
          sys <- unique(stats::na.omit(code_system[!is.na(valid_date)]))
          stopifnot(all(sys %in% c("ICD-9", "ICD-10")))
          if (length(sys) == 0L)                           NA_character_
          else if (length(sys) == 1L && sys == "ICD-9")   "ICD-9"
          else if (length(sys) == 1L && sys == "ICD-10")  "ICD-10"
          else if (length(sys) == 2L)                      "Both"
          else                                             NA_character_  # unreachable after stopifnot
        },
        .groups = "drop"
      )
  } else {
    per_id <- tibble::tibble(
      ID                        = character(0),
      first_autoimmune_dx_date  = as.Date(character(0)),
      any_qualifying            = logical(0),
      any_valid_date            = logical(0),
      autoimmune_dx_code_system = character(0)
    )
  }

  out <- tibble::tibble(ID = unique(cohort_ids)) |>
    dplyr::left_join(per_id, by = "ID") |>
    dplyr::mutate(
      has_autoimmune_dx = !is.na(first_autoimmune_dx_date),
      qc_qualifying_no_valid_date =
        dplyr::coalesce(any_qualifying, FALSE) &
        !dplyr::coalesce(any_valid_date, FALSE),
      # D-04/D-05: code_system is NA for any patient where has_autoimmune_dx is FALSE
      # (covers both no-qualifying-code and qualifying-no-valid-date patients)
      autoimmune_dx_code_system =
        dplyr::if_else(has_autoimmune_dx, autoimmune_dx_code_system, NA_character_)
    )

  # Invariant assertions (fail-fast)
  stopifnot(
    "output has one row per distinct cohort ID" =
      nrow(out) == dplyr::n_distinct(cohort_ids),
    "no TRUE flag with NA date" =
      !any(out$has_autoimmune_dx & is.na(out$first_autoimmune_dx_date)),
    "no FALSE flag with non-NA date" =
      !any(!out$has_autoimmune_dx & !is.na(out$first_autoimmune_dx_date)),
    "code_system NA iff has_autoimmune_dx FALSE" =
      all(is.na(out$autoimmune_dx_code_system) == !out$has_autoimmune_dx)
  )

  out
}


#' Build patient-level autoimmune flags by querying DuckDB DIAGNOSIS
#'
#' Joins DIAGNOSIS to the cohort via a registered table (no IN-list), collects
#' into memory, then delegates to \code{summarise_autoimmune_dx()} for all
#' aggregation logic.
#'
#' Connection protocol: opens a connection only if one is not already open;
#' always unregisters the temporary table; closes only if it opened.
#' Uses \code{open_pcornet_con()} / \code{close_pcornet_con()} from
#' utils_duckdb.R (single shared connection pattern).
#'
#' @param cohort_ids    character vector of patient IDs
#' @param sentinel      Date passed to \code{summarise_autoimmune_dx()}
#' @param codes         Named list passed to \code{summarise_autoimmune_dx()}
#'   (default AUTOIMMUNE_DX_CODES). Phase 192.2 sensitivity runs pass a reduced list.
#' @param return_records logical (default FALSE). When TRUE, returns a named list:
#'   \itemize{
#'     \item \code{$flags}   — the standard tibble (unchanged from default behavior)
#'     \item \code{$records} — qualifying, validly-dated rows with columns
#'       ID, DX, DX_TYPE, dx_date, matched_key (longest config key that
#'       prefix-matches the dot-stripped DX)
#'   }
#'   When FALSE (default), returns only the flags tibble (identical to prior behavior).
#' @return tibble (return_records = FALSE) or named list (return_records = TRUE)
build_autoimmune_dx_flags <- function(cohort_ids, sentinel = SENTINEL_CUTOFF,
                                      codes = AUTOIMMUNE_DX_CODES,
                                      return_records = FALSE) {
  opened_here <- FALSE
  if (!exists("pcornet_con", envir = .GlobalEnv) || !DBI::dbIsValid(pcornet_con)) {
    open_pcornet_con()
    opened_here <- TRUE
  }

  duckdb::duckdb_register(
    pcornet_con, "aim_cohort",
    tibble::tibble(ID = unique(as.character(cohort_ids)))
  )

  on.exit({
    try(duckdb::duckdb_unregister(pcornet_con, "aim_cohort"), silent = TRUE)
    if (opened_here) try(close_pcornet_con(), silent = TRUE)
  }, add = TRUE)

  # Phase 199 (performance): pre-filter DIAGNOSIS in DuckDB to rows whose code could
  # match a config key, instead of collecting every cohort diagnosis row into R.
  # The SQL filter is deliberately a SUPERSET of is_autoimmune_code(): it strips ALL
  # non-alphanumeric characters (normalize_icd() strips fewer) and does not gate on
  # DX_TYPE. summarise_autoimmune_dx() still applies the exact DX_TYPE-gated match,
  # and its output row set comes from cohort_ids, not from dx, so flags are unchanged.
  # Verified by the Phase 199 PRE199 regression (has_autoimmune_dx etc. are in the
  # 23 original columns of gantt_episodes_180.csv).
  all_keys <- unique(c(names(codes$icd10), names(codes$icd9)))
  stopifnot("codes keys must be alphanumeric (safe to inline in SQL)" =
              all(grepl("^[A-Za-z0-9]+$", all_keys)))
  key_where <- if (length(all_keys) == 0L) {
    "FALSE"
  } else {
    paste0("starts_with(dx_norm, '", toupper(all_keys), "')", collapse = " OR ")
  }

  dx <- DBI::dbGetQuery(pcornet_con, paste0(
    "SELECT ID, DX, DX_TYPE, DX_DATE, ADMIT_DATE FROM (
       SELECT d.ID, d.DX, d.DX_TYPE, d.DX_DATE, d.ADMIT_DATE,
              regexp_replace(upper(trim(CAST(d.DX AS VARCHAR))), '[^A-Z0-9]', '', 'g') AS dx_norm
       FROM DIAGNOSIS d JOIN aim_cohort c ON c.ID = d.ID
     ) WHERE ", key_where
  ))

  flags <- summarise_autoimmune_dx(dx, cohort_ids, sentinel, codes = codes)

  if (!return_records) return(flags)

  # Build qualifying, validly-dated records for return_records = TRUE
  dx_df   <- as.data.frame(dx)
  keep    <- is_autoimmune_code(dx_df$DX, dx_df$DX_TYPE, codes = codes)
  q       <- dx_df[keep, , drop = FALSE]

  if (nrow(q) > 0) {
    dx_clean <- normalize_icd(trimws(q$DX))
    d1       <- as.Date(q$DX_DATE)
    d2       <- as.Date(q$ADMIT_DATE)
    ok1      <- !is.na(d1) & d1 > sentinel
    ok2      <- !is.na(d2) & d2 > sentinel
    dx_date  <- as.Date(ifelse(ok1, as.character(d1),
                               ifelse(ok2, as.character(d2), NA_character_)))
    valid    <- !is.na(dx_date)

    q_valid  <- q[valid, , drop = FALSE]
    dx_clean_valid <- dx_clean[valid]
    dx_date_valid  <- dx_date[valid]

    # Determine matched_key: longest prefix key that prefix-matches the normalized DX
    all_keys <- c(names(codes$icd10), names(codes$icd9))
    matched_key <- vapply(seq_len(nrow(q_valid)), function(i) {
      cx <- dx_clean_valid[i]
      hits <- all_keys[startsWith(cx, all_keys)]
      if (length(hits) == 0L) NA_character_ else hits[which.max(nchar(hits))]
    }, character(1))

    records <- tibble::tibble(
      ID          = q_valid$ID,
      DX          = q_valid$DX,
      DX_TYPE     = q_valid$DX_TYPE,
      dx_date     = dx_date_valid,
      matched_key = matched_key
    )
    records <- records[!is.na(records$matched_key), , drop = FALSE]
  } else {
    records <- tibble::tibble(
      ID          = character(0),
      DX          = character(0),
      DX_TYPE     = character(0),
      dx_date     = as.Date(character(0)),
      matched_key = character(0)
    )
  }

  list(flags = flags, records = records)
}


#' Full-history drug exposure from raw CDM tables (Phase 199, D-02b)
#'
#' Searches PROCEDURES (HCPCS), PRESCRIBING (RxNorm + medication name),
#' MED_ADMIN (code + medication name) and DISPENSING (medication name) over ALL
#' dates for the cohort. No date window is applied. Columns that do not exist
#' in this extract are skipped (listed in a message); a query error is fatal.
#'
#' @param cohort_ids character vector of patient IDs
#' @param defs       named list (drug label -> list(hcpcs, rxnorm, names));
#'   default IMMUNE_DRUG_DEFS from R/00_config.R
#' @return tibble(ID, drug, source): one row per patient x drug x source
get_drug_exposure_ids <- function(cohort_ids, defs = IMMUNE_DRUG_DEFS) {
  opened_here <- FALSE
  if (!exists("pcornet_con", envir = .GlobalEnv) || !DBI::dbIsValid(pcornet_con)) {
    open_pcornet_con()
    opened_here <- TRUE
  }
  duckdb::duckdb_register(pcornet_con, "drx_cohort",
                          tibble::tibble(ID = unique(as.character(cohort_ids))))
  on.exit({
    try(duckdb::duckdb_unregister(pcornet_con, "drx_cohort"), silent = TRUE)
    if (opened_here) try(close_pcornet_con(), silent = TRUE)
  }, add = TRUE)

  flds     <- function(tbl) toupper(DBI::dbListFields(pcornet_con, tbl))
  sql_in   <- function(x) paste0("'", gsub("'", "''", toupper(x)), "'", collapse = ", ")
  sql_like <- function(col, words)
    paste0("lower(CAST(t.", col, " AS VARCHAR)) LIKE '%", tolower(words), "%'", collapse = " OR ")
  q_ids <- function(tbl, where) {
    DBI::dbGetQuery(pcornet_con, paste0(
      "SELECT DISTINCT t.ID FROM ", tbl, " t JOIN drx_cohort c ON c.ID = t.ID WHERE ", where))$ID
  }

  f_px <- flds("PROCEDURES"); f_rx <- flds("PRESCRIBING")
  f_ma <- flds("MED_ADMIN");  f_di <- flds("DISPENSING")
  rx_name_cols <- intersect(c("RAW_RX_MED_NAME", "RX_MED_NAME"), f_rx)
  ma_name_cols <- intersect(c("RAW_MEDADMIN_MED_NAME", "MEDADMIN_MED_NAME"), f_ma)
  di_name_cols <- intersect(c("RAW_DISPENSE_MED_NAME", "DISPENSE_MED_NAME"), f_di)
  message("  [get_drug_exposure_ids] name columns used: PRESCRIBING=",
          paste(c(rx_name_cols, "none")[1:max(1, length(rx_name_cols))], collapse = ","),
          "; MED_ADMIN=", paste(c(ma_name_cols, "none")[1:max(1, length(ma_name_cols))], collapse = ","),
          "; DISPENSING=", paste(c(di_name_cols, "none")[1:max(1, length(di_name_cols))], collapse = ","))

  out <- list()
  add <- function(ids, drug, source) {
    if (length(ids)) out[[length(out) + 1L]] <<-
        tibble::tibble(ID = as.character(ids), drug = drug, source = source)
  }

  for (drug in names(defs)) {
    d <- defs[[drug]]
    if ("PX" %in% f_px && length(d$hcpcs))
      add(q_ids("PROCEDURES", paste0("upper(trim(CAST(t.PX AS VARCHAR))) IN (", sql_in(d$hcpcs), ")")),
          drug, "PROCEDURES code")
    if ("RXNORM_CUI" %in% f_rx && length(d$rxnorm))
      add(q_ids("PRESCRIBING", paste0("trim(CAST(t.RXNORM_CUI AS VARCHAR)) IN (", sql_in(d$rxnorm), ")")),
          drug, "PRESCRIBING code")
    for (nc in rx_name_cols)
      add(q_ids("PRESCRIBING", sql_like(nc, d$names)), drug, "PRESCRIBING name")
    if ("MEDADMIN_CODE" %in% f_ma && length(c(d$rxnorm, d$hcpcs)))
      add(q_ids("MED_ADMIN", paste0("upper(trim(CAST(t.MEDADMIN_CODE AS VARCHAR))) IN (",
                                     sql_in(c(d$rxnorm, d$hcpcs)), ")")),
          drug, "MED_ADMIN code")
    for (nc in ma_name_cols)
      add(q_ids("MED_ADMIN", sql_like(nc, d$names)), drug, "MED_ADMIN name")
    for (nc in di_name_cols)
      add(q_ids("DISPENSING", sql_like(nc, d$names)), drug, "DISPENSING name")
  }

  if (!length(out))
    return(tibble::tibble(ID = character(0), drug = character(0), source = character(0)))
  dplyr::distinct(dplyr::bind_rows(out))
}


#' Build patient-level immune flags for Phase 199 (Rituximab/Methotrexate + qualifying diagnosis)
#'
#' Wraps \code{build_autoimmune_dx_flags(return_records = TRUE)} with IMMUNE_FLAG_DX_CODES,
#' adds drug exposure flags from canonicalized episode drug_names, and builds immune_flag_dx.
#'
#' @param ids                character vector of patient IDs
#' @param drug_names_by_patient tibble with columns patient_id and drug_names
#'   (canonicalized, semicolon-separated — from episodes_export after Section 4D cleanup).
#'   May hold several rows per patient; they are collapsed here.
#'   Drug tokens are matched EXACTLY against \code{drugs} / \code{brentuximab}.
#'   Name variants ("Methotrexate Sodium", "Rituximab (Truxima)", lowercase RxNorm
#'   names, ...) must therefore be mapped to these labels BEFORE calling: R/142
#'   does this with normalize_family_tokens() (case-insensitive prefix match on
#'   ^rituximab / ^methotrexate / ^brentuximab, D-02a). Passing raw drug_names
#'   undercounts the flags.
#' @param codes              Named list ($icd10, $icd9) for the immune flag diagnosis codes
#'   (default IMMUNE_FLAG_DX_CODES)
#' @param drugs              character(2): canonical label for c(Rituximab, Methotrexate)
#'   (default IMMUNE_FLAG_DRUGS). drugs[1] = Rituximab label, drugs[2] = Methotrexate label.
#' @param brentuximab        canonical label for Brentuximab (default BRENTUXIMAB_DRUG)
#' @param sentinel           Date; passed to build_autoimmune_dx_flags()
#' @param raw_history        logical (default TRUE). Phase 199 D-02b: drug exposure is
#'   the UNION of Gantt drug_names and get_drug_exposure_ids() (raw CDM, all dates).
#'   FALSE reproduces the episode-only behaviour.
#' @return tibble with one row per id: patient_id, immune_flag, ever_brentuximab,
#'   immune_flag_dx, has_rituximab, has_methotrexate, has_immune_flag_dx,
#'   qc_immune_dx_no_valid_date, plus QC columns *_gantt / *_raw for each drug.
#'   All logical columns are coerced to FALSE (no NA). attr(, "raw_exposure") holds
#'   the get_drug_exposure_ids() rows (ID, drug, source) for source QC.
build_immune_flags <- function(ids,
                               drug_names_by_patient,
                               codes      = IMMUNE_FLAG_DX_CODES,
                               drugs      = IMMUNE_FLAG_DRUGS,
                               brentuximab = BRENTUXIMAB_DRUG,
                               nivolumab   = "Nivolumab",
                               pembrolizumab = "Pembrolizumab",
                               sentinel   = SENTINEL_CUTOFF,
                               raw_history = TRUE,
                               aim_fn     = build_autoimmune_dx_flags) {

  # --- 1. Diagnosis flags (DuckDB query) ---
  aim_out <- aim_fn(ids, sentinel = sentinel, codes = codes,
                                       return_records = TRUE)
  aim_flags   <- aim_out$flags
  aim_records <- aim_out$records

  # Rename to immune-specific column names
  aim_flags <- aim_flags |>
    dplyr::rename(
      has_immune_flag_dx        = has_autoimmune_dx,
      qc_immune_dx_no_valid_date = qc_qualifying_no_valid_date
    ) |>
    dplyr::select(ID, has_immune_flag_dx, qc_immune_dx_no_valid_date)

  # --- 2. Drug exposure flags ---
  # drug_names_by_patient: distinct patient_id / drug_names; semicolon-separated tokens
  drug_flags <- drug_names_by_patient |>
    dplyr::group_by(patient_id) |>
    dplyr::summarise(
      all_drugs = paste(drug_names, collapse = ";"),
      .groups   = "drop"
    ) |>
    dplyr::mutate(
      tokens                 = strsplit(all_drugs, ";"),
      has_rituximab_gantt    = vapply(tokens, function(t) drugs[1]     %in% trimws(t), logical(1)),
      has_methotrexate_gantt = vapply(tokens, function(t) drugs[2]     %in% trimws(t), logical(1)),
      ever_brentuximab_gantt = vapply(tokens, function(t) brentuximab  %in% trimws(t), logical(1)),
      ever_nivolumab_gantt   = vapply(tokens, function(t) nivolumab    %in% trimws(t), logical(1)),
      ever_pembrolizumab_gantt = vapply(tokens, function(t) pembrolizumab %in% trimws(t), logical(1))
    ) |>
    dplyr::select(patient_id, has_rituximab_gantt, has_methotrexate_gantt, ever_brentuximab_gantt,
                  ever_nivolumab_gantt, ever_pembrolizumab_gantt)

  # --- 2b. Raw full-history exposure (D-02b) ---
  base <- tibble::tibble(patient_id = unique(as.character(ids)))
  if (raw_history) {
    raw_exp <- get_drug_exposure_ids(base$patient_id)
    raw_flags <- base |>
      dplyr::mutate(
        has_rituximab_raw      = patient_id %in% raw_exp$ID[raw_exp$drug == drugs[1]],
        has_methotrexate_raw   = patient_id %in% raw_exp$ID[raw_exp$drug == drugs[2]],
        ever_brentuximab_raw   = patient_id %in% raw_exp$ID[raw_exp$drug == brentuximab],
        ever_nivolumab_raw     = patient_id %in% raw_exp$ID[raw_exp$drug == nivolumab],
        ever_pembrolizumab_raw = patient_id %in% raw_exp$ID[raw_exp$drug == pembrolizumab]
      )
  } else {
    raw_exp <- tibble::tibble(ID = character(0), drug = character(0), source = character(0))
    raw_flags <- base |>
      dplyr::mutate(has_rituximab_raw = FALSE, has_methotrexate_raw = FALSE,
                    ever_brentuximab_raw = FALSE, ever_nivolumab_raw = FALSE,
                    ever_pembrolizumab_raw = FALSE)
  }

  # --- 3. Combine ---
  out <- base |>
    dplyr::left_join(
      aim_flags |> dplyr::rename(patient_id = ID),
      by = "patient_id"
    ) |>
    dplyr::left_join(drug_flags, by = "patient_id") |>
    dplyr::left_join(raw_flags, by = "patient_id") |>
    dplyr::mutate(
      dplyr::across(c(has_rituximab_gantt, has_methotrexate_gantt, ever_brentuximab_gantt,
                      ever_nivolumab_gantt, ever_pembrolizumab_gantt,
                      has_rituximab_raw, has_methotrexate_raw, ever_brentuximab_raw,
                      ever_nivolumab_raw, ever_pembrolizumab_raw,
                      has_immune_flag_dx, qc_immune_dx_no_valid_date),
                    ~ dplyr::coalesce(.x, FALSE)),
      has_rituximab      = has_rituximab_gantt      | has_rituximab_raw,
      has_methotrexate   = has_methotrexate_gantt   | has_methotrexate_raw,
      ever_brentuximab   = ever_brentuximab_gantt   | ever_brentuximab_raw,
      ever_nivolumab     = ever_nivolumab_gantt     | ever_nivolumab_raw,
      ever_pembrolizumab = ever_pembrolizumab_gantt | ever_pembrolizumab_raw,
      immune_flag = (has_rituximab | has_methotrexate) & has_immune_flag_dx
    )

  # --- 4. immune_flag_dx: plain-language labels for immune_flag = TRUE patients ---
  # Build a lookup from matched_key -> label (all keys across both systems)
  all_labels <- c(codes$icd10, codes$icd9)  # named vector: key -> label

  if (nrow(aim_records) > 0) {
    dx_labels <- aim_records |>
      dplyr::filter(!is.na(matched_key)) |>
      dplyr::mutate(label = all_labels[matched_key]) |>
      dplyr::filter(!is.na(label)) |>
      dplyr::group_by(ID) |>
      dplyr::summarise(
        immune_flag_dx = paste(sort(unique(label)), collapse = "; "),
        .groups = "drop"
      ) |>
      dplyr::rename(patient_id = ID)
  } else {
    dx_labels <- tibble::tibble(patient_id = character(0), immune_flag_dx = character(0))
  }

  out <- out |>
    dplyr::left_join(dx_labels, by = "patient_id") |>
    dplyr::mutate(
      immune_flag_dx = dplyr::if_else(immune_flag,
                                      dplyr::coalesce(immune_flag_dx, ""),
                                      "")
    )

  # Assertions
  stopifnot("build_immune_flags: duplicate patient_ids"   = !anyDuplicated(out$patient_id))
  stopifnot("build_immune_flags: immune_flag NA"          = !anyNA(out$immune_flag))
  stopifnot("build_immune_flags: ever_brentuximab NA"     = !anyNA(out$ever_brentuximab))
  stopifnot("build_immune_flags: ever_nivolumab NA"       = !anyNA(out$ever_nivolumab))
  stopifnot("build_immune_flags: ever_pembrolizumab NA"   = !anyNA(out$ever_pembrolizumab))

  res <- out |> dplyr::select(patient_id, immune_flag, ever_brentuximab, immune_flag_dx,
                               ever_nivolumab, ever_pembrolizumab,
                               has_rituximab, has_methotrexate, has_immune_flag_dx,
                               qc_immune_dx_no_valid_date,
                               has_rituximab_gantt, has_rituximab_raw,
                               has_methotrexate_gantt, has_methotrexate_raw,
                               ever_brentuximab_gantt, ever_brentuximab_raw,
                               ever_nivolumab_gantt, ever_nivolumab_raw,
                               ever_pembrolizumab_gantt, ever_pembrolizumab_raw)
  attr(res, "raw_exposure") <- raw_exp
  res
}

# ==============================================================================
# End of utils_doi.R
# ==============================================================================
