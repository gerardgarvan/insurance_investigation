# Phase 218: tests for R/utils/utils_age_masking.R (synthetic data only)
source(file.path(here::here(), "R", "utils", "utils_age_masking.R"), local = TRUE)

test_that("dob_masked: all mask formats, incl. TR2 bare year", {
  x <- c("01JAN1900", "1900", "1900-01-01", "19000101", "15MAR1950", "1950", NA, "", "junk")
  expect_equal(age_dob_masked(x), c(TRUE, TRUE, TRUE, TRUE, FALSE, FALSE, FALSE, FALSE, FALSE))
  expect_equal(age_dob_masked(as.Date(c("1900-01-01", "1950-03-15", NA))), c(TRUE, FALSE, FALSE))
})

test_that("masked and year-only DOB never become a Date", {
  d <- age_dob_to_date(c("01JAN1900", "1900", "1950", "15MAR1950", "1950-03-15"))
  expect_true(all(is.na(d[1:3])))
  expect_equal(d[4:5], as.Date(c("1950-03-15", "1950-03-15")))
})

test_that("registry age: 200 is 90, 999 is missing, 90-120 capped at 90", {
  r <- age_clean_tr_age(c(45, 200, 999, NA, -3, 95, 90, 89, 120, 121))
  expect_equal(r$tr_age_num, c(45, 90, NA, NA, NA, 90, 90, 89, 90, NA))
  expect_equal(r$tr_age_over89,  c(FALSE, TRUE, FALSE, FALSE, FALSE, TRUE, TRUE, FALSE, TRUE, FALSE))
  expect_equal(r$tr_age_missing, c(FALSE, FALSE, TRUE, TRUE, TRUE, FALSE, FALSE, FALSE, FALSE, TRUE))
})

test_that("age_category (kept, unused): levels, 90 is >89, ages above 90 refused", {
  f <- age_category(c(5, 20, 50, 70, NA, NA, 90), c(FALSE, FALSE, FALSE, FALSE, TRUE, FALSE, FALSE))
  expect_equal(as.character(f), c("0-17", "18-39", "40-64", "65-89", ">89", "Unknown", ">89"))
  expect_equal(levels(f), AGE_CAT_LEVELS)
  expect_error(age_category(95), "above 90")
})

test_that("assertion: no age exceeds 90", {
  expect_error(age_assert_max_90(c(40, 91)), "exceed 90")
  expect_true(age_assert_max_90(c(40, 89, 90, NA)))
  expect_false(exists("age_assert_no_numeric_over89"))
})

test_that("age_from_dob: masked -> 90; unmasked completed years; 90-120 capped at 90; >120, negative -> NA", {
  dob <- c("1960-06-15", "01JAN1900", "1900", "1900-01-01", "1920-01-01", "1850-01-01", "2020-01-01", NA, "junk", "1950")
  dx  <- as.Date("2020-06-14")
  a <- age_from_dob(dob, dx)
  expect_equal(a, c(59, 90, 90, 90, 90, NA, 0, NA, NA, NA))   # 59: birthday not reached; year-only DOB is unusable
  expect_false(any(a > 90, na.rm = TRUE))
})

test_that("age_from_dob: masked needs a reference date; recycling; Date input", {
  expect_equal(age_from_dob(as.Date(c("1900-01-01", "1960-01-01")), as.Date(c("2015-01-01", NA))), c(90, NA))
  expect_equal(age_from_dob(c("01JAN1900", "01JAN1900"), as.Date("2015-01-01")), c(90, 90))
  expect_equal(age_from_dob(as.Date("1960-06-15"), as.Date("2020-06-15")), 60)
})

test_that("age_from_dob: derived age at exactly 90 and 91 is 90; 89 stays 89", {
  expect_equal(age_from_dob(as.Date(c("1930-01-01", "1929-01-01", "1931-01-02")), as.Date("2020-01-01")), c(90, 90, 88))
  expect_equal(age_from_dob(as.Date("1930-01-02"), as.Date("2020-01-01")), 89)
})

test_that("age_from_dob fractional: days / 365.25, masked 90, capped at 90 (floor reproduces the old gantt value)", {
  d <- as.Date("1960-06-15"); x <- as.Date("2020-06-14")
  expect_equal(age_from_dob(d, x, fractional = TRUE), as.numeric(x - d) / 365.25)
  expect_equal(floor(age_from_dob(d, x, fractional = TRUE)),
               floor(as.numeric(difftime(x, d, units = "days")) / 365.25))
  expect_equal(age_from_dob(c(as.Date("1900-01-01"), as.Date("1910-01-01")), x, fractional = TRUE), c(90, 90))
})

test_that("masked 1900 DOB never yields a 114-year numeric age", {
  expect_equal(age_from_dob(rep("01JAN1900", 3), as.Date(rep("2014-05-05", 3))), c(90, 90, 90))
})

test_that("summary row: 90 counted, 1-10 suppressed", {
  s <- age_summary_row("after", c(rep(40, 20), rep(90, 5), NA, NA, NA))
  expect_equal(s$n_age_gt_89, "<11"); expect_equal(s$n_age_equal_90, "<11"); expect_equal(s$n_missing, "<11")
  expect_equal(s$max_age, 90)
  expect_equal(age_fmt_n(c(0, 11, 1234)), c("0", "11", "1,234"))
})

test_that("no other age function or option switch remains", {
  expect_false(exists("age_derive_dx")); expect_false(exists("age_option_diff"))
})

# ---- registry age vs DEMOGRAPHIC-derived age (consistency check) ----
test_that("registry vs demographic bands", {
  id  <- letters[1:12]
  tab <- rep("TUMOR_REGISTRY1", 12)
  reg <- c(60, 61, 63, 70, 200, 999, -3, 130, 55, NA, 60, 95)
  dx  <- as.Date(rep("2020-06-14", 12))
  dem_id  <- letters[1:12]
  dem_dob <- c("1960-06-15", "1960-06-15", "1960-06-15", "1960-06-15", "1960-06-15", "1960-06-15", "1960-06-15",
               "1960-06-15", "01JAN1900", "1960-06-15", NA, "1925-01-01")
  r <- age_registry_vs_demog(id, tab, reg, dx, dem_id, dem_dob)
  # a: DOB 1960-06-15 at 2020-06-14 is 59, registry 60 -> differs by 1 (not same)
  expect_equal(as.character(r$band), c("differs by 1 year", "differs by 2-5 years", "differs by 2-5 years",
    "differs by more than 5 years", "registry age 200 or 999", "registry age 200 or 999",
    "registry age negative or implausible", "registry age negative or implausible",
    "demographic date masked, valid registry age", "missing", "missing", "same"))
  expect_equal(levels(r$band), AGE_CMP_BANDS)
})

test_that("registry vs demographic: unknown ID and missing dx date are missing; first demographic row used", {
  r <- age_registry_vs_demog(c("x", "a", "a"), rep("TUMOR_REGISTRY2", 3), c(59, 59, 59),
                             as.Date(c("2020-06-14", NA, "2020-06-14")), c("a", "a"), c("1960-06-15", "1900"))
  expect_equal(as.character(r$band), c("missing", "missing", "same"))
})

test_that("registry vs demographic counts: totals, <11 and complementary suppression", {
  n <- 40
  rec <- data.frame(ID = as.character(seq_len(n)), table = "TUMOR_REGISTRY1",
                    band = factor(c(rep("same", 30), rep("differs by 1 year", 5), rep("differs by 2-5 years", 3),
                                    rep("differs by more than 5 years", 2)), levels = AGE_CMP_BANDS))
  k <- age_registry_vs_demog_counts(rec); t1 <- k[k$table == "TUMOR_REGISTRY1", ]
  expect_equal(t1$records[t1$band == "comparable total"], 40)
  expect_equal(t1$records_display[t1$band == "comparable total"], "40")
  expect_equal(t1$records_display[t1$band == "differs by 1 year"], "<11")
  expect_equal(t1$records_display[t1$band == "same"], "30")        # more than one cell suppressed: no extra
  expect_equal(k$records[k$table == "ALL" & k$band == "same"], 30)
  expect_equal(nrow(k[k$table == "TUMOR_REGISTRY3", ]), length(AGE_CMP_BANDS) + 1L)
  # exactly one suppressed cell: the smallest displayed other cell is also suppressed
  expect_equal(age_suppress_block(c(30, 15, 5, 40)), c("30", "suppressed", "<11", "40"))
  expect_equal(age_suppress_block(c(30, 15, 20, 40)), c("30", "15", "20", "40"))
})

# ---- TR2/TR3 BDATE: birth year stored as a spreadsheet day count (fix 2026-12-09) ----
test_that("age_tr_birth_year recovers the year from days since 1899-12-30", {
  x <- as.Date("1899-12-30") + c(1950L, 1943L, 1900L, 2005L)
  expect_true(all(format(x, "%Y")[1:2] == "1905"))
  r <- age_tr_birth_year(x)
  expect_equal(r$birth_year, c(1950L, 1943L, NA, 2005L))
  expect_equal(r$birth_year_masked, c(FALSE, FALSE, TRUE, FALSE))
})

test_that("age_tr_birth_year: NA, numeric day count and out-of-range input", {
  r <- age_tr_birth_year(c(1960, 1900, NA, 1850, 2500, 1960.5))
  expect_equal(r$birth_year, c(1960L, NA, NA, NA, NA, NA))
  expect_equal(r$birth_year_masked, c(FALSE, TRUE, FALSE, FALSE, FALSE, FALSE))
  expect_equal(nrow(age_tr_birth_year(as.Date(NA))), 1L)
  expect_true(is.na(age_tr_birth_year(as.Date(NA))$birth_year))
})

test_that("age_tr_birth_year never returns a Date or a day-level age", {
  r <- age_tr_birth_year(as.Date("1899-12-30") + 1950L)
  expect_true(is.integer(r$birth_year)); expect_false(inherits(r$birth_year, "Date"))
  expect_equal(names(r), c("birth_year", "birth_year_masked"))
})

test_that("age_tr_year_band: certain / possible >89 are flags, 1-year ambiguity kept", {
  b <- age_tr_year_band(c(1920L, 1925L, 1924L, NA), as.Date(rep("2015-06-01", 4)))
  expect_equal(b$over89_certain,  c(TRUE, FALSE, TRUE, FALSE))
  expect_equal(b$over89_possible, c(FALSE, TRUE, FALSE, FALSE))
})

test_that("assertion: no age from TR2/TR3 BDATE", {
  expect_silent(age_assert_no_tr_bdate_age(c("TUMOR_REGISTRY1", "TUMOR_REGISTRY2"), c("DATE_OF_BIRTH", "DXAGE")))
  expect_error(age_assert_no_tr_bdate_age("TUMOR_REGISTRY2", "BDATE"), "DXAGE")
  expect_error(age_assert_no_tr_bdate_age("TUMOR_REGISTRY3", "bdate"), "DXAGE")
})

test_that("no R script outside the ingest, probes and R/218 reads BDATE", {
  root <- here::here("R")
  fs <- list.files(root, pattern = "[.]R$", full.names = TRUE, recursive = TRUE)
  fs <- fs[!grepl("[.]planning|worktrees", fs)]
  allowed <- c("01_load_pcornet.R", "90_diagnostics.R", "91_data_quality_summary.R",
               "utils_schema_probe.R", "utils_age_masking.R", "218_dob_age_masking_audit.R",
               "utils_hl_dx_date.R",   # utils_hl_dx_date.R: dob-conflict loader passes BDATE to age_tr_birth_year() only
               # Phase 218.1: the DOB discrepancy table compares registry birth years; BDATE is read as a year only
               "218_1_dob_discrepancy_table.R", "utils_dob_discrepancy.R")
  hit <- vapply(fs, function(f) any(grepl("BDATE", readLines(f, warn = FALSE), fixed = TRUE)), logical(1))
  expect_equal(sort(setdiff(basename(fs[hit]), allowed)), character(0))
})
