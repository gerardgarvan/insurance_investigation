# Phase 219.3 (D05): death date ignored when the last treatment encounter is 14+ days after it.
# Synthetic IDs and dates only. Config constants come from R/00_config.R.
if (!exists("DEATH_RULE_BASIS")) suppressMessages(source(here::here("R", "00_config.R")))

DD <- as.Date("2020-01-01")
dth <- function(id, date = DD, src = NA_character_)
  tibble::tibble(ID = as.character(id), DEATH_DATE = as.Date(date), DEATH_SOURCE = src)
act <- function(id, last_observed)
  tibble::tibble(ID = as.character(id), last_observed = as.Date(last_observed))
trt <- function(id, last_trt)
  tibble::tibble(ID = as.character(id), last_treatment_date = as.Date(last_trt))
flag <- function(r, id) r$death_flag[r$ID == id]
rs_new <- function(d, a, t, ...) resolve_death_date(d, a, treatment_tbl = t, basis = "last_treatment", ...)
rs_old <- function(d, a, ...) resolve_death_date(d, a, grace_days = 30L, basis = "any_activity", inclusive = FALSE, ...)

test_that("config defaults: last_treatment, 14 days, inclusive", {
  expect_identical(DEATH_RULE_BASIS, "last_treatment")
  expect_identical(DEATH_RULE_GRACE_DAYS, 14L)
  expect_true(DEATH_RULE_INCLUSIVE)
  expect_setequal(DEATH_RULE_TREATMENT_TYPES,
                  c("Chemotherapy", "Immunotherapy", "Radiation", "Proton Therapy", "SCT",
                    if (DRUG_OWN_LABELS_SWITCH) c("Brentuximab Vedotin", "Nivolumab", "Pembrolizumab")))
})

test_that("last_treatment basis: 13 kept, 14 and 15 ignored (inclusive)", {
  for (g in c(13L, 14L, 15L)) {
    r <- rs_new(dth("a"), act("a", DD + 500), trt("a", DD + g), grace_days = 14L, inclusive = TRUE)
    expect_equal(flag(r, "a"), if (g >= 14L) "implausible_post_activity" else "plausible", info = g)
    expect_equal(is.na(r$death_date_resolved), g >= 14L, info = g)
    expect_equal(r$death_to_basis_days, g)
  }
})

test_that("last_treatment basis: 30 and 31 days at grace 30, both inclusive settings", {
  r30 <- rs_new(dth("a"), act("a", DD + 500), trt("a", DD + 30L), grace_days = 30L, inclusive = TRUE)
  r31 <- rs_new(dth("a"), act("a", DD + 500), trt("a", DD + 31L), grace_days = 30L, inclusive = TRUE)
  expect_equal(flag(r30, "a"), "implausible_post_activity")   # 30 >= 30
  expect_equal(flag(r31, "a"), "implausible_post_activity")
  n30 <- rs_new(dth("a"), act("a", DD + 500), trt("a", DD + 30L), grace_days = 30L, inclusive = FALSE)
  n31 <- rs_new(dth("a"), act("a", DD + 500), trt("a", DD + 31L), grace_days = 30L, inclusive = FALSE)
  expect_equal(flag(n30, "a"), "plausible")                   # 30 > 30 is FALSE
  expect_equal(flag(n31, "a"), "implausible_post_activity")
})

test_that("any_activity basis: 13/14/15 days at grace 14 inclusive; 30/31 at grace 30 not inclusive", {
  for (g in c(13L, 14L, 15L)) {
    r <- resolve_death_date(dth("a"), act("a", DD + g), grace_days = 14L, basis = "any_activity", inclusive = TRUE)
    expect_equal(is.na(r$death_date_resolved), g >= 14L, info = g)
  }
  for (g in c(30L, 31L)) {
    r <- rs_old(dth("a"), act("a", DD + g))
    expect_equal(is.na(r$death_date_resolved), g > 30L, info = g)
  }
})

test_that("old behaviour reproduced exactly: any_activity, 30, not inclusive equals Phase 161 expectations", {
  d <- dplyr::bind_rows(dth("p1", DD), dth("p2", DD), dth("p3", DD), dth("p4", DD))
  a <- dplyr::bind_rows(act("p1", DD + 30), act("p2", DD + 31), act("p3", DD - 5), act("p4", NA))
  r <- rs_old(d, a)
  expect_equal(flag(r, "p1"), "plausible")
  expect_equal(flag(r, "p2"), "implausible_post_activity")
  expect_equal(flag(r, "p3"), "plausible")
  expect_equal(flag(r, "p4"), "plausible")
})

test_that("late non-treatment activity only: kept under last_treatment, ignored under old rule; descriptive flag unchanged", {
  a <- act("a", DD + 200)            # lab/visit 200 days after death
  t <- trt("a", DD - 40)             # last treatment before death
  rn <- rs_new(dth("a"), a, t)
  ro <- rs_old(dth("a"), a)
  expect_equal(flag(rn, "a"), "plausible")
  expect_false(is.na(rn$death_date_resolved))
  expect_equal(flag(ro, "a"), "implausible_post_activity")
  expect_equal(rn$post_death_activity_days, 200L)   # descriptive, same under both bases
  expect_equal(ro$post_death_activity_days, 200L)
})

test_that("no treatment at all: death kept (no basis date), even with late activity", {
  r <- rs_new(dth("a"), act("a", DD + 400), trt("zzz", DD))   # treatment table has only another patient
  expect_equal(flag(r, "a"), "plausible")
  expect_true(is.na(r$death_to_basis_days))
  r0 <- rs_new(dth("a"), act("a", DD + 400), trt(character(0), as.Date(character(0))))
  expect_equal(flag(r0, "a"), "plausible")
})

test_that("multiple death records: ignored only if every record is 14+ days before last treatment", {
  t <- trt("a", DD + 100)
  d <- dplyr::bind_rows(dth("a", DD), dth("a", DD + 95))   # 100 and 5 days before last treatment
  r <- rs_new(d, act("a", DD + 300), t)
  expect_equal(flag(r, "a"), "conflicting_resolved")
  expect_equal(r$death_date_resolved, DD + 95)
  d2 <- dplyr::bind_rows(dth("b", DD), dth("b", DD + 50))
  r2 <- rs_new(d2, act("b", DD + 300), trt("b", DD + 100))
  expect_equal(flag(r2, "b"), "conflicting_unresolved")
  expect_true(is.na(r2$death_date_resolved))
})

test_that("last_treatment basis without treatment_tbl stops; no_death_record and one row per cohort ID", {
  expect_error(resolve_death_date(dth("a"), act("a", DD), basis = "last_treatment"), "219.3")
  r <- rs_new(dth("a"), dplyr::bind_rows(act("a", DD), act("b", DD)), trt("a", DD))
  expect_equal(nrow(r), 2L)
  expect_equal(flag(r, "b"), "no_death_record")
})

test_that("load_last_treatment_dates: five types only, pseudo-rows ignored, cutoff applied", {
  det <- tibble::tibble(
    patient_id = c("a", "a", "a", "b", "c"),
    treatment_type = c("Chemotherapy", "Death", "HL Diagnosis", "SCT", "Radiation"),
    treatment_date = as.Date(c("2020-01-10", "2021-01-01", "2022-01-01", "2020-06-01", "2030-01-01")))
  r <- load_last_treatment_dates(detail = det, cutoff = as.Date("2025-12-31"))
  expect_equal(r$last_treatment_date[r$ID == "a"], as.Date("2020-01-10"))
  expect_equal(r$last_treatment_date[r$ID == "b"], as.Date("2020-06-01"))
  expect_false("c" %in% r$ID)
  expect_error(load_last_treatment_dates(detail = det[, c("patient_id", "treatment_type")]), "lacks")
})

test_that("death_sensitivity_table keeps its Phase 161 default basis", {
  tb <- death_sensitivity_table(dth("a"), act("a", DD + 31), grace_values = c(30L))
  expect_equal(tb$n_implausible_post_activity, 1L)
})
