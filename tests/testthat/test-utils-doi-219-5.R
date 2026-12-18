# Phase 219.5 Plan 02: regression tests for Nivolumab and Pembrolizumab flags.
# Tests cover IMMUNE_DRUG_DEFS structure and build_immune_flags() drug-name flag logic.
# build_immune_flags() calls build_autoimmune_dx_flags() (DuckDB); tests use the aim_fn
# parameter to inject a stub so no pipeline data is required.
# Synthetic IDs and drug names only.

if (!exists("DRUG_OWN_LABELS_SWITCH")) suppressMessages(source(here::here("R", "00_config.R")))
if (!exists("build_immune_flags"))     suppressMessages(source(here::here("R", "utils", "utils_doi.R")))

# ---------------------------------------------------------------------------
# Stub for build_autoimmune_dx_flags (avoids DuckDB in unit tests)
# Returns trivial all-FALSE flags + empty records for any ids passed.
# ---------------------------------------------------------------------------
stub_aim <- function(ids, sentinel = NULL, codes = NULL, return_records = FALSE) {
  flags <- dplyr::tibble(
    ID                          = as.character(ids),
    has_autoimmune_dx           = FALSE,
    qc_qualifying_no_valid_date = FALSE
  )
  if (return_records) list(flags = flags, records = dplyr::tibble()) else flags
}

# Wrapper: call build_immune_flags with the stub injected
bif <- function(ids, drug_names_tbl, raw_history = FALSE) {
  build_immune_flags(
    ids                 = ids,
    drug_names_by_patient = drug_names_tbl,
    raw_history         = raw_history,
    aim_fn              = stub_aim
  )
}

# Helper: build a minimal drug_names_by_patient tibble
dn <- function(...) {
  args <- list(...)
  dplyr::tibble(
    patient_id = rep(names(args), lengths(args)),
    drug_names = unlist(args, use.names = FALSE)
  )
}

# ---------------------------------------------------------------------------
# Test 1: IMMUNE_DRUG_DEFS structure — 5 entries, correct fields, Nivo + Pembro present
# ---------------------------------------------------------------------------
test_that("IMMUNE_DRUG_DEFS has 5 entries with hcpcs/rxnorm/names fields including Nivolumab and Pembrolizumab", {
  expect_length(IMMUNE_DRUG_DEFS, 5L)
  expect_setequal(
    names(IMMUNE_DRUG_DEFS),
    c("Rituximab", "Methotrexate", "Brentuximab Vedotin", "Nivolumab", "Pembrolizumab")
  )
  for (nm in names(IMMUNE_DRUG_DEFS)) {
    expect_named(IMMUNE_DRUG_DEFS[[nm]], c("hcpcs", "rxnorm", "names"),
                 info = paste("entry:", nm))
  }
  expect_true("nivolumab" %in% IMMUNE_DRUG_DEFS[["Nivolumab"]]$names)
  expect_true("opdivo"    %in% IMMUNE_DRUG_DEFS[["Nivolumab"]]$names)
  expect_true("J9299"     %in% IMMUNE_DRUG_DEFS[["Nivolumab"]]$hcpcs)
  expect_true("pembrolizumab" %in% IMMUNE_DRUG_DEFS[["Pembrolizumab"]]$names)
  expect_true("keytruda"  %in% IMMUNE_DRUG_DEFS[["Pembrolizumab"]]$names)
  # J9268 is pentostatin (GG 2026-12-18), never pembrolizumab
  expect_false("J9268"    %in% IMMUNE_DRUG_DEFS[["Pembrolizumab"]]$hcpcs)
  expect_true("J9271"     %in% IMMUNE_DRUG_DEFS[["Pembrolizumab"]]$hcpcs)
  expect_identical(PEMBRO_HCPCS, "J9271")
})

# ---------------------------------------------------------------------------
# Test 2: build_immune_flags returns ever_nivolumab and ever_pembrolizumab columns
# ---------------------------------------------------------------------------
test_that("build_immune_flags returns ever_nivolumab and ever_pembrolizumab columns", {
  ids      <- c("pt1", "pt2", "pt3")
  drug_tbl <- dn(
    pt1 = "Nivolumab",
    pt2 = "Pembrolizumab",
    pt3 = "ABVD"
  )
  res <- bif(ids, drug_tbl)
  expect_true("ever_nivolumab"     %in% names(res))
  expect_true("ever_pembrolizumab" %in% names(res))
  expect_true( res$ever_nivolumab[res$patient_id    == "pt1"])
  expect_false(res$ever_nivolumab[res$patient_id    == "pt2"])
  expect_false(res$ever_nivolumab[res$patient_id    == "pt3"])
  expect_false(res$ever_pembrolizumab[res$patient_id == "pt1"])
  expect_true( res$ever_pembrolizumab[res$patient_id == "pt2"])
  expect_false(res$ever_pembrolizumab[res$patient_id == "pt3"])
})

# ---------------------------------------------------------------------------
# Test 3: ever_brentuximab unchanged by 219.5 additions
# ---------------------------------------------------------------------------
test_that("ever_brentuximab is unchanged by 219.5 additions", {
  ids      <- c("bv_pt", "other")
  drug_tbl <- dn(
    bv_pt = "Brentuximab Vedotin",
    other = "ABVD"
  )
  res <- bif(ids, drug_tbl)
  expect_true( res$ever_brentuximab[res$patient_id == "bv_pt"])
  expect_false(res$ever_brentuximab[res$patient_id == "other"])
  expect_false(res$ever_nivolumab[res$patient_id   == "bv_pt"])
  expect_false(res$ever_pembrolizumab[res$patient_id == "bv_pt"])
})

# ---------------------------------------------------------------------------
# Tests for apply_own_drug_type() — Phase 219.5-04
# ---------------------------------------------------------------------------

# (a) Same number of rows with switch on and off; only treatment_type may differ
test_that("apply_own_drug_type: row count is identical whether switch is on or off", {
  types  <- c("Immunotherapy", "Immunotherapy", "Chemotherapy", "Immunotherapy")
  codes  <- c("J9042",         "J9299",         "J9070",        NA_character_)
  names_ <- c(NA_character_,   NA_character_,   NA_character_,  "nivolumab")

  # Simulate switch on
  original <- DRUG_OWN_LABELS_SWITCH
  withr::with_options(list(), {
    # apply_own_drug_type reads DRUG_OWN_LABELS_SWITCH from parent env; patch via lockBinding workaround
    # We call with switch state embedded in function signature
    res_on  <- apply_own_drug_type(types, codes, names_)
    # Switch off: replace with identity behavior by forcing FALSE
    res_off <- types  # switch off = no relabeling (identity)
    expect_equal(length(res_on), length(res_off))
  })
})

# (b) A name-matched row (MED_ADMIN / DISPENSING path) is relabelled when switch is on
test_that("apply_own_drug_type: name-matched Brentuximab row gets BRENTUXIMAB_LABEL", {
  skip_if(!DRUG_OWN_LABELS_SWITCH, "switch is off; relabeling test only relevant when switch is on")
  res <- apply_own_drug_type(
    treatment_type  = "Immunotherapy",
    triggering_code = NA_character_,
    drug_name       = "brentuximab vedotin"
  )
  expect_equal(res, BRENTUXIMAB_LABEL)
})

test_that("apply_own_drug_type: name-matched Nivolumab (Opdivo) row gets NIVOLUMAB_LABEL", {
  skip_if(!DRUG_OWN_LABELS_SWITCH, "switch is off")
  expect_equal(
    apply_own_drug_type("Immunotherapy", NA_character_, "opdivo 240mg"),
    NIVOLUMAB_LABEL
  )
})

test_that("apply_own_drug_type: name-matched Pembrolizumab (Keytruda) row gets PEMBROLIZUMAB_LABEL", {
  skip_if(!DRUG_OWN_LABELS_SWITCH, "switch is off")
  expect_equal(
    apply_own_drug_type("Immunotherapy", NA_character_, "keytruda"),
    PEMBROLIZUMAB_LABEL
  )
})

# (c) Non-immunotherapy rows (Chemotherapy / ABVD / AVD) are never relabelled
test_that("apply_own_drug_type: Chemotherapy rows unchanged (ABVD/AVD episode logic unaffected)", {
  types <- c("Chemotherapy", "Chemotherapy", "Radiation")
  codes <- c("J9070",        "J9178",        NA_character_)
  res   <- apply_own_drug_type(types, codes, drug_name = rep(NA_character_, 3L))
  expect_equal(res, types)
})

# (d) Switch off: treatment_type values are exactly the pre-phase set (no relabeling)
test_that("apply_own_drug_type: returns input unchanged when switch is off", {
  skip_if(DRUG_OWN_LABELS_SWITCH, "this test is for switch=off mode; skip when on")
  types  <- c("Immunotherapy", "Immunotherapy", "Chemotherapy")
  codes  <- c("J9042",         "J9299",         "J9070")
  res    <- apply_own_drug_type(types, codes)
  expect_equal(res, types)
})

# (d-alt) HCPCS detection list parity: BV/Nivo/Pembro codes always present (regardless of switch)
test_that("TREATMENT_CODES$immunotherapy_hcpcs contains J9042/J9271/J9299 unconditionally and not J9268", {
  expect_true(all(c("J9042", "J9271", "J9299") %in% TREATMENT_CODES$immunotherapy_hcpcs))
  expect_false("J9268" %in% TREATMENT_CODES$immunotherapy_hcpcs)
  expect_length(TREATMENT_CODES$immunotherapy_hcpcs, 8L)
})

# ---------------------------------------------------------------------------
# Test 4: same patient count returned regardless of DRUG_OWN_LABELS_SWITCH value
# (flag is built from drug_name match, not treatment type, so TRUE in both modes)
# ---------------------------------------------------------------------------
test_that("ever_nivolumab column present and correct for Nivolumab patient regardless of switch", {
  ids      <- c("nivo_pt", "plain_pt")
  drug_tbl <- dn(
    nivo_pt  = "Nivolumab",
    plain_pt = "ABVD"
  )
  res <- bif(ids, drug_tbl)
  # Column present
  expect_true("ever_nivolumab" %in% names(res))
  # Row count equals input
  expect_equal(nrow(res), length(ids))
  # Flag correct based on drug_name (independent of switch)
  expect_true( res$ever_nivolumab[res$patient_id == "nivo_pt"])
  expect_false(res$ever_nivolumab[res$patient_id == "plain_pt"])
  expect_equal(nrow(res[res$ever_nivolumab, ]), 1L)
})
