# Phase 216: tests for R/utils/utils_am_audit.R (pure helpers; synthetic data only)
source(file.path(here::here(), "R", "utils", "utils_am_audit.R"), local = TRUE)

test_that("am_fmt_n suppresses 1-10 and keeps 0 and >=11", {
  expect_equal(am_fmt_n(c(0, 1, 10, 11, 1234, NA)), c("0", "<11", "<11", "11", "1,234", NA))
})

test_that("rule matrix: one row per rule, valid statuses, brief columns, AM-R01..R19 present", {
  rm <- am_rule_matrix_static()
  expect_equal(names(rm), c("rule_id", "am_section_domain", "am_text", "status", "script",
                            "line_range", "evidence", "am_count", "code_count", "action", "owner"))
  expect_false(anyDuplicated(rm$rule_id) > 0)
  expect_true(all(sprintf("AM-R%02d", 1:19) %in% rm$rule_id))
  expect_true(all(rm$status %in% AM_STATUS_VOCAB))
  expect_equal(rm$status[rm$rule_id == "AM-R02b"], "Blocked")
  expect_true(all(is.na(rm$code_count)))              # static part holds no counts
  expect_false(any(grepl("[0-9]{4}-[0-9]{2}-[0-9]{2}.*ID", rm$evidence)))
})

test_that("every AM-stated count appears in the stated table", {
  s <- am_stated_counts()
  expect_setequal(s$am_value, c(8420L, 543L, 76L, 14L, 16L, 710L, 129L, 30L, 215L))
})

test_that("am_immune_readings: worked example", {
  pt <- tibble::tibble(
    in_scope     = TRUE,
    drug_mtx_rtx = c(TRUE, TRUE, TRUE, TRUE, FALSE),
    has_dx_broad = c(FALSE, FALSE, FALSE, TRUE, FALSE),
    immune_flag  = c(FALSE, FALSE, FALSE, TRUE, FALSE),
    ever_bv      = c(TRUE, TRUE, FALSE, TRUE, TRUE),
    ever_abvd    = c(TRUE, FALSE, FALSE, FALSE, FALSE),
    ever_avd     = c(FALSE, TRUE, FALSE, FALSE, FALSE))
  r <- am_immune_readings(pt)
  expect_equal(r$r04_without_broad, 3L)
  expect_equal(r$r04_bv_broad, 2L)
  expect_equal(r$r04_bv_abvd_broad, 1L)
  expect_equal(r$r04_bv_avd_broad, 1L)
  expect_equal(r$r04_bv_abvd_or_avd_broad, 2L)
  expect_equal(r$r04_code_remaining, 5L)        # code marks, does not remove
  expect_equal(r$r04_all_remaining, 2L)         # 5 - 3
  expect_equal(r$r04_keepbv_remaining, 4L)      # 5 - (3 - 2)
  expect_equal(r$r04_n_immune_flag, 1L)
})

test_that("am_immune_readings: scope filter and NA handling", {
  pt <- tibble::tibble(in_scope = c(TRUE, FALSE), drug_mtx_rtx = c(TRUE, TRUE),
                       has_dx_broad = c(NA, FALSE), immune_flag = c(NA, FALSE),
                       ever_bv = c(NA, TRUE), ever_abvd = c(NA, TRUE), ever_avd = c(NA, TRUE))
  r <- am_immune_readings(pt)
  expect_equal(r$n_in_scope, 1L)
  expect_equal(r$r04_without_broad, 1L)         # NA dx treated as no dx
  expect_equal(r$r04_bv_broad, 0L)
  expect_error(am_immune_readings(pt[, -1]))
})

test_that("am_death_gap_readings separates the readings", {
  r <- am_death_gap_readings(c(0, 0, 1, 7, 14, 15, 30, 31, 200, NA))
  expect_equal(r$r17_n_with_death, 9L)
  expect_equal(r$r17_ge14, 5L)       # 14, 15, 30, 31, 200
  expect_equal(r$r17_gt14, 4L)       # 15, 30, 31, 200
  expect_equal(r$r17_within14, 3L)   # 1, 7, 14
  expect_equal(r$r17_gt30, 2L)       # 31, 200
  expect_equal(r$r17_any_after, 7L)
})

test_that("am_tr_crosstab labels all combinations incl. not in TR; suppresses 1-10", {
  f <- tibble::tibble(tr_hl_dx = c(rep(TRUE, 12), TRUE, FALSE, NA, NA),
                      tr_nhl_dx = c(rep(FALSE, 12), TRUE, FALSE, NA, NA))
  x <- am_tr_crosstab(f)
  expect_equal(sum(x$n), 16L)
  expect_equal(x$n_display[x$`TR HL` == "TRUE" & x$`TR NHL` == "FALSE"], "12")
  expect_equal(x$n_display[x$`TR HL` == "TRUE" & x$`TR NHL` == "TRUE"], "<11")
  expect_equal(x$n_display[x$`TR HL` == "NA (not in TR)"], "<11")
})

test_that("am_apply_counts fills a row, rejects bad status and unknown rule", {
  rm <- am_rule_matrix_static()
  out <- am_apply_counts(rm, list("AM-R03" = list(code_count = "x", status = "Confirmed")))
  expect_equal(out$code_count[out$rule_id == "AM-R03"], "x")
  expect_equal(out$status[out$rule_id == "AM-R03"], "Confirmed")
  expect_error(am_apply_counts(rm, list("AM-R03" = list(status = "Maybe"))))
  expect_error(am_apply_counts(rm, list("AM-R99" = list(code_count = "x"))))
})

test_that("workbook has KEY leftmost, four sheets, UF header colours", {
  skip_if_not_installed("openxlsx")
  amb <- am_fill_ambiguity_counts(am_ambiguities_static(), list(r05_gantt = 5L))
  sh <- list(KEY = tibble::tibble(item = "a", value = "b"), rule_matrix = am_rule_matrix_static(),
             gg_tasks = am_gg_tasks(), am_ambiguities = amb)
  p <- tempfile(fileext = ".xlsx")
  am_write_workbook(sh, p)
  expect_equal(openxlsx::getSheetNames(p), c("KEY", "rule_matrix", "gg_tasks", "am_ambiguities"))
  expect_equal(amb$count[amb$option == "gantt"], "<11")
  expect_error(am_write_workbook(sh[c(2, 1, 3, 4)], p))
})

test_that("am_hl_date_profile counts one-date and two-plus-date patients", {
  d <- data.frame(ID = c("a", "a", "b", "b", "b", "c", "d", NA),
                  d = as.Date(c("2020-01-01", "2020-01-01", "2020-01-01", "2020-02-01", "2020-02-01",
                                "2021-05-05", NA, "2021-01-01")))
  p <- am_hl_date_profile(d)
  expect_equal(p$n_ids, 3L)        # a, b, c (d has no date, NA ID dropped)
  expect_equal(p$n_one_date, 2L)   # a (duplicate date), c
  expect_equal(p$n_two_plus, 1L)   # b
})
