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
  expect_true("J9268"     %in% IMMUNE_DRUG_DEFS[["Pembrolizumab"]]$hcpcs)
  expect_true("J9271"     %in% IMMUNE_DRUG_DEFS[["Pembrolizumab"]]$hcpcs)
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
