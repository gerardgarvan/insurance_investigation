# Phase 219 addition: tr_demo_dob_conflict switch in resolve_hl_dx_date(). D02 decided option B (2026-12-18):
# switch off by default; the "on" behaviour is kept and tested here. Synthetic IDs only.
d <- function(x) as.Date(x)
HL <- c("9650", "9657")

tr_raw <- dplyr::tibble(
  ID = c("p_trhl", "p_both", "p_both", "p_first", "p_first", "p_codeonly", "p_tr2"),
  HISTOLOGICAL_TYPE = c("96503", "96503", "96803", "96503", "96803", NA, NA),
  MORPH = c(NA, NA, NA, NA, NA, NA, "96573"),
  DATE_OF_DIAGNOSIS = d(c("2015-06-01", "2016-03-01", "2013-01-01", "2016-03-01", "2013-01-01", NA, NA)),
  DXDATE = d(c(NA, NA, NA, NA, NA, NA, "2017-05-05")))
dx_dates <- dplyr::tibble(
  ID = c("p_trhl", "p_both", "p_first", "p_codeonly", "p_tr2"),
  first_dx_date_diagnosis = d(c("2015-09-01", "2016-04-01", "2016-04-01", "2018-01-01", "2017-06-06")))
dec <- dplyr::tibble(ID = c("p_both", "p_first"), decision_class = c("both", "first_code"))
rec <- hl_dx_tr_records(tr_raw)
run <- function(ids = NULL, sw = TRUE, dx = dx_dates, rule = "new")
  resolve_hl_dx_date(dx, rec, HL, decisions = dec, rule = rule, dob_conflict_ids = ids, dob_conflict_switch = sw)
base <- run()

test_that("switch on: flagged patient uses first HL code date, own path label, stays listed", {
  r <- run("p_trhl")
  expect_equal(r$first_hl_dx_date[r$ID == "p_trhl"], d("2015-09-01"))   # code date, not TR 2015-06-01
  expect_equal(r$hl_dx_date_path[r$ID == "p_trhl"], "dob_conflict_first_code")
  expect_equal(r$first_hl_dx_source[r$ID == "p_trhl"], "DIAGNOSIS")
  expect_equal(r$date_old[r$ID == "p_trhl"], d("2015-06-01"))           # old rule column untouched
  expect_setequal(r$ID, base$ID)                                        # no patient dropped
})

test_that("baseline path without flags is tr_hl_record", {
  expect_equal(base$hl_dx_date_path[base$ID == "p_trhl"], "tr_hl_record")
})

test_that("switch off, or no flagged ids: identical to the unflagged result", {
  expect_equal(run("p_trhl", sw = FALSE), base)
  expect_equal(run(NULL, sw = TRUE), base)
  expect_equal(run(character(0), sw = TRUE), base)
})

test_that("EMM first_code keeps its path; EMM both is overridden; no registry date -> unchanged", {
  r <- run(c("p_first", "p_both", "p_codeonly", "p_tr2"))
  p <- function(id) r$hl_dx_date_path[r$ID == id]
  expect_equal(p("p_first"), "emm_first_code")
  expect_equal(p("p_both"), "dob_conflict_first_code")
  expect_equal(r$first_hl_dx_date[r$ID == "p_both"], d("2016-04-01"))
  expect_equal(p("p_codeonly"), "code_first")
  expect_equal(p("p_tr2"), "dob_conflict_first_code")
  expect_equal(r$first_hl_dx_date[r$ID == "p_tr2"], d("2017-06-06"))    # TR2 DXDATE 2017-05-05 not used
})

test_that("flagged patient with a registry date but no code date: no date, still listed, path none", {
  r <- run("p_trhl", dx = dx_dates[dx_dates$ID != "p_trhl", ])
  expect_true("p_trhl" %in% r$ID)
  expect_true(is.na(r$first_hl_dx_date[r$ID == "p_trhl"]))
  expect_equal(r$hl_dx_date_path[r$ID == "p_trhl"], "none")
})

test_that("rule 'old' ignores the switch", {
  expect_equal(run("p_trhl", rule = "old")$first_hl_dx_date, run(NULL, rule = "old")$first_hl_dx_date)
})

test_that("patients whose date changes with the switch are counted by the change class", {
  off <- run("p_trhl", sw = FALSE); on <- run("p_trhl", sw = TRUE)
  cls <- hl_dx_date_change_class(data.frame(ID = off$ID, date_old = off$date_new, date_new = on$date_new))
  expect_equal(cls$ID[cls$direction == "later"], "p_trhl")   # 2015-06-01 -> 2015-09-01
  expect_equal(sum(cls$direction != "unchanged"), 1L)
})

test_that("config default for the switch is off (D02 option B, 2026-12-18)", {
  expect_false(isTRUE(get0("HL_DX_DOB_CONFLICT_SWITCH", ifnotfound = FALSE)))
})

test_that("function default (no config object, no argument) is off: flagged patient keeps the registry date", {
  r <- resolve_hl_dx_date(dx_dates, rec, HL, decisions = dec, rule = "new", dob_conflict_ids = "p_trhl")
  expect_equal(r$first_hl_dx_date[r$ID == "p_trhl"], d("2015-06-01"))
  expect_equal(r$hl_dx_date_path[r$ID == "p_trhl"], "tr_hl_record")
})
