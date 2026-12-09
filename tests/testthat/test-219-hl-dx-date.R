# Phase 219: confirmed HL diagnosis date, EMM Final.Decision, DX-03/DX-04 guards. Synthetic IDs only.
d <- function(x) as.Date(x)
HL <- c("9650", "9657")

tr_raw <- dplyr::tibble(
  ID = c("p_trhl", "p_trhl", "p_both", "p_both", "p_first", "p_first", "p_nhl", "p_nhl",
         "p_codeonly", "p_nonhl_tr", "p_tr2", "p_trnodate", "p_sent"),
  HISTOLOGICAL_TYPE = c("96503", "81403", "96503", "96803", "96503", "96803", "96503", "96803",
                        NA, "81403", NA, "96503", "96503"),
  MORPH = c(NA, NA, NA, NA, NA, NA, NA, NA, NA, NA, "96573", NA, NA),
  DATE_OF_DIAGNOSIS = d(c("2015-06-01", "2014-01-01", "2016-03-01", "2013-01-01", "2016-03-01", "2013-01-01",
                          "2016-03-01", "2013-01-01", NA, "2012-01-01", NA, NA, "1900-01-01")),
  DXDATE = d(c(NA, NA, NA, NA, NA, NA, NA, NA, NA, NA, "2017-05-05", NA, NA)))

dx_dates <- dplyr::tibble(
  ID = c("p_trhl", "p_both", "p_first", "p_nhl", "p_codeonly", "p_nonhl_tr", "p_tr2", "p_trnodate", "p_sent"),
  first_dx_date_diagnosis = d(c("2015-09-01", "2016-04-01", "2016-04-01", "2016-04-01", "2018-01-01",
                                "2019-01-01", "2017-06-06", "2020-02-02", "2021-01-01")))

dec <- dplyr::tibble(ID = c("p_both", "p_first", "p_nhl"),
                     decision_class = c("both", "first_code", "nhl"))

rec <- hl_dx_tr_records(tr_raw)
res <- resolve_hl_dx_date(dx_dates, rec, HL, decisions = dec, rule = "new")
g <- function(id, col) res[[col]][res$ID == id]

test_that("decision labels map to classes; unknown stops", {
  expect_equal(hl_dx_decision_class(c("Both", "Include, but don't use TR diagnosis date", "NHL", NA, "")),
               c("both", "first_code", "nhl", "none", "none"))
  expect_equal(hl_dx_decision_class("Include, but don’t use TR diagnosis date  "), "first_code")
  expect_error(hl_dx_decision_class("Maybe"), "unrecognised")
})

test_that("EMM decisions: one row per ID; conflicting decisions stop", {
  emm <- data.frame(ID = c("a", "a", "b"), Final.Decision = c("Both", "Both", "NHL"))
  expect_equal(nrow(hl_dx_decisions_from_emm(emm)), 2L)
  expect_error(hl_dx_decisions_from_emm(data.frame(ID = c("a", "a"), Final.Decision = c("Both", "NHL"))), "more than one")
  expect_error(hl_dx_decisions_from_emm(data.frame(ID = "a", X = 1)), "lacks")
})

test_that("new rule: TR HL record date, not the earliest TR record of any cancer", {
  expect_equal(g("p_trhl", "date_new"), d("2015-06-01"))
  expect_equal(g("p_trhl", "date_old"), d("2014-01-01"))      # old: earliest TR of any record
  expect_equal(g("p_trhl", "source_new"), "TUMOR_REGISTRY")
  expect_equal(res$hl_dx_date_path[res$ID == "p_trhl"], "tr_hl_record")
})

test_that("new rule: no TR HL record -> first HL-code date", {
  expect_equal(g("p_codeonly", "date_new"), d("2018-01-01"))
  expect_equal(res$hl_dx_date_path[res$ID == "p_codeonly"], "code_first")
  expect_equal(g("p_nonhl_tr", "date_new"), d("2019-01-01"))  # TR record is not HL histology
  expect_equal(g("p_nonhl_tr", "date_old"), d("2012-01-01"))
  expect_equal(g("p_trnodate", "date_new"), d("2020-02-02"))  # TR HL record without a date
})

test_that("new rule: TR2/TR3 DXDATE and 9657 (HL in new list) are used", {
  expect_equal(g("p_tr2", "date_new"), d("2017-05-05"))
  expect_equal(g("p_tr2", "source_new"), "TUMOR_REGISTRY")
  expect_equal(g("p_tr2", "date_old"), d("2017-06-06"))       # old rule ignores DXDATE
})

test_that("sentinel TR date is ignored by the new rule", {
  expect_equal(g("p_sent", "date_new"), d("2021-01-01"))
})

test_that("Final.Decision Both: include, TR HL record date", {
  expect_equal(g("p_both", "date_new"), d("2016-03-01"))
  expect_equal(res$hl_dx_date_path[res$ID == "p_both"], "emm_both_tr_hl")
})

test_that("Final.Decision 'Include, but don't use TR diagnosis date': first HL-code date", {
  expect_equal(g("p_first", "date_new"), d("2016-04-01"))
  expect_equal(g("p_first", "source_new"), "DIAGNOSIS")
  expect_equal(res$hl_dx_date_path[res$ID == "p_first"], "emm_first_code")
})

test_that("Final.Decision NHL: date follows the default rule (TR HL record)", {
  expect_equal(g("p_nhl", "date_new"), d("2016-03-01"))
})

test_that("old rule reproduces the earlier of code date and earliest TR date of any record", {
  r_old <- resolve_hl_dx_date(dx_dates, rec, HL, decisions = dec, rule = "old")
  expect_equal(r_old$first_hl_dx_date[r_old$ID == "p_both"], d("2013-01-01"))
  expect_equal(r_old$first_hl_dx_source[r_old$ID == "p_both"], "TUMOR_REGISTRY")
  expect_equal(r_old$first_hl_dx_source[r_old$ID == "p_codeonly"], "DIAGNOSIS")
  expect_equal(r_old$hl_dx_date_path[1], "old_min_any_tr")
  rr <- resolve_hl_dx_date(dplyr::tibble(ID = "x", first_dx_date_diagnosis = d("2010-01-01")),
                           hl_dx_tr_records(data.frame(ID = "x", HISTOLOGICAL_TYPE = "96503",
                                                       DATE_OF_DIAGNOSIS = d("2010-01-01"))), HL, rule = "old")
  expect_equal(rr$first_hl_dx_source, "Both")
})

test_that("patient with only a TR HL record and no code date still gets a date", {
  rr <- resolve_hl_dx_date(dplyr::tibble(ID = character(), first_dx_date_diagnosis = as.Date(character())),
                           hl_dx_tr_records(data.frame(ID = "y", HISTOLOGICAL_TYPE = "96503",
                                                       DATE_OF_DIAGNOSIS = d("2011-02-03"))), HL)
  expect_equal(rr$first_hl_dx_date, d("2011-02-03"))
})

test_that("change classes: direction and day bands", {
  r <- dplyr::tibble(ID = letters[1:7],
    date_old = d(c("2015-01-01", "2015-01-01", "2015-01-01", "2015-01-01", NA, "2015-01-01", NA)),
    date_new = d(c("2015-01-01", "2014-12-20", "2015-04-01", "2017-01-01", "2015-01-01", NA, NA)))
  cl <- hl_dx_date_change_class(r)
  expect_equal(cl$direction, c("unchanged", "earlier", "later", "later", "gained", "lost", "no_date"))
  expect_equal(cl$band[2:4], c("1-30 days", "31-180 days", ">365 days"))
})

test_that("change by site: <11 suppressed, ALL masked when a site cell is masked", {
  ids <- paste0("i", 1:30)
  r <- dplyr::tibble(ID = ids, date_old = d("2015-01-01"),
                     date_new = d("2015-01-01") + c(rep(10, 25), rep(0, 5)))
  sm <- dplyr::tibble(ID = ids, site = c(rep("S1", 20), rep("S2", 5), rep("S3", 5)))
  out <- hl_dx_date_change_by_site(r, sm)
  row <- function(dir, site) out[out$direction == dir & out$site == site, ]
  expect_equal(row("later", "S1")$n_display, "20")
  expect_equal(row("later", "S2")$n_display, "<11")
  expect_equal(row("later", "ALL")$n_display, "<11")          # S2 cell masked, ALL 25 > 10
  expect_equal(row("unchanged", "S3")$n_display, "<11")
  expect_false(any(grepl("^[1-9]$|^10$", out$n_display)))
})

test_that("NHL switch: include keeps (default), exclude removes only NHL-decision patients", {
  coh <- c("p_both", "p_first", "p_nhl", "p_other")
  inc <- apply_nhl_decision_switch(coh, dec, "include")
  exc <- apply_nhl_decision_switch(coh, dec, "exclude")
  expect_setequal(inc$ids, coh); expect_length(inc$excluded, 0L)
  expect_setequal(exc$ids, c("p_both", "p_first", "p_other")); expect_equal(exc$excluded, "p_nhl")
  expect_setequal(apply_nhl_decision_switch(coh, NULL, "exclude")$ids, coh)
})

test_that("DX-03: TR HL patient excluded -> stop, unless removed by the NHL switch", {
  tr_hl <- c("a", "b", "c", "outside")
  demog <- c("a", "b", "c", "z")
  ok <- assert_tr_hl_not_excluded(c("a", "b", "c", "z"), tr_hl, demog)
  expect_equal(ok$n_tr_hl_in_demog, 3L)
  expect_error(assert_tr_hl_not_excluded(c("a", "b"), tr_hl, demog), "DX-03 violated: 1")
  sw <- assert_tr_hl_not_excluded(c("a", "b"), tr_hl, demog, switch_excluded = "c")
  expect_equal(sw$n_excluded_by_switch, 1L)
  expect_silent(assert_tr_hl_not_excluded(c("a", "b", "c"), tr_hl, demog))
})

test_that("DX-04: chemo designation cannot admit a patient; neither-patient counts", {
  rule_a <- c("a", "b", "n1", "n2"); tr_hl <- c("c")
  cohort <- c("a", "b", "c", "n1", "n2")
  g4 <- assert_cohort_independent_of_chemo(cohort, rule_a, tr_hl, chemo_ids = c("a", "c", "chemo_only"),
                                           neither_ids = c("n1", "n2", "n3"))
  expect_equal(g4$n_chemo_not_dx_based, 1L)
  expect_equal(g4$n_chemo_not_dx_in_cohort, 0L)
  expect_equal(g4$n_neither, 3L); expect_equal(g4$n_neither_in_cohort, 2L); expect_equal(g4$n_neither_meet_rule_a, 2L)
  expect_error(assert_cohort_independent_of_chemo(c(cohort, "chemo_only"), rule_a, tr_hl, "chemo_only", "n1"),
               "DX-04 violated")
})

test_that("old vs new waterfall by site: gained, lost, dates changed, suppression", {
  old <- paste0("o", 1:30); new <- c(old[-(1:2)], "g1")
  r <- dplyr::tibble(ID = unique(c(old, new)), date_old = d("2015-01-01"), date_new = d("2015-01-01"))
  r$date_new[r$ID %in% paste0("o", 3:14)] <- d("2015-03-01")      # 12 changed, in both cohorts
  sm <- dplyr::tibble(ID = r$ID, site = ifelse(seq_len(nrow(r)) <= 15, "S1", "S2"))
  wf <- hl_dx_cohort_date_waterfall(old, new, r, sm)
  v <- function(s, st) wf$n_display[wf$step == s & wf$site == st]
  expect_equal(v("old", "ALL"), "30"); expect_equal(v("new", "ALL"), "29")
  expect_equal(v("lost", "ALL"), "<11"); expect_equal(v("gained", "S2"), "<11")
  expect_equal(v("dates_changed", "ALL"), "12")
  expect_false(any(grepl("^[1-9]$|^10$", wf$n_display)))
})
