# ==============================================================================
# utils_age_masking.R -- Phase 218 (AGE-02..AGE-05)
# Pure helpers (base R only). A masked date of birth or a masked TR age is never turned
# into a numeric age. DOB source of truth: DEMOGRAPHIC.BIRTH_DATE (probe 184).
#
# Mask conventions (DatasetCoverPage, brief Phase C):
#   DEMOGRAPHIC / TR1 / TR3 DOB = 01JAN1900; TR2 DOB = "1900" (possibly a bare year).
#   TR AGE_AT_DIAGNOSIS: 200 = ">89"; 999 = missing (TR3).
# Age categories: AGE_CAT_LEVELS. ">89" is a level, never a number.
# ==============================================================================

AGE_MASK_YEAR       <- 1900L
AGE_TR_CODE_OVER89  <- 200L
AGE_TR_CODE_MISSING <- 999L
AGE_CAT_LEVELS <- c("0-17", "18-39", "40-64", "65-89", ">89", "Unknown")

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

#' Classify TR AGE_AT_DIAGNOSIS. Returns data.frame(tr_age_num, tr_age_over89, tr_age_missing).
#' 200 -> over89; 999 / NA / negative -> missing; any other value > 89 -> over89 (never numeric).
age_clean_tr_age <- function(x) {
  v <- suppressWarnings(as.numeric(x))
  missing <- is.na(v) | v == AGE_TR_CODE_MISSING | v < 0
  over89  <- !missing & (v == AGE_TR_CODE_OVER89 | v > 89)
  num     <- ifelse(missing | over89, NA_real_, v)
  data.frame(tr_age_num = num, tr_age_over89 = over89, tr_age_missing = missing)
}

#' Categorical age. over89 flag wins; NA numeric and not over89 -> "Unknown".
age_category <- function(age_num, over89 = rep(FALSE, length(age_num))) {
  stopifnot(length(age_num) == length(over89))
  if (any(age_num > 89, na.rm = TRUE)) stop("[age] numeric age above 89 passed to age_category")
  out <- rep("Unknown", length(age_num))
  out[!is.na(age_num) & age_num >= 0  & age_num <= 17] <- "0-17"
  out[!is.na(age_num) & age_num >= 18 & age_num <= 39] <- "18-39"
  out[!is.na(age_num) & age_num >= 40 & age_num <= 64] <- "40-64"
  out[!is.na(age_num) & age_num >= 65 & age_num <= 89] <- "65-89"
  out[over89 %in% TRUE] <- ">89"
  factor(out, levels = AGE_CAT_LEVELS)
}

#' AGE-05 assertion: no numeric age above 89.
age_assert_no_numeric_over89 <- function(x) {
  n_bad <- sum(x > 89, na.rm = TRUE)
  if (n_bad > 0) stop("[age] ", n_bad, " derived numeric age(s) exceed 89; masked ages must stay categorical")
  invisible(TRUE)
}

#' Age at diagnosis from DEMOGRAPHIC.BIRTH_DATE with >89 masking (AGE-02..05, D-AGE-1).
#' @param dob     raw BIRTH_DATE (Date or character)
#' @param dx_date Date of diagnosis
#' @param tr_age  raw TR AGE_AT_DIAGNOSIS (optional; used only for masked-DOB patients, option "a")
#' @param option  "a" or "b" (default AGE_MASK_OPTION from R/00_config.R)
#' @return data.frame(dob_masked, age_at_dx (integer, never > 89), age_over89, age_cat, age_source)
age_derive_dx <- function(dob, dx_date, tr_age = NULL,
                          option = get0("AGE_MASK_OPTION", ifnotfound = "a")) {
  stopifnot(option %in% c("a", "b"), length(dob) == length(dx_date))
  n <- length(dob)
  masked <- age_dob_masked(dob)
  d      <- age_dob_to_date(dob)
  dx     <- as.Date(dx_date)
  calc   <- rep(NA_real_, n)
  ok <- !masked & !is.na(d) & !is.na(dx)
  if (any(ok)) {
    lt <- as.POSIXlt(d[ok]); lx <- as.POSIXlt(dx[ok])
    calc[ok] <- lx$year - lt$year - ((lx$mon < lt$mon) | (lx$mon == lt$mon & lx$mday < lt$mday))
  }
  calc[!is.na(calc) & calc < 0] <- NA_real_
  tr <- if (is.null(tr_age)) age_clean_tr_age(rep(NA_real_, n)) else age_clean_tr_age(tr_age)

  age <- rep(NA_real_, n); over <- rep(FALSE, n); src <- rep("unknown", n)
  # Unmasked DOB: DOB is the single source. A calculated age > 89 contradicts the mask rule;
  # it is shown as ">89", not as a number.
  u <- !masked & !is.na(calc)
  age[u]  <- ifelse(calc[u] > 89, NA_real_, calc[u])
  over[u] <- calc[u] > 89
  src[u]  <- ifelse(calc[u] > 89, "dob_over89", "dob")
  m <- masked
  if (option == "b") {
    over[m] <- TRUE; src[m] <- "masked_dob"
  } else {
    use_tr <- m & !is.na(tr$tr_age_num)
    age[use_tr] <- tr$tr_age_num[use_tr]; src[use_tr] <- "tr_age"
    tr200 <- m & !use_tr & tr$tr_age_over89
    over[tr200] <- TRUE; src[tr200] <- "tr_200"
    rest <- m & !use_tr & !tr200
    over[rest] <- TRUE; src[rest] <- "masked_dob_no_valid_tr_age"
  }
  out <- data.frame(dob_masked = masked, age_at_dx = as.integer(age), age_over89 = over,
                    age_cat = age_category(age, over), age_source = src,
                    stringsAsFactors = FALSE)
  age_assert_no_numeric_over89(out$age_at_dx)
  out
}

#' D-AGE-1 impact: patients whose age category differs between option a and option b.
age_option_diff <- function(dob, dx_date, tr_age) {
  a <- age_derive_dx(dob, dx_date, tr_age, option = "a")
  b <- age_derive_dx(dob, dx_date, tr_age, option = "b")
  list(n_patients = length(dob), n_masked = sum(a$dob_masked),
       n_differ = sum(as.character(a$age_cat) != as.character(b$age_cat)))
}

#' Count display: 1-10 -> "<11".
age_fmt_n <- function(n) {
  vapply(n, function(x) if (is.na(x)) NA_character_ else if (x >= 1 && x <= 10) "<11" else
    format(x, big.mark = ",", scientific = FALSE, trim = TRUE), character(1))
}

#' AGE-06 summary row: max numeric age, n over 89 (numeric or flagged), n missing.
age_summary_row <- function(label, age_num, over89 = rep(FALSE, length(age_num))) {
  data.frame(version = label,
             max_numeric_age = if (all(is.na(age_num))) NA_real_ else max(age_num, na.rm = TRUE),
             n_over_89 = age_fmt_n(sum(age_num > 89, na.rm = TRUE) + sum(over89 %in% TRUE)),
             n_missing = age_fmt_n(sum(is.na(age_num) & !(over89 %in% TRUE))),
             stringsAsFactors = FALSE)
}
