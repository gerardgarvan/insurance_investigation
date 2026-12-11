# Phase 219.4 (D10 = A): population-weighted ZIP5 ADI builder and tier-4 consumer. Synthetic data only.
if (!exists("adi_build_zip5_weighted")) suppressMessages(source(here::here("R", "00_config.R")))

BG_A <- "010010201001"; BG_B <- "010010201002"; BG_C <- "010010201003"; BG_D <- "010010201004"
BG_E <- "010010201005"; BG_F <- "010010201006"; BG_G <- "010010201007"
zip9_df <- data.frame(
  zip9 = c("100010001", "100010002", "100010003", "100010004",     # 10001: A,A,B (split), C (suppressed)
           "100020001", "100020002", "100020003", "100020004",     # 10002: B (split), D x3
           "100030001", "100030002",                               # 10003: PO box only, no block group
           "100040001", "100040002",                               # 10004: E usable, F suppressed (low coverage)
           "100050001", "100050002"),                              # 10005: one block group, rank 55 mixed with PH
  bg_geoid = c(BG_A, BG_A, BG_B, BG_C, BG_B, BG_D, BG_D, BG_D, NA, NA, BG_E, BG_F, BG_G, BG_G),
  ADI_NATRANK = c("40", "40", "60", "GQ", "60", "80", "80", "80", "P", "P", "20", "QDI", "55", "PH"),
  stringsAsFactors = FALSE)
bgpop <- data.frame(geoid = c(BG_A, BG_B, BG_C, BG_D, BG_E, BG_F, BG_G), pop = c(1000, 2000, 500, 300, 100, 900, 50))
cols <- list(zip9 = "zip9", geoid = "bg_geoid", natrank = "ADI_NATRANK")

built <- local({
  skip_if_not_installed("duckdb")
  con <- DBI::dbConnect(duckdb::duckdb()); on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  DBI::dbWriteTable(con, "t_zip9", zip9_df)
  adi_build_zip5_weighted(con, "t_zip9", cols, bgpop, floor = 0.80)
})
row_of <- function(z, m) built[built$ZIP5 == z & built$weight_method == m, ]

test_that("every ZIP5 gets one row per weight method", {
  skip_if_not_installed("duckdb")
  expect_equal(nrow(built), 5L * 3L)
  expect_false(anyDuplicated(built[, c("ZIP5", "weight_method")]) > 0)
})

test_that("block group split across two ZIP5s: whole population vs apportioned vs address count", {
  skip_if_not_installed("duckdb")
  r <- row_of("10001", "pop_whole")
  expect_equal(r$adi_natrank_wmean, (1000 * 40 + 2000 * 60) / 3000)
  expect_equal(r$adi_natrank_wmedian, 60)
  expect_equal(r$w_total, 3500); expect_equal(r$w_usable, 3000)
  r <- row_of("10001", "pop_apport")           # B has one record in each ZIP5 -> half its population
  expect_equal(r$adi_natrank_wmean, (1000 * 40 + 1000 * 60) / 2000)
  expect_equal(r$w_total, 2500)
  r <- row_of("10001", "addresses")
  expect_equal(r$adi_natrank_wmean, (2 * 40 + 60) / 3); expect_equal(r$adi_natrank_wmedian, 40)
  expect_equal(c(r$n_bg, r$n_bg_usable, r$n_zip9), c(3L, 2L, 4L))
  r <- row_of("10002", "pop_whole")
  expect_equal(r$adi_natrank_wmean, (2000 * 60 + 300 * 80) / 2300)
})

test_that("suppressed block group is dropped from numerator and denominator but lowers coverage", {
  skip_if_not_installed("duckdb")
  r <- row_of("10001", "pop_whole")
  expect_equal(r$coverage, 3000 / 3500); expect_false(r$low_coverage)
  expect_true(row_of("10001", "addresses")$low_coverage)         # 3 of 4 records = 0.75 < 0.80
  expect_false(row_of("10001", "pop_apport")$low_coverage)       # 2000 / 2500 = 0.80, not below the floor
})

test_that("PO-box-only ZIP5 has no usable weight and no weighted value", {
  skip_if_not_installed("duckdb")
  for (m in c("pop_whole", "pop_apport")) {
    r <- row_of("10003", m)
    expect_true(is.na(r$adi_natrank_wmean)); expect_true(is.na(r$coverage)); expect_true(r$low_coverage)
  }
  r <- row_of("10003", "addresses")
  expect_true(is.na(r$adi_natrank_wmean)); expect_equal(r$coverage, 0); expect_true(r$low_coverage)
})

test_that("low coverage is flagged and the value is still reported", {
  skip_if_not_installed("duckdb")
  r <- row_of("10004", "pop_whole")
  expect_equal(r$coverage, 0.1); expect_true(r$low_coverage); expect_equal(r$adi_natrank_wmean, 20)
})

test_that("a cell mixing a numeric rank with a code keeps the numeric rank; the record still counts in the weight", {
  skip_if_not_installed("duckdb")
  r <- row_of("10005", "addresses")
  expect_equal(r$adi_natrank_wmean, 55); expect_equal(r$w_total, 2); expect_equal(r$coverage, 1)
})

test_that("GEOID is built from state, county, tract and block-group parts and padded", {
  df <- data.frame(GISJOIN = c("G1", "G2", "G3"), STATEA = c("01", "1", "06"), COUNTYA = c("001", "1", "037"),
                   TRACTA = c("020100", "20100", "123456"), BLKGRPA = c("1", "2", "x"), U7B001 = c("1,234", "88", "5"),
                   stringsAsFactors = FALSE)
  g <- adi_nhgis_geoid_pop(df, "U7B001")
  expect_equal(g$geoid, c("010010201001", "010010201002"))     # bad block-group part dropped
  expect_equal(g$pop, c(1234, 88))
  expect_error(adi_nhgis_geoid_pop(rbind(df[1, ], df[1, ]), "U7B001"), "more than one row")
  expect_error(adi_nhgis_geoid_pop(df[, -2], "U7B001"), "lacks column")
})

test_that("population column resolution: one candidate resolves, several stop and list names", {
  nms <- c("GISJOIN", "YEAR", "STATE", "STATEA", "COUNTYA", "TRACTA", "BLKGRPA", "U7B001")
  expect_equal(adi_resolve_nhgis_pop_col(nms), "U7B001")
  expect_equal(adi_resolve_nhgis_pop_col(c(nms, "U7B002", "U7B009")), "U7B001")           # U7B series: default total population
  expect_error(adi_resolve_nhgis_pop_col(c(nms[-8], "X001", "X002")), "exactly one population column.*X001, X002")
  expect_equal(adi_resolve_nhgis_pop_col(c(nms, "U7B002"), override = "U7B002"), "U7B002")
  expect_error(adi_resolve_nhgis_pop_col(nms, override = "nope"), "not a column")
})

test_that("parquet column resolution stops listing the names when it cannot resolve", {
  expect_equal(unlist(adi_resolve_parquet_cols(c("zip9", "bg_geoid", "adi_natrank", "state"))), c(zip9 = "zip9", geoid = "bg_geoid", natrank = "adi_natrank"))
  expect_error(adi_resolve_parquet_cols(c("zip9", "bg_geoid", "foo")), "national rank|natrank.*Available: zip9, bg_geoid, foo")
})

med <- data.frame(ZIP5 = c("10001", "10002", "10003", "10004", "10009"), adi_natrank_median = c(50, 70, 30, 25, NA))
wtd <- data.frame(ZIP5 = rep(c("10001", "10002", "10003", "10004"), 2),
                  weight_method = rep(c("pop_whole", "addresses"), each = 4),
                  adi_natrank_wmean = c(53, 62, NA, 20, 46, 75, NA, 20),
                  low_coverage = c(FALSE, FALSE, TRUE, TRUE, TRUE, FALSE, TRUE, TRUE), stringsAsFactors = FALSE)

test_that("consumer, method median: every value is the unweighted median (reproduces delivered values)", {
  x <- adi_zip5_fallback_lookup(med, wtd, "median", "median")
  expect_equal(x$adi_natrank_zip5, med$adi_natrank_median)
  expect_equal(x$adi_natrank_zip5_median, med$adi_natrank_median)
  expect_true(all(x$adi_zip5_source == ADI_SRC_MED_CONFIG))
})

test_that("consumer, pop_whole_wmean with low-coverage rule median", {
  x <- adi_zip5_fallback_lookup(med, wtd, "pop_whole_wmean", "median")
  expect_equal(x$adi_natrank_zip5, c(53, 62, 30, 25, NA))
  expect_equal(x$adi_zip5_source, c(ADI_SRC_WEIGHTED, ADI_SRC_WEIGHTED, ADI_SRC_MED_NOWT, ADI_SRC_MED_LOWCOV, ADI_SRC_MED_NOWT))
  expect_equal(x$adi_natrank_zip5_median, med$adi_natrank_median)   # compatibility column unchanged
})

test_that("consumer, low-coverage rule na", {
  x <- adi_zip5_fallback_lookup(med, wtd, "pop_whole_wmean", "na")
  expect_equal(x$adi_natrank_zip5, c(53, 62, NA, NA, NA))
  expect_equal(x$adi_zip5_source, c(ADI_SRC_WEIGHTED, ADI_SRC_WEIGHTED, ADI_SRC_NA_NOWT, ADI_SRC_NA_LOWCOV, ADI_SRC_NA_NOWT))
})

test_that("consumer, addresses_wmean uses its own rows; pop_apport absent from the file means no weighted value", {
  x <- adi_zip5_fallback_lookup(med, wtd, "addresses_wmean", "median")
  expect_equal(x$adi_natrank_zip5, c(50, 75, 30, 25, NA))   # 10001 low coverage under addresses -> median kept
  expect_equal(x$adi_zip5_source[1:2], c(ADI_SRC_MED_LOWCOV, ADI_SRC_WEIGHTED))
  y <- adi_zip5_fallback_lookup(med, wtd, "pop_apport_wmean", "median")
  expect_true(all(y$adi_zip5_source == ADI_SRC_MED_NOWT)); expect_equal(y$adi_natrank_zip5, med$adi_natrank_median)
  z <- adi_zip5_fallback_lookup(med, NULL, "pop_whole_wmean", "median")
  expect_true(all(z$adi_zip5_source == ADI_SRC_MED_NOWT))
})

test_that("config defaults", {
  if (!exists("ADI_ZIP5_FALLBACK_METHOD")) suppressMessages(source(here::here("R", "00_config.R")))
  expect_equal(ADI_ZIP5_FALLBACK_METHOD, "pop_whole_wmean")
  expect_equal(ADI_ZIP5_LOW_COVERAGE_RULE, "median")
  expect_equal(ADI_ZIP5_LOW_COVERAGE_FLOOR, 0.80)
})

test_that("U7B sanity check: silent when U7B001 = U7B002 + U7B009, warns with counts otherwise, skipped without the columns", {
  ok <- data.frame(U7B001 = c("10", "1,000"), U7B002 = c("6", "900"), U7B009 = c("4", "100"), stringsAsFactors = FALSE)
  expect_equal(suppressMessages(adi_check_nhgis_u7b(ok, "U7B001"))$n_mismatch, 0L)
  bad <- rbind(ok, data.frame(U7B001 = "5", U7B002 = "1", U7B009 = "1"))
  expect_warning(adi_check_nhgis_u7b(bad, "U7B001"), "1 of 3 NHGIS rows")
  expect_null(adi_check_nhgis_u7b(ok[, 1:2], "U7B001"))
  expect_null(adi_check_nhgis_u7b(ok, "U7B002"))
})

test_that("report helpers: mean/SD ignore NA but keep the n >= 11 rule; no-value count needs both methods missing", {
  x <- c(1:12, NA, NA)
  expect_equal(adi_stat_ok(x, mean), 6.5)
  expect_equal(adi_stat_ok(x, sd), round(sd(1:12), 2))
  expect_true(is.na(adi_stat_ok(c(1:10, NA), mean)))
  expect_equal(adi_n_no_value_either(c(NA, 1, NA, 2), c(NA, NA, 3, NA)), 1L)
})
