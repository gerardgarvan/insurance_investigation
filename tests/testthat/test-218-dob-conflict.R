# Phase 218 addition: registry age cleaning and tr_demo_dob_conflict (proposed rule). Synthetic data only.
source(file.path(here::here(), "R", "utils", "utils_age_masking.R"), local = TRUE)

test_that("registry age: negative and above 120 (other than 200 / 999) are missing", {
  r <- age_clean_tr_age(c(-3, -17, 121, 150, 500, 120, 90, 89, 200, 999, NA))
  expect_equal(r$tr_age_missing, c(TRUE, TRUE, TRUE, TRUE, TRUE, FALSE, FALSE, FALSE, FALSE, TRUE, TRUE))
  expect_equal(r$tr_age_over89,  c(FALSE, FALSE, FALSE, FALSE, FALSE, TRUE, TRUE, FALSE, TRUE, FALSE, FALSE))
  expect_equal(r$tr_age_num, c(rep(NA_real_, 7), 89, NA, NA, NA))
  expect_false(any(r$tr_age_over89 & r$tr_age_missing))
})

test_that("age_derive_dx: implausible registry age on a masked DOB is not used", {
  r <- age_derive_dx("01JAN1900", as.Date("2015-01-01"), tr_age = 130, option = "a")
  expect_equal(r$age_source, "masked_dob_no_valid_tr_age")
  expect_true(r$age_over89)
  r2 <- age_derive_dx("01JAN1900", as.Date("2015-01-01"), tr_age = -4, option = "a")
  expect_equal(r2$age_source, "masked_dob_no_valid_tr_age")
})

# TR2 BDATE is a day count from 1899-12-30: year 1950 -> 1950 days.
tr2 <- function(y) as.Date("1899-12-30") + y
rec <- age_tr_demo_dob_records(
  id    = c("a", "b", "c", "d", "e", "e", "f", "g", "h", "z"),
  table = c("TUMOR_REGISTRY1", "TUMOR_REGISTRY1", "TUMOR_REGISTRY2", "TUMOR_REGISTRY1", "TUMOR_REGISTRY1",
            "TUMOR_REGISTRY2", "TUMOR_REGISTRY3", "TUMOR_REGISTRY1", "TUMOR_REGISTRY2", "TUMOR_REGISTRY1"),
  dob   = c("1961-01-01", "1965-01-01", NA, "1930-01-01", "01JAN1900", NA, "1990-01-01", "1990-01-01", NA, "1950-01-01"),
  demog_id  = c("a", "b", "c", "d", "e", "f", "g", "h"),
  demog_dob = c("1960-05-05", "1960-05-05", "1960-05-05", "01JAN1900", "1960-05-05", "1960-05-05", NA, "1960-05-05"))

test_that("conflict: TR1 year difference over one year flags; one year does not", {
  expect_false(rec$conflict[rec$ID == "a"])   # 1961 vs 1960
  expect_true(rec$conflict[rec$ID == "b"])    # 1965 vs 1960
})

test_that("conflict: masked years, missing DEMOGRAPHIC, unknown ID and TR3 are never compared", {
  expect_false(rec$compared[rec$ID == "d"])                                   # DEMOGRAPHIC masked
  expect_false(rec$compared[rec$ID == "e" & rec$table == "TUMOR_REGISTRY1"])  # TR1 masked 1900
  expect_false(any(rec$table == "TUMOR_REGISTRY3"))                           # TR3 dropped
  expect_false(rec$compared[rec$ID == "g"])                                   # DEMOGRAPHIC NA
  expect_false(rec$compared[rec$ID == "z"])                                   # not in DEMOGRAPHIC
  expect_false(any(rec$conflict[rec$ID %in% c("d", "e", "g", "z")]))
})

test_that("conflict: TR2 birth year recovered from the day count", {
  r2 <- age_tr_demo_dob_records(c("a", "b", "c"), rep("TUMOR_REGISTRY2", 3),
                                tr2(c(1960, 1975, 1900)), c("a", "b", "c"), rep("1960-05-05", 3))
  expect_equal(r2$tr_year, c(1960L, 1975L, NA))
  expect_equal(r2$conflict, c(FALSE, TRUE, FALSE))   # 1900 = mask -> skipped
  expect_equal(r2$dem_year, rep(1960L, 3))
})

test_that("conflict ids and counts by table, 1-10 shown as <11", {
  expect_equal(sort(age_tr_demo_dob_conflict_ids(rec)), "b")
  cn <- age_tr_demo_dob_conflict_counts(rec)
  expect_equal(cn$table, c("TUMOR_REGISTRY1", "TUMOR_REGISTRY2", "ANY (distinct patients)"))
  expect_equal(cn$patients_conflict, c(1L, 0L, 1L))
  expect_equal(cn$patients_conflict_display, c("<11", "0", "<11"))
  expect_equal(cn$records_conflict_display[1], "<11")
  big <- age_tr_demo_dob_records(sprintf("p%03d", 1:12), rep("TUMOR_REGISTRY1", 12), rep("1970-01-01", 12),
                                 sprintf("p%03d", 1:12), rep("1950-01-01", 12))
  expect_equal(age_tr_demo_dob_conflict_counts(big)$patients_conflict_display[1], "12")
})

test_that("conflict helper returns years only, never a date or an age", {
  expect_true(all(vapply(rec[c("tr_year", "dem_year")], is.integer, logical(1))))
  expect_false(any(c("dob", "age") %in% names(rec)))
})

test_that("conflict helper handles empty input", {
  e <- age_tr_demo_dob_records(character(), character(), character(), "a", "1960-01-01")
  expect_equal(nrow(e), 0L)
  expect_equal(length(age_tr_demo_dob_conflict_ids(e)), 0L)
  expect_equal(age_tr_demo_dob_conflict_counts(e)$patients_conflict, c(0L, 0L, 0L))
})
