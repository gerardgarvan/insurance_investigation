# Phase 219.2: methotrexate / rituximab exclusion (drug-matched). Synthetic IDs only.
# Config constants come from R/00_config.R (helper-utils.R sources R/utils only).
if (!exists("MTX_RTX_DRUG_DX_MAP")) suppressMessages(source(here::here("R", "00_config.R")))
RTX <- "Rituximab"; MTX <- "Methotrexate"; BV <- "Brentuximab Vedotin"
# key examples: RA = M05, GPA = M313, Psoriasis = L40, 6961 (icd9), pJIA = M083
ex <- function(...) { l <- list(...); dplyr::tibble(ID = rep(names(l), lengths(l)), drug = unlist(l, use.names = FALSE)) }
dxr <- function(...) { l <- list(...)
  if (!length(l)) return(dplyr::tibble(ID = character(0), matched_key = character(0)))
  dplyr::tibble(ID = rep(names(l), lengths(l)), matched_key = unlist(l, use.names = FALSE)) }
tbl <- function(exposure, dx, rule = "each") mtx_rtx_exclusion_table(exposure, dx, rule = rule)
excl <- function(t, id) t$mtx_rtx_excluded[t$ID == id]

test_that("config: map resolves, labels cover the two lists, keys exist in AUTOIMMUNE_DX_CODES", {
  expect_setequal(MTX_RTX_DRUG_DX_MAP$Rituximab, c("Rheumatoid Arthritis", "GPA", "MPA", "Pemphigus Vulgaris"))
  expect_setequal(MTX_RTX_DRUG_DX_MAP$Methotrexate, c("Rheumatoid Arthritis", "Polyarticular JIA", "Psoriasis"))
  all_keys <- c(names(AUTOIMMUNE_DX_CODES$icd10), names(AUTOIMMUNE_DX_CODES$icd9))
  expect_true(all(unlist(MTX_RTX_DX_LABEL_KEYS) %in% all_keys))
  expect_true("M05" %in% MTX_RTX_DX_LABEL_KEYS[["Rheumatoid Arthritis"]])
  expect_true("M313" %in% MTX_RTX_DX_LABEL_KEYS[["GPA"]])
  expect_identical(MTX_RTX_BOTH_DRUGS_RULE, "each")
  # am_R (D03 flag only, 2026-12-18): the switch is off unless R2192_EXCLUSION is set to on
  skip_if(nzchar(Sys.getenv("R2192_EXCLUSION", "")), "R2192_EXCLUSION set in this session")
  expect_false(MTX_RTX_EXCLUSION_SWITCH)
})

test_that("each drug alone: removed without its own diagnosis, kept with it", {
  e <- ex(r_no = RTX, r_ra = RTX, m_no = MTX, m_ps = MTX, m_ra = MTX, none = BV)
  d <- dxr(r_ra = "M05", m_ps = "L40", m_ra = "7140")
  t <- tbl(e, d)
  expect_true(excl(t, "r_no")); expect_false(excl(t, "r_ra"))
  expect_true(excl(t, "m_no")); expect_false(excl(t, "m_ps")); expect_false(excl(t, "m_ra"))
  expect_false("none" %in% t$ID)             # brentuximab-only is not an exposed patient here
})

test_that("a diagnosis listed only for the other drug does not protect", {
  e <- ex(r_psor = RTX, m_gpa = MTX, r_jia = RTX)
  d <- dxr(r_psor = "L40", m_gpa = "M313", r_jia = "M083")
  t <- tbl(e, d)
  expect_true(all(t$mtx_rtx_excluded))
  expect_true(all(t$listed_dx_any_drug))     # the group drug-matching adds
  expect_false(any(t$rtx_matched_dx & t$ever_rituximab) || any(t$mtx_matched_dx & t$ever_methotrexate))
  # a code in the broad list but listed for neither drug (psoriatic arthropathy is Psoriasis; M0809 is pJIA)
  expect_false(tbl(ex(a = RTX), dxr(a = "ZZZ"))$listed_dx_any_drug)
})

test_that("both drugs: RA satisfies both; psoriasis only is kept under 'any', removed under 'each'", {
  e <- ex(both_ra = c(RTX, MTX), both_ps = c(RTX, MTX), both_gpa = c(RTX, MTX))
  d <- dxr(both_ra = "M06", both_ps = "6961", both_gpa = "4464")
  te <- tbl(e, d, "each"); ta <- tbl(e, d, "any")
  expect_false(excl(te, "both_ra")); expect_false(excl(ta, "both_ra"))
  expect_true(excl(te, "both_ps"));  expect_false(excl(ta, "both_ps"))
  expect_true(excl(te, "both_gpa")); expect_false(excl(ta, "both_gpa"))
  expect_equal(te$excl_any, ta$mtx_rtx_excluded); expect_equal(ta$excl_each, te$mtx_rtx_excluded)
  expect_match(te$mtx_matched_labels[te$ID == "both_ps"], "Psoriasis")
})

test_that("registry HL and brentuximab patients are removed (no exemption); chemo-only not touched", {
  cohort <- c("tr_hl", "bv", "ok", "plain")
  e <- ex(tr_hl = RTX, bv = c(MTX, BV), ok = MTX)
  t <- tbl(e, dxr(ok = "M05"))
  st <- mtx_rtx_apply_exclusion(cohort, t, enabled = TRUE)
  expect_setequal(st$removed, c("tr_hl", "bv"))
  expect_setequal(st$cohort, c("ok", "plain"))
  expect_true(t$ever_brentuximab[t$ID == "bv"])
  expect_silent(mtx_rtx_assert_guards(cohort, st$cohort, t, TRUE, "each"))
})

test_that("switch off returns the cohort unchanged and the guard rejects removal", {
  cohort <- c("a", "b"); t <- tbl(ex(a = RTX), dxr())
  st <- mtx_rtx_apply_exclusion(cohort, t, enabled = FALSE)
  expect_identical(st$cohort, cohort); expect_length(st$removed, 0L)
  expect_error(mtx_rtx_assert_guards(cohort, "b", t, enabled = FALSE), "switch off")
  s2 <- suppressMessages(mtx_rtx_cohort_step(cohort, enabled = FALSE))
  expect_identical(s2$cohort, cohort); expect_null(s2$table)
})

test_that("guards stop on a wrong removal and on a patient who should have left", {
  t <- tbl(ex(a = RTX, b = RTX), dxr(b = "M05"))
  expect_error(mtx_rtx_assert_guards(c("a", "b", "u"), c("a", "u"), t, TRUE, "each"), "matched diagnosis for every")
  expect_error(mtx_rtx_assert_guards(c("a", "u"), c("a"), t, TRUE, "each"), "not exposed")
  expect_error(mtx_rtx_assert_guards(c("a", "b"), c("a", "b"), t, TRUE, "each"), "remain in the cohort")
  expect_error(mtx_rtx_assert_guards(c("a"), c("a", "x"), t, TRUE, "each"), "added")
})

test_that("DX-03 permits exactly two reasons for excluding a registry HL patient", {
  tr_hl <- c("a", "b", "c", "d"); demog <- tr_hl
  # c excluded by the NHL decision, d by the MTX/RTX exclusion: permitted
  expect_silent(assert_tr_hl_not_excluded(c("a", "b"), tr_hl, demog, "c", "d"))
  # any other exclusion stops
  expect_error(assert_tr_hl_not_excluded(c("a"), tr_hl, demog, "c", "d"), "neither Final.Decision NHL nor")
  expect_error(assert_tr_hl_not_excluded(c("a", "b"), tr_hl, demog, "c"), "neither Final.Decision NHL nor")
  # an excluded patient who is still in the cohort stops
  expect_error(assert_tr_hl_not_excluded(c("a", "b", "d"), tr_hl, demog, "c", "d"), "exclusion are in the cohort")
  expect_error(assert_tr_hl_not_excluded(c("a", "b", "c", "d"), tr_hl, demog, "c"), "Final.Decision NHL are in the cohort")
  # old call form still works
  expect_silent(assert_tr_hl_not_excluded(c("a", "b", "d"), tr_hl, demog, "c"))
})

test_that("DX-04: chemo designation still cannot admit a patient after the exclusion", {
  expect_error(assert_cohort_independent_of_chemo(c("a", "z"), "a", character(0), "z", "n"), "DX-04")
  g <- assert_cohort_independent_of_chemo(c("a"), "a", character(0), c("a", "z"), "n")
  expect_equal(g$n_chemo_not_dx_in_cohort, 0L)
})

test_that("DX-03 with the switch off: Final.Decision NHL is the only permitted reason; with it on, the MTX/RTX ids are a second reason", {
  # switch off: the step removes nobody, so no MTX/RTX ids are passed
  expect_no_error(assert_tr_hl_not_excluded(c("a"), c("a", "b"), c("a", "b"), "b", character(0)))
  expect_error(assert_tr_hl_not_excluded(c("a"), c("a", "b", "c"), c("a", "b", "c"), "b", character(0)), "DX-03")
  # switch on: a patient removed by the exclusion is permitted
  expect_no_error(assert_tr_hl_not_excluded(c("a"), c("a", "b", "c"), c("a", "b", "c"), "b", "c"))
  # the rule still identifies the flagged patient while nobody is removed
  t <- tbl(ex(r_no = RTX), dxr())
  st <- mtx_rtx_apply_exclusion("r_no", t, enabled = FALSE)
  expect_true(excl(t, "r_no")); expect_identical(st$removed, character(0)); expect_identical(st$cohort, "r_no")
})
