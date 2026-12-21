# Phase 219.7: helpers of the read-only raw text gap audit. Synthetic data only.
# helper-utils.R sources R/utils/*.R; config constants come from R/00_config.R.

library(testthat)
if (!exists("DRUG_NAME_ALIASES")) source(here::here("R", "00_config.R"))

test_that("rg_classify_group: G1 no code or type not handled; G2 diluent pattern or code for another drug; G3 matching code", {
  st <- UA_STATUS_LEVELS[c(2, 3, 4, 1, 1, 1)]
  cn <- c("Doxorubicin", "Doxorubicin", "Bleomycin", "Doxorubicin", "Doxorubicin", "Doxorubicin")
  cd <- c(NA, NA, NA, "Doxorubicin", NA, "Vinblastine")
  r <- rg_classify_group(st, cn, cd)
  expect_equal(r$group, c("G1", "G1", "G2", "G3", "G3", "G2"))
  expect_equal(r$g2_basis, c(NA, NA, "code not in the lists", NA, NA, "code in the lists, for another drug"))
})

test_that("rg_classify_group: every status maps to exactly one group", {
  r <- rg_classify_group(rep(UA_STATUS_LEVELS, each = 2), rep("Doxorubicin", 8), rep(c(NA, "Bleomycin"), 4))
  expect_true(all(r$group %in% c("G1", "G2", "G3")))
  expect_equal(nrow(r), 8L)
})

test_that("rg_code_drug: RX through the lookup, other types and unknown codes give NA", {
  lk <- c("3639" = "Doxorubicin", "J9000" = "Doxorubicin")
  out <- rg_code_drug(c("RX", "RX", "UN", "RX", NA), c("3639", "9999", "3639", "", "3639"), lookup = lk, ndc_xwalk = character(0))
  expect_equal(out[1], canonicalize_drug_name("Doxorubicin"))
  expect_true(all(is.na(out[2:5])))
})

test_that("rg_code_usable: empty, NI / UN / OT and unrecognised types are not usable", {
  code <- c("3639", "", NA, "NI", "ot", "J9000", "99.25", "X")
  expect_equal(rg_code_usable(code), c(TRUE, FALSE, FALSE, FALSE, FALSE, TRUE, TRUE, TRUE))
  ty <- c("RX", "RX", "RX", "RX", "RX", "UN", "OT", NA)
  expect_equal(rg_code_usable(code, ty, c("RX", "ND")), c(TRUE, FALSE, FALSE, FALSE, FALSE, FALSE, FALSE, FALSE))
  expect_equal(rg_code_usable("96413", "ch", c("CH", "09")), TRUE)      # type match ignores case
})

test_that("rg_raw_present: empty and NI / UN / OT text is absent", {
  expect_equal(rg_raw_present(c("Doxorubicin", " ", NA, "NI", "un", "x")), c(TRUE, FALSE, FALSE, FALSE, FALSE, TRUE))
})

test_that("the SQL usable-code and raw-present rules agree with the R rules", {
  skip_if_not_installed("duckdb")
  con <- DBI::dbConnect(duckdb::duckdb(), dbdir = ":memory:")
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE), add = TRUE)
  d <- data.frame(code = c("3639", "", NA, "NI", "ot", "J9000", "99.25", " 5 "),
                  ty   = c("RX", "RX", "RX", "RX", "RX", "UN", "OT", NA),
                  raw  = c("a", "", NA, "NI", "un", "b", " ", "c"), stringsAsFactors = FALSE)
  DBI::dbWriteTable(con, "tt", d)
  rec <- c("RX", "ND")
  q <- paste0("SELECT ", rg_sql_code_usable("code", "ty", rec), " AS cu, ", rg_sql_code_usable("code"), " AS cu2, ",
              rg_sql_raw_present("raw"), " AS rp FROM tt t")
  r <- DBI::dbGetQuery(con, q)
  expect_equal(as.logical(r$cu), rg_code_usable(d$code, d$ty, rec) & TRUE)
  expect_equal(as.logical(r$cu2), rg_code_usable(d$code))
  expect_equal(as.logical(r$rp), rg_raw_present(d$raw))
})

test_that("rg_pair_columns: RAW_X with X, X_DESCRIPTION with X, an explicit-map pair, and an unpaired column", {
  cols <- data.frame(table = c(rep("PROCEDURES", 5), rep("PRESCRIBING", 4), rep("TR", 3), rep("ODD", 2)),
                     column = c("ID", "PX", "PX_TYPE", "RAW_PX", "RAW_PX_TYPE",
                                "ID", "RXNORM_CUI", "RAW_RX_MED_NAME", "RAW_NOTE_TEXT",
                                "HISTOLOGICAL_TYPE", "HISTOLOGICAL_TYPE_DESCRIPTION", "SITE",
                                "ID", "RAW_ORPHAN"), stringsAsFactors = FALSE)
  em <- data.frame(table = "PRESCRIBING", raw = "RAW_RX_MED_NAME", coded = "RXNORM_CUI", note = "x", stringsAsFactors = FALSE)
  tm <- data.frame(table = "PROCEDURES", coded = "PX", type = "PX_TYPE", recognised = "CH,09,10", stringsAsFactors = FALSE)
  r <- rg_pair_columns(cols, em, tm)
  p <- r$pairs
  expect_equal(p$how[p$raw == "RAW_PX"], "RAW_X with X")
  expect_equal(p$coded[p$raw == "RAW_PX_TYPE"], "PX_TYPE")
  expect_equal(p$how[p$raw == "RAW_RX_MED_NAME"], "explicit map")          # no RX_MED_NAME column: only the map can pair it
  expect_equal(p$coded[p$raw == "RAW_RX_MED_NAME"], "RXNORM_CUI")
  expect_equal(p$coded[p$raw == "HISTOLOGICAL_TYPE_DESCRIPTION"], "HISTOLOGICAL_TYPE")
  expect_equal(p$type[p$raw == "RAW_PX"], "PX_TYPE")
  expect_equal(p$recognised[p$raw == "RAW_PX"], "CH,09,10")
  expect_true(is.na(p$type[p$raw == "RAW_RX_MED_NAME"]))
  # unpaired: nothing in the map or by name; none is silently skipped
  expect_setequal(paste(r$unpaired$table, r$unpaired$raw), c("PRESCRIBING RAW_NOTE_TEXT", "ODD RAW_ORPHAN"))
  expect_equal(nrow(p) + nrow(r$unpaired), 6L)
})

test_that("rg_pair_columns: an explicit entry whose columns do not both exist is not used", {
  cols <- data.frame(table = c("ENCOUNTER", "ENCOUNTER"), column = c("ID", "RAW_PAYER_NAME_PRIMARY"), stringsAsFactors = FALSE)
  em <- data.frame(table = "ENCOUNTER", raw = "RAW_PAYER_NAME_PRIMARY", coded = "PAYER_TYPE_PRIMARY", note = "x", stringsAsFactors = FALSE)
  r <- rg_pair_columns(cols, em)
  expect_equal(nrow(r$pairs), 0L)
  expect_equal(r$unpaired$raw, "RAW_PAYER_NAME_PRIMARY")
})

test_that("rg_value_listing_allowed: results, notes, names of people, addresses and identifiers are counts only", {
  ok  <- c("RAW_MEDADMIN_MED_NAME", "RAW_RX_MED_NAME", "RAW_PAYER_NAME_PRIMARY", "RAW_PX", "RAW_PX_TYPE", "RAW_LAB_NAME", "RAW_SEX", "RAW_DX",
           "HISTOLOGICAL_TYPE_DESCRIPTION", "RAW_ENC_TYPE")
  bad <- c("RAW_RESULT", "RAW_NOTE", "RESULT_COMMENT", "RAW_PATIENT_NAME", "RAW_FIRST_NAME", "RAW_ADDRESS_STREET", "RAW_ZIP",
           "RAW_PAYER_ID_PRIMARY", "RAW_PATID", "RAW_MRN", "RAW_BIRTH_DATE", "RAW_PROVIDER_NAME", "RAW_NARRATIVE")
  expect_true(all(rg_value_listing_allowed(ok)))
  expect_false(any(rg_value_listing_allowed(bad)))
})

test_that("rg_pct: shown only when numerator, denominator and their difference are not 1-10", {
  expect_equal(rg_pct(50, 100), "50.0%")
  expect_equal(rg_pct(0, 100), "0.0%")
  expect_equal(rg_pct(5, 100), "<11")
  expect_equal(rg_pct(95, 100), "<11")        # the complement is 5
  expect_equal(rg_pct(5, 8), "<11")
  expect_equal(rg_pct(0, 0), "")
})

test_that("rg_supp_blocks: complementary suppression inside a partition table; other columns untouched", {
  df <- data.frame(k = c("a", "b", "c"), x = c(5, 20, 30), y = c(40, 50, 60), z = c(100, 200, 300))
  out <- rg_supp_blocks(df, list(c("x", "y")))
  expect_equal(out$x[1], "<11")
  expect_equal(out$y[1], SUPP_WORD)           # row a has exactly one hidden cell: its smallest other cell is hidden too
  expect_equal(out$x[2], SUPP_WORD)           # column x has exactly one hidden cell: its smallest other cell is hidden too
  expect_equal(out$x[3], "30")
  expect_equal(df$z, out$z)
  expect_false(rg_has_small_cell(out[, c("x", "y")]))
  expect_true(rg_has_small_cell(df[, c("x", "y")]))
})

test_that("rg_text_flags: dose, diluent, bag, route, trial, brand and multi-drug flags", {
  nm <- c("doxorubicin 50 mg ivpb", "bleomycin in sodium chloride 0.9% 100 ml bag", "investigational study drug", "adriamycin", "plain")
  f <- rg_text_flags(nm, brand_terms = c("adriamycin"), multi_n = c(1L, 1L, 1L, 1L, 2L))
  expect_true(f$`dose or strength`[1]); expect_false(f$`dose or strength`[5])
  expect_true(f$`diluent or carrier`[2]); expect_true(f$`bag or volume`[2])
  expect_true(f$`route or form word`[1]); expect_true(f$`trial or investigational`[3])
  expect_true(f$`brand name`[4]); expect_false(f$`brand name`[1])
  expect_equal(f$`more than one treatment drug`, c(FALSE, FALSE, FALSE, FALSE, TRUE))
})

test_that("rg_ending_screen and rg_near_miss: screens for human review", {
  expect_equal(rg_ending_screen(c("zorbotinib 100 mg", "adalimumab", "tacrolimus", "aspirin", "obinutuzumab")), c(TRUE, FALSE, FALSE, FALSE, TRUE))
  vocab <- data.frame(term = c("cyclophosphamide", "vinblastine"), canonical = c("Cyclophosphamide", "Vinblastine"), stringsAsFactors = FALSE)
  r <- rg_near_miss(c("cyclo-phosphamide 500", "vinblastin", "vinblastine", "saline"), vocab)
  expect_equal(r$near_drug, c("Cyclophosphamide", "Vinblastine", NA, NA))
  expect_match(r$near_how[1], "separators"); expect_match(r$near_how[2], "edit distance 1")
})
