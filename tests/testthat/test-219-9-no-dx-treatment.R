# Phase 219.9: switch for visit diagnosis codes as a treatment source (DX_AS_TREATMENT_SWITCH, default on). Synthetic tables only.
# The extractor functions are read out of R/25 and R/26 (the scripts cannot be sourced: they run the pipeline) and
# run against in-memory tables, with the switch on and off.

library(testthat)
if (!exists("DRUG_NAME_ALIASES")) source(here::here("R", "00_config.R"))

fn_env <- function(file, names, env) {
  for (e in parse(here::here(file))) {
    if (is.call(e) && identical(e[[1]], as.name("<-")) && is.name(e[[2]]) && as.character(e[[2]]) %in% names) eval(e, env)
  }
  env
}
d <- as.Date
DX_ROWS <- data.frame(
  ID = c("A1", "A2", "A3", "A4", "B1", "C1", "A5"),
  DX = c("Z51.11", "Z51.0", "Z51.12", "V58.11", "Z51.11", "C81.90", "V58.0"),
  DX_TYPE = c("10", "10", "10", "09", "10", "10", "09"),
  DX_DATE = d(c("2020-01-01", "2020-01-02", "2020-01-03", "2020-01-04", "2020-02-02", "2020-01-05", "2020-01-06")),
  ENCOUNTERID = paste0("E", 1:7), stringsAsFactors = FALSE)
PX_ROWS <- data.frame(
  ID = c("B1", "R1", "I1"),
  PX = c(TREATMENT_CODES$chemo_hcpcs[1], TREATMENT_CODES$radiation_cpt[1], TREATMENT_CODES$immunotherapy_hcpcs[1]),
  PX_TYPE = "CH", PX_DATE = d(c("2020-02-01", "2020-03-01", "2020-04-01")), ENCOUNTERID = c("E8", "E9", "E10"),
  stringsAsFactors = FALSE)

mk_env <- function(switch_on) {
  env <- new.env(parent = globalenv())
  tabs <- list(DIAGNOSIS = DX_ROWS, PROCEDURES = PX_ROWS)
  env$get_pcornet_table <- function(table_name, con = NULL) tabs[[table_name]]
  env$get_chemo_hits <- function(...) NULL
  env$load_ndc_crosswalk <- function() NULL
  env$DX_AS_TREATMENT_SWITCH <- switch_on
  env$MEDADMIN_NAME_MATCH_SWITCH <- FALSE
  env$OUTPUT_RDS <- tempfile(fileext = ".rds")      # absent: the extractor then writes nothing
  fn_env("R/25_treatment_durations.R", c("stack_and_dedup", "extract_chemo_dates", "extract_radiation_dates"), env)
  fn_env("R/26_treatment_episodes.R", c("stack_and_dedup_with_codes", "extract_chemo_dates_with_codes",
                                         "extract_radiation_dates_with_codes", "extract_immunotherapy_dates_with_codes"), env)
  env
}
quietly <- function(x) suppressMessages(x)
on <- mk_env(TRUE); off <- mk_env(FALSE)
TYPES <- list(Chemotherapy = "extract_chemo_dates_with_codes", Radiation = "extract_radiation_dates_with_codes",
              Immunotherapy = "extract_immunotherapy_dates_with_codes")
run <- function(env, f) quietly(env[[f]]())
DX_SET <- ndx_dx_code_set()

test_that("switch on: diagnosis-code rows are present; off: exactly those rows are gone, nothing else changes", {
  for (ty in names(TYPES)) {
    r_on <- run(on, TYPES[[ty]]); r_off <- run(off, TYPES[[ty]])
    is_dx <- r_on$source_hint == "DIAGNOSIS"
    expect_true(any(is_dx), info = ty)                                   # switch on still has the diagnosis source
    expect_true(all(ndx_is_dx_code(r_on$triggering_code[is_dx])), info = ty)
    expect_false(any(r_off$source_hint == "DIAGNOSIS"), info = ty)
    expect_false(any(ndx_is_dx_code(r_off$triggering_code)), info = ty)
    expect_equal(as.data.frame(r_off), `rownames<-`(as.data.frame(r_on[!is_dx, ]), NULL), info = ty)    # off = on minus the diagnosis rows
  }
})

test_that("switch on equals the diagnosis rows the pre-219.9 code produced (filter on the code lists)", {
  r <- run(on, TYPES$Chemotherapy)
  want <- DX_ROWS[(DX_ROWS$DX_TYPE == "10" & DX_ROWS$DX %in% TREATMENT_CODES$chemo_dx_icd10) |
                    (DX_ROWS$DX_TYPE == "09" & DX_ROWS$DX %in% TREATMENT_CODES$chemo_dx_icd9), ]
  expect_setequal(r$ID[r$source_hint == "DIAGNOSIS"], want$ID)
  expect_equal(sort(r$treatment_date[r$source_hint == "DIAGNOSIS"]), sort(want$DX_DATE))
  expect_false("C1" %in% r$ID)                                            # the HL diagnosis itself is never a treatment source
})

test_that("a patient whose only evidence is a visit diagnosis code has no treatment row with the switch off", {
  expect_false("A1" %in% run(off, TYPES$Chemotherapy)$ID)
  expect_false("A4" %in% run(off, TYPES$Chemotherapy)$ID)
  expect_false("A2" %in% run(off, TYPES$Radiation)$ID)
  expect_false("A5" %in% run(off, TYPES$Radiation)$ID)
  expect_false("A3" %in% run(off, TYPES$Immunotherapy)$ID)
  expect_true("A1" %in% run(on, TYPES$Chemotherapy)$ID)
  expect_true("A3" %in% run(on, TYPES$Immunotherapy)$ID)
})

test_that("a patient with procedure evidence keeps the procedure row and loses only the diagnosis row", {
  r_on <- run(on, TYPES$Chemotherapy); r_off <- run(off, TYPES$Chemotherapy)
  expect_equal(sum(r_on$ID == "B1"), 2L)
  expect_equal(sum(r_off$ID == "B1"), 1L)
  expect_equal(r_off$source_hint[r_off$ID == "B1"], "PROCEDURES")
  expect_true("R1" %in% run(off, TYPES$Radiation)$ID)
  expect_true("I1" %in% run(off, TYPES$Immunotherapy)$ID)
})

test_that("R/25 date extractors follow the switch the same way", {
  c_on <- quietly(on$extract_chemo_dates()); c_off <- quietly(off$extract_chemo_dates())
  expect_true(all(c("A1", "A4", "B1") %in% c_on$ID))
  expect_setequal(unique(c_off$ID), "B1")
  r_on <- quietly(on$extract_radiation_dates()); r_off <- quietly(off$extract_radiation_dates())
  expect_true(all(c("A2", "A5", "R1") %in% r_on$ID))
  expect_setequal(unique(r_off$ID), "R1")
})

test_that("every diagnosis read in R/25 and R/26 is behind the switch; the code lists are still in config", {
  for (f in c("R/25_treatment_durations.R", "R/26_treatment_episodes.R")) {
    txt <- paste(readLines(here::here(f), warn = FALSE), collapse = "\n")
    n_all <- lengths(regmatches(txt, gregexpr('get_pcornet_table\\("DIAGNOSIS"\\)', txt)))
    n_guard <- lengths(regmatches(txt, gregexpr('isTRUE\\(DX_AS_TREATMENT_SWITCH\\) && !is\\.null\\(get_pcornet_table\\("DIAGNOSIS"\\)\\)', txt)))
    expect_gt(n_guard, 0L)
    expect_equal(n_all, 2L * n_guard, info = f)
  }
  expect_true(all(c("chemo_dx_icd10", "chemo_dx_icd9", "immunotherapy_dx_icd10", "immunotherapy_dx_icd9",
                    "radiation_dx_icd10", "radiation_dx_icd9") %in% names(TREATMENT_CODES)))
  expect_setequal(DX_SET, c("Z5111", "V5811", "Z5112", "V5812", "Z510", "V580"))
})

test_that("switch defined from R2199_DX_TREATMENT, default on", {
  expect_identical(DX_AS_TREATMENT_SWITCH, !identical(Sys.getenv("R2199_DX_TREATMENT"), "off"))
  if (!nzchar(Sys.getenv("R2199_DX_TREATMENT"))) expect_true(DX_AS_TREATMENT_SWITCH)
})

# ---- report helpers -----------------------------------------------------------------------------------------------------
test_that("ndx_disp3 never prints 1-10 and hides what arithmetic would reveal", {
  x <- ndx_disp3(c(100, 20, 8, 15, 12, 3), c(95, 8, 20, 12, 12, 3))
  expect_false(ndx_has_bare_small(x))
  expect_equal(x$change[1], "<11")                  # small drop: hidden
  expect_equal(x$post[1], SUPP_WORD)                # before and after both >= 11: "after" hidden
  expect_equal(x$post[2], "<11"); expect_equal(x$change[2], SUPP_WORD)   # 20 -> 8: change would reveal 8
  expect_equal(x$pre[3], "<11"); expect_equal(x$change[3], SUPP_WORD)    # 8 -> 20
  expect_equal(x$change[5], "0")
})

test_that("ndx_split hides the next smallest cell when exactly one cell is 1-10", {
  expect_equal(ndx_split(c(500, 4, 30)), c("500", "<11", SUPP_WORD))
  expect_equal(ndx_split(c(500, 40)), c("500", "40"))
  expect_equal(ndx_median(c(1, 2)), "<11")
})

test_that("ndx_part_total hides a total that a visible part would reveal", {
  expect_equal(ndx_part_total(50, 6, 44), SUPP_WORD)
  expect_equal(ndx_part_total(50, 20, 30), "50")
  expect_equal(ndx_part_total(8, 3, 5), "<11")
})

mkd <- function(pid, type, dt, code, ep = NA) data.frame(patient_id = pid, treatment_type = type, date = d(dt), code = code,
  episode_number = ep, key = paste(pid, type, dt, code, sep = "\r"), stringsAsFactors = FALSE)

test_that("episode fates: removed, boundaries moved, fewer dates", {
  e0 <- data.frame(patient_id = c("a", "b", "c", "e"), treatment_type = "Chemotherapy", episode_number = "1",
                   start = d(c("2020-01-01", "2020-01-01", "2020-01-01", "2020-06-01")),
                   stop = d(c("2020-01-01", "2020-04-10", "2020-01-20", "2020-06-01")), n_dates = c(1, 3, 3, 1), stringsAsFactors = FALSE)
  e1 <- data.frame(patient_id = c("b", "b", "c"), treatment_type = "Chemotherapy", episode_number = "1",
                   start = d(c("2020-01-01", "2020-04-10", "2020-01-01")), stop = d(c("2020-01-01", "2020-04-10", "2020-01-10")),
                   n_dates = c(1, 1, 2), stringsAsFactors = FALSE)
  keys <- paste(c("a", "e"), "Chemotherapy", "1", sep = "\r")
  f <- ndx_episode_fates(e0, e1, keys)
  expect_equal(as.character(f$fate), c(NDX_FATES[1], NDX_FATES[2], NDX_FATES[3], NDX_FATES[1]))
  expect_equal(ndx_episodes_added(e0, e1), 0L)
})

test_that("first / last date shifts and death changes", {
  d0 <- rbind(mkd("a", "Chemotherapy", "2020-01-01", "Z51.11"), mkd("a", "Chemotherapy", "2020-03-01", "J9000"),
              mkd("a", "Chemotherapy", "2020-09-01", "Z51.11"), mkd("a", "Death", "2020-05-01", "DEATH"),
              mkd("b", "Chemotherapy", "2020-01-01", "J9000"))
  d1 <- d0[!ndx_is_dx_code(d0$code), ]
  d1 <- rbind(d1, mkd("a", "Death", "2020-05-01", "DEATH")[0, ])
  fl <- ndx_first_last(d0, d1, "Chemotherapy")
  a <- fl[fl$patient_id == "a", ]
  expect_equal(a$first_shift, 60); expect_equal(a$last_shift, 184)
  expect_equal(as.character(ndx_band(c(10, 30, 180, 181))), NDX_BANDS[c(1, 2, 2, 3)])
  # death on 2020-05-01 was ignored before (treatment on 2020-09-01 is >= 14 days later); after, last treatment is 2020-03-01
  d0 <- d0[d0$treatment_type != "Death", ]; d1 <- d1[d1$treatment_type != "Death", ]
  dth <- mkd("a", "Death", "2020-05-01", "DEATH")
  r <- ndx_death_changes(d0, rbind(d1, dth), "Chemotherapy", grace = 14L, inclusive = TRUE, basis = "last_treatment")
  expect_equal(r$gained, 1L); expect_equal(r$gained_explained, 1L); expect_equal(r$unexplained, 0L)
  r2 <- ndx_death_changes(rbind(d0, dth), d1, "Chemotherapy", grace = 14L, inclusive = TRUE, basis = "last_treatment")
  expect_equal(r2$lost, 1L); expect_equal(r2$unexplained, 1L)
})

test_that("219.8 report: the To_label table hides a small before / after difference (disp3), no side-by-side supp_cell pair", {
  txt <- paste(readLines(here::here("R", "219_8_base_terms_report.R"), warn = FALSE), collapse = "\n")
  expect_true(grepl("disp3(as.numeric(lab0), as.numeric(lab1))", txt, fixed = TRUE))
  expect_false(grepl("`episodes before` = supp_cell(lab0)", txt, fixed = TRUE))
})
