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

test_that("AGE_AT_DIAGNOSIS 200 is >89 and 999 is missing, never numeric", {
  r <- age_clean_tr_age(c(45, 200, 999, NA, -3, 95))
  expect_equal(r$tr_age_over89,  c(FALSE, TRUE, FALSE, FALSE, FALSE, TRUE))
  expect_equal(r$tr_age_missing, c(FALSE, FALSE, TRUE, TRUE, TRUE, FALSE))
  expect_equal(r$tr_age_num, c(45, NA, NA, NA, NA, NA))
})

test_that("age_category: levels, >89 never numeric, unknown", {
  f <- age_category(c(5, 20, 50, 70, NA, NA), c(FALSE, FALSE, FALSE, FALSE, TRUE, FALSE))
  expect_equal(as.character(f), c("0-17", "18-39", "40-64", "65-89", ">89", "Unknown"))
  expect_equal(levels(f), AGE_CAT_LEVELS)
  expect_error(age_category(95), "above 89")
})

test_that("assertion fires on numeric age above 89", {
  expect_error(age_assert_no_numeric_over89(c(40, 91)), "exceed 89")
  expect_true(age_assert_no_numeric_over89(c(40, 89, NA)))
})

dob  <- c("1960-06-15", "01JAN1900", "01JAN1900", "1900", "01JAN1900")
dxd  <- as.Date(c("2020-06-14", "2015-01-01", "2015-01-01", "2015-01-01", "2015-01-01"))
tr   <- c(NA, 60, 200, 999, NA)

test_that("option a: unmasked uses DOB; masked uses valid TR age, 200 -> >89, else >89", {
  r <- age_derive_dx(dob, dxd, tr, option = "a")
  expect_equal(r$age_at_dx, c(59L, 60L, NA, NA, NA))        # 59: birthday not yet reached
  expect_equal(as.character(r$age_cat), c("40-64", "40-64", ">89", ">89", ">89"))
  expect_equal(r$age_source, c("dob", "tr_age", "tr_200", "masked_dob_no_valid_tr_age", "masked_dob_no_valid_tr_age"))
  expect_equal(r$dob_masked, c(FALSE, TRUE, TRUE, TRUE, TRUE))
  expect_false(any(r$age_at_dx > 89, na.rm = TRUE))
})

test_that("option b: every masked DOB is >89", {
  r <- age_derive_dx(dob, dxd, tr, option = "b")
  expect_equal(as.character(r$age_cat), c("40-64", ">89", ">89", ">89", ">89"))
  expect_true(all(is.na(r$age_at_dx[2:5])))
})

test_that("age_option_diff counts patients whose category differs between a and b", {
  d <- age_option_diff(dob, dxd, tr)
  expect_equal(d$n_patients, 5L); expect_equal(d$n_masked, 4L); expect_equal(d$n_differ, 1L)
})

test_that("masked 1900 DOB never yields a 114-year numeric age; no-TR input works", {
  r <- age_derive_dx(rep("01JAN1900", 3), as.Date(rep("2014-05-05", 3)), option = "a")
  expect_true(all(is.na(r$age_at_dx)))
  expect_true(all(r$age_cat == ">89"))
})

test_that("unmasked DOB with calculated age > 89 stays categorical", {
  r <- age_derive_dx("1920-01-01", as.Date("2015-01-01"))
  expect_true(is.na(r$age_at_dx)); expect_equal(as.character(r$age_cat), ">89")
})

test_that("summary row suppresses 1-10", {
  s <- age_summary_row("after", c(rep(40, 20), NA, NA, NA), c(rep(FALSE, 20), TRUE, FALSE, FALSE))
  expect_equal(s$n_over_89, "<11"); expect_equal(s$n_missing, "<11"); expect_equal(s$max_numeric_age, 40)
  expect_equal(age_fmt_n(c(0, 11, 1234)), c("0", "11", "1,234"))
})
