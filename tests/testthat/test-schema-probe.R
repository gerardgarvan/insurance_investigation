# Schema probe privacy (Phase 217 extra task): xlsx probing never prints first-column
# labels; character columns that look like dates never list their values.
# All vectors are synthetic.

test_that("character date columns never list values (ISO, US, compact, datetime)", {
  mk <- function(v) probe_df(data.frame(when = v, stringsAsFactors = FALSE), "t")
  for (v in list(c("2021-03-04", "2020-01-15", "2019-12-31"),
                 c("3/4/2021", "12/31/2019", "1/15/2020"),
                 c("20210304", "20200115", "20191231"),
                 c("2021-03-04 10:11:12", "2020-01-15T08:00:00", "2019-12-31 00:00:00"))) {
    ln <- paste(mk(v), collapse = "\n")
    expect_match(ln, "date-like")
    expect_match(ln, "not listed")
    expect_false(grepl("levels(", ln, fixed = TRUE))
    for (val in v) expect_false(grepl(val, ln, fixed = TRUE))
  }
})

test_that("date-like detection tolerates blanks/NA and mostly-date columns", {
  v <- c("2021-03-04", "", NA, "2020-01-15", "2019-12-31", "unknown")
  ln <- paste(probe_df(data.frame(when = v, stringsAsFactors = FALSE), "t"), collapse = "\n")
  expect_match(ln, "date-like")
  expect_false(grepl("2021-03-04", ln, fixed = TRUE))
})

test_that("date-named columns never list values even when values are not date-shaped", {
  d <- data.frame(dx_date = c("Mar 2021", "Apr 2020"), DXDATE = c("a", "b"),
                  DATE_OF_DIAGNOSIS = c("x", "y"), stringsAsFactors = FALSE)
  ln <- paste(probe_df(d, "t"), collapse = "\n")
  expect_false(grepl("levels(", ln, fixed = TRUE))
  expect_false(grepl("Mar 2021", ln, fixed = TRUE))
})

test_that("ordinary categorical character columns are still listed with <11 suppression", {
  d <- data.frame(src = c(rep("UFH", 12), rep("ORL", 3)), stringsAsFactors = FALSE)
  ln <- paste(probe_df(d, "t"), collapse = "\n")
  expect_match(ln, "levels(2)", fixed = TRUE)
  expect_match(ln, "UFH=12", fixed = TRUE)
  expect_match(ln, "ORL=<11", fixed = TRUE)
})

test_that("code-like digit columns are not mistaken for dates", {
  d <- data.frame(dx_code = c("96503", "96573", "9650", "96803"), stringsAsFactors = FALSE)
  ln <- paste(probe_df(d, "t"), collapse = "\n")
  expect_false(grepl("date-like", ln, fixed = TRUE))
  expect_match(ln, "levels(4)", fixed = TRUE)
})

test_that("xlsx probing prints sheet names, row counts and column names only", {
  skip_if_not_installed("writexl")
  skip_if_not_installed("openxlsx")
  f <- tempfile(fileext = ".xlsx")
  out <- tempfile("probe_out_"); on.exit(unlink(c(f, out), recursive = TRUE), add = TRUE)
  secret_ids <- c("PATIENT_A1", "PATIENT_B2", "PATIENT_C3")
  writexl::write_xlsx(list(sheet_one = data.frame(
    ID = secret_ids, dx_date = c("2021-03-04", "2020-01-15", "2019-12-31"),
    Final.Decision = c("HL", "NHL", "HL"), stringsAsFactors = FALSE)), f)
  path <- NULL
  invisible(utils::capture.output(path <- probe_inputs("unit_test", files = f, out_dir = out)))
  txt <- paste(readLines(path), collapse = "\n")
  expect_match(txt, "sheet_one", fixed = TRUE)
  expect_match(txt, "`ID`", fixed = TRUE)
  expect_match(txt, "`Final.Decision`", fixed = TRUE)
  expect_false(grepl("first-column", txt, fixed = TRUE))
  for (v in c(secret_ids, "2021-03-04", "2020-01-15", "2019-12-31"))
    expect_false(grepl(v, txt, fixed = TRUE))
})
