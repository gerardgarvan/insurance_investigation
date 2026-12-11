# Phase 223 (D10): ADI 5-digit fallback helpers. Synthetic data only.
if (!exists("adi_alt_value")) suppressMessages(source(here::here("R", "00_config.R")))

wtab <- data.frame(zip5 = c("10001", "10002", "10003"), adi_nat_wmean = c(50, 60, 70), adi_nat_wmedian = c(50, 61, 72),
                   low_coverage = c(FALSE, FALSE, TRUE), stringsAsFactors = FALSE)
enc <- data.frame(zip5 = c("10001", "10002", "10003", "99999", "10001"),
                  tier = c(ADI_TIER4, ADI_TIER4, ADI_TIER4, ADI_TIER4, "zip9_observed"),
                  adi = c(NA, NA, NA, NA, 33), med = c(50, 55, 40, 45, NA), stringsAsFactors = FALSE)
cur <- adi_current_value(enc$tier, enc$adi, enc$med)

test_that("current value: median for tier 4, ZIP9 rank otherwise", {
  expect_equal(cur, c(50, 55, 40, 45, 33))
})
test_that("median and weighted agree -> difference 0; differ -> difference shown", {
  a <- adi_alt_value(enc$zip5, enc$tier, cur, wtab, "adi_nat_wmean")
  expect_equal(a$value[1:3] - cur[1:3], c(0, 5, 30))
})
test_that("ZIP5 missing from the weighted file keeps the current value and is not flagged replaced", {
  a <- adi_alt_value(enc$zip5, enc$tier, cur, wtab, "adi_nat_wmean")
  expect_equal(a$value[4], 45); expect_false(a$replaced[4])
})
test_that("low-coverage ZIP5 still gets its weighted value (flag is reported, not used to drop)", {
  a <- adi_alt_value(enc$zip5, enc$tier, cur, wtab, "adi_nat_wmedian")
  expect_equal(a$value[3], 72); expect_true(wtab$low_coverage[wtab$zip5 == "10003"])
})
test_that("tier-1 encounter in a ZIP5 that is in the weighted file is unaffected", {
  a <- adi_alt_value(enc$zip5, enc$tier, cur, wtab, "adi_nat_wmean")
  expect_equal(a$value[5], 33); expect_false(a$replaced[5])
})
test_that("NA weighted value does not replace", {
  w2 <- wtab; w2$adi_nat_wmean[1] <- NA
  a <- adi_alt_value(enc$zip5, enc$tier, cur, w2, "adi_nat_wmean")
  expect_equal(a$value[1], 50); expect_false(a$replaced[1])
})
test_that("unresolvable column names stop with the available names listed", {
  expect_error(adi_resolve_cols(c("PATID", "ENCOUNTERID", "ZIP5")), "Available names: PATID, ENCOUNTERID, ZIP5")
  r <- adi_resolve_cols(c("PATID", "ENCOUNTERID", "ZIP5", "zip9_source", "adi_natrank", "adi_natrank_zip5_median"))
  expect_equal(r$id, "PATID"); expect_equal(r$tier, "zip9_source")
})
test_that("weighted file with a missing column stops and prints the columns found", {
  df <- data.frame(zip5 = "10001", method = "pop_whole")
  expect_error(adi_check_weighted_cols(df), "Columns found: zip5, method")
})
test_that("cleaning pads ZIP5, reads low_coverage text, stops on duplicate zip5 x method", {
  df <- as.data.frame(setNames(replicate(length(ADI_WEIGHTED_EXPECTED_COLS), c("1234", "10001"), simplify = FALSE),
                               ADI_WEIGHTED_EXPECTED_COLS), stringsAsFactors = FALSE)
  df$method <- "pop_whole"; df$low_coverage <- c("TRUE", "FALSE")
  cl <- adi_clean_weighted(df)
  expect_equal(cl$zip5, c("01234", "10001")); expect_equal(cl$low_coverage, c(TRUE, FALSE))
  df$zip5 <- "10001"
  expect_error(adi_clean_weighted(df), "more than one row")
})
test_that("difference summary: shares and small n suppressed", {
  d <- c(rep(0, 8), rep(6, 3), rep(12, 4), -20)
  s <- adi_diff_summary(d)
  expect_equal(s$n, "16"); expect_equal(s$share_abs_diff_5_or_more, round(8 / 16, 2))
  expect_equal(s$share_abs_diff_10_or_more, round(5 / 16, 2))
  s2 <- adi_diff_summary(c(1, 2, 3))
  expect_equal(s2$n, "<11"); expect_true(is.na(s2$mean_diff))
})
test_that("correlation: needs 11 pairs; identical vectors give 1", {
  x <- 1:20
  expect_equal(unname(adi_cor(x, x)), c(1, 1))
  expect_true(all(is.na(adi_cor(1:5, 1:5))))
})
test_that("patient means and from-to table with complementary suppression", {
  id <- rep(c("a", "b"), each = 2)
  m <- adi_patient_mean(id, c(10, 20, 30, NA))
  expect_equal(m$value, c(15, 30))
  cur <- seq(1, 100, length.out = 60); alt <- pmin(100, cur + 15)
  ft <- adi_from_to(cur, alt, 3)
  expect_equal(nrow(ft), 4)
  expect_equal(ft$row_total[4], "60")
  small <- adi_from_to(c(1:59, 60), c(1:59, 100), 3)   # a few movers; any 1-10 cell is "<11" or "suppressed"
  cells <- unlist(small[1:3, 2:4])
  expect_false(any(grepl("^([1-9]|10)$", cells)))
})
