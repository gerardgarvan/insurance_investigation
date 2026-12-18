# ==============================================================================
# utils_age_masking.R -- Phase 218 (AGE-02..AGE-05; D-AGE-1 closed 2026-12-10)
# Pure helpers (base R only). DOB source of truth: DEMOGRAPHIC.BIRTH_DATE (probe 184).
#
# Age rule (analyst decision 2026-12-10, closes D-AGE-1): age comes from DEMOGRAPHIC.BIRTH_DATE only.
#   * Masked birth date (1900) -> the explicit number 90, a sentinel meaning "90 or older".
#   * Any derived or registry age from 90 to 120 is capped at 90. Derived ages below 0 or above 120
#     are missing. Registry age 200 is read as 90; 999 is missing.
#   * No age above 90 exists anywhere (age_assert_max_90()). A categorical age is not used now;
#     age_category() is kept available but unused.
# Mask conventions (DatasetCoverPage, brief Phase C):
#   DEMOGRAPHIC / TR1 / TR3 DOB = 01JAN1900; TR2 DOB = "1900" (possibly a bare year).
#   TR AGE_AT_DIAGNOSIS / DXAGE: 200 = 90 or older; 999 = missing.
# The former AGE_MASK_OPTION a/b switch is removed: the numeric-90 rule is the only behaviour.
# ==============================================================================

AGE_MASK_YEAR       <- 1900L
AGE_MASKED_VALUE    <- 90L     # stored age for a masked birth date; means 90 or older
AGE_CAP             <- 90L     # no age above this exists
AGE_TR_CODE_OVER89  <- 200L
AGE_TR_CODE_MISSING <- 999L
AGE_CAT_LEVELS <- c("0-17", "18-39", "40-64", "65-89", ">89", "Unknown")   # categorical helper, unused

#' Year of a DOB value that may be Date, "01JAN1900", "1900", "1900-01-01" or "19000101".
#' Unparseable or NA -> NA_integer_. (TR2 "1900" is read explicitly as a year.)
age_dob_year <- function(x) {
  if (inherits(x, "Date")) return(as.integer(format(x, "%Y")))
  s <- trimws(as.character(x))
  yr <- rep(NA_integer_, length(s))
  is_year <- grepl("^[0-9]{4}$", s)
  is_dmy  <- grepl("^[0-9]{1,2}[A-Za-z]{3}[0-9]{4}$", s)
  is_iso  <- grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}", s)
  is_comp <- grepl("^[0-9]{8}$", s)
  yr[is_year] <- as.integer(s[is_year])
  yr[is_dmy]  <- as.integer(sub("^[0-9]{1,2}[A-Za-z]{3}([0-9]{4})$", "\\1", s[is_dmy]))
  yr[is_iso]  <- as.integer(substr(s[is_iso], 1, 4))
  yr[is_comp] <- as.integer(substr(s[is_comp], 1, 4))
  yr
}

#' TRUE when DOB is the 1900 mask; NA / unparseable input -> FALSE.
age_dob_masked <- function(x) {
  yr <- age_dob_year(x)
  !is.na(yr) & yr == AGE_MASK_YEAR
}

#' Full Date for an unmasked DOB; masked, year-only and unparseable values -> NA.
age_dob_to_date <- function(x) {
  if (inherits(x, "Date")) {
    d <- x
  } else {
    s <- trimws(as.character(x))
    d <- as.Date(rep(NA_character_, length(s)))
    iso <- grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}", s)
    d[iso] <- as.Date(substr(s[iso], 1, 10))
    dmy <- grepl("^[0-9]{1,2}[A-Za-z]{3}[0-9]{4}$", s)
    if (any(dmy)) {
      mon <- match(toupper(sub("^[0-9]{1,2}([A-Za-z]{3}).*$", "\\1", s[dmy])), toupper(month.abb))
      day <- as.integer(sub("^([0-9]{1,2}).*$", "\\1", s[dmy]))
      yr  <- as.integer(sub("^.*([0-9]{4})$", "\\1", s[dmy]))
      d[dmy] <- as.Date(sprintf("%04d-%02d-%02d", yr, mon, day))
    }
  }
  d[age_dob_masked(x)] <- as.Date(NA)
  d
}


AGE_TR_MAX_PLAUSIBLE <- 120L   # age above this (other than registry 200 / 999) is not a real age

#' Classify a registry age (TR1 AGE_AT_DIAGNOSIS, TR2/TR3 DXAGE).
#' Returns data.frame(tr_age_num, tr_age_over89, tr_age_missing).
#' 200 -> 90; any value 90-120 -> 90 (capped); 999 / NA / negative / above 120 (other than 200) -> missing.
#' tr_age_over89 is TRUE when the age is 90 or older (tr_age_num is then 90).
#' Negative values (HiPerGator check 2026-12-10: two TUMOR_REGISTRY2 rows, two different values)
#' are not a code and are treated as missing, as are implausible values above 120.
age_clean_tr_age <- function(x) {
  v <- suppressWarnings(as.numeric(x))
  missing <- is.na(v) | v == AGE_TR_CODE_MISSING | v < 0 |
    (v > AGE_TR_MAX_PLAUSIBLE & v != AGE_TR_CODE_OVER89)
  over89  <- !missing & (v == AGE_TR_CODE_OVER89 | v > 89)
  num     <- ifelse(missing, NA_real_, ifelse(over89, as.numeric(AGE_CAP), v))
  data.frame(tr_age_num = num, tr_age_over89 = over89, tr_age_missing = missing)
}

#' Categorical age (kept available, currently unused). over89 flag wins; a numeric 90 is ">89";
#' NA numeric and not over89 -> "Unknown". Ages above 90 are refused.
age_category <- function(age_num, over89 = rep(FALSE, length(age_num))) {
  stopifnot(length(age_num) == length(over89))
  if (any(age_num > AGE_CAP, na.rm = TRUE)) stop("[age] numeric age above 90 passed to age_category")
  out <- rep("Unknown", length(age_num))
  out[!is.na(age_num) & age_num >= 0  & age_num <= 17] <- "0-17"
  out[!is.na(age_num) & age_num >= 18 & age_num <= 39] <- "18-39"
  out[!is.na(age_num) & age_num >= 40 & age_num <= 64] <- "40-64"
  out[!is.na(age_num) & age_num >= 65 & age_num <= 89] <- "65-89"
  out[!is.na(age_num) & age_num >= 90] <- ">89"
  out[over89 %in% TRUE] <- ">89"
  factor(out, levels = AGE_CAT_LEVELS)
}

#' AGE-05 assertion: no age exceeds 90 (90 is the sentinel for "90 or older").
age_assert_max_90 <- function(x) {
  n_bad <- sum(x > AGE_CAP, na.rm = TRUE)
  if (n_bad > 0) stop("[age] ", n_bad, " age value(s) exceed 90; ages of 90 or older are stored as 90")
  invisible(TRUE)
}

#' Uncapped age from a birth date at a reference date; NA when the birth date is masked,
#' year-only, unparseable or missing, or the reference date is missing. Negative values are returned.
#' fractional = FALSE: completed calendar years. fractional = TRUE: days / 365.25.
age_completed_years <- function(dob, ref_date, fractional = FALSE) {
  n   <- length(dob)
  ref <- as.Date(ref_date)
  if (length(ref) == 1L && n != 1L) ref <- rep(ref, n)
  stopifnot(length(ref) == n)
  d   <- age_dob_to_date(dob)
  out <- rep(NA_real_, n)
  ok  <- !is.na(d) & !is.na(ref)
  if (any(ok)) {
    if (fractional) {
      out[ok] <- as.numeric(ref[ok] - d[ok]) / 365.25
    } else {
      lt <- as.POSIXlt(d[ok]); lx <- as.POSIXlt(ref[ok])
      out[ok] <- lx$year - lt$year - ((lx$mon < lt$mon) | (lx$mon == lt$mon & lx$mday < lt$mday))
    }
  }
  out
}

#' THE age function (AGE-02..05). Numeric age from DEMOGRAPHIC.BIRTH_DATE at ref_date.
#'   masked birth date (and a non-missing ref_date) -> 90 (sentinel: 90 or older)
#'   derived age 90-120 -> 90; derived age below 0 or above 120 -> NA
#'   unparseable / missing birth date or missing ref_date -> NA
#' @param dob raw BIRTH_DATE (Date or character); @param ref_date Date (recycled when length 1)
#' @param fractional FALSE = completed years; TRUE = days / 365.25 (for models and floor() callers)
#' @return numeric vector, never above 90
age_from_dob <- function(dob, ref_date, fractional = FALSE) {
  ref <- as.Date(ref_date)
  if (length(ref) == 1L && length(dob) != 1L) ref <- rep(ref, length(dob))
  out <- age_completed_years(dob, ref, fractional)
  out[!is.na(out) & (out < 0 | out > AGE_TR_MAX_PLAUSIBLE)] <- NA_real_
  out[!is.na(out) & out >= AGE_CAP] <- as.numeric(AGE_CAP)
  out[age_dob_masked(dob) & !is.na(ref)] <- as.numeric(AGE_MASKED_VALUE)
  age_assert_max_90(out)
  out
}

#' Count display: 1-10 -> "<11".
age_fmt_n <- function(n) {
  vapply(n, function(x) if (is.na(x)) NA_character_ else if (x >= 1 && x <= 10) "<11" else
    format(x, big.mark = ",", scientific = FALSE, trim = TRUE), character(1))
}

#' AGE-06 summary row: max age, n above 89 (the sentinel 90 included), n equal to 90, n missing.
age_summary_row <- function(label, age_num) {
  data.frame(version = label,
             max_age = if (all(is.na(age_num))) NA_real_ else max(age_num, na.rm = TRUE),
             n_age_gt_89 = age_fmt_n(sum(age_num > 89, na.rm = TRUE)),
             n_age_equal_90 = age_fmt_n(sum(age_num == AGE_CAP, na.rm = TRUE)),
             n_missing = age_fmt_n(sum(is.na(age_num))),
             stringsAsFactors = FALSE)
}

# ------------------------------------------------------------------------------
# TUMOR_REGISTRY2 / TUMOR_REGISTRY3 BDATE (Phase 218 fix, HiPerGator checks 2026-12-09)
# BDATE holds a birth YEAR that the ingest read as a spreadsheet day count (origin 1899-12-30):
# every TR2 row shows year 1905 in DuckDB. The year is recovered as days since 1899-12-30.
# A recovered year of 1900 is the mask. A date or a day-level age is NEVER returned from this
# column; callers get a birth year (integer) and categorical >89 flags only.
# Ingest line: R/utils/utils_dates.R:114-119 (Attempt 4, Excel serial), called from
# R/01_load_pcornet.R:517-521. See 218-03-SUMMARY.md.
# ------------------------------------------------------------------------------
AGE_TR_BDATE_ORIGIN <- as.Date("1899-12-30")
AGE_TR_YEAR_MIN <- 1901L
AGE_TR_YEAR_MAX <- 2100L

#' Recover the birth year from a TR2/TR3 BDATE (Date as stored, or the numeric day count).
#' Returns data.frame(birth_year, birth_year_masked). Recovered 1900 -> masked, year NA.
#' Non-integer or out-of-range (outside 1901-2100) values -> year NA, not masked.
age_tr_birth_year <- function(x) {
  n <- if (inherits(x, "Date")) as.numeric(x - AGE_TR_BDATE_ORIGIN) else suppressWarnings(as.numeric(as.character(x)))
  n[!is.na(n) & n != round(n)] <- NA_real_
  masked <- !is.na(n) & n == AGE_MASK_YEAR
  valid  <- !is.na(n) & !masked & n >= AGE_TR_YEAR_MIN & n <= AGE_TR_YEAR_MAX
  data.frame(birth_year = ifelse(valid, as.integer(n), NA_integer_), birth_year_masked = masked)
}

#' Year-level >89 flags from a recovered birth year and a diagnosis date/year.
#' certain: year difference >= 91 (age is at least 90). possible: difference == 90 (age 89 or 90).
#' No numeric age is returned.
age_tr_year_band <- function(birth_year, dx) {
  dx_year <- if (inherits(dx, "Date")) as.integer(format(dx, "%Y")) else as.integer(dx)
  d <- dx_year - as.integer(birth_year)
  data.frame(over89_certain = !is.na(d) & d >= 91L, over89_possible = !is.na(d) & d == 90L)
}

#' Assertion: registry age is never computed from TR2/TR3 BDATE as a date. `source` is the column
#' an age was computed from; TR2/TR3 must use DXAGE (200 / 999 rules via age_clean_tr_age).
age_assert_no_tr_bdate_age <- function(table, source) {
  bad <- table %in% c("TUMOR_REGISTRY2", "TUMOR_REGISTRY3") & toupper(source) == "BDATE"
  if (any(bad)) stop("[AGE] age computed from ", paste(unique(table[bad]), collapse = ", "),
                     " BDATE as a date; use DXAGE (200 = >89, 999 = missing)")
  invisible(TRUE)
}

# ------------------------------------------------------------------------------
# Registry vs DEMOGRAPHIC birth-year conflict (D02 decided option B, 2026-12-18: reported, no rule applied)
# HiPerGator check 2026-12-10: registry age at diagnosis equals the DEMOGRAPHIC-derived age in
# 1,075 of 1,092 comparable records; the 10 that differ by more than 5 years have a registry birth year more than
# one year from the DEMOGRAPHIC birth year (7 TR1, 3 TR2). A patient with such a record is flagged
# tr_demo_dob_conflict. Compared per registry record:
#   TUMOR_REGISTRY1: year of DATE_OF_BIRTH.  TUMOR_REGISTRY2: birth year recovered from BDATE
#   (days since 1899-12-30, age_tr_birth_year()).  TUMOR_REGISTRY3: skipped.
# Masked years (1900) on either side are skipped. Years only: no date or age is returned.
# ------------------------------------------------------------------------------
AGE_DOB_CONFLICT_YEARS  <- 1L                      # conflict = year difference greater than this
AGE_DOB_CONFLICT_TABLES <- c("TUMOR_REGISTRY1", "TUMOR_REGISTRY2")

#' Per-record birth-year comparison.
#' @param id,table,dob  registry rows: patient ID, table name, raw DOB column
#'   (TR1 DATE_OF_BIRTH; TR2 BDATE as stored). Rows of other tables (TR3) are dropped.
#' @param demog_id,demog_dob DEMOGRAPHIC ID and BIRTH_DATE (first row per ID is used)
#' @return data.frame(ID, table, tr_year, dem_year, compared, conflict); years are integers, masked -> NA.
age_tr_demo_dob_records <- function(id, table, dob, demog_id, demog_dob) {
  stopifnot(length(id) == length(table), length(id) == length(dob), length(demog_id) == length(demog_dob))
  keep <- table %in% AGE_DOB_CONFLICT_TABLES
  id <- as.character(id)[keep]; table <- as.character(table)[keep]; dob <- dob[keep]
  tr_year <- rep(NA_integer_, length(id))
  t1 <- table == "TUMOR_REGISTRY1"; t2 <- table == "TUMOR_REGISTRY2"
  if (any(t1)) { y <- age_dob_year(dob[t1]); y[y == AGE_MASK_YEAR] <- NA_integer_; tr_year[t1] <- y }
  if (any(t2)) tr_year[t2] <- age_tr_birth_year(dob[t2])$birth_year
  dy <- age_dob_year(demog_dob); dy[!is.na(dy) & dy == AGE_MASK_YEAR] <- NA_integer_
  di <- as.character(demog_id)
  dem_year <- dy[match(id, di)]            # match() takes the first DEMOGRAPHIC row per ID
  compared <- !is.na(tr_year) & !is.na(dem_year)
  data.frame(ID = id, table = table, tr_year = tr_year, dem_year = dem_year, compared = compared,
             conflict = compared & abs(tr_year - dem_year) > AGE_DOB_CONFLICT_YEARS,
             stringsAsFactors = FALSE)
}

#' Patient IDs flagged tr_demo_dob_conflict (any compared registry record conflicts).
age_tr_demo_dob_conflict_ids <- function(rec) unique(rec$ID[rec$conflict %in% TRUE])

#' Counts by table plus an ANY row (distinct patients). Display columns use "<11" for 1-10.
#' @return data.frame(table, records_compared, records_conflict, patients_conflict, *_display)
age_tr_demo_dob_conflict_counts <- function(rec) {
  one <- function(tb, r) data.frame(table = tb, records_compared = sum(r$compared),
                                    records_conflict = sum(r$conflict),
                                    patients_conflict = length(unique(r$ID[r$conflict])),
                                    stringsAsFactors = FALSE)
  out <- do.call(rbind, c(lapply(AGE_DOB_CONFLICT_TABLES, function(tb) one(tb, rec[rec$table == tb, ])),
                          list(one("ANY (distinct patients)", rec))))
  out$records_compared_display <- age_fmt_n(out$records_compared)
  out$records_conflict_display <- age_fmt_n(out$records_conflict)
  out$patients_conflict_display <- age_fmt_n(out$patients_conflict)
  out
}

# ------------------------------------------------------------------------------
# Registry age at diagnosis vs age computed from DEMOGRAPHIC.BIRTH_DATE (Phase 218 consistency check)
# Registry age: TUMOR_REGISTRY1 AGE_AT_DIAGNOSIS; TUMOR_REGISTRY2 / 3 DXAGE. Computed age: completed
# years from DEMOGRAPHIC.BIRTH_DATE at the registry diagnosis date, uncapped. Bands are exclusive and
# assigned in this order: missing registry age, 200 / 999, negative or implausible, masked demographic
# date, missing (no usable demographic date or diagnosis date), then the four comparable bands.
# ------------------------------------------------------------------------------
AGE_CMP_BANDS <- c("same", "differs by 1 year", "differs by 2-5 years", "differs by more than 5 years",
                   "registry age 200 or 999", "registry age negative or implausible",
                   "demographic date masked, valid registry age", "missing")
AGE_CMP_COMPARABLE <- AGE_CMP_BANDS[1:4]
AGE_REGISTRY_TABLES <- c("TUMOR_REGISTRY1", "TUMOR_REGISTRY2", "TUMOR_REGISTRY3")

#' Per-record band. @param id,table,reg_age,dx_date registry rows; @param demog_id,demog_dob DEMOGRAPHIC
#' (first row per ID is used). @return data.frame(ID, table, band (factor over AGE_CMP_BANDS)).
age_registry_vs_demog <- function(id, table, reg_age, dx_date, demog_id, demog_dob) {
  n <- length(id)
  stopifnot(length(table) == n, length(reg_age) == n, length(dx_date) == n, length(demog_id) == length(demog_dob))
  v    <- suppressWarnings(as.numeric(reg_age))
  dob  <- demog_dob[match(as.character(id), as.character(demog_id))]   # NA when the ID has no row
  masked <- age_dob_masked(dob)
  calc <- age_completed_years(dob, dx_date)
  band <- rep(NA_character_, n)
  band[is.na(v)] <- "missing"
  code  <- !is.na(v) & v %in% c(AGE_TR_CODE_OVER89, AGE_TR_CODE_MISSING)
  bad   <- !is.na(v) & !code & (v < 0 | v > AGE_TR_MAX_PLAUSIBLE)
  valid <- !is.na(v) & !code & !bad
  band[code] <- "registry age 200 or 999"
  band[bad]  <- "registry age negative or implausible"
  band[valid & masked] <- "demographic date masked, valid registry age"
  band[valid & !masked & is.na(calc)] <- "missing"
  cmp <- valid & !masked & !is.na(calc)
  dif <- abs(v - calc)
  band[cmp & dif == 0] <- "same"
  band[cmp & dif > 0 & dif <= 1] <- "differs by 1 year"
  band[cmp & dif > 1 & dif <= 5] <- "differs by 2-5 years"
  band[cmp & dif > 5] <- "differs by more than 5 years"
  data.frame(ID = as.character(id), table = as.character(table),
             band = factor(band, levels = AGE_CMP_BANDS), stringsAsFactors = FALSE)
}

#' Display a block of counts that have a displayed total: 1-10 -> "<11"; when exactly one cell is
#' suppressed, the smallest displayed cell above 10 is also suppressed ("suppressed") so the total
#' does not give the small cell back.
age_suppress_block <- function(n) {
  out  <- age_fmt_n(n)
  supp <- !is.na(n) & n >= 1 & n <= 10
  if (sum(supp) == 1L) {
    cand <- which(!supp & !is.na(n) & n > 10)
    if (length(cand)) out[cand[which.min(n[cand])]] <- "suppressed"
  }
  out
}

#' Counts by table and band (rows and distinct patients) plus an ALL block. Each block has the four
#' comparable bands, a "comparable total" row (always shown, as a count or "<11"), and the other
#' bands. Display columns apply 1-10 -> "<11" and complementary suppression inside the comparable
#' bands. @return data.frame(table, band, records, patients, records_display, patients_display)
age_registry_vs_demog_counts <- function(rec) {
  block <- function(tb, r) {
    rows <- vapply(AGE_CMP_BANDS, function(b) sum(r$band == b), numeric(1))
    pats <- vapply(AGE_CMP_BANDS, function(b) length(unique(r$ID[r$band == b])), numeric(1))
    ct_r <- sum(rows[AGE_CMP_COMPARABLE])
    ct_p <- length(unique(r$ID[r$band %in% AGE_CMP_COMPARABLE]))
    bands <- c(AGE_CMP_COMPARABLE, "comparable total", setdiff(AGE_CMP_BANDS, AGE_CMP_COMPARABLE))
    rr <- c(rows[AGE_CMP_COMPARABLE], ct_r, rows[setdiff(AGE_CMP_BANDS, AGE_CMP_COMPARABLE)])
    pp <- c(pats[AGE_CMP_COMPARABLE], ct_p, pats[setdiff(AGE_CMP_BANDS, AGE_CMP_COMPARABLE)])
    rd <- age_fmt_n(rr); pd <- age_fmt_n(pp)
    rd[1:4] <- age_suppress_block(rr[1:4]); pd[1:4] <- age_suppress_block(pp[1:4])
    data.frame(table = tb, band = bands, records = as.numeric(rr), patients = as.numeric(pp),
               records_display = rd, patients_display = pd, stringsAsFactors = FALSE)
  }
  do.call(rbind, c(lapply(AGE_REGISTRY_TABLES, function(tb) block(tb, rec[rec$table == tb, ])),
                   list(block("ALL", rec))))
}
