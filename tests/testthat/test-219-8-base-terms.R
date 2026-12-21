# Phase 219.8: base-name terms in the shared name vocabulary. Synthetic tables only (real drug names, no data).
library(testthat)
if (!exists("DRUG_NAME_ALIASES")) source(here::here("R", "00_config.R"))

tmap <- tibble::tibble(
  canonical = c("Vincristine Sulfate", "Fludarabine Phosphate", "Doxorubicin", "Polatuzumab Vedotin-Piiq",
                "Vinorelbine Tartrate", "Calcium Folinate", "Calcium Leucovorin", "Sodium Thing", "Carboplatin"),
  treatment_type = "Chemotherapy", type_basis = "test")
LOOK <- setNames(tmap$canonical, paste0("C", seq_len(nrow(tmap))))
mk <- function(on) ua_name_vocab(tmap, aliases = character(0), lookup = LOOK, base_terms = on)
v_on <- mk(TRUE); v_off <- mk(FALSE)
res <- function(x, v) ua_resolve_names(x, v, tmap)

test_that("a plain base name resolves with the switch on and not with it off", {
  expect_equal(res("Vincristine 1 mg/mL injection", v_on), "Vincristine Sulfate")
  expect_equal(res("fludarabine", v_on), "Fludarabine Phosphate")
  expect_equal(res("POLATUZUMAB 140 mg vial", v_on), "Polatuzumab Vedotin-Piiq")
  expect_true(is.na(res("Vincristine 1 mg/mL injection", v_off)))
  expect_true(is.na(res("fludarabine", v_off)))
})

test_that("switch off gives exactly the pre-219.8 vocabulary; on only adds terms", {
  expect_false("vincristine" %in% v_off$term)
  expect_true(all(v_off$term %in% v_on$term))
  expect_setequal(setdiff(v_on$term, v_off$term), c("vincristine", "fludarabine", "polatuzumab", "vinorelbine"))
})

test_that("a full listed name still resolves once", {
  expect_equal(res("Vincristine Sulfate 2 mg", v_on), "Vincristine Sulfate")
  r <- ua_resolve_all_names("Vincristine Sulfate 2 mg", v_on, tmap)
  expect_equal(nrow(r), 1L); expect_equal(r$canonical, "Vincristine Sulfate")
  expect_equal(nrow(ua_resolve_all_names("vincristine", v_on, tmap)), 1L)
})

test_that("an ambiguous base word adds nothing and is listed", {
  tm2 <- tibble::tibble(canonical = c("Foobarine Alfa", "Foobarine Beta"), treatment_type = "Chemotherapy", type_basis = "t")
  b2 <- ua_base_terms(tm2, tibble::tibble(term = character(0), canonical = character(0)))
  expect_equal(nrow(b2$added), 0L)
  expect_setequal(b2$ambiguous$canonical, c("Foobarine Alfa", "Foobarine Beta"))
})

test_that("a salt, carrier or generic word alone never resolves", {
  for (w in c("sodium", "calcium", "sulfate", "phosphate", "acetate", "liposomal", "injection", "hydrochloride"))
    expect_true(is.na(res(paste(w, "50 mg"), v_on)), info = w)
  expect_false(any(c("sodium", "calcium") %in% v_on$term))
  expect_equal(res("carboplatin", v_on), "Carboplatin")
})

test_that("terms under 5 characters are never added", {
  tm3 <- tibble::tibble(canonical = "Ado-Trastuzumab Emtansine", treatment_type = "Chemotherapy", type_basis = "t")
  expect_equal(nrow(ua_base_terms(tm3, tibble::tibble(term = character(0), canonical = character(0)))$added), 0L)
})

test_that("the real vocabulary: switch off equals today; on adds the reviewed list", {
  tm <- ua_drug_type_map()
  skip_if_not("Vincristine Sulfate" %in% tm$canonical, "reference workbook (MEDICATION_LOOKUP) not available here: verify on HiPerGator")
  a <- ua_name_vocab(tm, base_terms = FALSE); b <- ua_name_vocab(tm, base_terms = TRUE)
  add <- b$term[!b$term %in% a$term]
  expect_true(all(c("vincristine", "fludarabine", "leuprolide", "vinorelbine", "goserelin") %in% add))
  rv <- utils::read.csv(here::here(".planning", "phases", "219.8-base-name-terms", "added_terms.csv"))
  expect_setequal(rv$term, add)
})
