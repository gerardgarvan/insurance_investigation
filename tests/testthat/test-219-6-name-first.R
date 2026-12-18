# Phase 219.6 stage 2: MED_ADMIN administrations identified by medication name first. Synthetic rows only.
# Rules 1 and 4-7 of am_P, the own-label reading of NAME: codes, and switch-off equality.

library(testthat)
if (!exists("DRUG_NAME_ALIASES")) source(here::here("R", "00_config.R"))

# Synthetic type map, vocabulary and code lookup: the reference workbook is not on every machine, so the pure
# function is tested with explicit tables (the names are real drugs; the codes are made up).
tmap <- tibble::tibble(
  canonical = c("Doxorubicin", "Bleomycin", "Vinblastine", "Dacarbazine", "Methotrexate", "Nivolumab", "Brentuximab Vedotin"),
  treatment_type = c(rep("Chemotherapy", 5), NIVOLUMAB_LABEL, BRENTUXIMAB_LABEL), type_basis = "test")
LOOK   <- c(DOXCUI = "Doxorubicin", BLEOCUI = "Bleomycin")
vocab  <- ua_name_vocab(tmap, aliases = DRUG_NAME_ALIASES, lookup = LOOK)
LISTED <- c("DOXCUI", "BLEOCUI")
CUI_DOX <- "DOXCUI"; CUI_BLEO <- "BLEOCUI"
d <- function(x) as.Date(x)
mk <- function(ID, date, type, code, name, dose = NA, partner = "P1")
  data.frame(ID = ID, treatment_date = d(date), MEDADMIN_TYPE = type, MEDADMIN_CODE = code,
             raw_name = name, dose = dose, partner = partner, stringsAsFactors = FALSE)
run <- function(rows, types = NULL)
  medadmin_name_first_hits(rows, call_types = types, chemo_rxnorm = LISTED, listed_rxnorm = LISTED,
                           vocab = vocab, type_map = tmap, lookup = LOOK)

test_that("rule 1: name wins when the code is the diluent or missing", {
  r <- run(rbind(
    mk("a", "2020-01-01", "RX", "313002", "DOXORUBICIN 2 MG/ML INJECTABLE"),     # diluent RxNorm
    mk("a", "2020-01-02", "UN", NA,       "Bleomycin 15 unit vial"),            # no code
    mk("b", "2020-01-03", "OT", "J9999",  "nivolumab 10 mg/mL"),                # code not in lists
    mk("c", "2020-01-04", "RX", "313002", "Sodium chloride 0.9 % bag")))        # names no treatment drug
  expect_setequal(r$hits$triggering_code, c("NAME:Doxorubicin", "NAME:Bleomycin", "NAME:Nivolumab"))
  expect_true(all(r$hits$source == "MED_ADMIN_NAME_FIRST"))
  expect_equal(r$counts$emitted_rows, 3L)
})

test_that("type routing: each extractor gets only the drugs of its own types", {
  rows <- rbind(mk("a", "2020-01-01", "UN", NA, "doxorubicin 50 mg vial"), mk("a", "2020-01-02", "UN", NA, "nivolumab 100 mg vial"),
                mk("a", "2020-01-03", "UN", NA, "brentuximab vedotin 50 mg"))
  expect_equal(run(rows, "Chemotherapy")$hits$triggering_code, "NAME:Doxorubicin")
  expect_setequal(run(rows, c("Immunotherapy", OWN_DRUG_LABELS))$hits$triggering_code,
                  c("NAME:Nivolumab", "NAME:Brentuximab Vedotin"))
  all_rows <- run(rows)$rows
  expect_equal(all_rows$treatment_type[all_rows$canonical == "Nivolumab"], NIVOLUMAB_LABEL)
})

test_that("rule 4: exactly-zero dose is left out for a new row; missing and positive are kept", {
  r <- run(rbind(mk("a", "2020-02-01", "UN", NA, "dacarbazine 200 mg", dose = 0),
                 mk("a", "2020-02-02", "UN", NA, "dacarbazine 200 mg", dose = NA),
                 mk("a", "2020-02-03", "UN", NA, "dacarbazine 200 mg", dose = 375),
                 mk("a", "2020-02-04", "UN", NA, "dacarbazine 200 mg", dose = "0.0")))
  expect_equal(sort(as.character(r$hits$treatment_date)), c("2020-02-02", "2020-02-03"))
  expect_equal(r$counts$zero_dose_dropped, 2L)
})

test_that("rule 4: a row the existing name tier already captures is not re-filtered (and not added again)", {
  # type UN, exact alias name, no chemo-list RX/ND hit that day: the existing tier captures it even at dose 0
  r <- run(mk("a", "2020-03-01", "UN", NA, "methotrexate", dose = 0))   # exact alias key
  expect_equal(nrow(r$hits), 0L)
  expect_equal(r$counts$already_on_file, 1L)
  expect_equal(r$counts$zero_dose_dropped, 0L)
})

test_that("existing name tier drops same-day rows behind a coded row of another drug; name-first adds them back", {
  r <- run(rbind(mk("a", "2020-03-05", "RX", CUI_DOX, "doxorubicin"),
                 mk("a", "2020-03-05", "UN", NA, "bleomycin")))
  expect_equal(r$hits$triggering_code, "NAME:Bleomycin")       # old tier anti-join drops it today
  expect_equal(r$counts$usable_code_rows, 1L)
})

test_that("rule 5: name and code name different treatment drugs -> today's code result, pair counted", {
  r <- run(rbind(mk("a", "2020-04-01", "RX", CUI_DOX, "Bleomycin 15 unit"),
                 mk("b", "2020-04-01", "RX", CUI_DOX, "Bleomycin 15 unit")))
  expect_equal(nrow(r$hits), 0L)
  expect_equal(nrow(r$counts$disagree), 1L)
  expect_equal(r$counts$disagree$code_drug, "Doxorubicin")
  expect_equal(r$counts$disagree$name_drug, "Bleomycin")
  expect_equal(r$counts$disagree$rows, 2L)
})

test_that("rule 6: a name that resolves to several drugs gives one row per drug, counted", {
  r <- run(mk("a", "2020-05-01", "UN", NA, "bleomycin + vinblastine kit"))
  expect_setequal(r$hits$triggering_code, c("NAME:Bleomycin", "NAME:Vinblastine"))
  expect_equal(r$counts$multi_drug_rows, 1L)
})

test_that("rule 7: patient, drug and date already on file from MED_ADMIN is not added twice", {
  r <- run(rbind(mk("a", "2020-06-01", "RX", CUI_DOX, "doxorubicin"),                # code row on file
                 mk("a", "2020-06-01", "UN", NA, "DOXORUBICIN 50 MG"),               # same drug, same day by name
                 mk("a", "2020-06-02", "UN", NA, "DOXORUBICIN 50 MG"),
                 mk("a", "2020-06-02", "UN", NA, "DOXORUBICIN 10 MG")))              # same drug/day, second string
  expect_equal(as.character(r$hits$treatment_date), "2020-06-02")
  expect_equal(nrow(r$hits), 1L)                                                      # collapsed by the NAME:<drug> code
  expect_equal(r$counts$already_on_file, 1L)
})

test_that("drop_name_rows_on_file drops a name-first row when another source has the same patient, drug and date", {
  ma <- tibble::tibble(ID = c("a", "a"), treatment_date = d(c("2020-07-01", "2020-07-02")),
                       triggering_code = c("NAME:Doxorubicin", "NAME:Doxorubicin"),
                       source = "MED_ADMIN_NAME_FIRST")
  rx <- tibble::tibble(ID = "a", treatment_date = d("2020-07-01"), triggering_code = CUI_DOX)
  out <- drop_name_rows_on_file(ma, list(rx, NULL), lookup = LOOK)
  expect_equal(as.character(out$treatment_date), "2020-07-02")
  expect_equal(attr(out, "name_first_dropped_other_sources"), 1L)
})

test_that("ua_resolve_all_names equals ua_resolve_names for a single-drug name", {
  raw <- c("DOXORUBICIN 2 MG/ML INJ", "Opdivo 100 mg", "doxorubicin liposomal", "sodium chloride 0.9%")
  one <- ua_resolve_names(raw, vocab, tmap)
  all <- ua_resolve_all_names(raw, vocab, tmap)
  for (i in which(!is.na(one))) expect_equal(all$canonical[all$raw == raw[i]], one[i])
  expect_false("sodium chloride 0.9%" %in% all$raw)
})

test_that("apply_own_drug_type reads a NAME:<own drug> code on an Immunotherapy row; Chemotherapy rows are never relabelled", {
  skip_if_not(DRUG_OWN_LABELS_SWITCH && MEDADMIN_NAME_MATCH_SWITCH)
  got <- apply_own_drug_type(c("Immunotherapy", "Immunotherapy", "Immunotherapy", "Chemotherapy", "Immunotherapy"),
                             c("NAME:Brentuximab Vedotin", "NAME:Nivolumab", "NAME:Rituximab", "NAME:Nivolumab", "1597876"))
  expect_equal(got, c(BRENTUXIMAB_LABEL, NIVOLUMAB_LABEL, "Immunotherapy", "Chemotherapy", NIVOLUMAB_LABEL))
})

# ---- get_chemo_hits wiring and switch-off equality (fixture table in place of the database) ----
CUI_REAL <- TREATMENT_CODES$chemo_rxnorm[1]
ma_tbl <- tibble::tibble(
  ID = c("a", "a", "b", "c"),
  MEDADMIN_START_DATE = d(c("2020-01-01", "2020-01-02", "2020-01-03", "2020-01-04")),
  MEDADMIN_TYPE = c("RX", "UN", "RX", "UN"),
  MEDADMIN_CODE = c(CUI_REAL, NA, "313002", NA),
  RAW_MEDADMIN_MED_NAME = c("doxorubicin 50 mg vial", "methotrexate 25 mg vial", "VINBLASTINE 1 MG/ML", "methotrexate"),
  MEDADMIN_DOSE_ADMIN = c("5", "0", "2", NA),
  SOURCE = "P1")
with_fixture <- function(code) {
  env <- environment(safe_table); old <- safe_table
  assign("safe_table", function(name) if (name == "MED_ADMIN") ma_tbl else NULL, envir = env)
  on.exit(assign("safe_table", old, envir = env), add = TRUE)
  force(code)
}

test_that("get_chemo_hits: name_first_types adds name-first rows with source and counts", {
  skip_if_not(MEDADMIN_NAME_MATCH_SWITCH)
  with_fixture({
    r <- get_chemo_hits("MED_ADMIN", TREATMENT_CODES$chemo_rxnorm, NULL, return_raw_name = TRUE, return_source = TRUE,
                        return_name_capture = TRUE, name_first_types = "Chemotherapy")
    nf <- r[r$source == "MED_ADMIN_NAME_FIRST", ]
    expect_setequal(paste(nf$ID, nf$triggering_code), c("b NAME:Vinblastine"))   # a's methotrexate vial: dose 0 dropped; c's methotrexate: existing name tier
    expect_true(!is.null(attr(r, "name_first_counts")))
    expect_equal(attr(r, "name_first_counts")$zero_dose_dropped, 1L)
  })
})

test_that("switch off: get_chemo_hits output is identical with and without name_first_types", {
  old <- MEDADMIN_NAME_MATCH_SWITCH
  assign("MEDADMIN_NAME_MATCH_SWITCH", FALSE, envir = globalenv())
  on.exit(assign("MEDADMIN_NAME_MATCH_SWITCH", old, envir = globalenv()), add = TRUE)
  with_fixture({
    a <- get_chemo_hits("MED_ADMIN", TREATMENT_CODES$chemo_rxnorm, NULL, return_raw_name = TRUE, return_source = TRUE,
                        return_name_capture = TRUE)
    b <- get_chemo_hits("MED_ADMIN", TREATMENT_CODES$chemo_rxnorm, NULL, return_raw_name = TRUE, return_source = TRUE,
                        return_name_capture = TRUE, name_first_types = "Chemotherapy")
    expect_identical(a, b)
    expect_null(attr(b, "name_first_counts"))
  })
})

test_that("switch off: apply_own_drug_type ignores NAME: codes", {
  old <- MEDADMIN_NAME_MATCH_SWITCH
  assign("MEDADMIN_NAME_MATCH_SWITCH", FALSE, envir = globalenv())
  on.exit(assign("MEDADMIN_NAME_MATCH_SWITCH", old, envir = globalenv()), add = TRUE)
  expect_equal(apply_own_drug_type("Immunotherapy", "NAME:Nivolumab"), "Immunotherapy")
})
