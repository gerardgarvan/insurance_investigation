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
  expect_equal(v("old", "ALL"), "30"); expect_equal(v("new", "ALL"), "<11")   # 29 vs 30: complementary
  expect_equal(v("lost", "ALL"), "<11"); expect_equal(v("gained", "S2"), "<11")
  expect_equal(v("dates_changed", "ALL"), "12")
  expect_false(any(grepl("^[1-9]$|^10$", wf$n_display)))
})

# ---- Phase 219 fix: complementary suppression, dates_changed agreement, pre-window report ----------
test_that("suppress_close_totals: second total masked when within 1-10 of an earlier one", {
  expect_equal(suppress_close_totals(c(9179, 9179, 9177)), c("9,179", "9,179", "<11"))
  expect_equal(suppress_close_totals(c(9179, 9179)), c("9,179", "9,179"))
  expect_equal(suppress_close_totals(c(9179, 9100)), c("9,179", "9,100"))
  expect_equal(suppress_close_totals(c(9179, 9169)), c("9,179", "<11"))    # diff 10
  expect_equal(suppress_close_totals(c(9179, 9168)), c("9,179", "9,168"))  # diff 11
  expect_equal(suppress_close_totals(c(5, 0)), c("<11", "0"))
  expect_equal(suppress_close_totals(c(723, 723, 720)), c("723", "723", "<11"))
  expect_equal(suppress_close_totals(c(NA, 5)), c("", "<11"))
})

test_that("suppress_cells_complementary: one masked cell masks the smallest other positive cell", {
  expect_equal(suppress_cells_complementary(c(5, 30, 20, 0)), c("<11", "30", "<11", "0"))
  expect_equal(suppress_cells_complementary(c(5, 3, 20)), c("<11", "<11", "20"))
  expect_equal(suppress_cells_complementary(c(40, 30)), c("40", "30"))
})

test_that("waterfall: new total within 1-10 of old is masked per site and ALL", {
  old <- paste0("o", 1:200); new <- c(old[-(1:3)], "g1")           # 200 -> 198
  r <- dplyr::tibble(ID = unique(c(old, new)), date_old = d("2015-01-01"), date_new = d("2015-01-01"))
  sm <- dplyr::tibble(ID = r$ID, site = "S1")
  wf <- hl_dx_cohort_date_waterfall(old, new, r, sm)
  expect_equal(wf$n_display[wf$step == "old" & wf$site == "ALL"], "200")
  expect_equal(wf$n_display[wf$step == "new" & wf$site == "ALL"], "<11")
  expect_equal(wf$n_display[wf$step == "new" & wf$site == "S1"], "<11")
})

# fixture: 100 patients, site S1 has 40 changed, site S2 has 5 changed (so the ALL 'changed' row is masked)
mk_dates <- function() {
  ids <- paste0("q", 1:100)
  res <- dplyr::tibble(ID = ids, date_old = d("2015-01-01"), date_new = d("2015-01-01"))
  res$date_new[1:40] <- d("2015-02-01")                 # S1 later x40
  res$date_new[61:65] <- d("2014-12-01")                # S2 earlier x5
  sm <- dplyr::tibble(ID = ids, site = c(rep("S1", 60), rep("S2", 40)))
  list(res = res, sm = sm, ids = ids)
}

test_that("dates_changed: console 'changed' figure equals waterfall ALL display (one source)", {
  f <- mk_dates()
  wf <- hl_dx_cohort_date_waterfall(f$ids, f$ids, f$res, f$sm)
  tot <- hl_dx_direction_totals(f$res, f$sm)
  line <- hl_dx_dates_line(tot, wf)
  wf_ch <- wf$n_display[wf$step == "dates_changed" & wf$site == "ALL"]
  expect_equal(wf_ch, "<11")                            # site S2 cell (5) masked -> ALL masked
  expect_match(line, paste0("changed ", wf_ch, ";"), fixed = TRUE)
  # direction ALL values are masked by the same rule, and unchanged cannot reveal them
  a <- tot[tot$site == "ALL", ]
  expect_equal(a$n_display[a$direction == "earlier"], "<11")
  expect_equal(a$n_display[a$direction == "unchanged"], "<11")
  expect_false(grepl("\b45\b|\b55\b", line))
})

test_that("dates_changed: when no site cell is masked both show the true count", {
  ids <- paste0("w", 1:100)
  res <- dplyr::tibble(ID = ids, date_old = d("2015-01-01"), date_new = d("2015-01-01"))
  res$date_new[c(1:20, 61:80)] <- d("2015-03-01")
  sm <- dplyr::tibble(ID = ids, site = c(rep("S1", 60), rep("S2", 40)))
  wf <- hl_dx_cohort_date_waterfall(ids, ids, res, sm)
  tot <- hl_dx_direction_totals(res, sm)
  expect_equal(wf$n_display[wf$step == "dates_changed" & wf$site == "ALL"], "40")
  expect_match(hl_dx_dates_line(tot, wf), "changed 40;", fixed = TRUE)
  expect_equal(tot$n_display[tot$direction == "unchanged" & tot$site == "ALL"], "60")
})

test_that("direction totals: unchanged masked when fewer than 11 patients are not unchanged", {
  ids <- paste0("v", 1:100)
  res <- dplyr::tibble(ID = ids, date_old = d("2015-01-01"), date_new = d("2015-01-01"))
  res$date_new[1:4] <- d("2015-03-01")
  tot <- hl_dx_direction_totals(res, dplyr::tibble(ID = ids, site = "S1"))
  expect_equal(tot$n_display[tot$direction == "unchanged" & tot$site == "ALL"], "<11")
  expect_equal(tot$n_display[tot$direction == "later" & tot$site == "ALL"], "<11")
})

test_that("tr records carry date basis; new_tr_basis shows DXDATE-only dates (cause of 'earlier')", {
  tr <- dplyr::tibble(ID = c("b1", "b2", "b3"), HISTOLOGICAL_TYPE = c(NA, "96503", "96503"),
                      MORPH = c("96503", NA, NA),
                      DATE_OF_DIAGNOSIS = d(c(NA, "2015-01-01", "1900-01-01")),
                      DXDATE = d(c("2010-01-01", NA, "2011-01-01")))
  rc <- hl_dx_tr_records(tr)
  expect_equal(rc$date_basis[rc$ID == "b1"][1], "DXDATE")
  expect_equal(rc$date_basis[rc$ID == "b2"][1], "DATE_OF_DIAGNOSIS")
  dx <- dplyr::tibble(ID = c("b1", "b2"), first_dx_date_diagnosis = d(c("2012-06-01", "2016-01-01")))
  rr <- resolve_hl_dx_date(dx, rc, HL)
  expect_equal(rr$new_tr_basis[rr$ID == "b1"], "DXDATE")
  expect_equal(rr$new_tr_basis[rr$ID == "b2"], "DATE_OF_DIAGNOSIS")
  # old rule never read DXDATE, so b1 gets earlier (2010 < 2012): the TR2/3 path
  expect_equal(rr$date_old[rr$ID == "b1"], d("2012-06-01"))
  expect_equal(rr$date_new[rr$ID == "b1"], d("2010-01-01"))
})

test_that("pre-window summary: counts before study start, year bands, before first encounter, suppression", {
  n <- 60
  ids <- paste0("z", 1:n)
  res <- dplyr::tibble(ID = ids, date_old = d("2015-01-01"), date_new = d("2015-01-01"))
  res$date_new[1:20] <- d("2011-06-01")      # <1 year before
  res$date_new[21:35] <- d("2008-01-01")     # 2-<5 years before
  res$date_new[36:38] <- d("1995-01-01")     # >=10 years before (3 -> masked)
  res$date_old[1:2] <- d("2011-12-01")       # old: 2 before start (masked)
  fe <- dplyr::tibble(ID = ids, first_enc = d("2013-01-01"))
  fe$first_enc[1:40] <- d("2005-01-01")      # first encounter 2005 for the first 40
  s <- hl_dx_pre_window_summary(res, fe, d("2012-01-01"))
  g <- function(r, m, b = "") s$n_display[s$rule == r & s$metric == m & s$band == b]
  expect_equal(g("new", "patients with a date"), "60")
  expect_equal(g("new", "date before study start"), "38")
  expect_equal(g("new", "date before study start", "<1 year"), "20")
  expect_equal(g("new", "date before study start", "2-<5 years"), "<11")   # 15, masked: only one band cell (3) is small
  expect_equal(g("new", "date before study start", ">=10 years"), "<11")
  expect_equal(g("new", "date before study start", "1-<2 years"), "0")
  expect_equal(g("old", "date before study start"), "<11")
  # new dates before first encounter (2005): rows 36-38 (1995) only -> 3, masked
  expect_equal(g("new", "date before first encounter in the data"), "<11")
  expect_false(any(grepl("^[1-9]$|^10$", s$n_display)))
  expect_equal(s$n[s$rule == "new" & s$metric == "date before study start" & s$band != ""] |> sum(), 38)
})
