# Phase 219.5 am_N: J9268 correction, row-preservation invariants, per-drug episode streams,
# consumers of the treatment-type labels, R/206 36-column schema. Synthetic IDs and values only.

if (!exists("DRUG_OWN_LABELS_SWITCH")) suppressMessages(source(here::here("R", "00_config.R")))
if (!exists("build_immune_flags"))     suppressMessages(source(here::here("R", "utils", "utils_doi.R")))

stub_aim <- function(ids, sentinel = NULL, codes = NULL, return_records = FALSE) {
  flags <- dplyr::tibble(ID = as.character(ids), has_autoimmune_dx = FALSE,
                         qc_qualifying_no_valid_date = FALSE)
  if (return_records) list(flags = flags, records = dplyr::tibble()) else flags
}
bif <- function(ids, tbl) build_immune_flags(ids = ids, drug_names_by_patient = tbl,
                                             raw_history = FALSE, aim_fn = stub_aim)
dn <- function(...) {
  a <- list(...)
  dplyr::tibble(patient_id = rep(names(a), lengths(a)), drug_names = unlist(a, use.names = FALSE))
}

# `with_switch` flips the global config switch for one block (the helpers read it from globalenv).
with_switch <- function(value, code) {
  old <- get("DRUG_OWN_LABELS_SWITCH", envir = globalenv())
  assign("DRUG_OWN_LABELS_SWITCH", value, envir = globalenv())
  on.exit(assign("DRUG_OWN_LABELS_SWITCH", old, envir = globalenv()), add = TRUE)
  force(code)
}

# ---------------------------------------------------------------------------
# J9268 = pentostatin (chemotherapy). GG 2026-12-18: restored to Chemotherapy everywhere commit
# 896bf4b (2026-06-03) or later placed it with immunotherapy.
# ---------------------------------------------------------------------------
test_that("J9268 is Chemotherapy / Pentostatin in every config map", {
  expect_true("J9268" %in% TREATMENT_CODES$chemo_hcpcs)
  expect_false("J9268" %in% TREATMENT_CODES$immunotherapy_hcpcs)
  expect_identical(unname(DRUG_GROUPINGS[names(DRUG_GROUPINGS) == "J9268"]), "Chemotherapy")
  expect_identical(unname(CODE_SUBCATEGORY_MAP[["J9268"]]), "Pentostatin")
  expect_identical(unname(MEDICATION_LOOKUP[["J9268"]]), "Pentostatin")
  expect_identical(canonicalize_drug_name("Pentostatin"), "Pentostatin")
  # J9271 stays with pembrolizumab / immunotherapy
  expect_true("J9271" %in% TREATMENT_CODES$immunotherapy_hcpcs)
  expect_false("J9271" %in% TREATMENT_CODES$chemo_hcpcs)
})

test_that("a J9268-only patient has ever_pembrolizumab FALSE and drug name Pentostatin", {
  nm <- unname(MEDICATION_LOOKUP[["J9268"]])   # drug_name of a J9268 row comes from this lookup
  expect_identical(nm, "Pentostatin")
  res <- bif(c("pent_pt", "pembro_pt"), dn(pent_pt = nm, pembro_pt = "Pembrolizumab"))
  expect_false(res$ever_pembrolizumab[res$patient_id == "pent_pt"])
  expect_false(res$ever_nivolumab[res$patient_id == "pent_pt"])
  expect_true( res$ever_pembrolizumab[res$patient_id == "pembro_pt"])
})

test_that("J9268 row is never relabelled Pembrolizumab (code tier and name tier)", {
  skip_if(!DRUG_OWN_LABELS_SWITCH, "switch is off")
  expect_equal(apply_own_drug_type("Chemotherapy", "J9268", "Pentostatin"), "Chemotherapy")
  expect_equal(apply_own_drug_type("Immunotherapy", "J9268", "Pentostatin"), "Immunotherapy")
  expect_equal(apply_own_drug_type("Immunotherapy", "J9271", "Pembrolizumab (IV)"), PEMBROLIZUMAB_LABEL)
})

# ---------------------------------------------------------------------------
# Row-preservation invariants, switch off vs on
# ---------------------------------------------------------------------------
# One row per administration as the extractors return them, with the extractor's type: Immunotherapy
# for rows found through the immunotherapy lists, Chemotherapy for the chemotherapy extractor
# (including a name-captured row whose drug name is nivolumab).
fx <- function() {
  dplyr::tibble(
    patient_id      = c("p1", "p1", "p2", "p3", "p4", "p4", "p5", "p6", "p7", "p8", "p9", "p9"),
    treatment_date  = as.Date("2024-01-01") + c(0, 1, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0),
    triggering_code = c("J9042", "1147324", "J9299", "1597876", "J9271", "1657751",
                        "J9022", "J9070", "NAME:Nivolumab", "9999999", "J9268", "J9042"),
    drug_name       = c("Brentuximab Vedotin", "Brentuximab Vedotin", "Nivolumab", "Nivolumab",
                        "Pembrolizumab (IV)", "Pembrolizumab", "Atezolizumab", "Cyclophosphamide",
                        "Nivolumab", "nivolumab", "Pentostatin", "Brentuximab Vedotin"),
    treatment_type  = c("Immunotherapy", "Immunotherapy", "Immunotherapy", "Immunotherapy",
                        "Immunotherapy", "Immunotherapy", "Immunotherapy", "Chemotherapy",
                        "Chemotherapy", "Immunotherapy", "Chemotherapy", "Immunotherapy")
  )
}
drug_match <- function(d) {
  x <- tolower(d$drug_name)
  list(bv = grepl("brentuximab", x), nivo = grepl("nivolumab", x), pembro = grepl("pembrolizumab", x))
}

test_that("per drug: administration rows and distinct patients are identical switch off vs on", {
  d <- fx()
  relabel <- function(sw) with_switch(sw,
    dplyr::mutate(d, treatment_type = apply_own_drug_type(treatment_type, triggering_code, drug_name)))
  off <- relabel(FALSE); on <- relabel(TRUE)
  expect_equal(nrow(off), nrow(on))
  expect_identical(dplyr::select(off, -treatment_type), dplyr::select(on, -treatment_type))
  for (k in c("bv", "nivo", "pembro")) {
    expect_equal(sum(drug_match(off)[[k]]), sum(drug_match(on)[[k]]), info = k)
    expect_equal(dplyr::n_distinct(off$patient_id[drug_match(off)[[k]]]),
                 dplyr::n_distinct(on$patient_id[drug_match(on)[[k]]]), info = k)
  }
})

test_that("Immunotherapy rows (off) == Immunotherapy + the three labels (on); others unchanged", {
  d <- fx()
  off <- with_switch(FALSE, apply_own_drug_type(d$treatment_type, d$triggering_code, d$drug_name))
  on  <- with_switch(TRUE,  apply_own_drug_type(d$treatment_type, d$triggering_code, d$drug_name))
  expect_equal(sum(off == "Immunotherapy"),
               sum(on %in% c("Immunotherapy", BRENTUXIMAB_LABEL, NIVOLUMAB_LABEL, PEMBROLIZUMAB_LABEL)))
  expect_identical(off, d$treatment_type)
  expect_equal(on[d$triggering_code == "J9022"], "Immunotherapy")           # atezolizumab keeps its label
  expect_true(all(on[d$treatment_type == "Chemotherapy"] == "Chemotherapy"))
  # name-identified row (unlisted code, drug_name nivolumab, incoming Immunotherapy) gets Nivolumab
  expect_equal(on[d$triggering_code == "9999999"], NIVOLUMAB_LABEL)
  expect_equal(on[d$triggering_code %in% c("J9042", "1147324")], rep(BRENTUXIMAB_LABEL, 3L))
  expect_equal(on[d$triggering_code %in% c("J9299", "1597876")], rep(NIVOLUMAB_LABEL, 2L))
  expect_equal(on[d$triggering_code %in% c("J9271", "1657751")], rep(PEMBROLIZUMAB_LABEL, 2L))
})

test_that("a Chemotherapy row whose drug_name mentions nivolumab is not relabelled", {
  skip_if(!DRUG_OWN_LABELS_SWITCH, "switch is off")
  expect_equal(apply_own_drug_type("Chemotherapy", "NAME:Nivolumab", "Nivolumab"), "Chemotherapy")
  expect_equal(apply_own_drug_type("Chemotherapy", "J9070", "Cyclophosphamide,Nivolumab"), "Chemotherapy")
})

# ---------------------------------------------------------------------------
# Episode streams. The episode functions live in R/25 and R/26 (scripts): evaluate only their
# function definitions.
# ---------------------------------------------------------------------------
load_episode_fns <- function() {
  e <- new.env(parent = globalenv())
  e$HISTORICAL_CUTOFF <- as.Date("2012-01-01")   # defined in R/26 itself; only the comparison matters here
  want <- list(c("R/25_treatment_durations.R", "assign_episode_ids"),
               c("R/26_treatment_episodes.R", "calculate_episodes_detailed"),
               c("R/26_treatment_episodes.R", "annotate_detail_with_episodes"))
  for (w in want) {
    for (ex in parse(here::here(w[1]), keep.source = FALSE)) {
      if (is.call(ex) && identical(ex[[1]], as.name("<-")) && is.name(ex[[2]]) &&
          identical(as.character(ex[[2]]), w[2])) eval(ex, envir = e)
    }
  }
  e
}

test_that("split_dates_by_own_label: mixed BV + nivolumab patient gets one episode per drug; rows preserved", {
  fns <- load_episode_fns()
  skip_if_not(all(c("assign_episode_ids", "calculate_episodes_detailed",
                    "annotate_detail_with_episodes") %in% ls(fns)))
  dates <- dplyr::tibble(
    ID = c("m1", "m1", "m1", "m1", "m2"),
    treatment_date = as.Date("2024-03-01") + c(0, 0, 10, 20, 0),
    triggering_code = c("J9042", "J9299", "J9299", "J9022", "J9022"),
    ENCOUNTERID = NA_character_,
    source_hint = "PROCEDURES"
  )
  build <- function(sw) with_switch(sw, {
    streams <- split_dates_by_own_label(dates, "Immunotherapy")
    out <- lapply(names(streams), function(ty) {
      ep  <- fns$calculate_episodes_detailed(streams[[ty]], gap_threshold = 180L)
      det <- fns$annotate_detail_with_episodes(streams[[ty]], ep, gap_threshold = 180L)
      list(ep = dplyr::mutate(ep, treatment_type = ty), det = dplyr::mutate(det, treatment_type = ty))
    })
    list(names = names(streams),
         ep  = dplyr::bind_rows(lapply(out, `[[`, "ep")),
         det = dplyr::bind_rows(lapply(out, `[[`, "det")))
  })
  off <- build(FALSE); on <- build(TRUE)
  expect_identical(off$names, "Immunotherapy")
  expect_equal(nrow(off$det), nrow(dates))
  expect_equal(nrow(on$det),  nrow(dates))                    # no row lost or doubled
  expect_setequal(on$names, c("Immunotherapy", BRENTUXIMAB_LABEL, NIVOLUMAB_LABEL))
  expect_equal(sum(off$ep$patient_id == "m1"), 1L)            # one combined episode with the switch off
  m1 <- on$ep[on$ep$patient_id == "m1", ]
  expect_equal(sort(m1$treatment_type), sort(c("Immunotherapy", BRENTUXIMAB_LABEL, NIVOLUMAB_LABEL)))
  expect_false(any(grepl("J9042", m1$triggering_codes[m1$treatment_type == NIVOLUMAB_LABEL])))
  expect_false(any(grepl("J9299", m1$triggering_codes[m1$treatment_type == BRENTUXIMAB_LABEL])))
  # other types and the empty frame pass through unchanged
  expect_identical(names(with_switch(TRUE, split_dates_by_own_label(dates, "Chemotherapy"))), "Chemotherapy")
  expect_identical(names(with_switch(TRUE, split_dates_by_own_label(dates[0, ], "Immunotherapy"))), "Immunotherapy")
  # mapping the labels back restores the five-type view
  expect_equal(unique(revert_own_labels(on$det$treatment_type)), "Immunotherapy")
})

# ---------------------------------------------------------------------------
# Consumers that filter by treatment type
# ---------------------------------------------------------------------------
test_that("regimen type vectors carry the own labels when the switch is on", {
  skip_if(!DRUG_OWN_LABELS_SWITCH, "switch is off")
  expect_true(all(c("Chemotherapy", "Immunotherapy", OWN_DRUG_LABELS) %in% REGIMEN_SYSTEMIC_TYPES))
  expect_true(all(c("Immunotherapy", OWN_DRUG_LABELS) %in% REGIMEN_IMMUNO_TYPES))
  expect_false("Chemotherapy" %in% REGIMEN_IMMUNO_TYPES)
})

test_that("R/203 TX_TYPES: a patient whose only treatment is one of the three drugs counts as treated", {
  txt  <- readLines(here::here("R", "203_no_treatment_characterization.R"), warn = FALSE)
  line <- grep("^TX_TYPES <- ", txt, value = TRUE)
  expect_length(line, 1L)
  tx <- eval(parse(text = line), envir = globalenv())
  expect_true(all(OWN_DRUG_LABELS %in% tx))
  gantt <- dplyr::tibble(ID = c("a", "b"), treatment_type = c(NIVOLUMAB_LABEL, "HL Diagnosis"))
  expect_equal(unique(gantt$ID[gantt$treatment_type %in% tx]), "a")
})

test_that("death rule counts a dose of any of the three drugs as a treatment encounter (D05)", {
  skip_if(!DRUG_OWN_LABELS_SWITCH, "switch is off")
  expect_true(all(OWN_DRUG_LABELS %in% DEATH_RULE_TREATMENT_TYPES))
  detail <- dplyr::tibble(
    patient_id = c("a", "b", "c", "d"),
    treatment_type = c(BRENTUXIMAB_LABEL, NIVOLUMAB_LABEL, PEMBROLIZUMAB_LABEL, "HL Diagnosis"),
    treatment_date = as.Date("2024-05-01") + 0:3)
  lt <- load_last_treatment_dates(detail = detail)
  expect_setequal(lt$ID, c("a", "b", "c"))
})

# ---------------------------------------------------------------------------
# R/206: schema from R/142, patient-flag carry
# ---------------------------------------------------------------------------
test_that("episodes_schema_from_r142 reads the 36-name schema and its 32/34 prefixes", {
  sch <- episodes_schema_from_r142()
  expect_false(anyDuplicated(sch) > 0)
  expect_identical(tail(sch, 2), c("ever_nivolumab", "ever_pembrolizumab"))
  s34 <- schema_prefix(sch, "ever_avd"); s32 <- schema_prefix(sch, "ever_abvd_plus")
  expect_identical(s34, sch[seq_along(s34)]); expect_identical(s32, sch[seq_along(s32)])
  expect_identical(setdiff(sch, s34), c("ever_nivolumab", "ever_pembrolizumab"))
  expect_identical(setdiff(s34, s32), c("avd_episode", "ever_avd"))
})

test_that("direct_mode_checks compares against the 36-name schema, not the 34-name one", {
  sch <- episodes_schema_from_r142(); s34 <- schema_prefix(sch, "ever_avd")
  core <- "Doxorubicin; Bleomycin; Vinblastine; Dacarbazine"
  d <- as.data.frame(stats::setNames(rep(list(NA_character_), length(sch)), sch), stringsAsFactors = FALSE)
  d <- d[rep(1, 3), ]
  d$patient_id <- c("a", "a", "b"); d$treatment_type <- c("HL Diagnosis", "Chemotherapy", "HL Diagnosis")
  d$drug_names <- c(NA, core, NA); d$abvd_class <- c(NA, "ABVD", NA)
  d$abvd_episode <- c("FALSE", "TRUE", "FALSE"); d$avd_episode <- "FALSE"
  d$ever_abvd <- c("TRUE", "TRUE", "FALSE"); d$ever_avd <- "FALSE"
  r36 <- direct_mode_checks(d, sch, expected_hl = 2L)
  expect_true(r36$schema_in_order)
  expect_false(direct_mode_checks(d, s34, expected_hl = 2L)$schema_in_order)
  expect_false(direct_mode_checks(d[, s34], sch, expected_hl = 2L)$schema_in_order)
})

test_that("carry_patient_flags: carries by patient, stops on missing or varying patients", {
  out  <- data.frame(patient_id = c("a", "a", "b"), x = 1:3, stringsAsFactors = FALSE)
  live <- data.frame(patient_id = c("a", "a", "b", "c"),
                     ever_nivolumab = c("TRUE", "TRUE", "FALSE", "TRUE"),
                     ever_pembrolizumab = c("FALSE", "FALSE", "FALSE", "FALSE"), stringsAsFactors = FALSE)
  res <- carry_patient_flags(out, live, c("ever_nivolumab", "ever_pembrolizumab"))
  expect_identical(res$ever_nivolumab, c("TRUE", "TRUE", "FALSE"))
  expect_identical(nrow(res), nrow(out))
  expect_error(carry_patient_flags(out, live[live$patient_id != "b", ], "ever_nivolumab"), "absent")
  live$ever_nivolumab[2] <- "FALSE"
  expect_error(carry_patient_flags(out, live, "ever_nivolumab"), "varies within patient")
  expect_error(carry_patient_flags(out, live[, c("patient_id", "ever_pembrolizumab")], "ever_nivolumab"), "lacks")
})
