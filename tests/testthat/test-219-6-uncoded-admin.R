# Phase 219.6 stage 1: classification of MED_ADMIN rows (usable / uncoded) and the already-captured rule.
# Synthetic data only. helper-utils.R sources R/utils/*.R; config constants come from R/00_config.R.

library(testthat)
if (!exists("DRUG_NAME_ALIASES")) source(here::here("R", "00_config.R"))

test_that("ua_code_status: RX code in list is usable; every other combination is uncoded", {
  rx <- c("1147327", "3639")
  st <- ua_code_status(
    type = c("RX",      "RX",      "RX",      "UN",      "OT",      "ND", NA,        "UN", "RX"),
    code = c("1147327", "9999999", NA,        NA,        "J9042",   NA,   "1147327", "",   ""),
    rxnorm = rx)
  expect_equal(st, c("usable code",
                     "code present, type handled, code not in lists",
                     "no code at all",
                     "no code at all",
                     "code present, type not handled",
                     "no code at all",
                     "code present, type not handled",
                     "no code at all",
                     "no code at all"))
})

test_that("ua_code_status: ND rows are usable only through the crosswalk to a listed CUI", {
  xw <- c("00069306030" = "3639", "00000000001" = "5")
  st <- ua_code_status(c("ND", "ND", "ND"), c("69306030", "00000000001", "12345678901"), rxnorm = "3639", ndc_xwalk = xw)
  expect_equal(st, c("usable code", "code present, type handled, code not in lists", "code present, type handled, code not in lists"))
  # no crosswalk on this machine: an ND row with a code is never usable
  expect_equal(ua_code_status("ND", "00069306030", "3639", character(0)), "code present, type handled, code not in lists")
})

test_that("ua_code_status: the status is always one of the four levels", {
  st <- ua_code_status(c("RX", "XX", NA, "nd"), c("1", "2", "3", "4"), "1")
  expect_true(all(st %in% UA_STATUS_LEVELS))
})

test_that("ua_already_captured: same day and +/- 1 day", {
  det <- data.frame(ID = "p1", canonical = "Brentuximab Vedotin", date = as.Date("2020-03-10"))
  rows <- data.frame(ID = c("p1", "p1", "p1", "p1", "p2", "p1"),
                     canonical = c("Brentuximab Vedotin", "Brentuximab Vedotin", "Brentuximab Vedotin", "Brentuximab Vedotin",
                                   "Brentuximab Vedotin", "Nivolumab"),
                     date = as.Date(c("2020-03-10", "2020-03-11", "2020-03-12", "2020-03-09", "2020-03-10", "2020-03-10")))
  expect_equal(ua_already_captured(rows, det, 0L), c(TRUE, FALSE, FALSE, FALSE, FALSE, FALSE))
  expect_equal(ua_already_captured(rows, det, 1L), c(TRUE, TRUE, FALSE, TRUE, FALSE, FALSE))
})

test_that("ua_already_captured: empty inputs, NA dates", {
  rows <- data.frame(ID = "p1", canonical = "Nivolumab", date = as.Date("2020-01-01"))
  expect_equal(ua_already_captured(rows[0, ], rows, 0L), logical(0))
  expect_false(ua_already_captured(rows, rows[0, ], 0L))
  det <- data.frame(ID = "p1", canonical = "Nivolumab", date = as.Date(NA))
  expect_false(ua_already_captured(rows, det, 1L))
})

test_that("ua_resolve_names: exact alias, contained term, supportive care and unknown names", {
  tm <- ua_drug_type_map(); vc <- ua_name_vocab(tm)
  r <- ua_resolve_names(c("BRENTUXIMAB VEDOTIN 50 MG INJ", "Adcetris", "opdivo 100 mg/10 ml", "KEYTRUDA", "ONDANSETRON 4 MG",
                          "SODIUM CHLORIDE 0.9%", NA, "pegfilgrastim 6 mg"), vc, tm)
  expect_equal(r[1:4], c("Brentuximab Vedotin", "Brentuximab Vedotin", "Nivolumab", "Pembrolizumab"))
  expect_true(all(is.na(r[5:8])))
})

test_that("ua_drug_type_map: own labels for the three drugs when the switch is on; no supportive care", {
  tm <- ua_drug_type_map()
  expect_false(any(tolower(tm$canonical) %in% SUPPORTIVE_CARE_NAMES))
  expect_true(all(tm$treatment_type %in% c("Chemotherapy", "Immunotherapy", OWN_DRUG_LABELS)))
  if (DRUG_OWN_LABELS_SWITCH) {
    expect_equal(tm$treatment_type[tm$canonical == "Nivolumab"], "Nivolumab")
  }
})

test_that("ua_patient_effect: untreated, new type, new drug in type, date shifts", {
  cur <- data.frame(ID = c("a", "a", "b"), canonical = c("Doxorubicin", "Doxorubicin", "Brentuximab Vedotin"),
                    treatment_type = c("Chemotherapy", "Chemotherapy", "Brentuximab Vedotin"),
                    date = as.Date(c("2020-02-01", "2020-06-01", "2020-02-01")))
  nd <- data.frame(ID = c("a", "a", "b", "c"), canonical = c("Bleomycin", "Doxorubicin", "Nivolumab", "Dacarbazine"),
                   treatment_type = c("Chemotherapy", "Chemotherapy", "Nivolumab", "Chemotherapy"),
                   date = as.Date(c("2020-01-01", "2020-08-01", "2020-02-01", "2020-05-05")))
  e <- ua_patient_effect(nd, cur, c("a", "b", "c", "d"))
  ea <- e[e$ID == "a", ]; eb <- e[e$ID == "b", ]; ec <- e[e$ID == "c", ]
  expect_true(ec$currently_untreated); expect_false(ea$currently_untreated)
  expect_true(eb$gains_new_type); expect_false(eb$gains_new_drug_in_type)
  expect_true(ea$gains_new_drug_in_type); expect_false(ea$gains_new_type)
  expect_equal(ea$first_earlier_days, 31L); expect_equal(ea$last_later_days, 61L)
  expect_true(is.na(ec$first_earlier_days))
  expect_equal(as.character(ua_shift_band(c(0, 5, 30, 180, 181))),
               c("none", "under 30 days", "30 to 180 days", "30 to 180 days", "over 180 days"))
})
