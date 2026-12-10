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

test_that("change by site: small cells <11, ALL total still prints", {
  ids <- paste0("i", 1:45)
  r <- dplyr::tibble(ID = ids, date_old = d("2015-01-01"),
                     date_new = d("2015-01-01") + c(rep(10, 25), rep(0, 20)))
  sm <- dplyr::tibble(ID = ids, site = c(rep("S1", 20), rep("S2", 5), rep("S3", 20)))
  out <- hl_dx_date_change_by_site(r, sm)
  row <- function(dir, site) out[out$direction == dir & out$site == site, ]
  expect_equal(row("later", "S2")$n_display, "<11")
  expect_equal(row("later", "S1")$n_display, SUPP_WORD)        # column rule: only other positive cell of the column
  expect_equal(row("later", "ALL")$n_display, "25")           # ALL never masked because a site cell is small
  expect_equal(row("unchanged", "ALL")$n_display, "20")
  expect_equal(row("unchanged", "S3")$n_display, "20")
  expect_false(any(grepl("^[1-9]$|^10$", out$n_display)))
})

# ---- NHL decision (analyst, 2026-12-10): Final.Decision NHL = counted as NHL, excluded -------------------
# One fixture patient per Final.Decision value, all HL + NHL in the registry (the EMM population).
emm_fx <- data.frame(ID = c("d_both", "d_first", "d_nhl", "d_blank"),
                     Final.Decision = c("Both", "Include, but don't use TR diagnosis date", "NHL", NA),
                     stringsAsFactors = FALSE)
dec_fx <- hl_dx_decisions_from_emm(emm_fx)
flags_fx <- dplyr::tibble(ID = c("d_both", "d_first", "d_nhl", "d_blank", "hl_only", "not_in_tr"),
                          tr_hl_dx  = c(TRUE, TRUE, TRUE, TRUE, TRUE, NA),
                          tr_nhl_dx = c(TRUE, TRUE, TRUE, TRUE, FALSE, NA))

test_that("NHL decision: Final.Decision NHL -> tr_hl_dx FALSE, tr_nhl_dx TRUE; Both, first-code, blank, others unchanged", {
  out <- apply_nhl_decision_to_flags(flags_fx, dec_fx)
  g <- function(id, col) out[[col]][out$ID == id]
  expect_false(g("d_nhl", "tr_hl_dx")); expect_true(g("d_nhl", "tr_nhl_dx"))
  for (id in c("d_both", "d_first", "d_blank")) { expect_true(g(id, "tr_hl_dx")); expect_true(g(id, "tr_nhl_dx")) }
  expect_true(g("hl_only", "tr_hl_dx")); expect_false(g("hl_only", "tr_nhl_dx"))
  expect_true(is.na(g("not_in_tr", "tr_hl_dx"))); expect_true(is.na(g("not_in_tr", "tr_nhl_dx")))
  expect_equal(attr(out, "nhl_decision_moved_ids"), "d_nhl")
  expect_identical(apply_nhl_decision_to_flags(flags_fx, NULL)$tr_hl_dx, flags_fx$tr_hl_dx)   # no decisions: unchanged
})

test_that("NHL decision: patient id column patient_id (gantt flags) and attributes are kept", {
  f <- dplyr::rename(flags_fx, patient_id = ID)
  attr(f, "tr_hl_ids_all") <- c("d_nhl", "hl_only")
  out <- apply_nhl_decision_to_flags(f, dec_fx, id_col = "patient_id")
  expect_false(out$tr_hl_dx[out$patient_id == "d_nhl"])
  expect_equal(attr(out, "tr_hl_ids_all"), c("d_nhl", "hl_only"))
})

test_that("NHL decision through the cohort rule: NHL-decision patient is excluded even with 2 HL encounters; Both and first-code stay", {
  fl <- apply_nhl_decision_to_flags(flags_fx, dec_fx)
  ids_dx2 <- c("d_both", "d_first", "d_nhl", "d_blank", "hl_only")      # rule A for all
  demog <- c(ids_dx2, "not_in_tr")
  pre <- apply_cohort_rule_v315(ids_dx2, flags_fx$ID[flags_fx$tr_hl_dx %in% TRUE], flags_fx$ID[flags_fx$tr_nhl_dx %in% TRUE], character(0), demog)
  aft <- apply_cohort_rule_v315(ids_dx2, fl$ID[fl$tr_hl_dx %in% TRUE], fl$ID[fl$tr_nhl_dx %in% TRUE], character(0), demog)
  expect_true("d_nhl" %in% pre$new)                 # before the decision: in the cohort (the earlier cohort)
  expect_false("d_nhl" %in% aft$new)                # after: excluded by the existing NHL-only rule
  expect_setequal(setdiff(pre$new, aft$new), "d_nhl")
  expect_true(all(c("d_both", "d_first", "d_blank", "hl_only") %in% aft$new))
})

test_that("NHL decision dates: Both uses the registry HL date; first-code uses the first HL diagnosis-code date", {
  expect_equal(g("p_both", "date_new"), d("2016-03-01"))
  expect_equal(g("p_first", "date_new"), d("2016-04-01"))
  expect_equal(res$hl_dx_date_path[res$ID == "p_first"], "emm_first_code")
})

test_that("hl_dx_load_decisions reads the file at its path; missing file and wrong sheet stop", {
  skip_if_not_installed("writexl"); skip_if_not_installed("openxlsx")
  f <- tempfile(fileext = ".xlsx")
  writexl::write_xlsx(setNames(list(emm_fx), HLDX_EMM_SHEET), f)
  ld <- hl_dx_load_decisions(f)
  expect_equal(ld$decision_class[ld$ID == "d_nhl"], "nhl")
  expect_equal(hl_dx_nhl_decision_ids(ld), "d_nhl")
  expect_error(hl_dx_load_decisions(file.path(tempdir(), "no_such_file.xlsx")), "missing")
  g2 <- tempfile(fileext = ".xlsx"); writexl::write_xlsx(list(other = emm_fx), g2)
  expect_error(hl_dx_load_decisions(g2), "sheet not found")
})

test_that("DX-03: only a Final.Decision NHL patient may be missing from the cohort; an NHL-decision patient in the cohort stops", {
  tr_hl <- c("a", "b", "c", "outside")      # TR HL before the decision
  demog <- c("a", "b", "c", "z")
  ok <- assert_tr_hl_not_excluded(c("a", "b", "c", "z"), tr_hl, demog)
  expect_equal(ok$n_tr_hl_in_demog, 3L)
  expect_error(assert_tr_hl_not_excluded(c("a", "b"), tr_hl, demog), "DX-03 violated: 1")           # c missing, no decision
  expect_error(assert_tr_hl_not_excluded(c("a", "b"), tr_hl, demog, nhl_decision_ids = "a"), "DX-03 violated: 1")  # other patient missing
  sw <- assert_tr_hl_not_excluded(c("a", "b"), tr_hl, demog, nhl_decision_ids = "c")
  expect_equal(sw$n_excluded_by_decision, 1L)
  expect_error(assert_tr_hl_not_excluded(c("a", "b", "c"), tr_hl, demog, nhl_decision_ids = "c"), "Final.Decision NHL are in the cohort")
  expect_silent(assert_tr_hl_not_excluded(c("a", "b", "c"), tr_hl, demog))
})

test_that("before/after tables: small change masked so the moved count cannot be derived", {
  mk <- function(n_both, n_hl) dplyr::tibble(ID = paste0("x", seq_len(n_both + n_hl + 40)),
    tr_hl_dx = c(rep(TRUE, n_both), rep(TRUE, n_hl), rep(FALSE, 40)),
    tr_nhl_dx = c(rep(TRUE, n_both), rep(FALSE, n_hl), rep(TRUE, 40)))
  fb <- mk(30, 100)
  dec <- dplyr::tibble(ID = fb$ID[1:4], decision_class = "nhl")               # 4 patients move
  fa <- apply_nhl_decision_to_flags(fb, dec)
  tb <- hl_dx_nhl_decision_tables(fb, fa, 130, 126)
  cx <- tb$crosstab
  cell <- function(h, n) cx[cx$`TR HL` == h & cx$`TR NHL` == n, ]
  expect_equal(cell("TRUE", "TRUE")$before, "30")
  expect_equal(cell("TRUE", "TRUE")$after, "suppressed (change <11)")
  expect_equal(cell("FALSE", "TRUE")$after, "suppressed (change <11)")
  expect_equal(cell("TRUE", "FALSE")$after, "100")                              # unchanged cell prints
  expect_equal(tb$moved_display, "<11")
  expect_equal(tb$cohort$patients, c(SUPP_WORD, "126"))                         # before total hidden, after prints
  # a move of 11 or more prints in full
  fa2 <- apply_nhl_decision_to_flags(fb, dplyr::tibble(ID = fb$ID[1:12], decision_class = "nhl"))
  tb2 <- hl_dx_nhl_decision_tables(fb, fa2, 130, 118)
  expect_equal(tb2$crosstab$after[tb2$crosstab$`TR HL` == "TRUE" & tb2$crosstab$`TR NHL` == "TRUE"], "18")
  expect_equal(tb2$moved_display, "12")
  expect_equal(tb2$cohort$patients, c("130", "118"))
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
  expect_equal(v("old", "ALL"), "30"); expect_equal(v("new", "ALL"), "29")   # totals always print
  expect_equal(v("lost", "ALL"), "<11"); expect_equal(v("gained", "S2"), "<11")   # ALL 2 and 1 are themselves small
  expect_equal(v("dates_changed", "ALL"), "12")
  expect_false(any(grepl("^[1-9]$|^10$", wf$n_display)))
})

# ---- Phase 219 fix: complementary suppression, dates_changed agreement, pre-window report ----------
test_that("rule 1: a count of 1-10 prints <11; 0 and 11+ print", {
  expect_equal(supp_cell(c(0, 1, 10, 11, 9179, NA)), c("0", "<11", "<11", "11", "9,179", ""))
})

test_that("rule 3: totals of 11 or more are never rendered <11, whatever the other totals are", {
  # the Phase 219 over-masking case: close totals, a total of 8,777, a cohort of 9,179
  expect_equal(supp_cell(8777), "8,777")
  expect_false(any(supp_cell(c(9179, 402, 222, 180, 8777)) %in% c("<11", SUPP_WORD)))
  expect_equal(supp_cell(c(9179, 9177)), c("9,179", "9,177"))         # close totals both print
})

test_that("rule 2: derived total prints 'suppressed', never <11", {
  expect_equal(suppress_derived_total(9170, 9), SUPP_WORD)            # exclude total, removed 9 -> hidden
  expect_equal(suppress_derived_total(9100, 79), "9,100")             # removed 11+ -> prints
  expect_equal(suppress_derived_total(5, 3), "<11")                   # itself small -> <11
  expect_false(identical(suppress_derived_total(9170, 9), "<11"))
})

test_that("suppress_cells_complementary: one hidden cell hides the next-smallest, as 'suppressed'", {
  expect_equal(suppress_cells_complementary(c(5, 30, 20, 0)), c("<11", "30", SUPP_WORD, "0"))
  expect_equal(suppress_cells_complementary(c(5, 3, 20)), c("<11", "<11", "20"))   # two small: no extra
  expect_equal(suppress_cells_complementary(c(40, 30)), c("40", "30"))
})

test_that("suppress_table_complementary: row and column rule, totals untouched", {
  m <- matrix(c(5, 30, 20,
                40, 50, 60), nrow = 2, byrow = TRUE, dimnames = list(c("S1", "S2"), c("a", "b", "c")))
  out <- suppress_table_complementary(m)
  expect_equal(out["S1", "a"], "<11")
  expect_equal(out["S1", "c"], SUPP_WORD)       # row S1: next-smallest (20)
  expect_equal(out["S2", "a"], SUPP_WORD)       # column a: next-smallest (40), after the cell hidden in row 1
  expect_equal(out["S2", "b"], "50")
  m2 <- matrix(c(100, 200, 300, 400), 2)
  expect_equal(as.vector(suppress_table_complementary(m2)), c("100", "200", "300", "400"))
})

test_that("by-site table: complementary applies in the small cell's row/column only; ALL and other sites print", {
  ids <- paste0("t", 1:200)
  r <- dplyr::tibble(ID = ids, date_old = d("2015-01-01"), date_new = d("2015-01-01"))
  r$date_new[c(1:60, 101:105)] <- d("2015-03-01")                      # later: S1 60, S2 5
  sm <- dplyr::tibble(ID = ids, site = c(rep("S1", 100), rep("S2", 50), rep("S3", 50)))
  tot <- hl_dx_direction_totals(r, sm)
  g <- function(dir, s) tot$n_display[tot$direction == dir & tot$site == s]
  expect_equal(g("later", "S2"), "<11")
  expect_equal(g("unchanged", "S2"), SUPP_WORD)       # row S2 has one hidden cell -> next-smallest (45)
  # the 2x2 block is then closed by the column rule: S1 later/unchanged are hidden too
  expect_equal(g("later", "S1"), SUPP_WORD); expect_equal(g("unchanged", "S1"), SUPP_WORD)
  expect_equal(g("unchanged", "S3"), "50")            # S3 has no hidden cell in its row or in a closed column  expect_equal(g("later", "ALL"), "65"); expect_equal(g("unchanged", "ALL"), "135")
})

test_that("waterfall: ALL totals always print even when old and new are close", {
  old <- paste0("o", 1:200); new <- c(old[-(1:3)], "g1")           # 200 -> 198
  r <- dplyr::tibble(ID = unique(c(old, new)), date_old = d("2015-01-01"), date_new = d("2015-01-01"))
  sm <- dplyr::tibble(ID = r$ID, site = "S1")
  wf <- hl_dx_cohort_date_waterfall(old, new, r, sm)
  expect_equal(wf$n_display[wf$step == "old" & wf$site == "ALL"], "200")
  expect_equal(wf$n_display[wf$step == "new" & wf$site == "ALL"], "198")
  expect_equal(wf$n_display[wf$step == "new" & wf$site == "S1"], "198")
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
  expect_equal(wf_ch, "45")                             # site S2 cell (5) small, ALL 45 still prints
  expect_match(line, paste0("changed ", wf_ch, ";"), fixed = TRUE)
  a <- tot[tot$site == "ALL", ]
  expect_equal(a$n_display[a$direction == "earlier"], "<11")       # the ALL cell is itself 5
  expect_equal(a$n_display[a$direction == "later"], SUPP_WORD)     # only small cell of the ALL row -> next-smallest
  expect_equal(a$n_display[a$direction == "unchanged"], "55")
})

test_that("Phase 219 real-size case: 402 changed (222/180), 8,777 unchanged, cohort 9,179 print in full", {
  n <- 9179
  ids <- paste0("r", seq_len(n))
  res <- dplyr::tibble(ID = ids, date_old = d("2015-01-01"), date_new = d("2015-01-01"))
  res$date_new[1:222] <- d("2014-06-01")
  res$date_new[223:402] <- d("2015-06-01")
  # 20 sites; the last site holds 3 of the changed patients (a small site cell)
  site <- rep(paste0("S", 1:20), length.out = n)
  site[1:402] <- c(rep("S1", 200), rep("S2", 199), rep("S20", 3))
  sm <- dplyr::tibble(ID = ids, site = site)
  wf <- hl_dx_cohort_date_waterfall(ids, ids, res, sm)
  tot <- hl_dx_direction_totals(res, sm)
  line <- hl_dx_dates_line(tot, wf)
  expect_equal(wf$n_display[wf$step == "dates_changed" & wf$site == "ALL"], "402")
  expect_equal(wf$n_display[wf$step == "new" & wf$site == "ALL"], "9,179")
  a <- tot[tot$site == "ALL", ]
  expect_equal(a$n_display[a$direction == "earlier"], "222")
  expect_equal(a$n_display[a$direction == "later"], "180")
  expect_equal(a$n_display[a$direction == "unchanged"], "8,777")        # a total of 8,777 is never <11
  expect_false(grepl("<11|suppressed", line))
  expect_match(line, "changed 402;", fixed = TRUE)
  expect_false(any(c("<11", SUPP_WORD) %in% wf$n_display[wf$site == "ALL"]))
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

test_that("direction totals: a small ALL cell is <11 and its row partner is 'suppressed' (cohort total printed)", {
  ids <- paste0("v", 1:100)
  res <- dplyr::tibble(ID = ids, date_old = d("2015-01-01"), date_new = d("2015-01-01"))
  res$date_new[1:4] <- d("2015-03-01")
  tot <- hl_dx_direction_totals(res, dplyr::tibble(ID = ids, site = "S1"))
  expect_equal(tot$n_display[tot$direction == "later" & tot$site == "ALL"], "<11")
  expect_equal(tot$n_display[tot$direction == "unchanged" & tot$site == "ALL"], SUPP_WORD)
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
  expect_equal(g("new", "date before study start", "2-<5 years"), SUPP_WORD)   # 15: only one band cell (3) is small -> next-smallest hidden
  expect_equal(g("new", "date before study start"), "38")                 # the total still prints
  expect_equal(g("new", "date before study start", ">=10 years"), "<11")
  expect_equal(g("new", "date before study start", "1-<2 years"), "0")
  expect_equal(g("old", "date before study start"), "<11")
  # new dates before first encounter (2005): rows 36-38 (1995) only -> 3, masked
  expect_equal(g("new", "date before first encounter in the data"), "<11")
  expect_false(any(grepl("^[1-9]$|^10$", s$n_display)))
  expect_equal(s$n[s$rule == "new" & s$metric == "date before study start" & s$band != ""] |> sum(), 38)
})
