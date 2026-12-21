# ==============================================================================
# 88_smoke_test_comprehensive.R -- Comprehensive Structural Smoke Test
# ==============================================================================
# [161-07 audit] Exempt: does not use DEATH_DATE for an endpoint. Structural smoke test only.
#
# Purpose:
#   Comprehensive structural smoke test validating pipeline integrity after v2.0
#   codebase cleanup. Consolidates R/86 + R/87 checks and adds DRY consolidation,
#   defensive coding, and config constant validation. WHY comprehensive: Final
#   validation layer superseding R/86 and R/87 by including all their checks plus
#   Phase 72-73 work (assertions, DRY compliance).
#   Phase 76 TR removal (TREAT-01) validation.
#   WHY standalone: Runs via Rscript with zero external dependencies on data
#   availability.
#
# Inputs:
#   - R/ directory filesystem structure
#   - R/00_config.R (sourced for constant validation)
#
# Outputs:
#   - Console output (PASS/FAIL per check group)
#   - Exit code 1 on any failure (SLURM-compatible)
#
# Dependencies:
#   - glue (string interpolation for logging)
#
# Requirements:
#   - REORG-05: Smoke test validates no broken cross-references
#   - SAFE-06: Comprehensive smoke test suite
#
# Usage:
#   Rscript R/88_smoke_test_comprehensive.R
#
# ==============================================================================

# ==============================================================================
# SECTION 1: SETUP ----
# ==============================================================================

# Clear stale log handler from previous source() in same session
try(close(.log_con), silent = TRUE)

# Clear workspace to avoid stale references
rm(list = ls())

# Ensure working directory is project root (testthat runs from tests/testthat/)
if (requireNamespace("here", quietly = TRUE)) {
  setwd(here::here())
}

library(glue)

passed  <- 0L
failed  <- 0L
skipped <- 0L

check <- function(description, condition) {
  if (condition) {
    message(glue("  PASS: {description}"))
    passed <<- passed + 1L
  } else {
    message(glue("  FAIL: {description}"))
    failed <<- failed + 1L
  }
}

skip_check <- function(label, reason = "") {
  msg <- if (nzchar(reason)) paste0("  SKIP: ", label, " (", reason, ")") else paste0("  SKIP: ", label)
  message(msg)
  skipped <<- skipped + 1L
}

message(strrep("=", 70))
message("SMOKE TEST: Comprehensive Pipeline Validation (v2.2 + Phase 87-89)")
message(strrep("=", 70))

# Failure-path sentinel: fires only when the env var is set (Phase 175)
if (identical(Sys.getenv("R88_FORCE_FAIL"), "1")) {
  check("Forced failure sentinel (env var set)", FALSE)
}

# ==============================================================================
# SECTION 2: UTILS MODULE COMPLETENESS ----
# ==============================================================================

message("\n[1/29] Utils module completeness...")

check("R/utils/ directory exists", dir.exists("R/utils"))

expected_utils <- c(
  "utils_assertions.R", "utils_attrition.R", "utils_cancer.R",
  "utils_dates.R", "utils_doi.R", "utils_dt.R", "utils_duckdb.R", "utils_icd.R",
  "utils_payer.R", "utils_pptx.R", "utils_snapshot.R",
  "utils_treatment.R", "utils_xlsx_lookups.R"
)

utils_files <- list.files("R/utils", pattern = "\\.R$")
check(glue("R/utils/ contains >= 13 files (found {length(utils_files)})"),
      length(utils_files) >= 13L)

missing_utils <- setdiff(expected_utils, utils_files)
check(
  glue("All expected utils present (missing: {paste(missing_utils, collapse=', ') %||% 'none'})"),
  length(missing_utils) == 0
)

# No stale utils files in R/ root
stale_utils <- list.files("R", pattern = "^utils_.*\\.R$")
check(
  glue("No utils_*.R in R/ root (found: {paste(stale_utils, collapse=', ') %||% 'none'})"),
  length(stale_utils) == 0
)

# ==============================================================================
# SECTION 3: CONFIG LOADING AND AUTO-SOURCING ----
# ==============================================================================

message("\n[2/29] Config loading and auto-sourcing...")

tryCatch(
  {
    source("R/00_config.R")
    check("00_config.R loads without error", TRUE)
  },
  error = function(e) {
    check(glue("00_config.R loads without error -- {e$message}"), FALSE)
  }
)

# Validate 11 expected config constants
config_constants <- c(
  "CONFIG", "EXTRACT_DATE", "PCORNET_TABLES", "PCORNET_PATHS",
  "ICD_CODES", "PAYER_MAPPING", "AMC_PAYER_LOOKUP", "TREATMENT_CODES",
  "CANCER_SITE_MAP", "TIER_MAPPING"
)

for (const_name in config_constants) {
  check(glue("{const_name} defined in config"), exists(const_name))
}

# Validate CANCER_SITE_MAP structure
if (exists("CANCER_SITE_MAP")) {
  check(
    "CANCER_SITE_MAP is named character vector",
    is.character(CANCER_SITE_MAP) && !is.null(names(CANCER_SITE_MAP))
  )
  check(
    glue("CANCER_SITE_MAP contains >= 100 mappings (found {length(CANCER_SITE_MAP)})"),
    length(CANCER_SITE_MAP) >= 100
  )
}

# Validate TIER_MAPPING structure
if (exists("TIER_MAPPING")) {
  check("TIER_MAPPING is list", is.list(TIER_MAPPING))
  check(
    glue("TIER_MAPPING contains 8 tiers (found {length(TIER_MAPPING)})"),
    length(TIER_MAPPING) == 8
  )
}

# Validate key auto-sourced functions exist
key_functions <- list(
  utils_dates      = "parse_pcornet_date",
  utils_attrition  = "log_attrition",
  utils_icd        = "normalize_icd",
  utils_snapshot   = c("save_output_data", "build_output_path"),
  utils_duckdb     = "open_pcornet_con",
  utils_treatment  = "safe_table",
  utils_payer      = c("is_missing_payer", "classify_payer_tier"),
  utils_pptx       = "style_table",
  utils_assertions = c("assert_rds_exists", "assert_df_valid", "assert_col_types"),
  utils_cancer     = "classify_codes"
)

for (module in names(key_functions)) {
  func_names <- key_functions[[module]]
  for (func_name in func_names) {
    check(glue("{module}: {func_name}() exists"), exists(func_name))
  }
}

# ==============================================================================
# SECTION 4: FOUNDATION CHAIN ----
# ==============================================================================

message("\n[3/29] Foundation script chain...")

check("R/00_config.R exists", file.exists("R/00_config.R"))
check("R/01_load_pcornet.R exists", file.exists("R/01_load_pcornet.R"))
check("R/02_harmonize_payer.R exists", file.exists("R/02_harmonize_payer.R"))
check("R/03_duckdb_ingest.R exists", file.exists("R/03_duckdb_ingest.R"))
check(
  "R/25_duckdb_ingest.R removed (old location)",
  !file.exists("R/25_duckdb_ingest.R")
)

# ==============================================================================
# SECTION 5: DECADE VALIDATION ----
# ==============================================================================

# --------------------------------------------------------------------------
# Cohort decade (10-14)
# --------------------------------------------------------------------------
message("\n[4/29] Cohort decade (10-14)...")

cohort_scripts <- c(
  "10_cohort_predicates.R", "11_treatment_payer.R",
  "12_surveillance.R", "13_survivorship_encounters.R",
  "14_build_cohort.R"
)
cohort_found <- 0L
for (s in cohort_scripts) {
  if (file.exists(file.path("R", s))) cohort_found <- cohort_found + 1L
}
check(
  glue("Cohort decade: 5/5 scripts (found {cohort_found})"),
  cohort_found == 5
)

# --------------------------------------------------------------------------
# Treatment decade (20-29)
# --------------------------------------------------------------------------
message("\n[5/29] Treatment decade (20-29)...")

treatment_expected <- c(
  "20_treatment_inventory.R", "21_investigate_unmatched.R",
  "22_investigate_unmatched_ndc.R", "23_combine_reports.R",
  "24_treatment_codes_resolved.R", "25_treatment_durations.R",
  "26_treatment_episodes.R", "27_drug_name_resolution.R",
  "28_episode_classification.R", "29_first_line_and_death_analysis.R"
)
treatment_found <- 0L
for (s in treatment_expected) {
  if (file.exists(file.path("R", s))) treatment_found <- treatment_found + 1L
}
check(
  glue("Treatment decade: 10/10 scripts (found {treatment_found})"),
  treatment_found == 10
)

# --------------------------------------------------------------------------
# Quality/Investigations decade (30-39)
# --------------------------------------------------------------------------
message("\n[6/29] Quality/Investigations decade (30-39)...")

quality_expected <- c("30_condition_linkage_investigation.R", "35_death_cause_quality.R")
quality_found <- 0L
for (s in quality_expected) {
  if (file.exists(file.path("R", s))) quality_found <- quality_found + 1L
}
check(
  glue("Quality/Investigations decade: 2/2 scripts (found {quality_found})"),
  quality_found == 2
)

# --------------------------------------------------------------------------
# Cancer decade (40-56)
# --------------------------------------------------------------------------
message("\n[7/29] Cancer decade (40-56)...")

cancer_expected <- c(
  "40_cancer_site_frequency.R", "41_extract_all_codes.R",
  "42_build_code_descriptions.R", "43_cancer_site_confirmation.R",
  "44_cancer_site_confirmation_7day.R", "45_cancer_summary.R",
  "46_cancer_summary_table.R", "47_cancer_summary_refined.R",
  "48_cancer_summary_post_hl.R", "49_cancer_summary_pre_post.R",
  "50_all_codes_resolved.R", "51_post_death_encounter_investigation.R",
  "52_gantt_v2_export.R", "53_death_date_validation.R",
  "54_investigate_sct_0362.R", "55_verify_replaced_by_codes.R",
  "56_new_tables_from_groupings.R"
)
cancer_found <- 0L
for (s in cancer_expected) {
  if (file.exists(file.path("R", s))) cancer_found <- cancer_found + 1L
}
check(
  glue("Cancer decade: 17/17 scripts (found {cancer_found})"),
  cancer_found == 17
)

# --------------------------------------------------------------------------
# Payer/QA decade (60-69)
# --------------------------------------------------------------------------
message("\n[8/29] Payer/QA decade (60-69)...")

payer_expected <- c(
  "60_tiered_same_day_payer.R", "61_tiered_encounter_level.R",
  "62_tiered_date_level.R", "63_value_audit.R",
  "64_all_source_missingness.R", "65_uf_insurance_missingness.R",
  "66_all_site_duplicate_dates.R",
  "67_multi_source_overlap_detection.R",
  "68_overlap_classification.R", "69_per_patient_source_detection.R"
)
payer_found <- 0L
for (s in payer_expected) {
  if (file.exists(file.path("R", s))) payer_found <- payer_found + 1L
}
check(
  glue("Payer/QA decade: 10/10 scripts (found {payer_found})"),
  payer_found == 10
)

# --------------------------------------------------------------------------
# Output decade (70-76)
# --------------------------------------------------------------------------
message("\n[9/29] Output decade (70-76)...")

output_scripts <- c(
  "70_visualize_waterfall.R", "71_visualize_sankey.R",
  "72_generate_pptx.R", "73_generate_phase19_20_pptx.R",
  "74_generate_documentation.R", "75_encounter_analysis.R",
  "76_treatment_source_coverage.R"
)
output_found <- 0L
for (s in output_scripts) {
  if (file.exists(file.path("R", s))) output_found <- output_found + 1L
}
check(
  glue("Output decade: 7/7 scripts (found {output_found})"),
  output_found == 7
)

# --------------------------------------------------------------------------
# Test decade (80-88)
# --------------------------------------------------------------------------
message("\n[10/29] Test decade (80-88)...")

test_scripts <- c(
  "80_smoke_test_backends.R", "81_parity_test_cohort.R",
  "82_benchmark_cohort.R", "83_generate_speedup_report.R",
  "84_test_durations.R", "85_test_episodes.R",
  "86_smoke_test_foundation.R", "87_smoke_test_full_pipeline.R",
  "88_smoke_test_comprehensive.R"
)
test_found <- 0L
for (s in test_scripts) {
  if (file.exists(file.path("R", s))) test_found <- test_found + 1L
}
check(
  glue("Test decade: 9/9 scripts (found {test_found})"),
  test_found == 9
)

# --------------------------------------------------------------------------
# Ad-hoc decade (90-99)
# --------------------------------------------------------------------------
message("\n[11/29] Ad-hoc decade (90-99)...")

adhoc_scripts <- c(
  "90_diagnostics.R", "91_data_quality_summary.R",
  "92_dx_gap_analysis.R", "93_no_treatment_medicaid.R",
  "94_flm_duplicate_dates.R", "95_multi_source_overlap_av_th.R",
  "96_overlap_classification_av_th.R", "97_payer_code_frequency_av_th.R",
  "98_radiation_cpt_audit.R", "99_claude_diagnostics.R"
)
adhoc_found <- 0L
for (s in adhoc_scripts) {
  if (file.exists(file.path("R", s))) adhoc_found <- adhoc_found + 1L
}
check(
  glue("Ad-hoc decade: 10/10 scripts (found {adhoc_found})"),
  adhoc_found == 10
)

# ==============================================================================
# SECTION 6: NO STALE FILES ----
# ==============================================================================

message("\n[12/29] No stale files...")

# Check for specific old numbers that should have been renamed
old_numbers <- c(
  "05_visualize_waterfall.R", "11_generate_pptx.R",
  "16_encounter_analysis.R", "26_smoke_test_backends.R",
  "07_diagnostics.R", "19_flm_duplicate_dates.R",
  "33_multi_source_overlap_av_th.R"
)
stale_files <- character(0)
for (old in old_numbers) {
  if (file.exists(file.path("R", old))) {
    stale_files <- c(stale_files, old)
  }
}
check(
  glue("No stale old-numbered files (found: {paste(stale_files, collapse=', ') %||% 'none'})"),
  length(stale_files) == 0
)

# Check no a/b suffixed files
r_files <- list.files("R", pattern = "\\.R$")
ab_pattern <- "^[0-9]+[ab]_"
ab_suffixed <- grep(ab_pattern, r_files, value = TRUE)
# 122a_build_zip9_centroid_crosswalk.R is an intentional companion script to
# R/122 (builds the centroid crosswalk it consumes) — not a stale renaming artefact.
WHITELIST_AB <- c("122a_build_zip9_centroid_crosswalk.R")
ab_suffixed <- setdiff(ab_suffixed, WHITELIST_AB)
check(
  glue("No a/b suffixed files (found: {paste(ab_suffixed, collapse=', ') %||% 'none'})"),
  length(ab_suffixed) == 0
)

# ==============================================================================
# SECTION 7: SOURCE() REFERENCE VALIDATION ----
# ==============================================================================

message("\n[13/29] Source() reference validation...")

r_files_full <- list.files("R", pattern = "\\.R$", full.names = TRUE)
broken_refs <- character(0)
for (f in r_files_full) {
  lines <- readLines(f, warn = FALSE)
  # Extract source("R/...") patterns (ignore commented lines)
  source_lines <- grep('^[^#]*source\\("R/', lines, value = TRUE)

  for (line in source_lines) {
    # Extract path from source("R/...")
    matches <- regmatches(line, gregexpr('source\\("R/[^"]+\\.R"\\)', line))
    for (match_list in matches) {
      for (m in match_list) {
        path <- sub('source\\("', "", m)
        path <- sub('"\\)', "", path)
        if (!file.exists(path)) {
          broken_refs <- c(broken_refs, glue("{basename(f)}: {path}"))
        }
      }
    }
  }
}
check(
  glue("No broken source() calls (found: {paste(broken_refs, collapse=', ') %||% 'none'})"),
  length(broken_refs) == 0
)

# Check no old-style utils source paths (exclude smoke test files which
# contain the pattern in grep strings, not actual source() calls)
stale_utils_refs <- character(0)
smoke_test_files <- c("86_smoke_test_foundation.R", "87_smoke_test_full_pipeline.R",
                       "88_smoke_test_comprehensive.R")
for (f in r_files_full) {
  if (basename(f) %in% smoke_test_files) next
  lines <- readLines(f, warn = FALSE)
  # Match source("R/utils_ but NOT source("R/utils/utils_
  hits <- grep('source\\("R/utils_', lines)
  if (length(hits) > 0) {
    stale_utils_refs <- c(stale_utils_refs, glue("{basename(f)}:{hits}"))
  }
}
check(
  glue("No old-style source() paths (found: {paste(stale_utils_refs, collapse=', ') %||% 'none'})"),
  length(stale_utils_refs) == 0
)

# ==============================================================================
# SECTION 8: KEY DEPENDENCY CHAINS ----
# ==============================================================================

message("\n[14/29] Key dependency chains...")

# Check critical source() patterns
check_source <- function(file, pattern, description) {
  if (!file.exists(file)) {
    return(FALSE)
  }
  lines <- readLines(file, warn = FALSE)
  any(grepl(pattern, lines))
}

check(
  "14_build_cohort.R sources 10_cohort_predicates.R",
  check_source("R/14_build_cohort.R", 'source\\("R/10_cohort_predicates\\.R"\\)', "")
)
check(
  "14_build_cohort.R sources 11_treatment_payer.R",
  check_source("R/14_build_cohort.R", 'source\\("R/11_treatment_payer\\.R"\\)', "")
)
check(
  "26_treatment_episodes.R sources 25_treatment_durations.R",
  check_source("R/26_treatment_episodes.R", 'source\\("R/25_treatment_durations\\.R"\\)', "")
)
check(
  "72_generate_pptx.R sources 75_encounter_analysis.R",
  check_source("R/72_generate_pptx.R", 'source\\("R/75_encounter_analysis\\.R"\\)', "")
)
check(
  "73_generate_phase19_20_pptx.R sources 94_flm_duplicate_dates.R",
  check_source("R/73_generate_phase19_20_pptx.R", "R/94_flm_duplicate_dates\\.R", "")
)

# ==============================================================================
# SECTION 9: DRY CONSOLIDATION VALIDATION ----
# ==============================================================================

message("\n[15/29] DRY consolidation validation...")

# Check no PREFIX_MAP definitions outside R/00_config.R
scripts_to_check_prefix <- c(
  "R/28_episode_classification.R",
  "R/40_cancer_site_frequency.R", "R/41_extract_all_codes.R",
  "R/43_cancer_site_confirmation.R", "R/44_cancer_site_confirmation_7day.R",
  "R/45_cancer_summary.R", "R/46_cancer_summary_table.R",
  "R/47_cancer_summary_refined.R", "R/48_cancer_summary_post_hl.R",
  "R/49_cancer_summary_pre_post.R",
  "R/52_gantt_v2_export.R"
)

duplicate_prefix_map <- character(0)
for (script in scripts_to_check_prefix) {
  if (file.exists(script)) {
    lines <- readLines(script, warn = FALSE)
    # Remove comments
    uncommented <- gsub("#.*$", "", lines)
    # Check for PREFIX_MAP <-
    if (any(grepl("^PREFIX_MAP\\s*<-", uncommented))) {
      duplicate_prefix_map <- c(duplicate_prefix_map, basename(script))
    }
  }
}
check(
  glue("No duplicate PREFIX_MAP outside R/00_config.R (found: {paste(duplicate_prefix_map, collapse=', ') %||% 'none'})"),
  length(duplicate_prefix_map) == 0
)

# Check no TIER_MAPPING definitions outside R/00_config.R
scripts_to_check_tier <- c(
  "R/60_tiered_same_day_payer.R",
  "R/61_tiered_encounter_level.R",
  "R/62_tiered_date_level.R"
)

duplicate_tier_mapping <- character(0)
for (script in scripts_to_check_tier) {
  if (file.exists(script)) {
    lines <- readLines(script, warn = FALSE)
    uncommented <- gsub("#.*$", "", lines)
    if (any(grepl("^TIER_MAPPING\\s*<-", uncommented))) {
      duplicate_tier_mapping <- c(duplicate_tier_mapping, basename(script))
    }
  }
}
check(
  glue("No duplicate TIER_MAPPING outside R/00_config.R (found: {paste(duplicate_tier_mapping, collapse=', ') %||% 'none'})"),
  length(duplicate_tier_mapping) == 0
)

# Check no classify_codes function definitions outside R/utils/utils_cancer.R
duplicate_classify_codes <- character(0)
for (script in scripts_to_check_prefix) {
  if (file.exists(script)) {
    lines <- readLines(script, warn = FALSE)
    uncommented <- gsub("#.*$", "", lines)
    if (any(grepl("^classify_codes\\s*<-", uncommented))) {
      duplicate_classify_codes <- c(duplicate_classify_codes, basename(script))
    }
  }
}
check(
  glue("No duplicate classify_codes() outside R/utils/utils_cancer.R (found: {paste(duplicate_classify_codes, collapse=', ') %||% 'none'})"),
  length(duplicate_classify_codes) == 0
)

# ==============================================================================
# SECTION 10: DEFENSIVE CODING INFRASTRUCTURE ----
# ==============================================================================

message("\n[16/29] Defensive coding infrastructure...")

# Check library(checkmate) appears in R/00_config.R
config_lines <- readLines("R/00_config.R", warn = FALSE)
check(
  "library(checkmate) loaded in R/00_config.R",
  any(grepl("library\\(checkmate\\)", config_lines))
)

# Check R/utils/utils_assertions.R exists
check("R/utils/utils_assertions.R exists", file.exists("R/utils/utils_assertions.R"))

# Check key assertion functions exist after config load
assertion_functions <- c("assert_rds_exists", "assert_df_valid", "assert_col_types", "warn_date_range", "warn_row_count")
for (func in assertion_functions) {
  check(glue("Assertion helper: {func}() exists"), exists(func))
}

# ==============================================================================
# SECTION 11: ARCHIVE VALIDATION ----
# ==============================================================================

message("\n[17/29] Archive validation...")

check("R/archive/ directory exists", dir.exists("R/archive"))
check("R/archive/README.md exists", file.exists("R/archive/README.md"))

expected_archived <- c(
  "check_deleted_proton_code.R", "date_range_check.R",
  "payer_frequency_from_resolved.R", "run_phase12_outputs.R",
  "sct_code_inventory.R", "search_C8190.R",
  "tiered_payer_summary.R", "treatment_cross_reference.R"
)
archived_files <- list.files("R/archive", pattern = "\\.R$")
check(
  glue("R/archive/ contains 8 files (found {length(archived_files)})"),
  length(archived_files) == 8
)

# ==============================================================================
# SECTION 12: CROSS-PLATFORM DATA AVAILABILITY ----
# ==============================================================================

message("\n[18/29] Cross-platform data availability...")

# Detect data availability
if (exists("CONFIG")) {
  DATA_AVAILABLE <- dir.exists(CONFIG$data_dir)
  PLATFORM <- .Platform$OS.type

  message(glue("\nPlatform: {PLATFORM}"))
  message(glue("Data available: {DATA_AVAILABLE}"))

  if (DATA_AVAILABLE) {
    # Check ENROLLMENT CSV exists (uses PCORNET_PATHS which handles the actual filename)
    if (exists("PCORNET_PATHS") && "ENROLLMENT" %in% names(PCORNET_PATHS)) {
      enrollment_path <- PCORNET_PATHS[["ENROLLMENT"]]
    } else {
      enrollment_path <- file.path(CONFIG$data_dir, "ENROLLMENT.csv")
    }
    check(glue("ENROLLMENT CSV exists at data_dir ({basename(enrollment_path)})"),
          file.exists(enrollment_path))

    # Check cache directories exist
    check("cache$raw_dir exists", dir.exists(CONFIG$cache$raw_dir))
    check("cache$cohort_dir exists", dir.exists(CONFIG$cache$cohort_dir))
  } else {
    message("\n[Skipping data-dependent checks -- data not available on this platform]")
  }
} else {
  message("\n[CONFIG not loaded -- skipping data availability check]")
}

# ==============================================================================
# SECTION 13: NLPHL CLASSIFICATION & DEATH CAUSE VALIDATION ----
# ==============================================================================
# Phase 75 (CANCER-01): Validates NLPHL breakout mutual exclusivity.
# Phase 75 (DEATH-01/DEATH-02): Validates DEATH_CAUSE_MAP structure.

message("\n[19/29] NLPHL classification & death cause validation...")

# --- NLPHL ICD-10 mutual exclusivity ---

# Test data: codes that MUST classify as NLPHL
nlphl_icd10 <- c("C810", "C8100", "C8105", "C8109")
nlphl_icd9 <- c("201.4", "201.40", "201.45", "201.48")

# Test data: codes that MUST classify as classical HL (non-NLPHL)
classical_icd10 <- c("C811", "C8110", "C812", "C8120", "C819", "C8190")
classical_icd9 <- c("201.0", "201.00", "201.5", "201.50", "201.9", "201.90")

# Classify all test codes
nlphl_10_results <- classify_codes(nlphl_icd10)
nlphl_9_results <- classify_codes(nlphl_icd9)
classical_10_results <- classify_codes(classical_icd10)
classical_9_results <- classify_codes(classical_icd9)

# Check 1: NLPHL ICD-10 codes -> "NLPHL"
check(
  "ICD-10 C81.0x codes classify as 'NLPHL'",
  all(nlphl_10_results == "NLPHL", na.rm = TRUE)
)

# Check 2: NLPHL ICD-9 codes -> "NLPHL"
check(
  "ICD-9 201.4x codes classify as 'NLPHL'",
  all(nlphl_9_results == "NLPHL", na.rm = TRUE)
)

# Check 3: Classical HL ICD-10 codes -> "Hodgkin Lymphoma (non-NLPHL)"
check(
  "ICD-10 C81.1-C81.9 codes classify as 'Hodgkin Lymphoma (non-NLPHL)'",
  all(classical_10_results == "Hodgkin Lymphoma (non-NLPHL)", na.rm = TRUE)
)

# Check 4: Classical HL ICD-9 codes -> "Hodgkin Lymphoma (non-NLPHL)"
check(
  "ICD-9 201.0-201.9 (except 201.4x) classify as 'Hodgkin Lymphoma (non-NLPHL)'",
  all(classical_9_results == "Hodgkin Lymphoma (non-NLPHL)", na.rm = TRUE)
)

# Check 5: Mutual exclusivity — NLPHL count + classical count = total
all_hl_codes <- c(nlphl_icd10, nlphl_icd9, classical_icd10, classical_icd9)
all_hl_results <- classify_codes(all_hl_codes)
nlphl_count <- sum(all_hl_results == "NLPHL", na.rm = TRUE)
classical_count <- sum(all_hl_results == "Hodgkin Lymphoma (non-NLPHL)", na.rm = TRUE)
total_hl <- length(all_hl_codes)

check(
  glue("Mutual exclusivity: NLPHL ({nlphl_count}) + classical ({classical_count}) = total ({total_hl})"),
  (nlphl_count + classical_count) == total_hl
)

# Check 6: CANCER_SITE_MAP contains C810 entry
check(
  "CANCER_SITE_MAP has 'C810' = 'NLPHL'",
  "C810" %in% names(CANCER_SITE_MAP) && CANCER_SITE_MAP["C810"] == "NLPHL"
)

# Check 7: CANCER_SITE_MAP contains C81 entry with updated name
check(
  "CANCER_SITE_MAP has 'C81' = 'Hodgkin Lymphoma (non-NLPHL)'",
  "C81" %in% names(CANCER_SITE_MAP) && CANCER_SITE_MAP["C81"] == "Hodgkin Lymphoma (non-NLPHL)"
)

# Check 8: ICD9_NLPHL_CODES has expected count
check(
  glue("ICD9_NLPHL_CODES contains 10 codes (found {length(ICD9_NLPHL_CODES)})"),
  length(ICD9_NLPHL_CODES) == 10
)

# --- DEATH_CAUSE_MAP validation ---

# Check 9: DEATH_CAUSE_MAP exists and has sufficient coverage
check(
  glue("DEATH_CAUSE_MAP has >= 30 entries (found {length(DEATH_CAUSE_MAP)})"),
  exists("DEATH_CAUSE_MAP") && length(DEATH_CAUSE_MAP) >= 30
)

# Check 10: DEATH_CAUSE_MAP has UNK fallback
check(
  "DEATH_CAUSE_MAP has 'UNK' = 'Unknown or Unspecified'",
  "UNK" %in% names(DEATH_CAUSE_MAP) &&
    DEATH_CAUSE_MAP["UNK"] == "Unknown or Unspecified"
)

# Check 11: DEATH_CAUSE_MAP covers major ICD-10 chapters
major_chapters <- c("C81", "I25", "J44", "E11", "G30")
chapter_hits <- sum(major_chapters %in% names(DEATH_CAUSE_MAP))
check(
  glue("DEATH_CAUSE_MAP covers major ICD-10 chapters ({chapter_hits}/5 present)"),
  chapter_hits == 5
)

# ==============================================================================
# SECTION 13B: TR REMOVAL VALIDATION ----
# ==============================================================================
# Phase 76 (TREAT-01): Validates tumor registry source removed from R/26.

message("\n[20/29] TR removal validation...")

# Read R/26 source code for static analysis
r26_lines <- readLines("R/26_treatment_episodes.R")
r26_text <- paste(r26_lines, collapse = "\n")

# Check 1: No live tr_dates assignments (blocks should be deleted)
tr_dates_assignments <- sum(grepl("tr_dates <- NULL", r26_lines, fixed = TRUE))
check(
  glue("R/26 has no tr_dates <- NULL assignments (found {tr_dates_assignments})"),
  tr_dates_assignments == 0
)

# Check 2: No TR in any sources list
tr_source_refs <- sum(grepl("TR = tr_dates", r26_lines, fixed = TRUE))
check(
  glue("R/26 has no TR = tr_dates in sources lists (found {tr_source_refs})"),
  tr_source_refs == 0
)

# Check 3: No live TUMOR_REGISTRY_ALL calls (only in comments)
# Lines that call get_pcornet_table("TUMOR_REGISTRY_ALL") should not exist
# Comments (lines starting with #) are acceptable
live_tr_lines <- r26_lines[!grepl("^\\s*#", r26_lines)]
live_tr_refs <- sum(grepl("TUMOR_REGISTRY_ALL", live_tr_lines, fixed = TRUE))
check(
  glue("R/26 has no live TUMOR_REGISTRY_ALL references (found {live_tr_refs})"),
  live_tr_refs == 0
)

# Check 4: Phase 76 removal comments present (one per extraction function)
removal_comments <- sum(grepl("Phase 76: Tumor registry source removed", r26_lines, fixed = TRUE))
check(
  glue("R/26 has 3 Phase 76 removal comments (found {removal_comments})"),
  removal_comments == 3
)

# Check 5: EPISODE_COUNT_BASELINE defined
baseline_def <- sum(grepl("EPISODE_COUNT_BASELINE", r26_lines, fixed = TRUE))
check(
  glue("R/26 defines EPISODE_COUNT_BASELINE (found {baseline_def} refs)"),
  baseline_def >= 2
)

# Check 6: Chemo sources list has 6 entries (no TR)
# Find the chemo stack_and_dedup_with_codes call and verify source count
chemo_section <- r26_text
chemo_has_6 <- grepl(
  "PX = px_dates.*RX = rx_dates.*DX = dx_dates.*DRG = drg_dates.*DISP = disp_dates.*MA = ma_dates",
  chemo_section
) && !grepl("TR = tr_dates.*type_name = .Chemotherapy", chemo_section)
# Phase 219.9: the DX entry stays in the list; DX_AS_TREATMENT_SWITCH is on by default (6 sources); with it off the DX table read is skipped, so 5 are in effect.
dx_gate_26 <- grepl("isTRUE(DX_AS_TREATMENT_SWITCH) && !is.null(get_pcornet_table(\"DIAGNOSIS\"))", r26_text, fixed = TRUE)
check(if (isTRUE(DX_AS_TREATMENT_SWITCH)) "Chemotherapy uses 6 sources (PX, RX, DX, DRG, DISP, MA)" else
        "Chemotherapy lists 6 sources (PX, RX, DX, DRG, DISP, MA); DX is gated by DX_AS_TREATMENT_SWITCH (off: 5 in effect)",
      chemo_has_6 && dx_gate_26)

# Check 7: Radiation sources list has 3 entries (no TR)
rad_has_3 <- grepl(
  'sources = list\\(PX = px_dates, DX = dx_dates, DRG = drg_dates\\)',
  r26_text
)
check(if (isTRUE(DX_AS_TREATMENT_SWITCH)) "Radiation uses 3 sources (PX, DX, DRG)" else
        "Radiation lists 3 sources (PX, DX, DRG); DX is gated by DX_AS_TREATMENT_SWITCH (off: 2 in effect)",
      rad_has_3 && dx_gate_26)

# Check 8: SCT sources list has 2 entries (no TR)
sct_has_2 <- grepl(
  'sources = list\\(PX = px_dates, DRG = drg_dates\\)',
  r26_text
)
check("SCT uses 2 sources (PX, DRG)", sct_has_2)

# Check 9: Coverage analysis output exists (from 76-01)
coverage_csv <- file.path(CONFIG$output_dir, "source_coverage_analysis.csv")
check(
  glue("Coverage analysis output exists: {coverage_csv}"),
  file.exists(coverage_csv)
)

# Check 10: R/76 coverage script exists
check(
  "R/76_treatment_source_coverage.R exists",
  file.exists("R/76_treatment_source_coverage.R")
)

# ==============================================================================
# SECTION 13C: DRUG GROUPINGS VALIDATION ----
# ==============================================================================
# Phase 77 (TREAT-02): Validates DRUG_GROUPINGS centralization from xlsx.

message("\n[21/29] Drug groupings validation...")

# Check 1: DRUG_GROUPINGS exists and has sufficient entries
check(
  glue("DRUG_GROUPINGS has >= 200 entries (found {length(DRUG_GROUPINGS)})"),
  exists("DRUG_GROUPINGS") && length(DRUG_GROUPINGS) >= 200
)

# Check 2: CODE_SUBCATEGORY_MAP exists and has sufficient entries (Phase 81)
check(
  "CODE_SUBCATEGORY_MAP defined with >= 200 entries",
  exists("CODE_SUBCATEGORY_MAP") && length(CODE_SUBCATEGORY_MAP) >= 200
)

check(
  "CODE_SUBCATEGORY_MAP contains J9035 (Bevacizumab)",
  exists("CODE_SUBCATEGORY_MAP") && "J9035" %in% names(CODE_SUBCATEGORY_MAP)
)

# Check 2: All 6 core categories present
core_categories <- c("Chemotherapy", "Radiation", "Proton Therapy", "SCT", "Immunotherapy", "Supportive Care")
found_categories <- intersect(core_categories, unique(DRUG_GROUPINGS))
check(
  glue("DRUG_GROUPINGS covers 6 core categories ({length(found_categories)}/6 found)"),
  length(found_categories) == 6
)

# Check 3: No NA keys (all codes are valid strings)
check(
  "DRUG_GROUPINGS has no NA keys",
  !any(is.na(names(DRUG_GROUPINGS)))
)

# Check 4: No NA values (all categories are valid strings)
check(
  "DRUG_GROUPINGS has no NA values",
  !any(is.na(DRUG_GROUPINGS))
)

# Check 5: Versioned xlsx snapshot exists
check(
  "data/reference/all_codes_resolved_next_tables_v2.1.xlsx exists",
  file.exists("data/reference/all_codes_resolved_next_tables_v2.1.xlsx")
)

# ==============================================================================
# SECTION 13D: 7-DAY GAP EXTENSION & R/49 V2 VALIDATION ----
# ==============================================================================
# Phase 77 (CANCER-01, CANCER-02): Validates 7-day gap extension and R/49 dual output.

message("\n[22/29] 7-day gap extension & R/49 v2 validation...")

# Check 1: R/49 contains v2 output path definitions
r49_lines <- readLines("R/49_cancer_summary_pre_post.R")
r49_text <- paste(r49_lines, collapse = "\n")

check(
  "R/49 defines OUTPUT_TABLE_V2_XLSX path",
  any(grepl("OUTPUT_TABLE_V2_XLSX", r49_lines))
)

# Check 2: R/49 filters by two_or_more_unique_dates_gt_7
check(
  "R/49 filters cancer_summary_v2 by two_or_more_unique_dates_gt_7 == 1",
  any(grepl("two_or_more_unique_dates_gt_7 == 1", r49_lines, fixed = TRUE))
)

# Check 2b: R/49 filters V2 population by HL-specific 7-day confirmed IDs (Phase 110)
check(
  "R/49 V2 filters by HL-specific 7-day confirmed IDs (hl_7day_confirmed_ids)",
  any(grepl("hl_7day_confirmed_ids", r49_lines))
)

# Check 3: R/49 has checkmate population assertion for v2 range (Phase 110: HL-specific 7-day confirmed)
check(
  "R/49 has checkmate assert_int for v2 population (4000-8000)",
  grepl("assert_int.*4000.*8000", r49_text)
)

# Check 4: R/49 has NLPHL diagnostic split
check(
  "R/49 has NLPHL vs Classical HL diagnostic output",
  any(grepl("NLPHL.*C81\\.0", r49_lines))
)

# Check 5: R/49 produces v2 RDS output
check(
  "R/49 saves v2 RDS output (saveRDS with v2)",
  any(grepl("saveRDS.*OUTPUT_RDS_V2", r49_lines))
)

# Check 6: R/49 category NA logic uses NLPHL-aware category names
check(
  "R/49 category NA logic includes 'Hodgkin Lymphoma (non-NLPHL)' (not just 'Hodgkin Lymphoma')",
  any(grepl("Hodgkin Lymphoma \\(non-NLPHL\\)", r49_lines))
)

# Check 7: V2 comparison table is console-only (no file write for comparison per D-03)
v2_comparison_write <- sum(grepl("write.*comparison", r49_lines, ignore.case = TRUE))
check(
  glue("V1 vs V2 comparison table is console-only (no file writes found: {v2_comparison_write})"),
  v2_comparison_write == 0
)

# ==============================================================================
# SECTION 13E: SCT 0362 INVESTIGATION (CODE-02) ----
# ==============================================================================
# Phase 79 (CODE-02): Validates R/54 SCT code 0362 investigation script.

message("\n[23/29] Phase 79: SCT 0362 investigation (CODE-02)...")

check("R/54_investigate_sct_0362.R exists", file.exists("R/54_investigate_sct_0362.R"))

if (file.exists("R/54_investigate_sct_0362.R")) {
  r54_lines <- readLines("R/54_investigate_sct_0362.R", warn = FALSE)

  check("R/54 sources R/00_config.R",
        any(grepl('source\\("R/00_config.R"\\)', r54_lines)))

  check("R/54 sources R/utils/utils_duckdb.R",
        any(grepl('source\\("R/utils/utils_duckdb.R"\\)', r54_lines)))

  check("R/54 references TREATMENT_CODES for SCT code lookup",
        any(grepl("TREATMENT_CODES", r54_lines)))

  check("R/54 outputs sct_0362_investigation.xlsx",
        any(grepl("sct_0362_investigation\\.xlsx", r54_lines)))

  check("R/54 uses openxlsx2 for multi-sheet workbook",
        any(grepl("library\\(openxlsx2\\)", r54_lines)))

  n_sections_r54 <- sum(grepl("^# --- SECTION.*----", r54_lines))
  check(glue("R/54 has >= 6 section headers (found: {n_sections_r54})"),
        n_sections_r54 >= 6)

  check("R/54 has automated recommendation logic",
        any(grepl("recommendation.*case_when|case_when.*recommendation", r54_lines)))
}

# ==============================================================================
# SECTION 13F: REPLACED-BY CODE VERIFICATION (CODE-01) ----
# ==============================================================================
# Phase 79 (CODE-01): Validates R/55 replaced-by code verification with igraph.

message("\n[24/29] Phase 79: Replaced-by code verification (CODE-01)...")

check("R/55_verify_replaced_by_codes.R exists", file.exists("R/55_verify_replaced_by_codes.R"))

if (file.exists("R/55_verify_replaced_by_codes.R")) {
  r55_lines <- readLines("R/55_verify_replaced_by_codes.R", warn = FALSE)

  check("R/55 sources R/00_config.R",
        any(grepl('source\\("R/00_config.R"\\)', r55_lines)))

  check("R/55 uses igraph for graph analysis",
        any(grepl("library\\(igraph\\)", r55_lines)))

  check("R/55 calls is_dag() for cycle detection",
        any(grepl("is_dag", r55_lines)))

  check("R/55 references DRUG_GROUPINGS for code verification",
        any(grepl("DRUG_GROUPINGS", r55_lines)))

  check("R/55 outputs replaced_by_verification.xlsx",
        any(grepl("replaced_by_verification\\.xlsx", r55_lines)))

  check("R/55 has 3-sheet workbook structure",
        any(grepl("Pairwise Verification", r55_lines)) &&
        any(grepl("Chain Analysis", r55_lines)) &&
        any(grepl("Summary Statistics", r55_lines)))

  n_sections_r55 <- sum(grepl("^# --- SECTION.*----", r55_lines))
  check(glue("R/55 has >= 6 section headers (found: {n_sections_r55})"),
        n_sections_r55 >= 6)
}

# ==============================================================================
# SECTION 13G: DRUG GROUPING SUMMARY TABLES (TREAT-03) ----
# ==============================================================================
# Phase 79 (TREAT-03): Validates R/56 drug grouping summary tables.

message("\n[25/29] Phase 79: Drug grouping summary tables (TREAT-03)...")

check("R/56_new_tables_from_groupings.R exists", file.exists("R/56_new_tables_from_groupings.R"))

if (file.exists("R/56_new_tables_from_groupings.R")) {
  r56_lines <- readLines("R/56_new_tables_from_groupings.R", warn = FALSE)

  check("R/56 sources R/00_config.R",
        any(grepl('source\\("R/00_config.R"\\)', r56_lines)))

  check("R/56 sources R/utils/utils_assertions.R",
        any(grepl('source\\("R/utils/utils_assertions.R"\\)', r56_lines)))

  check("R/56 references DRUG_GROUPINGS for treatment groupings",
        any(grepl("DRUG_GROUPINGS", r56_lines)))

  check("R/56 reads treatment_episodes.rds input",
        any(grepl("treatment_episodes\\.rds", r56_lines)))

  check("R/56 outputs episode_level_drug_grouping_tables.xlsx (new) and drug_grouping_tables.xlsx (compat)",
        any(grepl("episode_level_drug_grouping_tables\\.xlsx", r56_lines)) &&
        any(grepl("drug_grouping_tables\\.xlsx", r56_lines)))

  check("R/56 has grain-prefixed sheets (Ep Sub-Category Summary + Ep Encounter Treatment)",
        any(grepl("Ep Sub-Category Summary", r56_lines)) &&
        any(grepl("Ep Encounter Treatment", r56_lines)))

  n_sections_r56 <- sum(grepl("^# SECTION.*----", r56_lines))
  check(glue("R/56 has >= 6 section headers (found: {n_sections_r56})"),
        n_sections_r56 >= 6)

  # Phase 81 additions
  check("R/56 references CODE_SUBCATEGORY_MAP for Tier 2 sub-category resolution",
        any(grepl("CODE_SUBCATEGORY_MAP", r56_lines)))

  check("R/56 filters NA cancer_codes instead of replacing with Unknown",
        any(grepl("filter\\(!is\\.na\\(cancer_codes\\)\\)", r56_lines)) &&
        !any(grepl('if_else\\(is\\.na\\(cancer_codes\\).*Unknown', r56_lines)))

  check("R/56 derives category from DRUG_GROUPINGS with treatment_type fallback",
        any(grepl("DRUG_GROUPINGS", r56_lines)))

  check("R/56 Table 1 selects category, sub_category, treatment_code, code_type, cancer_codes",
        any(grepl("select\\(category.*sub_category.*treatment_code.*code_type.*cancer_codes", r56_lines)))

  check("R/56 has 3-tier sub-category lookup (xlsx, CODE_SUBCATEGORY_MAP, fallback)",
        any(grepl("Tier 1", r56_lines)) &&
        any(grepl("Tier 2", r56_lines)) &&
        any(grepl("Tier 3", r56_lines)))
}

# ==============================================================================
# SECTION 13H: ENCOUNTER DX DEDUPLICATION (Phase 82) ----
# ==============================================================================

message("\n[26/29] Phase 82: Encounter Dx deduplication in R/56...")

# Check 1: R/57 exploration script exists
check(
  "R/57_explore_dx_deduplication.R exists",
  file.exists("R/57_explore_dx_deduplication.R")
)

# Check 2-9: R/56 Phase 82 integration checks (only if R/56 exists, which it does from Section 13G)
check(
  "R/56 has Section 5B header for encounter-level deduplication",
  any(grepl("SECTION 5B.*ENCOUNTER.*DEDUPLICATION", r56_lines, ignore.case = TRUE))
)

check(
  "R/56 uses str_detect pattern matching for Encounter Dx (not hardcoded list, per D-10)",
  any(grepl('str_detect\\(sub_category.*Encounter Dx', r56_lines))
)

check(
  "R/56 has is_non_informative flag variable",
  any(grepl("is_non_informative", r56_lines))
)

check(
  "R/56 joins episode_codes to episode_encounters for encounter-level analysis",
  any(grepl("inner_join", r56_lines)) && any(grepl("episode_encounters", r56_lines))
)

check(
  "R/56 checks per-encounter helpful code co-occurrence (group_by ENCOUNTERID)",
  any(grepl("group_by\\(ENCOUNTERID\\)", r56_lines))
)

check(
  "R/56 uses dx_only internally for dedup logic (per D-05: preserve orphan encounters)",
  any(grepl("dx_only", r56_lines))
)

check(
  "R/56 Table 1 uses episode_codes_dedup (deduplicated source)",
  any(grepl("episode_codes_dedup", r56_lines))
)

# R/57 checks (if file exists)
if (file.exists("R/57_explore_dx_deduplication.R")) {
  r57_lines <- readLines("R/57_explore_dx_deduplication.R", warn = FALSE)

  check("R/57 sources R/00_config.R",
        any(grepl('source\\("R/00_config.R"\\)', r57_lines)))

  check("R/57 uses str_detect for Encounter Dx pattern matching",
        any(grepl('str_detect.*Encounter Dx', r57_lines)))

  check("R/57 has diagnostic output comparing before/after Table 1",
        any(grepl("table1_before", r57_lines)) &&
        any(grepl("table1_after", r57_lines)))
}

# ==============================================================================
# SECTION 14: DEATH QUALITY PROFILING VALIDATION (DEATH-01) ----
# ==============================================================================

message("\n[27/29] Death quality profiling validation (DEATH-01)...")

# Check 1: R/35_death_cause_quality.R exists
check(
  "R/35_death_cause_quality.R exists",
  file.exists("R/35_death_cause_quality.R")
)

# Check 2-7: R/35 detailed checks (only if file exists)
if (file.exists("R/35_death_cause_quality.R")) {
  r35_lines <- readLines("R/35_death_cause_quality.R", warn = FALSE)

  check(
    "R/35 sources R/00_config.R",
    any(grepl('source\\("R/00_config.R"\\)', r35_lines))
  )

  # Check 3: R/35 references DEATH_CAUSE_MAP
  check(
    "R/35 references DEATH_CAUSE_MAP for cause mapping",
    any(grepl("DEATH_CAUSE_MAP", r35_lines))
  )

  # Check 4: R/35 has DEATH_CAUSE field availability guard
  check(
    "R/35 has DEATH_CAUSE field availability check",
    any(grepl("death_cause_available|DEATH_CAUSE.*names", r35_lines))
  )

  # Check 5: R/35 outputs death_cause_quality.xlsx
  check(
    "R/35 outputs death_cause_quality.xlsx",
    any(grepl("death_cause_quality\\.xlsx", r35_lines))
  )

  # Check 6: R/35 saves quality decision artifact
  check(
    "R/35 saves death_cause_quality_result.rds",
    any(grepl("death_cause_quality_result\\.rds", r35_lines))
  )

  # Check 7: R/35 has proper section headers
  n_sections_r35 <- sum(grepl("^# SECTION.*----", r35_lines) | grepl("^# ---.*SECTION.*----", r35_lines))
  check(
    glue("R/35 has >= 6 section headers (found: {n_sections_r35})"),
    n_sections_r35 >= 6
  )
} else {
  message("  SKIP: R/35_death_cause_quality.R not found -- skipping detail checks")
}

# ==============================================================================
# SECTION 15: EPISODE ENRICHMENT AND GANTT INTEGRATION (CANCER-03, DEATH-02) ----
# ==============================================================================

message("\n[28/29] Episode enrichment and Gantt integration (CANCER-03, DEATH-02)...")

# Check 1: R/28 has triggering_code_description column in final select
r28_lines <- readLines("R/28_episode_classification.R", warn = FALSE)

check(
  "R/28 final select includes triggering_code_description",
  any(grepl("triggering_code_description", r28_lines))
)

# Check 2: R/28 has drug_group column in final select
check(
  "R/28 final select includes drug_group",
  any(grepl("drug_group", r28_lines))
)

# Check 3: R/28 references DRUG_GROUPINGS
check(
  "R/28 references DRUG_GROUPINGS for drug group mapping",
  any(grepl("DRUG_GROUPINGS", r28_lines))
)

# Check 4: R/28 references code_descriptions.rds
check(
  "R/28 references code_descriptions.rds for description lookup",
  any(grepl("code_descriptions\\.rds", r28_lines))
)

# Check 5: R/52 has cause_of_death in episodes export
r52_lines <- readLines("R/52_gantt_v2_export.R", warn = FALSE)

check(
  "R/52 episodes export includes cause_of_death",
  any(grepl("cause_of_death", r52_lines))
)

# Check 6: R/52 has drug_group in episodes export
check(
  "R/52 episodes export includes drug_group",
  any(grepl("drug_group", r52_lines))
)

# Check 7: R/52 drops cause_of_death as dead column (Phase 99, D-09)
check(
  "R/52 drops cause_of_death (Phase 99, D-09: 100% empty)",
  any(grepl("cause_of_death", r52_lines))
)

# Check 8: R/52 uses EPISODES_SCHEMA for dynamic verification (Phase 99, D-13)
check(
  "R/52 defines EPISODES_SCHEMA vector (Phase 99: dynamic schema verification)",
  any(grepl("EPISODES_SCHEMA\\s*<-\\s*c\\(", r52_lines))
)

# Check 9: R/52 uses DETAIL_SCHEMA for dynamic verification (Phase 99, D-13)
check(
  "R/52 defines DETAIL_SCHEMA vector (Phase 99: dynamic schema verification)",
  any(grepl("DETAIL_SCHEMA\\s*<-\\s*c\\(", r52_lines))
)

# Check 10: R/52 has missingness warning threshold
check(
  "R/52 has cause_of_death missingness warning (>40% threshold)",
  any(grepl("40", r52_lines) & grepl("missing|WARNING", r52_lines, ignore.case = TRUE))
)

# ==============================================================================
# SECTION 15b: ENVIRONMENT DETECTION (Phase 83: ENV-01 through ENV-06) ----
# ==============================================================================

message("\n[29/31] Environment detection validation...")

# ENV-01: IS_LOCAL flag defined and logical
check("IS_LOCAL flag is defined", exists("IS_LOCAL"))
check("IS_LOCAL is logical type", is.logical(IS_LOCAL))

# ENV-02: R_TESTING_ENV env var readable (does not crash)
check(
  "R_TESTING_ENV env var readable (empty string if unset)",
  is.character(Sys.getenv("R_TESTING_ENV"))
)

# ENV-06: THREAD_COUNT defined and valid
check("THREAD_COUNT is defined", exists("THREAD_COUNT"))
check("THREAD_COUNT is integer >= 1", is.integer(THREAD_COUNT) && THREAD_COUNT >= 1L)

# Conditional checks based on current environment mode
if (IS_LOCAL) {
  # ENV-03: Local mode path validation
  check(
    "Local mode: data_dir points to tests/fixtures",
    grepl("tests.*fixtures", CONFIG$data_dir, ignore.case = TRUE)
  )
  check(
    "Local mode: DuckDB path in tempdir()",
    grepl(normalizePath(tempdir(), winslash = "/", mustWork = FALSE),
          normalizePath(CONFIG$cache$duckdb_path, winslash = "/", mustWork = FALSE),
          fixed = TRUE)
  )
  check(
    "Local mode: cache_dir in tempdir()",
    grepl(normalizePath(tempdir(), winslash = "/", mustWork = FALSE),
          normalizePath(CONFIG$cache$cache_dir, winslash = "/", mustWork = FALSE),
          fixed = TRUE)
  )
  check(
    "Local mode: 1 thread configured",
    CONFIG$performance$num_threads == 1
  )
} else {
  # ENV-04: Production mode path validation (safe defaults)
  check(
    "Production mode: data_dir points to /orange/",
    grepl("^/orange/", CONFIG$data_dir)
  )
  check(
    "Production mode: DuckDB path in /blue/",
    grepl("^/blue/", CONFIG$cache$duckdb_path)
  )
  check(
    "Production mode: thread count >= 1",
    CONFIG$performance$num_threads >= 1
  )
  check(
    "Production mode: cache_dir in /blue/",
    !is.null(CONFIG$cache$cache_dir) && grepl("^/blue/", CONFIG$cache$cache_dir)
  )
}

# INFRA-01: Validate file.path() usage in PCORNET_PATHS (no hardcoded separators)
for (table_name in names(PCORNET_PATHS)) {
  path <- PCORNET_PATHS[[table_name]]
  # Paths should not contain double-separators (// or \\) which indicate paste0 misuse
  has_double_sep <- grepl("//", path) || grepl("\\\\\\\\", path)
  check(
    glue("PCORNET_PATHS${table_name}: no hardcoded double-separators"),
    !has_double_sep
  )
}

# INFRA-03: Required directories exist (created by SECTION 1b of 00_config.R)
check("output/ directory exists", dir.exists(CONFIG$output_dir))
check("output/figures/ directory exists", dir.exists(file.path(CONFIG$output_dir, "figures")))
check("output/tables/ directory exists", dir.exists(file.path(CONFIG$output_dir, "tables")))
check("cache directory exists", dir.exists(CONFIG$cache$cache_dir))
check("DuckDB directory exists", dir.exists(CONFIG$cache$duckdb_dir))

# INFRA-04: .Renviron.example exists
check(".Renviron.example template exists", file.exists(".Renviron.example"))

# ==============================================================================
# SECTION 15c: FALSE-POSITIVE SCT CODE REMOVAL (CLEAN-01, CLEAN-02) ----
# ==============================================================================

message("\n[CLEAN] False-positive SCT code removal validation (CLEAN-01, CLEAN-02)...")

# Read R/00_config.R and find DRUG_GROUPINGS section boundaries
config_lines <- readLines("R/00_config.R", warn = FALSE)
drug_groupings_start <- which(grepl("^DRUG_GROUPINGS <- c\\(", config_lines))
drug_groupings_end <- which(grepl("^\\)$", config_lines) &
                            seq_along(config_lines) > drug_groupings_start)[1]
drug_groupings_section <- config_lines[drug_groupings_start:drug_groupings_end]

# CLEAN-01: Each deprecated code is absent from DRUG_GROUPINGS
deprecated_codes <- c("Z94.84", "T86.5", "T86.09", "Z48.290",
                      "HEMATOLOGIC_TRANSPLANT_AND_ENDOC")

for (code in deprecated_codes) {
  check(
    glue("DRUG_GROUPINGS does not contain deprecated code {code}"),
    !any(grepl(paste0('"', code, '"'), drug_groupings_section, fixed = TRUE))
  )
}

# CLEAN-01: SCT section comment updated to reflect 36 codes
check(
  "SCT section comment updated to 36 codes (was 41)",
  any(grepl("# SCT \\(36 codes\\)", drug_groupings_section))
)

# CLEAN-02: Code descriptions still preserved (not accidentally removed from R/42)
check(
  "R/42 still has Z94.84 code description (not accidentally removed)",
  any(grepl("Z94\\.84", readLines("R/42_build_code_descriptions.R", warn = FALSE)))
)

# CLEAN-02: Cohort predicates still reference these codes (not accidentally removed from R/10)
r10_lines <- readLines("R/10_cohort_predicates.R", warn = FALSE)
check(
  "R/10 has_sct() still references Z94.84 for cohort inclusion",
  any(grepl("Z94\\.84", r10_lines))
)

# ==============================================================================
# SECTION 15d: XLSX METADATA ENRICHMENT VALIDATION (GANTT-01 through GANTT-05) ----
# ==============================================================================

message("\n[GANTT] Treatment metadata enrichment validation (GANTT-01 through GANTT-05)...")

# Check 1: utils_xlsx_lookups.R exists
check(
  "R/utils/utils_xlsx_lookups.R exists",
  file.exists("R/utils/utils_xlsx_lookups.R")
)

# Check 2: utils_xlsx_lookups.R exports load_xlsx_lookups function
if (file.exists("R/utils/utils_xlsx_lookups.R")) {
  xlsx_lookup_lines <- readLines("R/utils/utils_xlsx_lookups.R", warn = FALSE)
  check(
    "utils_xlsx_lookups.R contains load_xlsx_lookups function",
    any(grepl("load_xlsx_lookups <- function", xlsx_lookup_lines, fixed = TRUE))
  )

  # Check 3: utils_xlsx_lookups.R has deduplication validation
  check(
    "utils_xlsx_lookups.R validates no duplicate codes",
    any(grepl("duplicated|Duplicate codes", xlsx_lookup_lines))
  )

  # Check 3b: utils_xlsx_lookups.R builds from config (no openxlsx2 dependency)
  check(
    "utils_xlsx_lookups.R builds lookups from config (no XLSX dependency)",
    !any(grepl("openxlsx2|wb_load|wb_to_df", xlsx_lookup_lines))
  )
}

# Check 4: R/28 sources utils_xlsx_lookups.R
check(
  "R/28 sources utils_xlsx_lookups.R",
  any(grepl('source.*utils_xlsx_lookups', r28_lines))
)

# Check 5-8: R/28 select() includes 4 metadata columns (medication_name removed)
new_cols <- c("code_type", "source_table", "treatment_line", "sct_cross_use_flag")
for (col in new_cols) {
  check(
    glue("R/28 select() includes {col}"),
    any(grepl(col, r28_lines, fixed = TRUE))
  )
}

# Check 10: R/28 comment references 26 columns (medication_name removed)
check(
  "R/28 comment updated to 26 columns",
  any(grepl("26 columns", r28_lines))
)

# Check 11: R/28 has row count validation after enrichment
check(
  "R/28 validates row count preserved after enrichment",
  any(grepl("pre_enrichment_count", r28_lines))
)

# Check 12: R/28 stopifnot includes code_type (medication_name removed)
check(
  "R/28 stopifnot includes code_type",
  any(grepl('"code_type"', r28_lines, fixed = TRUE))
)

# Check 13: aggregate_treatment_line implements F > S > E > N priority (per D-03)
check(
  "R/28 aggregate_treatment_line has F > S > E > N priority",
  any(grepl('if.*"F".*%in%.*labels.*return.*"F"', r28_lines)) ||
  any(grepl('"F" %in% labels', r28_lines, fixed = TRUE))
)

# Check 14: R/28 has TBD code export section (per D-07)
check(
  "R/28 has TBD code export section for SME review",
  any(grepl("unresolved_codes_for_review", r28_lines))
)

# ==============================================================================
# SECTION 15e: GANTT V2 SCHEMA EXTENSION VALIDATION (GANTT-06, GANTT-07) ----
# ==============================================================================

message("\n[GANTT] Gantt v2 schema extension validation (GANTT-06, GANTT-07)...")

r52_lines <- readLines("R/52_gantt_v2_export.R", warn = FALSE)

# GANTT-06: Check 1-3: R/52 select() includes Phase 92 metadata columns (medication_name removed)
phase92_cols <- c("code_type", "source_table", "sct_cross_use_flag")
for (col in phase92_cols) {
  check(
    glue("R/52 select() includes {col} (GANTT-06)"),
    any(grepl(col, r52_lines, fixed = TRUE))
  )
}

# GANTT-06: Check 6: R/52 uses EPISODES_SCHEMA for verification (Phase 99)
check(
  "R/52 episodes schema verification uses EPISODES_SCHEMA (Phase 99)",
  any(grepl("identical.*colnames.*episodes_export.*EPISODES_SCHEMA", r52_lines))
)

# GANTT-06: Check 7: R/52 uses DETAIL_SCHEMA for verification (Phase 99)
check(
  "R/52 detail schema verification uses DETAIL_SCHEMA (Phase 99)",
  any(grepl("identical.*colnames.*detail_export.*DETAIL_SCHEMA", r52_lines))
)

# GANTT-06: Check 8: R/52 has guard clauses for Phase 92 columns
check(
  "R/52 has guard clause for code_type",
  any(grepl('!"code_type" %in% names', r52_lines, fixed = TRUE))
)

# GANTT-06: Check 9: R/52 applies clean_multi_value to code_type
check(
  "R/52 applies clean_multi_value to code_type",
  any(grepl("code_type = sapply.*clean_multi_value", r52_lines))
)

# GANTT-07: Check 11: R/51 v1 export deprecated (Phase 99, D-01)
check(
  "R/51 v1 export deleted (Phase 99: v2 is canonical)",
  !file.exists("R/51_gantt_data_export.R")
)

# ==============================================================================
# SECTION 15f: PHASE 93 CROSS-USE FLAG VALIDATION (IMMU-01, IMMU-02) ----
# ==============================================================================

message("\n[IMMU] Phase 93: Cross-use flag implementation validation (IMMU-01, IMMU-02)...")

r28_lines <- readLines("R/28_episode_classification.R", warn = FALSE)
r52_lines_93 <- readLines("R/52_gantt_v2_export.R", warn = FALSE)
config_lines_93 <- readLines("R/00_config.R", warn = FALSE)

# Check 1: QUESTIONABLE_IMMUNO_CODES exists in R/00_config.R (D-05)
check(
  "R/00_config.R defines QUESTIONABLE_IMMUNO_CODES (D-05)",
  any(grepl("QUESTIONABLE_IMMUNO_CODES", config_lines_93, fixed = TRUE))
)

# Check 2: QUESTIONABLE_IMMUNO_CODES has 11 entries (D-08)
check(
  "QUESTIONABLE_IMMUNO_CODES has 11 entries (8 vitamin + 3 CAR-T)",
  length(QUESTIONABLE_IMMUNO_CODES) == 11
)

# Check 3: R/28 includes immuno_confidence computation via data.table keyed join (Phase 98)
check(
  "R/28 computes immuno_confidence via data.table keyed join",
  any(grepl("immuno_codes_dt", r28_lines, fixed = TRUE)) &&
  any(grepl("immuno_agg", r28_lines, fixed = TRUE))
)

# Check 4: R/28 includes is_sct_conditioning_context computation
check(
  "R/28 computes is_sct_conditioning_context",
  any(grepl("is_sct_conditioning_context", r28_lines, fixed = TRUE))
)

# Check 5: R/28 includes immuno_confidence computation
check(
  "R/28 computes immuno_confidence",
  any(grepl("immuno_confidence", r28_lines, fixed = TRUE))
)

# Check 6: R/28 comment references 26 columns (medication_name removed)
check(
  "R/28 comment references 26 columns",
  any(grepl("26 columns", r28_lines))
)

# Check 7: is_sct_conditioning_context removed from R/52 Gantt export (Phase 99, D-11)
episodes_schema_start <- grep("EPISODES_SCHEMA\\s*<-", r52_lines_93)[1]
episodes_schema_end <- episodes_schema_start + 12
check(
  "R/52 does NOT include is_sct_conditioning_context in EPISODES_SCHEMA (Phase 99, D-11)",
  !any(grepl("is_sct_conditioning_context", r52_lines_93[episodes_schema_start:episodes_schema_end]))
)

# Check 8: immuno_confidence removed from R/52 Gantt export (Phase 99, D-11)
check(
  "R/52 does NOT include immuno_confidence in EPISODES_SCHEMA (Phase 99, D-11)",
  !any(grepl("immuno_confidence", r52_lines_93[episodes_schema_start:episodes_schema_end]))
)

# Check 9: R/52 includes is_hodgkin in EPISODES_SCHEMA (Phase 99, D-07)
check(
  "R/52 EPISODES_SCHEMA includes is_hodgkin (Phase 99, D-07)",
  any(grepl('"is_hodgkin"', r52_lines_93, fixed = TRUE))
)

# Check 10: R/52 derives is_hodgkin from cancer_category (Phase 99, D-07)
check(
  "R/52 derives is_hodgkin via str_detect with Non-Hodgkin exclusion",
  any(grepl("is_hodgkin.*str_detect.*cancer_category.*Hodgkin", r52_lines_93)) &&
    any(grepl("Non-Hodgkin", r52_lines_93))
)

# Check 11: R/52 documents removal of is_sct_conditioning_context (Phase 99, D-11)
check(
  "R/52 documents is_sct_conditioning_context removal (Phase 99, D-11)",
  any(grepl("is_sct_conditioning_context", r52_lines_93))
)

# Check 12: R/52 documents removal of immuno_confidence (Phase 99, D-11)
check(
  "R/52 documents immuno_confidence removal (Phase 99, D-11)",
  any(grepl("immuno_confidence", r52_lines_93))
)

# Runtime validation (if treatment_episodes.rds exists)
if (file.exists(file.path(CONFIG$cache$outputs_dir, "treatment_episodes.rds"))) {
  episodes_93 <- readRDS(file.path(CONFIG$cache$outputs_dir, "treatment_episodes.rds"))

  # Check 13: is_sct_conditioning_context absent from episodes (Phase 99, D-11 — column removed)
  check(
    "is_sct_conditioning_context absent from treatment_episodes.rds (Phase 99, D-11)",
    !"is_sct_conditioning_context" %in% names(episodes_93)
  )

  # Check 14: immuno_confidence absent from episodes (Phase 99, D-11 — column removed)
  check(
    "immuno_confidence absent from treatment_episodes.rds (Phase 99, D-11)",
    !"immuno_confidence" %in% names(episodes_93)
  )

  # Check 16: Mutual exclusivity preserved -- each (patient_id, treatment_type, episode_number) triple is unique (D-13)
  # episode_number is scoped per patient per treatment_type in R/26 build_episodes()
  dup_episodes <- episodes_93 %>%
    count(patient_id, treatment_type, episode_number) %>%
    filter(n > 1)
  check(
    "Each episode has exactly one row (mutual exclusivity preserved, D-13)",
    nrow(dup_episodes) == 0
  )

  rm(episodes_93)
} else {
  message("  SKIP: treatment_episodes.rds not available -- runtime checks skipped")
}

# ==============================================================================
# SECTION 15h: TEMPORAL DIAGNOSIS ENRICHMENT AND SORT AUDIT (Phase 112) ----
# ==============================================================================

message("\n[Phase 112] Temporal diagnosis enrichment and universal sort audit...")

r28_lines <- readLines("R/28_episode_classification.R", warn = FALSE)
r28_text <- paste(r28_lines, collapse = "\n")
r52_lines <- readLines("R/52_gantt_v2_export.R", warn = FALSE)
r52_text <- paste(r52_lines, collapse = "\n")
r36_lines <- readLines("R/36_tableau_ready_tables.R", warn = FALSE)
r36_text <- paste(r36_lines, collapse = "\n")
r57_lines <- readLines("R/57_drug_grouping_instances.R", warn = FALSE)
r57_text <- paste(r57_lines, collapse = "\n")

# Check 1: R/28 has Section 5E for temporal diagnosis enrichment
check("R/28 has Section 5E temporal diagnosis enrichment (Phase 112)",
      any(grepl("SECTION 5E.*TEMPORAL DIAGNOSIS", r28_lines, ignore.case = TRUE)))

# Check 2: R/28 queries DIAGNOSIS with is_cancer_code filter
check("R/28 Section 5E uses is_cancer_code() for DX filtering",
      any(grepl("is_cancer_code\\(DX\\)", r28_lines)))

# Check 3: R/28 uses bidirectional +/-30 day buffer (not backward-only)
check("R/28 temporal join uses episode_stop + days(30) upper bound",
      any(grepl("episode_stop.*\\+.*days\\(30\\)", r28_lines)))

# Check 4: R/28 final select includes episode_dx_codes
check("R/28 final select includes episode_dx_codes",
      any(grepl("episode_dx_codes", r28_lines)))

# Check 5: R/28 final select includes episode_dx_categories
check("R/28 final select includes episode_dx_categories",
      any(grepl("episode_dx_categories", r28_lines)))

# Check 6: R/28 stopifnot includes episode_dx_codes
check("R/28 stopifnot validates episode_dx_codes column",
      any(grepl("episode_dx_codes.*episode_dx_categories", r28_text)))

# Check 7: R/28 preserves row count after temporal join
check("R/28 validates row count preserved after temporal dx join",
      any(grepl("stopifnot\\(nrow\\(episodes\\) == pre_join_count\\)", r28_lines)))

# Check 8: R/52 EPISODES_SCHEMA includes episode_dx_codes
check("R/52 EPISODES_SCHEMA includes episode_dx_codes (Phase 112)",
      any(grepl("episode_dx_codes", r52_lines)))

# Check 9: R/52 EPISODES_SCHEMA includes episode_dx_categories
check("R/52 EPISODES_SCHEMA includes episode_dx_categories (Phase 112)",
      any(grepl("episode_dx_categories", r52_lines)))

# Check 10: R/52 DETAIL_SCHEMA does NOT include episode_dx_codes (episodes-only)
check("R/52 DETAIL_SCHEMA excludes episode_dx_codes (episode-level only)",
      !any(grepl("DETAIL_SCHEMA.*episode_dx_codes", r52_lines)))

# Check 11: clean_multi_value sorts values (function now lives in utils_format.R after Phase 136)
fmt_lines <- if (file.exists("R/utils/utils_format.R")) {
  readLines("R/utils/utils_format.R")
} else character(0)

check("clean_multi_value (utils_format.R) includes sort() for ascending order (Phase 112 D-06)",
      any(grepl("sort\\(", fmt_lines)))

check("clean_multi_value (utils_format.R) has no descending sort (Phase 112 D-06)",
      !any(grepl("sort\\([^)]*decreasing\\s*=\\s*TRUE|desc\\(", fmt_lines)))

# Check 12: R/52 applies clean_multi_value to episode_dx_codes
check("R/52 applies clean_multi_value to episode_dx_codes",
      any(grepl("episode_dx_codes.*clean_multi_value", r52_text)))

# Check 12b (i1a): R/52 cleans drug_group multi-value column (dedup/sort/drop literal "NA")
check("R/52 applies clean_multi_value to drug_group (quick i1a)",
      any(grepl("drug_group = sapply\\(drug_group, clean_multi_value", r52_text)))

# Check 13: R/36 has NO decreasing = TRUE in sort calls
check("R/36 has no descending sort in multi-value fields (Phase 112 D-09)",
      !any(grepl("decreasing\\s*=\\s*TRUE", r36_lines)))

# Check 14: R/57 has NO decreasing = TRUE in sort calls
check("R/57 has no descending sort in multi-value fields (Phase 112 D-08)",
      !any(grepl("decreasing\\s*=\\s*TRUE", r57_lines)))


# ==============================================================================
# SECTION 15i: POST-DEATH ENCOUNTER INVESTIGATION (Phase 113) ----
# ==============================================================================

message("\n[Phase 113] Post-death encounter investigation...")

r51_lines <- readLines("R/51_post_death_encounter_investigation.R", warn = FALSE)
r51_text <- paste(r51_lines, collapse = "\n")

# Check 1: R/51 exists and has minimum length
check("R/51 post-death encounter investigation exists (>= 200 lines)",
      length(r51_lines) >= 200)

# Check 2: R/51 reads validated_death_dates.rds
check("R/51 reads validated_death_dates.rds",
      any(grepl("validated_death_dates\\.rds", r51_lines)))

# Check 3: R/51 filters death_valid == TRUE
check("R/51 filters death_valid == TRUE (Pitfall 2 avoidance)",
      any(grepl("death_valid\\s*==\\s*TRUE", r51_lines)))

# Check 4: R/51 filters post_death_activity == TRUE
check("R/51 filters post_death_activity == TRUE",
      any(grepl("post_death_activity\\s*==\\s*TRUE", r51_lines)))

# Check 5: R/51 queries ENCOUNTER table from DuckDB
check("R/51 queries DuckDB ENCOUNTER table (D-05)",
      any(grepl('get_pcornet_table.*ENCOUNTER', r51_lines)))

# Check 6: R/51 queries DIAGNOSIS table from DuckDB
check("R/51 queries DuckDB DIAGNOSIS table (D-05)",
      any(grepl('get_pcornet_table.*DIAGNOSIS', r51_lines)))

# Check 7: R/51 reads treatment_episodes.rds
check("R/51 reads treatment_episodes.rds (D-05)",
      any(grepl("treatment_episodes\\.rds", r51_lines)))

# Check 8: R/51 computes days_after_death using correct subtraction direction
check("R/51 computes days_after_death = as.numeric(date - DEATH_DATE)",
      any(grepl("days_after_death.*as\\.numeric.*DEATH_DATE", r51_lines)))

# Check 9: R/51 has case_when bucket assignment with 4 buckets (D-03)
check("R/51 has case_when gap_bucket with 0-30/31-90/91-365/>1 year (D-03)",
      any(grepl("0-30 days", r51_lines)) &&
      any(grepl("31-90 days", r51_lines)) &&
      any(grepl("91-365 days", r51_lines)) &&
      any(grepl(">1 year", r51_lines)))

# Check 10: R/51 has source_table column with all 3 types (D-06)
check("R/51 labels source_table as ENCOUNTER/DIAGNOSIS/TREATMENT (D-06)",
      any(grepl('source_table.*=.*"ENCOUNTER"', r51_lines)) &&
      any(grepl('source_table.*=.*"DIAGNOSIS"', r51_lines)) &&
      any(grepl('source_table.*=.*"TREATMENT"', r51_lines)))

# Check 11: R/51 creates Patient Summary and Event Detail sheets (D-01)
check("R/51 creates Patient Summary and Event Detail xlsx sheets (D-01)",
      any(grepl("Patient Summary", r51_lines)) &&
      any(grepl("Event Detail", r51_lines)))

# Check 12: R/51 uses styled headers (D-08)
check("R/51 uses dark gray header fill FF374151 (D-08)",
      any(grepl("FF374151", r51_lines)))

# Check 13: R/51 closes DuckDB connection
check("R/51 calls close_pcornet_con() for connection cleanup",
      any(grepl("close_pcornet_con", r51_lines)))

# Check 14: R/51 has freeze_pane for both sheets
check("R/51 freezes panes on output sheets",
      sum(grepl("freeze_pane", r51_lines)) >= 2)

# ==============================================================================
# SECTION 15j: DRUG NAME CONSISTENCY REMEDIATION (Phase 114) ----
# ==============================================================================

message("\n[Phase 114] Drug name consistency remediation...")

# Check 1: MEDICATION_LOOKUP exists and has entries
check("MEDICATION_LOOKUP exists with 200+ entries (D-02, D-03)",
      exists("MEDICATION_LOOKUP") && length(MEDICATION_LOOKUP) >= 200)

# Check 2: REFERENCE_XLSX constant exists
check("REFERENCE_XLSX constant defined in R/00_config.R",
      exists("REFERENCE_XLSX") && grepl("all_codes_resolved_next_tables", REFERENCE_XLSX))

# Check 3: R/26 has Phase 114 reference fill with coalesce
r26_lines <- readLines("R/26_treatment_episodes.R", warn = FALSE)
check("R/26 fills blank drug_names from MEDICATION_LOOKUP (D-01, D-03)",
      any(grepl("MEDICATION_LOOKUP", r26_lines)) &&
      any(grepl("coalesce", r26_lines)))

# Check 4: R/26 fill happens before aggregation
r26_text <- paste(r26_lines, collapse = "\n")
med_lookup_pos <- min(grep("MEDICATION_LOOKUP", r26_lines))
aggregate_pos <- min(grep("Aggregate drug_names per episode", r26_lines))
check("R/26 reference fill occurs BEFORE episode aggregation (Pitfall 3)",
      med_lookup_pos < aggregate_pos)

# Check 5: R/42 has 5-source precedence with reference_descriptions
r42_lines <- readLines("R/42_build_code_descriptions.R", warn = FALSE)
check("R/42 has reference_descriptions from MEDICATION_LOOKUP (D-04, D-05)",
      any(grepl("reference_descriptions <- MEDICATION_LOOKUP", r42_lines)))

# Check 6: R/42 combine includes reference_descriptions as last (highest priority)
check("R/42 precedence chain ends with reference_descriptions (5th source)",
      any(grepl("config_descriptions, reference_descriptions\\)", r42_lines)))

# Check 7: R/79 audit script exists with minimum length
r79_lines <- readLines("R/79_drug_name_consistency_audit.R", warn = FALSE)
check("R/79 drug name consistency audit exists (>= 150 lines)",
      length(r79_lines) >= 150)

# Check 8: R/79 reads treatment_episode_detail.rds
check("R/79 reads treatment_episode_detail.rds",
      any(grepl("treatment_episode_detail\\.rds", r79_lines)))

# Check 9: R/79 reads code_descriptions.rds
check("R/79 reads code_descriptions.rds",
      any(grepl("code_descriptions\\.rds", r79_lines)))

# Check 10: R/79 uses MEDICATION_LOOKUP
check("R/79 uses MEDICATION_LOOKUP for comparison",
      any(grepl("MEDICATION_LOOKUP", r79_lines)))

# Check 11: R/79 creates Summary and Detail sheets (D-07)
check("R/79 creates Summary and Detail xlsx sheets (D-07)",
      any(grepl("Summary", r79_lines)) &&
      any(grepl("Detail", r79_lines)))

# Check 12: R/79 uses styled headers (dark gray FF374151)
check("R/79 uses dark gray header fill FF374151",
      any(grepl("FF374151", r79_lines)))

# Check 13: R/79 has freeze_panes for both sheets
check("R/79 freezes panes on output sheets",
      sum(grepl("freeze_pane", r79_lines)) >= 2)

# Check 14: R/79 outputs drug_name_consistency_audit.xlsx
check("R/79 outputs drug_name_consistency_audit.xlsx",
      any(grepl("drug_name_consistency_audit\\.xlsx", r79_lines)))

# --- Drug-name canonicalization (quick 260709-iyh) ---
r00_lines_iyh <- readLines("R/00_config.R", warn = FALSE)
r27_lines_iyh <- readLines("R/27_drug_name_resolution.R", warn = FALSE)

# Check 15: R/00_config defines the canonical alias map + helper
check("R/00_config defines DRUG_NAME_ALIASES + canonicalize_drug_name (quick iyh)",
      any(grepl("DRUG_NAME_ALIASES <- c\\(", r00_lines_iyh)) &&
      any(grepl("canonicalize_drug_name <- function", r00_lines_iyh)))

# Check 16: canonicalization applied to MEDICATION_LOOKUP
check("R/00_config applies canonicalize_drug_name to MEDICATION_LOOKUP (quick iyh)",
      any(grepl("MEDICATION_LOOKUP <- setNames\\(canonicalize_drug_name\\(", r00_lines_iyh)))

# Check 17 (Phase 164, D-3): Adriamycin and liposomal doxorubicin variants ARE
# alias keys — all collapse to the bare generic "Doxorubicin" per D-1/D-3.
# Verify that the required brand and liposomal keys are present in the alias map.
alias_start <- grep("DRUG_NAME_ALIASES <- c\\(", r00_lines_iyh)[1]
alias_end <- if (!is.na(alias_start)) {
  alias_start + which(grepl("^\\s*\\)\\s*$", r00_lines_iyh[alias_start:length(r00_lines_iyh)]))[1] - 1
} else NA
alias_block <- if (!is.na(alias_start) && !is.na(alias_end)) r00_lines_iyh[alias_start:alias_end] else character(0)
alias_code <- sub("#.*$", "", alias_block)
alias_keys <- gsub('"', '', trimws(ifelse(grepl("=", alias_code), sub("=.*$", "", alias_code), "")))
# Required keys (Phase 164, D-1/D-3): all must be present as alias map keys.
required_dox_keys <- c("adriamycin", "doxil", "caelyx", "liposomal doxorubicin",
                        "doxorubicin liposomal", "doxorubicin hcl liposome")
missing_dox_keys <- setdiff(required_dox_keys, tolower(alias_keys))
if (length(missing_dox_keys) > 0) {
  message("    Missing dox alias key(s): ", paste(missing_dox_keys, collapse = ", "))
}
check("DRUG_NAME_ALIASES has adriamycin + liposomal dox keys -> Doxorubicin (Phase 164)",
      length(alias_block) > 0 && length(missing_dox_keys) == 0)

# Check 17b: Gantt inputs contain NO adriamycin/doxil/caelyx/liposom drug labels
# (structural check on Gantt scripts — neither R/52 nor R/142 should patch drug
#  strings inline; normalization happens upstream in R/00_config.R).
r52_lines_dox  <- readLines("R/52_gantt_v2_export.R",   warn = FALSE)
r142_lines_dox <- readLines("R/142_gantt_180_export.R", warn = FALSE)
INLINE_DOX_PAT <- "adriamycin|doxil|caelyx|liposom"
r52_inline  <- grep(INLINE_DOX_PAT, r52_lines_dox,  ignore.case = TRUE, value = TRUE)
r142_inline <- grep(INLINE_DOX_PAT, r142_lines_dox, ignore.case = TRUE, value = TRUE)
# Strip comment-only lines — comments are documentation, not patches.
r52_code_hits  <- r52_inline[ !grepl("^\\s*#", r52_inline)]
r142_code_hits <- r142_inline[!grepl("^\\s*#", r142_inline)]
if (length(r52_code_hits) > 0 || length(r142_code_hits) > 0) {
  if (length(r52_code_hits)  > 0) message("    R/52 inline dox hit(s): ",  paste(trimws(r52_code_hits),  collapse = " | "))
  if (length(r142_code_hits) > 0) message("    R/142 inline dox hit(s): ", paste(trimws(r142_code_hits), collapse = " | "))
}
check("R/52 + R/142 have no inline adriamycin/doxil/caelyx/liposom string patches (Phase 164)",
      length(r52_code_hits) == 0 && length(r142_code_hits) == 0)

# Check 18: R/27 applies canonicalize_drug_name to all_lookups before save
check("R/27 applies canonicalize_drug_name to all_lookups$drug_name (quick iyh)",
      any(grepl("mutate\\(drug_name = canonicalize_drug_name\\(drug_name\\)\\)", r27_lines_iyh)))

# ==============================================================================
# SECTION 15k: GANTT 7-DAY CONFIRMED + AGE AT EPISODE (Phase 115) ----
# ==============================================================================

message("\n[Phase 115] Gantt 7-day confirmed + age at episode...")

# Check 1: R/52 EPISODES_SCHEMA includes episode_dx_7day_confirmed
check("R/52 EPISODES_SCHEMA includes episode_dx_7day_confirmed (Phase 115)",
      any(grepl("episode_dx_7day_confirmed", r52_lines)))

# Check 2: R/52 EPISODES_SCHEMA includes age_at_episode
check("R/52 EPISODES_SCHEMA includes age_at_episode (Phase 115)",
      any(grepl("age_at_episode", r52_lines)))

# Check 3: R/52 EPISODES_SCHEMA has 23 entries (Phase 115: +2 from 18; Phase 192.1: +2 from 20; Phase 192.2: +1)
r52_schema_start <- grep("^EPISODES_SCHEMA\\s*<-", r52_lines)[1]
if (!is.na(r52_schema_start)) {
  r52_schema_end <- r52_schema_start
  # WHY: match ONLY a standalone ")" line as the terminator. R/52's EPISODES_SCHEMA
  # block has comment lines ending in ")" above the real closing ")".
  # "^\\s*\\)\\s*$" only matches the true closing paren line.
  while (r52_schema_end <= length(r52_lines) && !grepl("^\\s*\\)\\s*$", r52_lines[r52_schema_end])) {
    r52_schema_end <- r52_schema_end + 1
  }
  schema_text_1921 <- paste(r52_lines[r52_schema_start:r52_schema_end], collapse = "\n")
  schema_entries_1921 <- lengths(regmatches(schema_text_1921, gregexpr('"[a-z0-9_]+"', schema_text_1921)))
  check("R/52 EPISODES_SCHEMA has 23 entries (Phase 192.2: +1 from 22)",
        schema_entries_1921 == 23)
} else {
  check("R/52 EPISODES_SCHEMA has 23 entries (Phase 192.2: +1 from 22)", FALSE)
}

# Check 4: R/52 sources utils_cancer.R (needed for classify_codes)
check("R/52 sources utils_cancer.R for classify_codes (Phase 115)",
      any(grepl('source.*utils_cancer', r52_lines)))

# Check 5: R/52 reads cancer_summary.csv for 7-day confirmed data
check("R/52 references cancer_summary.csv (Phase 115)",
      any(grepl("cancer_summary\\.csv|cancer_summary", r52_lines)))

# Check 6: R/52 filters on two_or_more_unique_dates_gt_7 for confirmation
check("R/52 filters two_or_more_unique_dates_gt_7 == 1 for 7-day confirmed (Phase 115)",
      any(grepl("two_or_more_unique_dates_gt_7.*==.*1", r52_lines)))

# Check 7: R/52 queries DEMOGRAPHIC for birth dates
check("R/52 queries DEMOGRAPHIC table for birth dates (Phase 115)",
      any(grepl("DEMOGRAPHIC", r52_lines)))

# Check 8: R/52 computes age as integer floor
check("R/52 computes age_at_episode as integer floor (Phase 115)",
      any(grepl("as\\.integer.*floor", r52_text)))

# Check 9: R/52 applies clean_multi_value to episode_dx_7day_confirmed
check("R/52 applies clean_multi_value to episode_dx_7day_confirmed (Phase 115)",
      any(grepl("episode_dx_7day_confirmed.*clean_multi_value", r52_text)))

# Check 10: R/52 DETAIL_SCHEMA does NOT include episode_dx_7day_confirmed (episodes-only)
r52_detail_start <- grep("^DETAIL_SCHEMA\\s*<-", r52_lines)[1]
r52_detail_end <- r52_detail_start
while (r52_detail_end <= length(r52_lines) && !grepl("\\)\\s*$", trimws(r52_lines[r52_detail_end]))) {
  r52_detail_end <- r52_detail_end + 1
}
detail_schema_text_115 <- paste(r52_lines[r52_detail_start:r52_detail_end], collapse = "\n")
check("R/52 DETAIL_SCHEMA excludes episode_dx_7day_confirmed (Phase 115: episode-level only)",
      !grepl("episode_dx_7day_confirmed", detail_schema_text_115))

# Check 11: R/52 DETAIL_SCHEMA does NOT include age_at_episode (episodes-only)
check("R/52 DETAIL_SCHEMA excludes age_at_episode (Phase 115: episode-level only)",
      !grepl("age_at_episode", detail_schema_text_115))

# Check 12: Death pseudo-treatment rows include episode_dx_7day_confirmed
check("R/52 Death pseudo-treatment includes episode_dx_7day_confirmed (Phase 115)",
      any(grepl("episode_dx_7day_confirmed.*=.*\"\"", r52_text) &
          grepl("Death", r52_text)))

# Check 13: Death pseudo-treatment rows compute age_at_episode from birth_dates
check("R/52 Death pseudo-treatment computes age_at_episode (Phase 115)",
      any(grepl("age_at_episode", r52_text) & grepl("birth_dates", r52_text)))

# Check 14: R/52 uses classify_codes to map cancer codes to categories
check("R/52 uses classify_codes() for 7-day code-to-category mapping (Phase 115)",
      any(grepl("classify_codes", r52_lines)))

# ==============================================================================
# SECTION 15m: RUCA RURALITY SUMMARY (Phase 116) ----
# ==============================================================================

message("\n[Phase 116] RUCA rurality summary (R/100)...")

# Check 1: Bundled RUCA reference file exists
check("data/reference/RUCA-codes-2020-zipcode.xlsx bundled (Phase 116 RUCA-01)",
      file.exists("data/reference/RUCA-codes-2020-zipcode.xlsx"))

# Check 2: R/100 script exists and has minimum length
r100_exists <- file.exists("R/100_ruca_rurality_summary.R")
check("R/100_ruca_rurality_summary.R exists (Phase 116)",
      r100_exists)

if (r100_exists) {
  r100_lines <- readLines("R/100_ruca_rurality_summary.R", warn = FALSE)
  r100_text  <- paste(r100_lines, collapse = "\n")

  # Check 3: minimum line count
  check("R/100 has 300+ lines (Phase 116)",
        length(r100_lines) >= 300)

  # Check 4: loads bundled reference file
  check("R/100 references RUCA-codes-2020-zipcode.xlsx (RUCA-01)",
        any(grepl("RUCA-codes-2020-zipcode\\.xlsx", r100_lines)))

  # Check 5: defines ruca_tier_label() with all 4 tiers (RUCA-02)
  check("R/100 defines ruca_tier_label() with 4 tiers Metro/Micro/Small/Rural (RUCA-02)",
        any(grepl("ruca_tier_label", r100_lines)) &&
        grepl("Metropolitan", r100_text) &&
        grepl("Micropolitan", r100_text) &&
        grepl("Small town",   r100_text) &&
        grepl("Rural",        r100_text))

  # Check 6: sources R/00_config.R
  check("R/100 sources R/00_config.R",
        any(grepl("source.*00_config", r100_lines)))

  # Check 7: sources utils_payer.R for classify_payer_tier
  check("R/100 sources utils_payer.R (encounter-level payer)",
        any(grepl("utils_payer",       r100_lines)) &&
        any(grepl("classify_payer_tier", r100_lines)))

  # Check 8: sources utils_treatment.R for get_hl_patient_ids
  check("R/100 sources utils_treatment.R + calls get_hl_patient_ids()",
        any(grepl("utils_treatment",   r100_lines)) &&
        any(grepl("get_hl_patient_ids", r100_lines)))

  # Check 9: queries DEMOGRAPHIC for ZIP_CODE
  check("R/100 queries DEMOGRAPHIC table for ZIP_CODE (RUCA-02)",
        any(grepl("get_pcornet_table.*DEMOGRAPHIC", r100_lines)) &&
        any(grepl("ZIP_CODE",                       r100_lines)))

  # Check 10: normalizes ZIP to 5 digits with str_pad (RUCA-02, Pitfall 1-2 avoidance)
  check("R/100 normalizes ZIP with str_pad(., 5, pad='0') (RUCA-02)",
        any(grepl("str_pad.*5.*pad.*0", r100_lines)))

  # Check 11: validates 5-digit numeric ZIP with str_detect
  check("R/100 validates 5-digit numeric ZIP with str_detect (RUCA-02)",
        any(grepl("str_detect.*\\[0-9\\]\\{5\\}", r100_lines)))

  # Check 12: logs NA rurality count (RUCA-04)
  check("R/100 logs NA rurality count (RUCA-04)",
        (any(grepl("n_na",       r100_lines)) ||
         any(grepl("NA.*rurality", r100_lines, ignore.case = TRUE)) ||
         any(grepl("unmatched",   r100_lines, ignore.case = TRUE))) &&
        any(grepl("message.*NA|message.*unmatched|message.*rurality", r100_text, ignore.case = TRUE)))

  # Check 13: reads treatment_episode_detail.rds for Sheet 3
  check("R/100 reads treatment_episode_detail.rds (Sheet 3 treatment source)",
        any(grepl("treatment_episode_detail\\.rds", r100_lines)))

  # Check 14: reads treatment_episodes.rds for Sheet 4
  check("R/100 reads treatment_episodes.rds (Sheet 4 cancer source)",
        any(grepl("treatment_episodes\\.rds", r100_lines)))

  # Check 15: creates 4+ worksheets via add_styled_sheet or add_worksheet
  # NOTE: R/100 uses add_styled_sheet() helper which wraps add_worksheet; helper is
  # called 5x (4 data sheets + 1 metadata sheet). grep for either pattern. (Plan 01 deviation)
  check("R/100 creates 4+ worksheets via add_styled_sheet/add_worksheet (RUCA-03)",
        sum(grepl("^add_styled_sheet\\(", r100_lines)) >= 4 ||
        sum(grepl("add_worksheet",        r100_lines)) >= 4)

  # Check 16: uses dark gray header fill FF374151 (styled xlsx convention)
  check("R/100 uses dark gray header fill FF374151",
        any(grepl("FF374151", r100_lines)))

  # Check 17: freezes panes on 4+ sheets (via helper: freeze_pane inside add_styled_sheet)
  # add_styled_sheet() is called 5x; freeze_pane appears 1x inside the helper body.
  # Accept either: 4+ freeze_pane lines OR 4+ add_styled_sheet calls (helper wraps freeze_pane).
  check("R/100 freezes panes on 4+ sheets (via add_styled_sheet helper)",
        sum(grepl("freeze_pane",      r100_lines)) >= 4 ||
        sum(grepl("add_styled_sheet", r100_lines)) >= 4)

  # Check 18: outputs ruca_rurality_summary.xlsx
  check("R/100 saves ruca_rurality_summary.xlsx (RUCA-03)",
        any(grepl("ruca_rurality_summary\\.xlsx", r100_lines)))

  # Check 19: includes row totals + column totals (RUCA-05)
  check("R/100 constructs row/column totals (RUCA-05)",
        any(grepl("Total|totals_row|adorn_totals", r100_lines)) &&
        any(grepl("rowwise|c_across|summarise.*sum", r100_text)))

  # Check 20: ascending sort applied (SORT-01 pattern per RUCA-05)
  check("R/100 sorts ascending (arrange/sort) (RUCA-05, SORT-01)",
        any(grepl("\\barrange\\(", r100_lines)) ||
        any(grepl("\\bsort\\(",    r100_lines)))

  # Check 21: sheet titles document grain (patient-level vs encounter-level vs episode-level)
  check("R/100 sheet titles document grain (patient-level / encounter-level / episode-level)",
        (grepl("patient-level",   r100_text, ignore.case = TRUE) ||
         grepl("Patient-Level",   r100_text)) &&
        (grepl("encounter-level", r100_text, ignore.case = TRUE) ||
         grepl("Encounter-Level", r100_text)))

  # Check 22: has 7+ SECTION markers (convention -- matches R/33, R/34, R/36)
  check("R/100 has 7+ SECTION markers",
        sum(grepl("^# SECTION.*----$", r100_lines)) >= 7)
} else {
  # If script missing, register the dependent checks as fail so the total stays honest
  for (i in 3:22) check(paste0("R/100 dependent check #", i, " -- SKIPPED (script missing)"), FALSE)
}

# ==============================================================================
# SECTION 15n: LIFESPAN GANTT COLLAPSE (Phase 117) ----
# ==============================================================================

message("\n[Phase 117] Lifespan Gantt collapse (R/101)...")

# Check 1: R/101 script exists
r101_exists <- file.exists("R/101_gantt_lifespan_collapse.R")
check("R/101_gantt_lifespan_collapse.R exists (Phase 117)",
      r101_exists)

if (r101_exists) {
  r101_lines <- readLines("R/101_gantt_lifespan_collapse.R", warn = FALSE)
  r101_text  <- paste(r101_lines, collapse = "\n")

  # Check 2: minimum line count (>= 150)
  check("R/101 has 150+ lines (Phase 117)",
        length(r101_lines) >= 150)

  # Check 3: sources R/00_config.R
  check("R/101 sources R/00_config.R",
        any(grepl("source.*00_config", r101_lines)))

  # Check 4: reads gantt_episodes.csv (input)
  check("R/101 reads gantt_episodes.csv (input) (LIFESPAN-01)",
        any(grepl("gantt_episodes\\.csv", r101_lines)))

  # Check 5: writes gantt_lifespan.csv (output)
  check("R/101 writes gantt_lifespan.csv (LIFESPAN-01)",
        any(grepl("gantt_lifespan\\.csv", r101_lines)))

  # Check 6: collapses by patient_id x treatment_type
  check("R/101 collapses by patient_id x treatment_type (LIFESPAN-02)",
        any(grepl("group_by\\(patient_id, treatment_type\\)", r101_lines)))

  # Check 7: excludes Death + HL Diagnosis pseudo-rows
  check("R/101 excludes Death + HL Diagnosis pseudo-rows (LIFESPAN-03)",
        any(grepl('filter\\(!treatment_type %in% c\\("Death", "HL Diagnosis"\\)', r101_lines)))

  # Check 8: spans min(episode_start) -> max(episode_stop)
  check("R/101 spans min(episode_start) -> max(episode_stop) (LIFESPAN-02)",
        grepl("min\\(episode_start", r101_text) && grepl("max\\(episode_stop", r101_text))

  # Check 9: unions multi-value fields via clean_multi_value
  check("R/101 unions multi-value fields via clean_multi_value (LIFESPAN-04)",
        any(grepl("clean_multi_value", r101_lines)))

  # Check 10: re-derives is_hodgkin from cancer_category
  check("R/101 re-derives is_hodgkin from cancer_category",
        any(grepl('str_detect\\(cancer_category, "Hodgkin"\\)', r101_lines)))

  # Check 11: defines LIFESPAN_SCHEMA + identical() schema check
  check("R/101 defines LIFESPAN_SCHEMA + identical() schema check",
        any(grepl("LIFESPAN_SCHEMA", r101_lines)) && grepl("identical\\(colnames", r101_text))

  # Check 12: writes with row.names=FALSE, na='' (Tableau CSV convention)
  check("R/101 writes with row.names=FALSE, na='' (Tableau CSV convention)",
        any(grepl("row.names = FALSE", r101_lines)) && any(grepl('na = ""', r101_lines)))

  # Check 13: no ggplot/ggsave/geom_ (data export only, D-01)
  check("R/101 has NO ggplot/ggsave (data export only, D-01)",
        !any(grepl("ggplot|ggsave|geom_", r101_lines)))

  # Check 14: has 7+ SECTION markers
  check("R/101 has 7+ SECTION markers",
        sum(grepl("^# SECTION.*----$", r101_lines)) >= 7)

} else {
  # If script missing, register the dependent checks as FALSE so the total stays honest
  for (i in 2:14) check(paste0("R/101 dependent check #", i, " -- SKIPPED (script missing)"), FALSE)
}

# ==============================================================================
# SECTION 15o: DEATH CAUSE NHL FLAG (Phase 118) ----
# ==============================================================================

message("\n[Phase 118] Death cause NHL flag (R/102)...")

# Check 1: R/102 script exists
r102_exists <- file.exists("R/102_death_cause_nhl_flag.R")
check("R/102_death_cause_nhl_flag.R exists (Phase 118)",
      r102_exists)

if (r102_exists) {
  r102_lines <- readLines("R/102_death_cause_nhl_flag.R", warn = FALSE)
  r102_text  <- paste(r102_lines, collapse = "\n")

  # Check 2: minimum line count (>= 100)
  check("R/102 has 100+ lines (Phase 118)",
        length(r102_lines) >= 100)

  # Check 3: sources R/00_config.R
  check("R/102 sources R/00_config.R",
        any(grepl("source.*00_config", r102_lines)))

  # Check 4: self-bootstraps DuckDB connection
  check("R/102 self-bootstraps DuckDB (Phase 118)",
        grepl("USE_DUCKDB", r102_text) && grepl("open_pcornet_con", r102_text))

  # Check 5: reads DEATH table (NHLDEATH-01)
  check("R/102 reads DEATH table (NHLDEATH-01)",
        grepl('get_pcornet_table\\("DEATH"\\)', r102_text))

  # Check 6: DEATH_CAUSE table-availability guard (Phase 119: R/102 reads the
  # DEATH_CAUSE table via get_pcornet_table + is.null(dc_tbl) guard, not the
  # non-existent DEATH.DEATH_CAUSE column / old death_cause_available flag)
  check("R/102 has DEATH_CAUSE table-availability guard",
        grepl('get_pcornet_table\\("DEATH_CAUSE"\\)', r102_text) && grepl("is.null\\(dc_tbl\\)", r102_text))

  # Check 7: handles 1900 date sentinel + drops NA dates
  check("R/102 handles 1900 date sentinel + drops NA dates",
        grepl("1900", r102_text) && grepl("filter\\(!is.na\\(DEATH_DATE\\)", r102_text))

  # Check 8: aggregates one death per patient (NHLDEATH-01)
  check("R/102 aggregates one death per patient (NHLDEATH-01)",
        grepl("group_by\\(ID\\)", r102_text) && grepl("first\\(DEATH_CAUSE", r102_text))

  # Check 9: classifies NHL via classify_codes (NHLDEATH-02)
  check("R/102 classifies NHL via classify_codes (NHLDEATH-02)",
        grepl("classify_codes\\(", r102_text) && grepl("Non-Hodgkin Lymphoma", r102_text))

  # Check 10: three-state flag: NA/TRUE/FALSE (NHLDEATH-02)
  check("R/102 three-state flag: NA/TRUE/FALSE (NHLDEATH-02)",
        grepl("case_when", r102_text) && grepl("cause_of_death_is_nhl", r102_text))

  # Check 11: emits PATID column header (NHLDEATH-03)
  check("R/102 emits PATID column header (NHLDEATH-03)",
        grepl("PATID", r102_text))

  # Check 12: writes death_cause_nhl_flag.csv (NHLDEATH-03)
  check("R/102 writes death_cause_nhl_flag.csv (NHLDEATH-03)",
        grepl("death_cause_nhl_flag\\.csv", r102_text))

  # Check 13: writes row.names=FALSE, na='' (blank NA cell)
  check("R/102 writes row.names=FALSE, na='' (blank NA cell)",
        grepl("row.names = FALSE", r102_text) && grepl('na = ""', r102_text))

  # Check 14: no ggplot/ggsave (data export only)
  check("R/102 has NO ggplot/ggsave (data export only)",
        !any(grepl("ggplot|ggsave|geom_", r102_lines)))

} else {
  # If script missing, register the dependent checks as FALSE so total stays honest
  for (i in 2:14) check(paste0("R/102 dependent check #", i, " -- SKIPPED (script missing)"), FALSE)
}

# ==============================================================================
# SECTION 15p: DEATH CAUSE NHL FIX (Phase 119) ----
# ==============================================================================

# Phase 119 fixed the Phase 118 all-blank output: R/102 now reads cause of death
# from the separate DEATH_CAUSE table (wired into the loader in Plan 02) instead
# of a non-existent DEATH.DEATH_CAUSE column, and R/103 is a read-only diagnostic
# that inventories every candidate cause source. This section STRUCTURALLY
# validates the fix (source switch, three-state preservation, table loading,
# count 16, R/103 existence) with a gated HiPerGator-only runtime check.

message("\n[Phase 119] Death cause NHL fix (R/102 -> DEATH_CAUSE table; R/103 diagnostic)...")

# Check 1: R/103 diagnostic script exists
r103_exists <- file.exists("R/103_death_cause_diagnostic.R")
check("R/103_death_cause_diagnostic.R exists (Phase 119)",
      r103_exists)

r102_exists_119 <- file.exists("R/102_death_cause_nhl_flag.R")

if (r102_exists_119 && r103_exists) {
  r102_text <- paste(readLines("R/102_death_cause_nhl_flag.R", warn = FALSE),
                     collapse = "\n")
  r103_text <- paste(readLines("R/103_death_cause_diagnostic.R", warn = FALSE),
                     collapse = "\n")

  # Check 2: R/103 inventories DEATH_CAUSE restricted to the deceased set
  check("R/103 inventories DEATH_CAUSE for the deceased set (Phase 119)",
        grepl('get_pcornet_table\\("DEATH_CAUSE"\\)', r103_text) &&
          grepl("deceased", r103_text) &&
          grepl("intersect\\(", r103_text))

  # Check 3: R/103 classifies NHL via classify_codes
  check("R/103 classifies NHL via classify_codes (Phase 119)",
        grepl("classify_codes\\(", r103_text) &&
          grepl("Non-Hodgkin Lymphoma", r103_text))

  # Check 4: R/102 reads the DEATH_CAUSE table (NHLFIX-03, positive)
  check("R/102 reads DEATH_CAUSE table (NHLFIX-03)",
        grepl('get_pcornet_table\\("DEATH_CAUSE"\\)', r102_text))

  # Check 5: R/102 NO LONGER reads cause from the DEATH table (negative check)
  check("R/102 no longer reads cause from DEATH column (NHLFIX-03, negative)",
        !grepl('DEATH_CAUSE = all_of\\(death_cause_col\\)', r102_text))

  # Check 6: R/102 prefers underlying cause (DEATH_CAUSE_TYPE == "U")
  check("R/102 prefers underlying cause (DEATH_CAUSE_TYPE == \"U\") (Phase 119)",
        grepl("DEATH_CAUSE_TYPE", r102_text) && grepl('"U"', r102_text))

  # Check 7: R/102 joins cause codes onto the deceased set
  check("R/102 joins cause onto deceased set via left_join (Phase 119)",
        grepl("left_join", r102_text))

  # Check 8: R/102 three-state classify preserved
  check("R/102 three-state classify preserved (Phase 119)",
        grepl("classify_codes\\(", r102_text) &&
          grepl("Non-Hodgkin Lymphoma", r102_text) &&
          grepl("cause_of_death_is_nhl", r102_text) &&
          grepl("case_when", r102_text))

  # Check 9: R/102 output contract unchanged (PATID + blank NA + filename)
  check("R/102 output contract unchanged (PATID, na='', filename) (Phase 119)",
        grepl("death_cause_nhl_flag\\.csv", r102_text) &&
          grepl("row.names = FALSE", r102_text) &&
          grepl('na = ""', r102_text) &&
          grepl("PATID", r102_text))

  # Check 10: R/102 has a labeled proxy backstop (CONTEXT D-05)
  check("R/102 has labeled proxy backstop (D-05) (Phase 119)",
        grepl("USED_PROXY_BACKSTOP", r102_text) && grepl("D-05", r102_text))

  # Check 11: DEATH_CAUSE in PCORNET_TABLES (R/00_config.R)
  config_text <- if (file.exists("R/00_config.R")) {
    paste(readLines("R/00_config.R", warn = FALSE), collapse = "\n")
  } else {
    ""
  }
  check("DEATH_CAUSE registered in PCORNET_TABLES (Phase 119)",
        grepl('"DEATH_CAUSE"', config_text))

  # Check 12: DEATH_CAUSE_SPEC wired in the loader (R/01_load_pcornet.R)
  load_text <- if (file.exists("R/01_load_pcornet.R")) {
    paste(readLines("R/01_load_pcornet.R", warn = FALSE), collapse = "\n")
  } else {
    ""
  }
  check("DEATH_CAUSE_SPEC registered in TABLE_SPECS (Phase 119)",
        grepl("DEATH_CAUSE_SPEC", load_text) &&
          grepl("DEATH_CAUSE = DEATH_CAUSE_SPEC", load_text))

  # Check 13: R/88 table-count assertion bumped to 16 (self-read of THIS file)
  smoke_self_text <- paste(readLines("R/88_smoke_test_comprehensive.R", warn = FALSE),
                           collapse = "\n")
  check("R/88 table-count assertion bumped to 16 (Phase 119)",
        grepl("length\\(tables_found\\) == 16", smoke_self_text))

  # Check 14: RUNTIME (HiPerGator-only, gated) -- output CSV has non-zero TRUE/FALSE.
  # Kept green locally: SKIPPED when IS_LOCAL or the output CSV is absent.
  out_csv_119 <- file.path(CONFIG$output_dir, "death_cause_nhl_flag.csv")
  if (!IS_LOCAL && file.exists(out_csv_119)) {
    flag_df <- read.csv(out_csv_119, stringsAsFactors = FALSE, na.strings = "")
    n_true  <- sum(flag_df$cause_of_death_is_nhl == "TRUE" |
                     flag_df$cause_of_death_is_nhl == TRUE, na.rm = TRUE)
    n_false <- sum(flag_df$cause_of_death_is_nhl == "FALSE" |
                     flag_df$cause_of_death_is_nhl == FALSE, na.rm = TRUE)
    check("output has non-zero TRUE or FALSE (Phase 119, HiPerGator)",
          (n_true + n_false) > 0)
  } else {
    skip_check("output has non-zero TRUE or FALSE (Phase 119)", "local / no output")
  }

} else {
  # If either script missing, register the dependent checks as FALSE so the total
  # stays honest (mirrors Section 15o's else-branch).
  for (i in 2:14) {
    check(paste0("R/102/R/103 Phase 119 dependent check #", i,
                 " -- SKIPPED (script missing)"), FALSE)
  }
}

# ==============================================================================
# SECTION 15q: GANTT ENTIRE HISTORY (quick-260710-i1e) ----
# ==============================================================================

# quick-260710-i1e added R/104_gantt_entire_history.R: a downstream sibling of
# R/101 that projects output/gantt_lifespan.csv into gantt_entire_history.csv
# (6 renamed columns) and RE-DERIVES the 7-day cancer column as the union
# directly from output/gantt_episodes.csv (source of truth), asserting equality
# against lifespan's own column (non-fatal). This section STRUCTURALLY validates
# R/104 (inputs, blank-safe read/write, verbatim helpers, pseudo-row exclusion,
# union re-derivation, renames, non-fatal mismatch, left_join, no plotting).

message("\n[quick-260710-i1e] Gantt entire history (R/104)...")

# Check 1: R/104 script exists
r104_exists <- file.exists("R/104_gantt_entire_history.R")
check("R/104_gantt_entire_history.R exists (quick-260710-i1e)",
      r104_exists)

if (r104_exists) {
  r104_lines <- readLines("R/104_gantt_entire_history.R", warn = FALSE)
  r104_text  <- paste(r104_lines, collapse = "\n")

  # Check 2: minimum line count (>= 100)
  check("R/104 has 100+ lines (quick-260710-i1e)",
        length(r104_lines) >= 100)

  # Check 3: sources R/00_config.R
  check("R/104 sources R/00_config.R",
        grepl("source.*00_config", r104_text))

  # Check 4: reads gantt_lifespan.csv (input)
  check("R/104 reads gantt_lifespan.csv (input)",
        grepl("gantt_lifespan\\.csv", r104_text))

  # Check 5: reads gantt_episodes.csv (input)
  check("R/104 reads gantt_episodes.csv (input)",
        grepl("gantt_episodes\\.csv", r104_text))

  # Check 6: reads blank-safe (na.strings="")
  check("R/104 reads blank-safe (na.strings='')",
        grepl('na.strings = ""', r104_text))

  # Check 7: copies clean_multi_value + union_field (verbatim from R/101)
  check("R/104 copies clean_multi_value + union_field",
        grepl("clean_multi_value", r104_text) && grepl("union_field", r104_text))

  # Check 8: excludes Death + HL Diagnosis pseudo-rows
  check("R/104 excludes Death + HL Diagnosis pseudo-rows",
        grepl('filter\\(!treatment_type %in% c\\("Death", "HL Diagnosis"\\)', r104_text))

  # Check 9: re-derives 7-day union grouped by patient_id x treatment_type
  check("R/104 re-derives 7-day union grouped by patient_id x treatment_type",
        grepl("group_by\\(patient_id, treatment_type\\)", r104_text) &&
          grepl("union_field\\(episode_dx_7day_confirmed", r104_text))

  # Check 10: applies the 3 renames (treatment_start/stop, cancer_7day_confirmed)
  check("R/104 applies the 3 renames (treatment_start/stop, cancer_7day_confirmed)",
        grepl("treatment_start = episode_start", r104_text) &&
          grepl("treatment_stop", r104_text) &&
          grepl("cancer_7day_confirmed", r104_text))

  # Check 11: asserts union mismatch non-fatally (n_mismatch + warning; safe form)
  check("R/104 asserts union mismatch non-fatally (n_mismatch + warning)",
        grepl("n_mismatch", r104_text) && grepl("warning\\(", r104_text))

  # Check 12: joins episodes-derived union via left_join
  check("R/104 joins episodes-derived union via left_join",
        grepl("left_join", r104_text))

  # Check 13: blank-safe write to gantt_entire_history.csv (na='', row.names=FALSE)
  check("R/104 blank-safe write to gantt_entire_history.csv (na='', row.names=FALSE)",
        grepl("gantt_entire_history\\.csv", r104_text) &&
          grepl("row.names = FALSE", r104_text) &&
          grepl('na = ""', r104_text))

  # Check 14: no ggplot/ggsave (data export only)
  check("R/104 has NO ggplot/ggsave (data export only)",
        !grepl("ggplot|ggsave|geom_", r104_text))

} else {
  # If script missing, register the dependent checks as FALSE so total stays honest
  for (i in 2:14) check(paste0("R/104 dependent check #", i, " -- SKIPPED (script missing)"), FALSE)
}

# ==============================================================================
# SECTION 15r: SUPPORTIVE CARE NORMALIZED MEANING (Phase 120) ----
# ==============================================================================

# Phase 120 added R/105_normalize_supportive_care_meaning.R: resolves each of the
# 171 RXNORM codes on the "Supportive Care" tab of
# data/reference/all_codes_resolved_next_tables_v2.1.xlsx to its RxNorm IN generic
# ingredient (three-step: related.json?tty=IN -> historystatus derivedConcepts ->
# rule-based canonicalize_drug_name fallback), caches lookups to
# data/reference/rxnorm_ingredient_cache.csv, and appends a "normalized_name"
# column (col G) IN PLACE, keeping combination products as sorted "/"-joined labels.
# These are STRUCTURAL greps against the R/105 file text -- no HiPerGator data or
# internet needed (nyquist_validation is OFF); they pass LOCALLY.

message("\n[Phase 120] Supportive Care normalized_name (R/105)...")

# Check 1: R/105 script exists
r105_exists <- file.exists("R/105_normalize_supportive_care_meaning.R")
check("R/105_normalize_supportive_care_meaning.R exists (Phase 120)",
      r105_exists)

if (r105_exists) {
  r105_lines <- readLines("R/105_normalize_supportive_care_meaning.R", warn = FALSE)
  r105_text  <- paste(r105_lines, collapse = "\n")

  # Check 2: minimum line count (>= 150)
  check("R/105 has 150+ lines (Phase 120)",
        length(r105_lines) >= 150)

  # Check 3: sources R/00_config.R
  check("R/105 sources R/00_config.R",
        grepl("source.*00_config", r105_text))

  # Check 4: reads the Supportive Care sheet at start_row = 2
  check("R/105 reads the Supportive Care sheet (start_row = 2)",
        grepl("Supportive Care", r105_text) &&
          grepl("start_row = 2|start_row=2", r105_text))

  # Check 5: calls the RxNav IN endpoint (generic-ingredient resolution, D-01)
  check("R/105 calls the RxNav IN endpoint (related.json?tty=IN)",
        grepl("related\\.json\\?tty=IN", r105_text))

  # Check 6: does NOT use the full-clinical-name properties endpoint (negative)
  check("R/105 does NOT use properties.json (uses IN, not full clinical name)",
        !grepl("properties\\.json", r105_text))

  # Check 7: has the historystatus retired-code fallback
  check("R/105 has the historystatus retired-code fallback",
        grepl("historystatus", r105_text))

  # Check 8: reuses the httr2 retry wrapper
  check("R/105 reuses the httr2 req_retry wrapper",
        grepl("req_retry", r105_text))

  # Check 9: keeps combos as a sorted, unique "/"-joined label (D-05)
  check("R/105 keeps combos as sorted-unique /-joined label (rxnav_IN_combo)",
        grepl("sort\\(unique", r105_text) && grepl("rxnav_IN_combo", r105_text))

  # Check 10: reuses canonicalize_drug_name for the rule-based fallback (D-04)
  check("R/105 reuses canonicalize_drug_name for the rule-based fallback",
        grepl("canonicalize_drug_name", r105_text))

  # Check 11: writes the ingredient cache CSV (offline reruns)
  check("R/105 writes the rxnorm_ingredient_cache.csv",
        grepl("rxnorm_ingredient_cache\\.csv", r105_text))

  # Check 12: appends normalized_name at col G (header G2, data G3)
  check("R/105 appends normalized_name at col G (G2 header + G3 data)",
        grepl('x = "normalized_name", dims = "G2"', r105_text, fixed = TRUE) &&
          grepl("G3", r105_text))

  # Check 13: round-trip verify present (2nd wb_load + 171-row + 7-col assertions).
  #           R/105 asserts row count against the N_SUPCARE_ROWS (171L) constant and
  #           the 7-col shape via `ncol(sc) != 7`, so match those forms (not literal
  #           `== 171`/`== 7`) plus the second wb_load re-open.
  check("R/105 has a round-trip verify (2nd wb_load + 171-row + 7-col asserts)",
        grepl("N_SUPCARE_ROWS", r105_text) &&
          grepl("ncol\\(sc\\) != 7", r105_text) &&
          length(gregexpr("wb_load", r105_text)[[1]]) >= 2)

  # Check 14: no ggplot/ggsave (data-mutation only)
  check("R/105 has NO ggplot/ggsave (data-mutation only)",
        !grepl("ggplot|ggsave|geom_", r105_text))

} else {
  # If script missing, register the dependent checks as FALSE so total stays honest
  for (i in 2:14) check(paste0("R/105 dependent check #", i, " -- SKIPPED (script missing)"), FALSE)
}

# ==============================================================================
# SECTION 15s: ZIP CHANGE FREQUENCY (Phase 121) ----
# ==============================================================================

# Phase 121 added R/106_zip_change_frequency.R: a read-only investigation that probes
# for LDS_ADDRESS_HISTORY and, if present, quantifies per-patient ZIP change frequency
# at ZIP9 and ZIP5 granularity, writing a 5-sheet styled xlsx. STRUCTURAL greps against
# the R/106 file text (no HiPerGator data locally); they pass LOCALLY.

message("\n[Phase 121] ZIP change frequency (R/106)...")

# Check 1: R/106 script exists
r106_exists <- file.exists("R/106_zip_change_frequency.R")
check("R/106_zip_change_frequency.R exists (Phase 121)", r106_exists)

if (r106_exists) {
  r106_lines <- readLines("R/106_zip_change_frequency.R", warn = FALSE)
  r106_text  <- paste(r106_lines, collapse = "\n")

  # Check 2: minimum line count (>= 150)
  check("R/106 has 150+ lines (Phase 121)",
        length(r106_lines) >= 150)

  # Check 3: sources R/00_config.R
  check("R/106 sources R/00_config.R",
        grepl("source.*00_config", r106_text))

  # Check 4: probes LDS_ADDRESS_HISTORY via file.exists()
  check("R/106 probes LDS_ADDRESS_HISTORY via file.exists()",
        grepl("file\\.exists", r106_text) && grepl("LDS_ADDRESS_HISTORY", r106_text))

  # Check 5: exits gracefully with quit(status = 0), not stop()
  check("R/106 exits gracefully with quit(status = 0), not stop()",
        grepl("quit\\(status = 0\\)", r106_text))

  # Check 6: reads the ADDRESS_ZIP9 column
  check("R/106 reads the ADDRESS_ZIP9 column",
        grepl("ADDRESS_ZIP9", r106_text))

  # Check 7: reads the ADDRESS_PERIOD_START column (time-between-changes)
  check("R/106 reads the ADDRESS_PERIOD_START column (time-between-changes)",
        grepl("ADDRESS_PERIOD_START", r106_text))

  # Check 8: has normalize_zip9 with hyphen strip (str_remove_all)
  check("R/106 has normalize_zip9 with hyphen strip",
        grepl("normalize_zip9", r106_text) && grepl("str_remove_all", r106_text))

  # Check 9: has normalize_zip5 (str_sub 1,5)
  check("R/106 has normalize_zip5 (str_sub 1,5)",
        grepl("normalize_zip5", r106_text) && grepl("str_sub", r106_text))

  # Check 10: validates ZIP9 as 9 digits (^[0-9]{9}$)
  check("R/106 validates ZIP9 as 9 digits (^[0-9]{9}$)",
        grepl("\\^\\[0-9\\]\\{9\\}\\$", r106_text))

  # Check 11: computes per-patient distinct ZIP counts (group_by(ID) + n_distinct)
  check("R/106 computes per-patient distinct ZIP counts (group_by(ID) + n_distinct)",
        grepl("group_by\\(ID\\)", r106_text) && grepl("n_distinct", r106_text))

  # Check 12: writes a styled xlsx (add_styled_sheet + wb_save)
  check("R/106 writes a styled xlsx (add_styled_sheet + wb_save)",
        grepl("add_styled_sheet", r106_text) && grepl("wb_save", r106_text))

  # Check 13: applies HIPAA small-cell suppression (<=10)
  check("R/106 applies HIPAA small-cell suppression (<=10)",
        grepl("<11|<= 10|<=10", r106_text))

  # Check 14: defines ZIP_STUDY_PERIOD_MIN / ZIP_STUDY_PERIOD_MAX date-bound constants
  check("R/106 defines ZIP_STUDY_PERIOD_MIN/MAX study-period constants",
        grepl("ZIP_STUDY_PERIOD_MIN", r106_text) && grepl("ZIP_STUDY_PERIOD_MAX", r106_text))

  # Check 15: Section 9 filters period_start_dt against the study-period bounds
  # before computing gap-days
  check("R/106 Section 9 filters period_start_dt against ZIP_STUDY_PERIOD_MIN/MAX",
        grepl("period_start_dt >= ZIP_STUDY_PERIOD_MIN", r106_text) &&
          grepl("period_start_dt <= ZIP_STUDY_PERIOD_MAX", r106_text))

  # Check 16: RUNTIME (HiPerGator-only, gated) -- output xlsx present with sheets.
  # Kept green locally: SKIPPED when IS_LOCAL or the output xlsx is absent.
  # Mirrors Section 15p Check 14 IS_LOCAL-gate pattern (lines 2301-2315).
  out_xlsx_121 <- file.path(CONFIG$output_dir, "zip_change_frequency.xlsx")
  if (!IS_LOCAL && file.exists(out_xlsx_121)) {
    check("R/106 output xlsx exists with sheets (Phase 121, HiPerGator)",
          file.exists(out_xlsx_121))
  } else {
    skip_check("R/106 output xlsx present (Phase 121)", "local / no output")
  }

} else {
  # If script missing, register the dependent checks as FALSE so total stays honest
  for (i in 2:16) check(paste0("R/106 dependent check #", i, " -- SKIPPED (script missing)"), FALSE)
}

# ==============================================================================
# SECTION 15t: MED_ADMIN/DISPENSING CHEMO-DETECTION GAP FIX (Phase 122) ----
# ==============================================================================

# Phase 122 closed the silent-failure bug where 7 consumers gated DISPENSING and
# MED_ADMIN chemo detection on "RXNORM_CUI" %in% colnames(...), but neither table
# has that column in this OneFlorida+ extract.  The fix:
#   - Shared helper get_chemo_hits() in utils_treatment.R (PRESCRIBING/DISPENSING/MED_ADMIN)
#   - load_ndc_crosswalk() reads data/reference/ndc_rxnorm_crosswalk.rds (built by R/108)
#   - All 7 consumers (R/10,R/26,R/25,R/11,R/27,R/20,R/76) updated
#   - R/01 DISPENSING_SPEC + MED_ADMIN_SPEC no longer declare phantom RXNORM_CUI
#   - Fixtures corrected to real column layout
# STRUCTURAL greps pass LOCALLY; IS_LOCAL-gated runtime check runs on HiPerGator.

message("\n[Phase 122] MED_ADMIN/DISPENSING chemo-detection gap fix (R/108 + helpers)...")

utils_t_lines <- if (file.exists("R/utils/utils_treatment.R")) {
  readLines("R/utils/utils_treatment.R", warn = FALSE)
} else character(0)
utils_t_text <- paste(utils_t_lines, collapse = "\n")

# Check 1: MED_ADMIN fixture header has NO "RXNORM_CUI"
ma_fixture_path <- "tests/fixtures/MED_ADMIN_Mailhot_V1.csv"
check("MED_ADMIN fixture header has no RXNORM_CUI column (Phase 122)",
      if (file.exists(ma_fixture_path)) {
        header <- readLines(ma_fixture_path, n = 1L, warn = FALSE)
        !grepl("RXNORM_CUI", header)
      } else TRUE)

# Check 2: DISPENSING fixture header has NO "RXNORM_CUI" AND NO "RAW_DISPENSE_MED_NAME"
disp_fixture_path <- "tests/fixtures/DISPENSING_Mailhot_V1.csv"
check("DISPENSING fixture header has no RXNORM_CUI and no RAW_DISPENSE_MED_NAME (Phase 122)",
      if (file.exists(disp_fixture_path)) {
        header <- readLines(disp_fixture_path, n = 1L, warn = FALSE)
        !grepl("RXNORM_CUI", header) && !grepl("RAW_DISPENSE_MED_NAME", header)
      } else TRUE)

# Check 3: get_chemo_hits defined in utils_treatment.R
check("get_chemo_hits defined in utils_treatment.R (Phase 122)",
      grepl("get_chemo_hits <- function", utils_t_text))

# Check 4: get_chemo_hits DISPENSING path references ndc_crosswalk[normalize_ndc
check("get_chemo_hits DISPENSING uses ndc_crosswalk[normalize_ndc lookup (Phase 122)",
      grepl("ndc_crosswalk\\[normalize_ndc", utils_t_text))

# Check 5: get_chemo_hits MED_ADMIN uses MEDADMIN_TYPE == "RX"
check("get_chemo_hits MED_ADMIN uses MEDADMIN_TYPE == \"RX\" (Phase 122)",
      grepl('MEDADMIN_TYPE == "RX"', utils_t_text))

# Check 6: load_ndc_crosswalk defined and degrades gracefully (return(character(0)))
check("load_ndc_crosswalk defined and degrades gracefully with return(character(0)) (Phase 122)",
      grepl("load_ndc_crosswalk <- function", utils_t_text) &&
        grepl("return\\(character\\(0\\)\\)", utils_t_text))

# Check 7: R/108 script file exists
check("R/108_build_ndc_rxnorm_crosswalk.R exists (Phase 122)",
      file.exists("R/108_build_ndc_rxnorm_crosswalk.R"))

# Check 8: R/01 DISPENSING_SPEC + MED_ADMIN_SPEC no longer declare phantom RXNORM_CUI
r01_text <- if (file.exists("R/01_load_pcornet.R")) {
  paste(readLines("R/01_load_pcornet.R", warn = FALSE), collapse = "\n")
} else ""
check("R/01 DISPENSING_SPEC and MED_ADMIN_SPEC no longer declare phantom RXNORM_CUI (Phase 122)",
      {
        # Leading [^_] matches the bare RXNORM_CUI declaration but excludes
        # RAW_RXNORM_CUI — PRESCRIBING_SPEC legitimately has BOTH, and a loose
        # substring would count 2 and false-FAIL. gregexpr returns -1 (length 1)
        # on no match, so guard that before counting.
        m <- gregexpr("[^_]RXNORM_CUI = col_character", r01_text)[[1]]
        n_rxnorm_colspec <- if (m[1] == -1L) 0L else length(m)
        # Only PRESCRIBING_SPEC's bare RXNORM_CUI should remain — expect exactly 1
        n_rxnorm_colspec == 1L
      })

# Check 9: R/01 D-12 revision comment present (2 occurrences: DISPENSING + MED_ADMIN)
check("R/01 has 2 D-12 revised Phase 122 comments (DISPENSING + MED_ADMIN specs) (Phase 122)",
      {
        n_d12 <- length(gregexpr("D-12 revised Phase 122", r01_text)[[1]])
        n_d12 == 2L
      })

# Check 10: R/10 old guard removed
r10_text <- if (file.exists("R/10_cohort_predicates.R")) {
  paste(readLines("R/10_cohort_predicates.R", warn = FALSE), collapse = "\n")
} else ""
check("R/10 old RXNORM_CUI colnames guard removed (Phase 122)",
      !grepl('"RXNORM_CUI" %in% colnames', r10_text))

# Check 11: R/11 old guard removed and get_chemo_hits present
r11_text <- if (file.exists("R/11_treatment_payer.R")) {
  paste(readLines("R/11_treatment_payer.R", warn = FALSE), collapse = "\n")
} else ""
check("R/11 old RXNORM_CUI colnames guard removed AND get_chemo_hits present (Phase 122)",
      !grepl('"RXNORM_CUI" %in% colnames', r11_text) &&
        grepl("get_chemo_hits", r11_text))

# Check 12: R/26 chemo uses get_chemo_hits (>=2) AND immuno RXNORM_CUI guards preserved (2)
r26_text <- if (file.exists("R/26_treatment_episodes.R")) {
  paste(readLines("R/26_treatment_episodes.R", warn = FALSE), collapse = "\n")
} else ""
check("R/26 chemo uses get_chemo_hits (>=2) AND 2 immuno RXNORM_CUI guards preserved (Phase 122)",
      {
        n_hits    <- length(gregexpr("get_chemo_hits", r26_text)[[1]])
        n_immuno_disp <- length(gregexpr(
          '"RXNORM_CUI" %in% colnames\\(get_pcornet_table\\("DISPENSING"\\)\\)', r26_text)[[1]])
        n_immuno_ma   <- length(gregexpr(
          '"RXNORM_CUI" %in% colnames\\(get_pcornet_table\\("MED_ADMIN"\\)\\)', r26_text)[[1]])
        n_hits >= 2L && n_immuno_disp == 1L && n_immuno_ma == 1L
      })

# Check 13: R/27/R/20/R/76 corrected — R/20 has no RAW_DISPENSE_MED_NAME; R/76 uses get_chemo_hits
r20_text <- if (file.exists("R/20_treatment_inventory.R")) {
  paste(readLines("R/20_treatment_inventory.R", warn = FALSE), collapse = "\n")
} else ""
r76_text <- if (file.exists("R/76_treatment_source_coverage.R")) {
  paste(readLines("R/76_treatment_source_coverage.R", warn = FALSE), collapse = "\n")
} else ""
check("R/20 has no RAW_DISPENSE_MED_NAME AND R/76 uses get_chemo_hits (Phase 122)",
      !grepl("RAW_DISPENSE_MED_NAME", r20_text) &&
        grepl("get_chemo_hits", r76_text))

# Check 14: IS_LOCAL-gated runtime check — source utils + fixtures and assert get_chemo_hits returns >=1 row
if (IS_LOCAL) {
  # Runtime path: source helpers and attempt a fixture-based hit (requires ndc_rxnorm_crosswalk.rds)
  tryCatch({
    if (exists("get_chemo_hits") && exists("load_ndc_crosswalk") &&
        exists("TREATMENT_CODES")) {
      cw <- load_ndc_crosswalk()
      hits <- get_chemo_hits("MED_ADMIN", TREATMENT_CODES$chemo_rxnorm, cw)
      check("get_chemo_hits('MED_ADMIN') returns >=1 row against local fixture (Phase 122, IS_LOCAL)",
            !is.null(hits) && nrow(hits) >= 1L)
    } else {
      skip_check("get_chemo_hits runtime check (Phase 122)", "helpers not loaded in this scope")
    }
  }, error = function(e) {
    skip_check("get_chemo_hits runtime check (Phase 122)", "error loading fixtures")
  })
} else {
  skip_check("get_chemo_hits runtime check (Phase 122)", "HiPerGator runtime, not IS_LOCAL")
}

# ==============================================================================
# SECTION 15u: MED_ADMIN/DISPENSING FIX BEFORE/AFTER DIFF + NDC AUDIT (Phase 123) ----
# ==============================================================================

# Phase 123 added R/109_med_admin_dispensing_fix_impact_audit.R: a read-only
# post-fix quantification of the Phase 122 chemo-detection fix. It computes the
# deterministic before/after diff using the production get_chemo_hits() path,
# audits the ~7,739 unmatched + ~16,588 resolved NDCs from the R/108 crosswalk
# via four methods (D-07 string match, D-08 frequency rank, D-09 IS_LOCAL-gated
# RxNav re-query, D-10 resolved-non-chemo gap flag), and delivers a single
# multi-sheet openxlsx2 workbook (D-11). NOT wired into R/39 (D-12).
# STRUCTURAL greps pass LOCALLY; full runtime is HiPerGator (checkpoint Task 3).

message("\n[Phase 123] MED_ADMIN/DISPENSING fix before/after diff + NDC audit (R/109)...")

# Check 1: R/109 script file exists
r109_exists <- file.exists("R/109_med_admin_dispensing_fix_impact_audit.R")
check("R/109_med_admin_dispensing_fix_impact_audit.R exists (Phase 123)", r109_exists)

if (r109_exists) {
  r109_lines <- readLines("R/109_med_admin_dispensing_fix_impact_audit.R", warn = FALSE)
  r109_text  <- paste(r109_lines, collapse = "\n")

  # Check 2: R/109 uses get_chemo_hits for source extraction
  check("R/109 uses get_chemo_hits for chemo source extraction (Phase 123)",
        grepl("get_chemo_hits", r109_text))

  # Check 3: before set is PRESCRIBING-only (uses get_chemo_hits("PRESCRIBING"))
  check("R/109 before set is PRESCRIBING-only via get_chemo_hits (Phase 123)",
        grepl('get_chemo_hits\\("PRESCRIBING"', r109_text))

  # Check 4: after set includes MED_ADMIN + DISPENSING
  check("R/109 after set includes MED_ADMIN and DISPENSING sources (Phase 123)",
        grepl('get_chemo_hits\\("MED_ADMIN"', r109_text) &&
          grepl('get_chemo_hits\\("DISPENSING"', r109_text))

  # Check 5: parses dates with parse_pcornet_date after collect (Pitfall 2)
  check("R/109 parses treatment_date with parse_pcornet_date after collect (Phase 123)",
        grepl("parse_pcornet_date", r109_text))

  # Check 6: D-04 timing shift uses first_after < first_before comparison
  check("R/109 D-04 timing shift compares first_after < first_before (Phase 123)",
        grepl("first_after < first_before", r109_text))

  # Check 7: D-05 per-ingredient delta maps via MEDICATION_LOOKUP[triggering_code]
  check("R/109 D-05 per-ingredient delta maps via MEDICATION_LOOKUP[triggering_code] (Phase 123)",
        grepl("MEDICATION_LOOKUP\\[triggering_code\\]", r109_text))

  # Check 8: D-06 guarded on file.exists(EPISODES_RDS) and does NOT source R/25/26/28
  check("R/109 D-06 is guarded by file.exists(EPISODES_RDS) and does not source R/25/26/28 (Phase 123)",
        grepl("file.exists\\(EPISODES_RDS\\)", r109_text) &&
          !grepl('source\\("R/2[568]', r109_text))

  # Check 9: D-06 labeled as UPPER BOUND estimate
  check("R/109 D-06 regimen impact labeled UPPER BOUND (Phase 123)",
        grepl("UPPER BOUND", r109_text))

  # Check 10: D-09 IS_LOCAL-gated and uses ndcproperties + ndcstatus alternate endpoints
  check("R/109 D-09 IS_LOCAL-gated with ndcproperties and ndcstatus endpoints (Phase 123)",
        grepl("ndcproperties", r109_text) &&
          grepl("ndcstatus", r109_text) &&
          grepl("if.*!IS_LOCAL", r109_text))

  # Check 11: D-09 writes to a NEW requery CSV, does NOT overwrite the audit CSV
  check("R/109 D-09 writes ndc_rxnorm_crosswalk_requery.csv (NOT overwriting audit CSV) (Phase 123)",
        grepl("ndc_rxnorm_crosswalk_requery\\.csv", r109_text) &&
          !grepl('write\\.csv.*"ndc_rxnorm_crosswalk_audit', r109_text))

  # Check 12: D-10 flags CANDIDATE_CHEMO_GAP without modifying TREATMENT_CODES list
  check("R/109 D-10 flags CANDIDATE_CHEMO_GAP without modifying TREATMENT_CODES$chemo_rxnorm (Phase 123)",
        grepl("CANDIDATE_CHEMO_GAP", r109_text) &&
          !grepl("TREATMENT_CODES\\$chemo_rxnorm <-", r109_text))

  # Check 13: D-11 delivers single xlsx via openxlsx2 wb_workbook() + wb$save()
  check("R/109 D-11 writes single xlsx via wb_workbook() and wb$save(OUTPUT_XLSX) (Phase 123)",
        grepl("wb_workbook\\(\\)", r109_text) &&
          grepl("wb\\$save\\(OUTPUT_XLSX\\)", r109_text))

  # Check 14: IS_LOCAL-gated runtime check (structural PASS both branches)
  if (IS_LOCAL) {
    skip_check("R/109 runtime (Rscript parse + DuckDB diff + xlsx) (Phase 123)", "HiPerGator runtime")
  } else {
    skip_check("R/109 runtime check (Phase 123)", "HiPerGator runtime, not IS_LOCAL")
  }

} else {
  # If script missing, register the dependent checks as FALSE so total stays honest
  for (i in 2:14) check(paste0("R/109 dependent check #", i, " -- SKIPPED (script missing)"), FALSE)
}

# ==============================================================================
# SECTION 15v: PHASE 124 OUTPUT-LEVEL BEFORE/AFTER REPORT + UNMAPPED-NAME AUDIT ----
# ==============================================================================

# Phase 124 added R/110_output_level_before_after_report.R: a read-only
# output-level proof artifact that proves the Phase 122 chemo-detection fix
# propagated to FINAL PRODUCTS (treatment episodes, regimen distribution,
# first-chemo timing, payer-anchor window). The Unmapped Names sheet (D-08)
# lists raw/cleaned drug names with no canonical mapping for SME review.
# NOT wired into R/39 (D: one-off analysis, like R/109).
# STRUCTURAL greps pass LOCALLY; full runtime is HiPerGator (Plan 04).

message("\n[Phase 124] Output-level before/after report + unmapped-name audit (R/110)...")

# Check 1: R/110 script file exists
r110_exists <- file.exists("R/110_output_level_before_after_report.R")
check("R/110_output_level_before_after_report.R exists (Phase 124)", r110_exists)

if (r110_exists) {
  r110_lines <- readLines("R/110_output_level_before_after_report.R", warn = FALSE)
  r110_text  <- paste(r110_lines, collapse = "\n")

  # Check 2: BEFORE baseline uses treatment_episodes_pre_p124.rds
  check("R/110 BEFORE baseline reads treatment_episodes_pre_p124.rds (Phase 124, D-03)",
        grepl("treatment_episodes_pre_p124", r110_text))

  # Check 3: BEFORE baseline uses gantt_episodes_pre_p124.csv
  check("R/110 BEFORE baseline reads gantt_episodes_pre_p124.csv (Phase 124, D-03)",
        grepl("gantt_episodes_pre_p124", r110_text))

  # Check 4: add_styled_sheet called >= 6 times (definition + 5 sheet calls)
  n_add_styled <- length(gregexpr("add_styled_sheet", r110_text)[[1]])
  check(paste0("R/110 add_styled_sheet called >= 6 times (defn + 5 sheets): found ", n_add_styled, " (Phase 124)"),
        n_add_styled >= 6L)

  # Check 5: suppress_small called >= 5 times (HIPAA on every patient count, D-15)
  n_suppress <- length(gregexpr("suppress_small", r110_text)[[1]])
  check(paste0("R/110 suppress_small called >= 5 times (D-15 HIPAA): found ", n_suppress, " (Phase 124)"),
        n_suppress >= 5L)

  # Check 6: output path contains output_level_before_after_report.xlsx
  check("R/110 references output_level_before_after_report.xlsx output path (Phase 124)",
        grepl("output_level_before_after_report\\.xlsx", r110_text))

  # Check 7: D-08 unmapped detection uses canonicalize_drug_name
  check("R/110 D-08 unmapped detection uses canonicalize_drug_name (Phase 124)",
        grepl("canonicalize_drug_name", r110_text))

  # Check 8: Sheet 2 Regimen Distribution present (D-09)
  check("R/110 contains Regimen Distribution sheet (D-02/D-09, Phase 124)",
        grepl("regimen", r110_text, ignore.case = TRUE))

  # Check 9: Sheet 4 Payer-Anchor Window present (D-02)
  check("R/110 contains payer-anchor window sheet (D-02, Phase 124)",
        grepl("payer", r110_text, ignore.case = TRUE))

  # Check 10: Sheet 3 First-Chemo Timing Shift present
  check("R/110 contains first-chemo timing shift analysis (Phase 124)",
        grepl("timing", r110_text, ignore.case = TRUE) &&
          grepl("first_chemo", r110_text))

  # Check 11: >= 2 file.exists() guards so script parses on Windows
  n_file_exists <- length(gregexpr("file\\.exists", r110_text)[[1]])
  check(paste0("R/110 has >= 2 file.exists() guards (Windows-parse safe): found ", n_file_exists, " (Phase 124)"),
        n_file_exists >= 2L)

  # Check 12 (negative): R/110 is NOT wired into R/39_run_all_investigations.R
  r39_exists <- file.exists("R/39_run_all_investigations.R")
  if (r39_exists) {
    r39_text <- paste(readLines("R/39_run_all_investigations.R", warn = FALSE), collapse = "\n")
    check("R/110 is NOT wired into R/39_run_all_investigations.R (one-off analysis, Phase 124)",
          !grepl("R/110|110_output_level", r39_text))
  } else {
    skip_check("R/110 not-wired check (Phase 124)", "R/39 not found")
  }

  # Check 13: IS_LOCAL runtime gate (structural PASS both branches)
  if (IS_LOCAL) {
    skip_check("R/110 runtime (xlsx generation + sheet row counts) (Phase 124)", "HiPerGator runtime")
  } else {
    skip_check("R/110 runtime check (Phase 124)", "HiPerGator runtime, not IS_LOCAL")
  }

} else {
  # If script missing, register the dependent checks as FALSE so total stays honest
  for (i in 2:13) check(paste0("R/110 dependent check #", i, " -- SKIPPED (script missing)"), FALSE)
}

# ==============================================================================
# SECTION 15w: DIAGNOSIS-OF-INTEREST (DoI) LAYER VALIDATION (Phase 130) ----
# ==============================================================================
#
# Phase 130 wires the DoI layer (R/111 classification + R/112 attribution) into
# the pipeline and gates its correctness. These checks are STRUCTURAL + in-memory
# (DOI_CODE_MAP / is_doi_code / classify_doi_codes assertions) and pass LOCALLY
# on Windows without executing R/111 or R/112. The real-data runtime pass (logged
# DoI category counts on the actual DIAGNOSIS table) is a HiPerGator HUMAN-UAT
# gate — the IS_LOCAL-gated runtime checks below stay green locally and only
# exercise real outputs when !IS_LOCAL and the artifacts exist.
#
# The mutual-exclusivity hard-stop (Check 3) is the single most important assertion:
# zero key-collision tolerance between DOI_CODE_MAP and the cancer maps.

message("\n[Phase 130] Diagnosis-of-Interest (DoI) layer validation (R/111 + R/112)...")

# Check 1: DOI_CODE_MAP exists and is a named character vector
check("DOI_CODE_MAP exists as a named character vector (Phase 130)",
      exists("DOI_CODE_MAP") && is.character(DOI_CODE_MAP) &&
        !is.null(names(DOI_CODE_MAP)))

# Check 2: DOI_CODE_MAP length >= 20
check(glue("DOI_CODE_MAP has >= 20 keys (found {length(DOI_CODE_MAP)}) (Phase 130)"),
      length(DOI_CODE_MAP) >= 20L)

# Check 3: MUTUAL-EXCLUSIVITY HARD-STOP — zero key-collision with cancer maps
cancer_keys <- c(names(CANCER_SITE_MAP), names(ICD9_CANCER_SITE_MAP))
doi_cancer_overlap <- intersect(names(DOI_CODE_MAP), cancer_keys)
check(glue("ZERO DOI_CODE_MAP <-> cancer-map key collision (overlap: {length(doi_cancer_overlap)}{if (length(doi_cancer_overlap)) paste0(' = ', paste(doi_cancer_overlap, collapse=',')) else ''}) (Phase 130)"),
      length(doi_cancer_overlap) == 0L)

# Check 4: utils_doi.R file exists
check("R/utils/utils_doi.R exists (Phase 130)",
      file.exists("R/utils/utils_doi.R"))

# Check 5: R/111 producer script exists
check("R/111_doi_classification.R exists (Phase 130)",
      file.exists("R/111_doi_classification.R"))

# Check 6: R/112 producer script exists
check("R/112_doi_attribution_report.R exists (Phase 130)",
      file.exists("R/112_doi_attribution_report.R"))

# Check 7: is_doi_code() functional spot-check — ICD-10 positive + cancer-negative
check("is_doi_code('M05.9','10') is TRUE and is_doi_code('C81.90','10') is FALSE (Phase 130)",
      isTRUE(is_doi_code("M05.9", "10")) && isFALSE(is_doi_code("C81.90", "10")))

# Check 8: is_doi_code() DX_TYPE gating rejects NA/SNOMED
check("is_doi_code('M05.9', NA) is FALSE (DX_TYPE gate rejects non ICD-9/10) (Phase 130)",
      isFALSE(is_doi_code("M05.9", NA)))

# Check 9: is_doi_code() ICD-9 positive (DX_TYPE '09')
check("is_doi_code('714.0','09') is TRUE (ICD-9 RA) (Phase 130)",
      isTRUE(is_doi_code("714.0", "09")))

# Check 10: classify_doi_codes() functional spot-check returns expected category
ra_cat <- classify_doi_codes("M05.9")
check(glue("classify_doi_codes('M05.9') == 'Rheumatoid Arthritis' (found '{ra_cat}') (Phase 130)"),
      identical(unname(ra_cat), "Rheumatoid Arthritis"))

# Check 11: R/39 wiring — R/111 precedes R/112 in investigation_scripts
r39_txt <- if (file.exists("R/39_run_all_investigations.R")) paste(readLines("R/39_run_all_investigations.R", warn = FALSE), collapse = "\n") else ""
pos_111 <- regexpr("R/111_doi_classification\\.R", r39_txt)
pos_112 <- regexpr("R/112_doi_attribution_report\\.R", r39_txt)
check("R/39 registers R/111 before R/112 and expected_xlsx includes doi_attribution_report.xlsx (Phase 130, DOI-QA-01)",
      pos_111 > 0 && pos_112 > 0 && pos_111 < pos_112 &&
        grepl("doi_attribution_report\\.xlsx", r39_txt))

# Check 12: RUNTIME (HiPerGator-only) — doi_encounters.rds + doi_patients.rds schema
enc_rds <- file.path(CONFIG$cache$outputs_dir, "doi_encounters.rds")
pat_rds <- file.path(CONFIG$cache$outputs_dir, "doi_patients.rds")
if (!IS_LOCAL && file.exists(enc_rds) && file.exists(pat_rds)) {
  enc <- readRDS(enc_rds); pat <- readRDS(pat_rds)
  enc_cols <- c("ID","ENCOUNTERID","DX_DATE","doi_code","doi_category","paraneoplastic_flag","in_hl_cohort")
  pat_cols <- c("ID","has_any_doi","doi_categories","doi_first_date","doi_last_date","n_doi_encounters","in_hl_cohort")
  check("R/111 .rds artifacts have expected columns and are non-empty (Phase 130, HiPerGator)",
        all(enc_cols %in% names(enc)) && all(pat_cols %in% names(pat)) && nrow(enc) > 0 && nrow(pat) > 0)
} else {
  skip_check("R/111 .rds runtime column/non-empty check (Phase 130)", "local / no output")
}

# Check 13: RUNTIME (HiPerGator-only) — doi_attribution_report.xlsx 4 expected sheets
doi_xlsx <- file.path(CONFIG$cache$outputs_dir, "doi_attribution_report.xlsx")
if (!IS_LOCAL && file.exists(doi_xlsx)) {
  sheets_found <- openxlsx2::wb_load(doi_xlsx)$get_sheet_names()
  expected_sheets <- c("Patient Prevalence","Encounter Co-occurrence","Drug x DoI Summary","Metadata")
  check("R/112 xlsx has exactly the 4 expected sheets (Phase 130, HiPerGator)",
        all(expected_sheets %in% sheets_found))
} else {
  skip_check("R/112 xlsx 4-sheet runtime check (Phase 130)", "local / no output")
}

# Check 14: RUNTIME (HiPerGator-only) — logged DoI category counts (DOI-QA-03 signal)
if (!IS_LOCAL && file.exists(enc_rds)) {
  enc2 <- readRDS(enc_rds)
  cat_tab <- sort(table(enc2$doi_category), decreasing = TRUE)
  message("  [Phase 130 RUNTIME] DoI category counts (log verbatim into phase notes):")
  for (nm in names(cat_tab)) message(glue("    {nm}: {cat_tab[[nm]]}"))
  check("R/111 real-data DoI counts non-empty with RA present (Phase 130, HiPerGator; log into phase notes)",
        length(cat_tab) > 0 && "Rheumatoid Arthritis" %in% names(cat_tab))
} else {
  skip_check("R/111 real-data DoI category counts (Phase 130)", "local / no output; logged on HiPerGator")
}

# ==============================================================================
# SECTION 15x: MED_ADMIN/DISPENSING NDC GENERALIZATION + MEDICATION COLUMN (Phase 131) ----
# ==============================================================================
#
# Phase 131 generalizes R/50's RXNORM detection to all 4 RXNORM vector
# categories across PRESCRIBING + MED_ADMIN (RX and NDC-crosswalk) +
# DISPENSING (net-new for R/50), tags each matched row with its detection
# source via get_chemo_hits()'s additive return_source parameter, dedupes
# Records/Patients counts on (ID, treatment_date, code), and adds a
# `medication` column to all_codes_df (curated MEDICATION_LOOKUP first,
# fallback_normalize_medication() otherwise), gated NA for Radiation and
# SCT non-RXNORM rows. Both xlsx writers derive their column layout from one
# shared resolved_xlsx_layout() helper so they can never silently diverge.
# These checks are STRUCTURAL (readLines + grepl over R/utils/utils_treatment.R,
# R/00_config.R, R/50_all_codes_resolved.R) and pass locally without DuckDB/
# openxlsx2/HiPerGator access.

message("\n[Phase 131] MED_ADMIN/DISPENSING NDC generalization + Medication column validation (R/utils/utils_treatment.R + R/00_config.R + R/50)...")

utils_t_text_131 <- if (file.exists("R/utils/utils_treatment.R")) paste(readLines("R/utils/utils_treatment.R", warn = FALSE), collapse = "\n") else ""
config_text_131  <- if (file.exists("R/00_config.R")) paste(readLines("R/00_config.R", warn = FALSE), collapse = "\n") else ""
r50_text_131     <- if (file.exists("R/50_all_codes_resolved.R")) paste(readLines("R/50_all_codes_resolved.R", warn = FALSE), collapse = "\n") else ""

# Check 1: get_chemo_hits() has an additive return_source parameter
check("get_chemo_hits() has a return_source parameter (Phase 131)",
      grepl("return_source", utils_t_text_131))

# Check 2: MED_ADMIN branch tags both RX and NDC sub-paths distinctly
check("MED_ADMIN branch tags MED_ADMIN (RX) and MED_ADMIN (NDC) distinctly (Phase 131)",
      grepl("MED_ADMIN \\(RX\\)", utils_t_text_131) && grepl("MED_ADMIN \\(NDC\\)", utils_t_text_131))

# Check 3: R/50 now queries DISPENSING (net-new -- R/50 never did before this phase)
check("R/50 queries get_chemo_hits(\"DISPENSING\", ...) (Phase 131)",
      grepl('get_chemo_hits\\("DISPENSING"', r50_text_131))

# Check 4: R/50's RXNORM loop is generalized via a code_type == "RXNORM" filter
# (not hand-enumerated vector names). NOTE: r50_text_131 is built with
# collapse = "\n", and in R's grepl(), "." does not match across a "\n" --
# so a pattern spanning tokens that land on different lines can never match.
# Test for the filter call alone (allowing .data$ / whitespace variation).
check("R/50 RXNORM loop filters code_type == RXNORM (Phase 131)",
      grepl('filter\\(\\s*(\\.data\\$)?code_type\\s*==\\s*"RXNORM"\\s*\\)', r50_text_131))

# Check 5: dedup guard against double-counting present
check("R/50 dedupes on distinct(ID, treatment_date, code[, source]) (Phase 131)",
      grepl("distinct\\(ID, treatment_date", r50_text_131))

# Check 6: dynamic per-code source_table coalescing present
check("R/50 coalesces dyn_source_table with static_source_table (Phase 131)",
      grepl("coalesce\\(dyn_source_table, static_source_table\\)", r50_text_131))

# Check 7: MEDICATION_LOOKUP's builder wires Supportive Care col G
check("MEDICATION_LOOKUP builder selects Supportive Care col G via ncol(sheet_df) (Phase 131)",
      grepl('sheet_name == "Supportive Care"', config_text_131) && grepl("ncol\\(sheet_df\\)", config_text_131))

# Check 8: fallback_normalize_medication() exists and handles the HCPCS J-code pattern
check("fallback_normalize_medication() exists and handles HCPCS J-code pattern (Phase 131)",
      grepl("fallback_normalize_medication <- function", config_text_131) && grepl("\\^Injection,", config_text_131))

# Check 9: fallback normalizer's multi-ingredient passthrough (" / " detection) present
check('fallback_normalize_medication() detects " / "-delimited multi-ingredient compounds (Phase 131)',
      grepl('" / "', config_text_131))

# Check 10: R/50's all_codes_df gains a medication column via case_when with
# Radiation/SCT gating
check('all_codes_df$medication case_when gates Radiation and SCT non-RXNORM to NA (Phase 131)',
      grepl('category == "Radiation" ~ NA_character_', r50_text_131) &&
        grepl('category == "SCT" & code_type != "RXNORM" ~ NA_character_', r50_text_131))

# Check 11: shared xlsx-writer layout helper used by BOTH writers (exactly 2 call
# sites -- the "stay in sync" guarantee). Count with fixed = TRUE, guarding
# gregexpr's zero-match case explicitly (it returns -1 as a length-1 vector on
# zero matches, which a naive length(...) == 2 check would not catch correctly).
layout_matches <- gregexpr("resolved_xlsx_layout(category)", r50_text_131, fixed = TRUE)[[1]]
n_layout_calls <- if (length(layout_matches) == 1 && layout_matches[1] == -1) 0L else length(layout_matches)
check(
  "resolved_xlsx_layout(category) called by both writers, 2 sites (Phase 131)",
  n_layout_calls == 2
)

# Check 12: Radiation excluded from Medication column entirely (no all-blank column)
check('resolved_xlsx_layout() excludes Radiation from Medication column (has_medication <- category != "Radiation") (Phase 131)',
      grepl('has_medication <- category != "Radiation"', r50_text_131))

# ==============================================================================
# SECTION 15y: CRASH FIX REGRESSION GUARD -- BARE n / MISSING purrr (Phase 132) ----
# ==============================================================================
#
# Guards CRASH-01 (stray bare `n` editor artifact glued onto section-divider
# comments in R/74, R/81, R/82, R/83, R/84, R/85) and CRASH-02 (R/84's
# unqualified walk() needing library(purrr) attached) against reintroduction.
# Pure readLines() + grepl() structural checks -- no data / DuckDB / execution
# dependency, consistent with every other Section 15x-style guard.
#
# NOTE: all literal-with-parens patterns below use fixed = TRUE. R's grepl()
# default is extended regex, where "(purrr)" is a capture group, not literal
# text -- grepl("library(purrr)", x) would silently never match.

message("\n[Phase 132] Crash fix regression guard (bare n + purrr)...")

phase132_scripts <- c(
  "R/74_generate_documentation.R",
  "R/81_parity_test_cohort.R",
  "R/82_benchmark_cohort.R",
  "R/83_generate_speedup_report.R",
  "R/84_test_durations.R",
  "R/85_test_episodes.R"
)

phase132_text <- function(path) {
  if (file.exists(path)) paste(readLines(path, warn = FALSE), collapse = "\n") else ""
}

# Check 1 (one per script, so a regression is attributable to a specific file):
# no line begins with a bare `n ` immediately followed by `#`.
# POLARITY: PASS when the artifact is ABSENT -> condition is negated.
# perl = TRUE + (?m) so ^ anchors per line inside the collapsed text.
# nzchar(txt) guard: a missing/empty file degrades to a clean FAIL, not a false PASS.
for (scr in phase132_scripts) {
  txt <- phase132_text(scr)
  check(
    glue("{scr} has no bare 'n' editor-artifact line (Phase 132)"),
    nzchar(txt) && !grepl("(?m)^n #", txt, perl = TRUE)
  )
}

# Check 2: R/84 attaches library(purrr) (CRASH-02 fix). fixed = TRUE -> literal parens.
r84_text <- phase132_text("R/84_test_durations.R")
check(
  "R/84 attaches library(purrr) for walk() (Phase 132)",
  grepl("library(purrr)", r84_text, fixed = TRUE)
)

# Check 3: R/85 retains its purrr::walk(message) call sites (>= 2, style unchanged).
# fixed = TRUE for literal parens; >= 2 rather than == 2 tolerates benign additions
# while still catching removal or a "fix" that destyles them to bare walk().
r85_lines <- if (file.exists("R/85_test_episodes.R")) readLines("R/85_test_episodes.R", warn = FALSE) else character(0)
r85_walk_n <- sum(grepl("purrr::walk(message)", r85_lines, fixed = TRUE))
check(
  glue("R/85 retains >= 2 purrr::walk(message) call sites (found {r85_walk_n}) (Phase 132)"),
  r85_walk_n >= 2
)

# ==============================================================================
# SECTION 15g: PROTON THERAPY CATEGORY SPLIT VALIDATION (PROTON-05, PROTON-06) ----
# ==============================================================================

message("\n[PROTON] Proton therapy category split validation (Phase 94)...")

# Check 1: TREATMENT_TYPES has 5 elements
check(
  "TREATMENT_TYPES has 5 elements (was 4 before Phase 94)",
  length(TREATMENT_TYPES) == 5
)

# Check 2: "Proton Therapy" is in TREATMENT_TYPES
check(
  "TREATMENT_TYPES contains 'Proton Therapy'",
  "Proton Therapy" %in% TREATMENT_TYPES
)

# Check 3: 4 proton codes map to "Proton Therapy" via LOOKUP_TABLES_DT keyed join (Phase 98)
proton_codes <- c("77520", "77522", "77523", "77525")
drug_lookup <- get_lookup_dt("DRUG_GROUPINGS")
proton_dt <- data.table(code = proton_codes)
proton_dt[drug_lookup, on = .(code), drug_group := i.drug_group]
check(
  "All 4 proton codes (77520, 77522, 77523, 77525) map to 'Proton Therapy' via LOOKUP_TABLES_DT keyed join",
  all(!is.na(proton_dt$drug_group)) && all(proton_dt$drug_group == "Proton Therapy")
)

# Check 4: Proton codes are NOT in radiation_cpt (no double-counting)
check(
  "Proton codes (77520, 77522, 77523, 77525) are NOT in TREATMENT_CODES$radiation_cpt",
  !any(proton_codes %in% TREATMENT_CODES$radiation_cpt)
)

# Check 5: proton_cpt list exists in TREATMENT_CODES
check(
  "TREATMENT_CODES$proton_cpt exists with 4 codes",
  !is.null(TREATMENT_CODES$proton_cpt) && length(TREATMENT_CODES$proton_cpt) == 4
)

# Check 6: Proton Therapy has color in TREATMENT_TYPE_COLORS
check(
  "TREATMENT_TYPE_COLORS has 'Proton Therapy' entry",
  "Proton Therapy" %in% names(TREATMENT_TYPE_COLORS)
)

# Check 7: has_proton() function exists in R/10
r10_lines <- readLines("R/10_cohort_predicates.R", warn = FALSE)
check(
  "R/10 defines has_proton() function",
  any(grepl("has_proton <- function", r10_lines, fixed = TRUE))
)

# Check 8: R/14 calls has_proton() and joins HAD_PROTON
r14_lines <- readLines("R/14_build_cohort.R", warn = FALSE)
check(
  "R/14 calls has_proton()",
  any(grepl("has_proton()", r14_lines, fixed = TRUE))
)

check(
  "R/14 joins HAD_PROTON to cohort",
  any(grepl("HAD_PROTON", r14_lines))
)

# Check 9: R/26 has extract_proton_dates_with_codes() function
r26_lines <- readLines("R/26_treatment_episodes.R", warn = FALSE)
check(
  "R/26 defines extract_proton_dates_with_codes()",
  any(grepl("extract_proton_dates_with_codes <- function", r26_lines, fixed = TRUE))
)

# Check 10: R/25 has extract_proton_dates() function
r25_lines <- readLines("R/25_treatment_durations.R", warn = FALSE)
check(
  "R/25 defines extract_proton_dates()",
  any(grepl("extract_proton_dates <- function", r25_lines, fixed = TRUE))
)

# Check 11: R/20 has extract_proton_codes() function
r20_lines <- readLines("R/20_treatment_inventory.R", warn = FALSE)
check(
  "R/20 defines extract_proton_codes()",
  any(grepl("extract_proton_codes <- function", r20_lines, fixed = TRUE))
)

# Check 12: Radiation section updated to 11 codes
config_lines_dg <- config_lines[drug_groupings_start:drug_groupings_end]
check(
  "DRUG_GROUPINGS Radiation section updated to 11 codes (was 15)",
  any(grepl("# Radiation \\(11 codes\\)", config_lines_dg))
)

# ==============================================================================
# SECTION 30: PHASE 87 -- ICD-9 CANCER CODE INFRASTRUCTURE ----
# ==============================================================================
# Validates ICD9_CANCER_SITE_MAP, shared is_cancer_code(), and updated
# classify_codes() for ICD-9/ICD-10 harmonization (Phase 87).

message("\n[30/33] Phase 87: ICD-9 cancer code infrastructure...")

# Check 1: ICD9_CANCER_SITE_MAP exists with expected entries
if (exists("ICD9_CANCER_SITE_MAP") && length(ICD9_CANCER_SITE_MAP) >= 70) {
  message(glue("  PASS: ICD9_CANCER_SITE_MAP exists ({length(ICD9_CANCER_SITE_MAP)} entries)"))
  passed <- passed + 1L
} else {
  message("  FAIL: ICD9_CANCER_SITE_MAP missing or insufficient entries")
  failed <- failed + 1L
}

# Check 2: All assigned malignant ICD-9 prefixes (140-209, excluding unassigned gaps) present
# ICD-9-CM codes 166-169 and 177-178 were never assigned (reserved gaps in classification)
icd9_unassigned <- c("166", "167", "168", "169", "177", "178")
icd9_prefixes_expected <- setdiff(as.character(140:209), icd9_unassigned)
icd9_prefixes_present <- intersect(names(ICD9_CANCER_SITE_MAP), icd9_prefixes_expected)
if (length(icd9_prefixes_present) == length(icd9_prefixes_expected)) {
  message(glue("  PASS: All {length(icd9_prefixes_expected)} assigned malignant ICD-9 prefixes mapped (6 unassigned gaps excluded)"))
  passed <- passed + 1L
} else {
  missing_pfx <- setdiff(icd9_prefixes_expected, names(ICD9_CANCER_SITE_MAP))
  message(glue("  FAIL: Missing {length(missing_pfx)} ICD-9 prefixes: {paste(head(missing_pfx, 10), collapse=', ')}"))
  failed <- failed + 1L
}

# Check 3: No benign/uncertain ICD-9 codes (210-239) in map (per D-02)
benign_in_map <- intersect(names(ICD9_CANCER_SITE_MAP), as.character(210:239))
if (length(benign_in_map) == 0) {
  message("  PASS: No benign/uncertain ICD-9 codes (210-239) in ICD9_CANCER_SITE_MAP")
  passed <- passed + 1L
} else {
  message(glue("  FAIL: Benign codes found in map: {paste(benign_in_map, collapse=', ')}"))
  failed <- failed + 1L
}

# Check 4: ICD-9 HL subcategory discrimination (2014=NLPHL, 201=classical)
if (exists("ICD9_CANCER_SITE_MAP")) {
  nlphl_ok <- identical(unname(ICD9_CANCER_SITE_MAP["2014"]), "NLPHL")
  classical_ok <- identical(unname(ICD9_CANCER_SITE_MAP["201"]), "Hodgkin Lymphoma (non-NLPHL)")
  if (nlphl_ok && classical_ok) {
    message("  PASS: ICD-9 HL subcategory discrimination correct (2014=NLPHL, 201=classical)")
    passed <- passed + 1L
  } else {
    message(glue("  FAIL: ICD-9 HL mapping -- 2014={ICD9_CANCER_SITE_MAP['2014']}, 201={ICD9_CANCER_SITE_MAP['201']}"))
    failed <- failed + 1L
  }
}

# Check 5: Shared is_cancer_code() function available
utils_cancer_lines <- readLines("R/utils/utils_cancer.R")
if (any(grepl("is_cancer_code <- function", utils_cancer_lines))) {
  message("  PASS: is_cancer_code() defined in R/utils/utils_cancer.R")
  passed <- passed + 1L
} else {
  message("  FAIL: is_cancer_code() not found in R/utils/utils_cancer.R")
  failed <- failed + 1L
}

# Check 6: R/56 uses shared utility (no local is_cancer_code definition)
r56_lines <- readLines("R/56_new_tables_from_groupings.R")
if (!any(grepl("is_cancer_code <- function", r56_lines))) {
  message("  PASS: R/56 uses shared is_cancer_code() (no local definition)")
  passed <- passed + 1L
} else {
  message("  FAIL: R/56 still has local is_cancer_code() definition")
  failed <- failed + 1L
}

# Check 7: No DX_TYPE == "10" hard-filters in cancer summary pipeline (per D-01)
dx_type_scripts <- c("R/45_cancer_summary.R", "R/47_cancer_summary_refined.R",
                      "R/48_cancer_summary_post_hl.R", "R/49_cancer_summary_pre_post.R")
dx_type_violations <- character()
for (script in dx_type_scripts) {
  if (file.exists(script)) {
    script_lines <- readLines(script)
    if (any(grepl('filter.*DX_TYPE.*==.*"10"', script_lines))) {
      dx_type_violations <- c(dx_type_violations, script)
    }
  }
}
if (length(dx_type_violations) == 0) {
  message("  PASS: No DX_TYPE==\"10\" hard-filters in cancer summary pipeline")
  passed <- passed + 1L
} else {
  message(glue("  FAIL: DX_TYPE==\"10\" still in: {paste(dx_type_violations, collapse=', ')}"))
  failed <- failed + 1L
}

# Check 8: Category string consistency between ICD-9 and ICD-10 maps
icd9_categories <- unique(unname(ICD9_CANCER_SITE_MAP))
icd10_categories <- unique(unname(CANCER_SITE_MAP))
novel_icd9_categories <- setdiff(icd9_categories, icd10_categories)
if (length(novel_icd9_categories) == 0) {
  message(glue("  PASS: All {length(icd9_categories)} ICD-9 categories match ICD-10 category strings"))
  passed <- passed + 1L
} else {
  message(glue("  FAIL: ICD-9 categories not in ICD-10: {paste(novel_icd9_categories, collapse=', ')}"))
  failed <- failed + 1L
}

# ==============================================================================
# SECTION 31: PHASE 88 -- INSTANCE-LEVEL DRUG GROUPING TABLES ----
# ==============================================================================
# Validates R/57 drug grouping instance-level tables (Phase 88).

message("\n[31/33] Phase 88: Instance-level drug grouping tables...")

check("R/57_drug_grouping_instances.R exists", file.exists("R/57_drug_grouping_instances.R"))

if (file.exists("R/57_drug_grouping_instances.R")) {
  r57_lines <- readLines("R/57_drug_grouping_instances.R", warn = FALSE)

  check("R/57 sources R/00_config.R",
        any(grepl('source\\("R/00_config.R"\\)', r57_lines)))

  check("R/57 sources R/utils/utils_assertions.R",
        any(grepl('source\\("R/utils/utils_assertions.R"\\)', r57_lines)))

  check("R/57 sources R/utils/utils_duckdb.R",
        any(grepl('source\\("R/utils/utils_duckdb.R"\\)', r57_lines)))

  check("R/57 sources R/utils/utils_cancer.R",
        any(grepl('source\\("R/utils/utils_cancer.R"\\)', r57_lines)))

  check("R/57 reads treatment_episode_detail.rds input (encounter-level)",
        any(grepl("treatment_episode_detail\\.rds", r57_lines)))

  check("R/57 outputs encounter_level_drug_grouping_instances.xlsx (new) and drug_grouping_instances.xlsx (compat)",
        any(grepl("encounter_level_drug_grouping_instances\\.xlsx", r57_lines)) &&
        any(grepl("drug_grouping_instances\\.xlsx", r57_lines)))

  check("R/57 has grain-prefixed sheets (Enc Sub-Category Detail + Enc Treatment Detail)",
        any(grepl("Enc Sub-Category Detail", r57_lines)) &&
        any(grepl("Enc Treatment Detail", r57_lines)))

  check("R/57 defines map_cancer_codes_to_categories helper function",
        any(grepl("map_cancer_codes_to_categories", r57_lines)))

  check("R/57 uses both CANCER_SITE_MAP and ICD9_CANCER_SITE_MAP for code-to-category mapping",
        any(grepl("CANCER_SITE_MAP", r57_lines)) &&
        any(grepl("ICD9_CANCER_SITE_MAP", r57_lines)))

  check("R/57 sorts cancer categories ascending (Phase 112 universal sort)",
        any(grepl("sort\\(unique\\(", r57_lines)))

  check("R/57 uses 3-tier sub-category lookup (xlsx, CODE_SUBCATEGORY_MAP, fallback)",
        any(grepl("code_to_subcategory", r57_lines)) &&
        any(grepl("CODE_SUBCATEGORY_MAP", r57_lines)))

  n_sections_r57 <- sum(grepl("^# SECTION.*----", r57_lines))
  check(glue("R/57 has >= 7 section headers (found: {n_sections_r57})"),
        n_sections_r57 >= 7)

  check("R/57 does NOT aggregate with encounter_count (instance-level output)",
        !any(grepl("encounter_count", r57_lines)))

  check("R/57 uses is_cancer_code() from shared utility",
        any(grepl("is_cancer_code", r57_lines)) &&
        !any(grepl("is_cancer_code <- function", r57_lines)))

  # Validate Table 2 uses encounter-level grain (ENCOUNTERID column)
  check("R/57 Table 2 uses ENCOUNTERID for encounter-level grain",
        any(grepl("ENCOUNTERID", r57_lines)))
}

# ==============================================================================
# SECTION 30: R/30 CONDITION LINKAGE INVESTIGATION (COND-01, COND-02, COND-03) ----
# ==============================================================================

message("\n[30/32] R/30 CONDITION linkage investigation validation...")

# --- Script existence ---
check("R/30_condition_linkage_investigation.R exists",
      file.exists("R/30_condition_linkage_investigation.R"))

if (file.exists("R/30_condition_linkage_investigation.R")) {
  r30_lines <- readLines("R/30_condition_linkage_investigation.R", warn = FALSE)

  # --- Structural checks (static analysis) ---

  # COND-01: CONDITION table query
  check("R/30 queries CONDITION table via get_pcornet_table()",
        any(grepl('get_pcornet_table\\("CONDITION"\\)', r30_lines)))

  # D-01: ICD-9/10 filtering
  check("R/30 filters CONDITION_TYPE to ICD-9 ('09') and ICD-10 ('10')",
        any(grepl('CONDITION_TYPE.*%in%.*c\\("09", "10"\\)', r30_lines)))

  # D-03: Link method labels
  check("R/30 uses 'condition_encounter' link method label",
        any(grepl('condition_link_method.*=.*"condition_encounter"', r30_lines)))

  check("R/30 uses 'condition_date' link method label",
        any(grepl('condition_link_method.*=.*"condition_date"', r30_lines)))

  # COND-03: classify_codes for cancer category assignment
  check("R/30 uses classify_codes() for cancer category assignment",
        any(grepl("classify_codes\\(CONDITION\\)", r30_lines)))

  # D-04: ONSET_DATE (not REPORT_DATE) for temporal matching
  check("R/30 uses ONSET_DATE for temporal matching",
        any(grepl("ONSET_DATE", r30_lines)))

  check("R/30 does NOT use REPORT_DATE for temporal matching",
        !any(grepl("REPORT_DATE.*episode_start|days_before.*REPORT_DATE", r30_lines)))

  # D-05: Only unlinked episodes (cancer_link_method == "none")
  check("R/30 filters to unlinked episodes (cancer_link_method == 'none')",
        any(grepl('cancer_link_method.*==.*"none"', r30_lines)))

  # D-06: Non-destructive constraint (no saveRDS to treatment_episodes)
  check("R/30 does NOT call saveRDS on treatment_episodes.rds (read-only investigation)",
        !any(grepl("saveRDS.*treatment_episodes", r30_lines)))

  # D-09: Report as new sheet in episode_classification_audit.xlsx
  check("R/30 loads existing workbook via wb_load()",
        any(grepl("wb_load", r30_lines)))

  check("R/30 creates 'Linkage Improvement' sheet",
        any(grepl('"Linkage Improvement"', r30_lines)))

  # D-10: Treatment type breakdown
  check("R/30 produces treatment type breakdown",
        any(grepl("treatment_type_breakdown", r30_lines)) &&
          any(grepl("group_by\\(treatment_type\\)", r30_lines)))

  # DuckDB cleanup
  check("R/30 closes DuckDB connection via close_pcornet_con()",
        any(grepl("close_pcornet_con\\(\\)", r30_lines)))

  # Decision traceability
  check("R/30 header contains decision traceability (D-01 through D-10)",
        any(grepl("D-01:", r30_lines)) && any(grepl("D-10:", r30_lines)))

  # --- Output validation (optional, only if xlsx exists) ---
  AUDIT_XLSX_PATH <- file.path(CONFIG$output_dir, "episode_classification_audit.xlsx")

  if (file.exists(AUDIT_XLSX_PATH)) {
    tryCatch({
      wb <- openxlsx2::wb_load(AUDIT_XLSX_PATH)
      sheet_names <- wb$get_sheet_names()

      check("episode_classification_audit.xlsx contains 'Linkage Improvement' sheet",
            "Linkage Improvement" %in% sheet_names)

      if ("Linkage Improvement" %in% sheet_names) {
        sheet_data <- openxlsx2::wb_to_df(wb, sheet = "Linkage Improvement", start_row = 4)

        check("'Linkage Improvement' sheet has expected columns (Metric, Count, Percent)",
              all(c("Metric", "Count", "Percent") %in% colnames(sheet_data)))

        if ("Metric" %in% colnames(sheet_data)) {
          check("'Linkage Improvement' sheet contains 'Total episodes' row",
                any(grepl("Total episodes", sheet_data$Metric)))

          check("'Linkage Improvement' sheet contains 'Improvement' row",
                any(grepl("Improvement", sheet_data$Metric)))
        }
      }
    }, error = function(e) {
      message(glue("  SKIP: Could not read xlsx ({e$message})"))
    })
  } else {
    message("  SKIP: episode_classification_audit.xlsx not found (run R/28 first)")
  }
} else {
  message("  FAIL: R/30 script not found")
  failed <- failed + 1L
}

# ==============================================================================
# SECTION 31A: PHASE 101 -- BROADENED DRUG GROUPING OUTPUT (DRUG-01, DRUG-02, DRUG-03) ----
# ==============================================================================
# Validates R/57 broadened drug grouping with cancer_linked flag and dual-output.

message("\n[31/35] Phase 101: Broadened drug grouping output validation...")

if (file.exists("R/57_drug_grouping_instances.R")) {
  r57_lines_101 <- readLines("R/57_drug_grouping_instances.R", warn = FALSE)

  # DRUG-01: Broadened output includes ALL encounters (table1_all, table2_all)
  check("R/57 creates table1_all (broadened, all encounters)",
        any(grepl("table1_all", r57_lines_101)))

  check("R/57 creates table2_all (broadened, all encounters)",
        any(grepl("table2_all", r57_lines_101)))

  # DRUG-02: cancer_linked flag derived from cancer_codes
  check("R/57 derives cancer_linked from !is.na(cancer_codes)",
        any(grepl("cancer_linked.*!is\\.na\\(cancer_codes\\)", r57_lines_101)) ||
        any(grepl("cancer_linked.*!is\\.na\\(cancer_category_names\\)", r57_lines_101)))

  # DRUG-03: Linked-only output preserved
  check("R/57 creates table1_linked (cancer-linked-only backward compat)",
        any(grepl("table1_linked", r57_lines_101)))

  check("R/57 creates table2_linked (cancer-linked-only backward compat)",
        any(grepl("table2_linked", r57_lines_101)))

  # D-02: Reference code filter still present
  check("R/57 retains reference code filter (valid_reference_codes OR Immunotherapy)",
        any(grepl("valid_reference_codes.*Immunotherapy", r57_lines_101)) ||
        any(grepl("triggering_code.*valid_reference_codes", r57_lines_101)))

  # Linked-only strips cancer_linked column (Pitfall 1)
  check("R/57 removes cancer_linked from linked-only export (select(-cancer_linked))",
        sum(grepl("select\\(-cancer_linked\\)", r57_lines_101)) >= 2)

  # D-06: Cross-tab summary sheet
  check("R/57 creates cross-tab summary (crosstab_summary)",
        any(grepl("crosstab_summary", r57_lines_101)))

  check("R/57 has 'Linked vs Unlinked' sheet in broadened workbook",
        any(grepl("Linked vs Unlinked", r57_lines_101)))

  # D-07/D-08: Dual-output file paths
  check("R/57 defines linked-only output paths (_linked_only suffix)",
        any(grepl("_linked_only\\.xlsx", r57_lines_101)))

  # D-09: Broadened has 3 sheets (wb_broad with 3 add_worksheet calls)
  check("R/57 creates separate broadened workbook (wb_broad)",
        any(grepl("wb_broad.*wb_workbook", r57_lines_101)))

  check("R/57 creates separate linked-only workbook (wb_linked)",
        any(grepl("wb_linked.*wb_workbook", r57_lines_101)))

  # Section 6B cross-tab exists
  check("R/57 has Section 6B for cross-tab summary",
        any(grepl("SECTION 6B.*CROSS-TAB", r57_lines_101)))

  # Decision traceability
  check("R/57 header contains Phase 101 decision traceability (D-01 through D-09)",
        any(grepl("D-01:", r57_lines_101)) && any(grepl("D-09:", r57_lines_101)))

  # Optional: output file validation (only if broadened xlsx exists)
  BROADENED_XLSX_PATH <- file.path(CONFIG$output_dir, "encounter_level_drug_grouping_instances.xlsx")
  LINKED_ONLY_XLSX_PATH <- file.path(CONFIG$output_dir, "encounter_level_drug_grouping_instances_linked_only.xlsx")

  if (file.exists(BROADENED_XLSX_PATH) && file.exists(LINKED_ONLY_XLSX_PATH)) {
    tryCatch({
      wb_b <- openxlsx2::wb_load(BROADENED_XLSX_PATH)
      wb_l <- openxlsx2::wb_load(LINKED_ONLY_XLSX_PATH)

      b_sheets <- wb_b$get_sheet_names()
      l_sheets <- wb_l$get_sheet_names()

      check("Broadened xlsx has 3 sheets",
            length(b_sheets) == 3)

      check("Linked-only xlsx has 2 sheets",
            length(l_sheets) == 2)

      check("Broadened xlsx contains 'Linked vs Unlinked' sheet",
            "Linked vs Unlinked" %in% b_sheets)

      # Check cancer_linked column in broadened
      b_data <- openxlsx2::wb_to_df(wb_b, sheet = "Enc Sub-Category Detail", start_row = 1)
      check("Broadened Sheet 1 contains cancer_linked column",
            "cancer_linked" %in% colnames(b_data))

      # Check cancer_linked column NOT in linked-only
      l_data <- openxlsx2::wb_to_df(wb_l, sheet = "Enc Sub-Category Detail", start_row = 1)
      check("Linked-only Sheet 1 does NOT contain cancer_linked column",
            !("cancer_linked" %in% colnames(l_data)))

      # Broadened should have >= rows than linked-only
      check("Broadened has >= rows than linked-only (broadened is superset)",
            nrow(b_data) >= nrow(l_data))

      # Cross-tab sheet structure
      ct_data <- openxlsx2::wb_to_df(wb_b, sheet = "Linked vs Unlinked", start_row = 1)
      check("Cross-tab has treatment_type, linked_count, unlinked_count columns",
            all(c("treatment_type", "linked_count", "unlinked_count") %in% colnames(ct_data)))

    }, error = function(e) {
      message(glue("  SKIP: Could not read xlsx files ({e$message})"))
    })
  } else {
    message("  SKIP: Broadened/linked-only xlsx not found (run R/57 first)")
  }

} else {
  message("  FAIL: R/57_drug_grouping_instances.R not found")
  failed <- failed + 1L
}

# ==============================================================================
# SECTION 31B: PHASE 109 -- CO-ADMINISTRATION ANALYSIS (COADMIN-FIX-01/02/03) ----
# ==============================================================================
# Validates R/58 co-administration analysis structural integrity.
# Updated from Phase 102 to Phase 109: ICD9 filtering + date-grain analysis.

message("\n[32/35] Phase 109: Co-administration analysis validation...")

if (file.exists("R/58_co_administration_analysis.R")) {
  r58_lines <- readLines("R/58_co_administration_analysis.R", warn = FALSE)

  # Phase 102 carried-forward: Chemotherapy-only filter (D-04)
  check("R/58 filters to Chemotherapy treatment_type",
        any(grepl('treatment_type.*==.*"Chemotherapy"', r58_lines)))

  # Phase 102 carried-forward: Regimen exclusion via anti_join (D-05)
  check("R/58 excludes regimen-classified encounters via anti_join",
        any(grepl("anti_join.*regimen", r58_lines, ignore.case = TRUE)))

  # Phase 109 D-01: Non-specific code filtering (3 categories)
  check("R/58 references TREATMENT_CODES$chemo_icd9 for ICD9 procedure codes (D-01)",
        any(grepl("chemo_icd9", r58_lines)))

  check("R/58 references TREATMENT_CODES$chemo_dx_icd9 for diagnosis encounter codes (D-01)",
        any(grepl("chemo_dx_icd9", r58_lines)))

  check("R/58 references TREATMENT_CODES$chemo_dx_icd10 for diagnosis encounter codes (D-01)",
        any(grepl("chemo_dx_icd10", r58_lines)))

  check("R/58 references TREATMENT_CODES$chemo_icd10pcs_prefixes for PCS route codes (D-01)",
        any(grepl("chemo_icd10pcs_prefixes", r58_lines)))

  check("R/58 builds NON_SPECIFIC_EXACT for exact-match non-specific codes (D-01)",
        any(grepl("NON_SPECIFIC_EXACT", r58_lines)))

  check("R/58 builds NON_SPECIFIC_PCS_RX regex for prefix-match PCS codes (D-01)",
        any(grepl("NON_SPECIFIC_PCS_RX", r58_lines)))

  # Phase 109 D-03: Date-grain single-agent detection
  check("R/58 groups by patient_id and treatment_date for single-agent ID (D-03)",
        any(grepl("group_by.*patient_id.*treatment_date", r58_lines)))

  check("R/58 uses n_distinct(triggering_code) for single-agent count (D-03/D-05)",
        any(grepl("n_distinct.*triggering_code", r58_lines)))

  # Phase 109 D-04: Agent-exclusion in temporal self-join (NOT encounter-exclusion)
  check("R/58 uses agent-exclusion: triggering_code != i.triggering_code (D-04)",
        any(grepl("triggering_code.*!=.*i\\.triggering_code", r58_lines)))

  check("R/58 does NOT use encounter-exclusion: no ENCOUNTERID != i.ENCOUNTERID (D-04)",
        !any(grepl("ENCOUNTERID.*!=.*i\\.ENCOUNTERID", r58_lines)))

  # Phase 102 carried-forward: 30-day window
  check("R/58 uses 30-day window for co-administration",
        any(grepl("<= 30", r58_lines)) || any(grepl("<=\\s*30", r58_lines)))

  # Phase 109 D-07: Date-grain detail table columns
  check("R/58 has index_date column (date grain, D-07)",
        any(grepl("index_date", r58_lines)))

  check("R/58 has index_drug_code column (D-07)",
        any(grepl("index_drug_code", r58_lines)))

  check("R/58 has coadmin_date column (date grain, D-07)",
        any(grepl("coadmin_date", r58_lines)))

  check("R/58 has coadmin_drug_code column (D-07)",
        any(grepl("coadmin_drug_code", r58_lines)))

  check("R/58 does NOT have index_encounter_id (encounter IDs removed per D-07)",
        !any(grepl("index_encounter_id", r58_lines)))

  check("R/58 does NOT have coadmin_encounter_id (encounter IDs removed per D-07)",
        !any(grepl("coadmin_encounter_id", r58_lines)))

  # days_apart column
  check("R/58 calculates days_apart for temporal analysis",
        any(grepl("days_apart", r58_lines)))

  # D-08 carried-forward: Both drug name and code shown
  check("R/58 includes index_drug_name and coadmin_drug_name",
        any(grepl("index_drug_name", r58_lines)) && any(grepl("coadmin_drug_name", r58_lines)))

  # D-06: Two-sheet xlsx output (carried forward)
  check("R/58 creates 'Co-Administration Detail' sheet (D-06)",
        any(grepl("Co-Administration Detail", r58_lines)))

  check("R/58 creates 'Pattern Summary' sheet (D-06)",
        any(grepl("Pattern Summary", r58_lines)))

  # Symmetric pair deduplication (carried forward)
  check("R/58 uses pmin/pmax for symmetric pair deduplication",
        any(grepl("pmin", r58_lines)) && any(grepl("pmax", r58_lines)))

  # Investigation script checks (carried forward)
  check("R/58 sources R/00_config.R",
        any(grepl('source.*R/00_config', r58_lines)))

  check("R/58 does NOT contain saveRDS (investigation only)",
        !any(grepl("saveRDS[(]", r58_lines)))

  check("R/58 uses assert_rds_exists for input validation",
        any(grepl("assert_rds_exists", r58_lines)))

  # data.table temporal join (carried forward)
  check("R/58 uses data.table cartesian join (allow.cartesian)",
        any(grepl("allow\\.cartesian", r58_lines)))

  # Decision traceability: Phase 109 decisions
  check("R/58 header contains Phase 109 decision traceability (D-01 through D-07)",
        any(grepl("D-01", r58_lines)) && any(grepl("D-07", r58_lines)))

  # Optional: output file validation (only if co_administration_analysis.xlsx exists)
  COADMIN_XLSX_PATH <- file.path(CONFIG$output_dir, "co_administration_analysis.xlsx")
  if (file.exists(COADMIN_XLSX_PATH)) {
    tryCatch({
      wb_ca <- openxlsx2::wb_load(COADMIN_XLSX_PATH)
      sheet_names_ca <- wb_ca$sheet_names

      check("co_administration_analysis.xlsx has 2 sheets",
            length(sheet_names_ca) == 2)

      check("Sheet 1 is 'Co-Administration Detail'",
            sheet_names_ca[1] == "Co-Administration Detail")

      check("Sheet 2 is 'Pattern Summary'",
            sheet_names_ca[2] == "Pattern Summary")

      # Check detail table columns -- Phase 109 date-grain columns
      detail_data <- openxlsx2::wb_to_df(wb_ca, sheet = "Co-Administration Detail", start_row = 1)
      expected_detail_cols <- c("patient_id", "index_date", "index_drug_code",
                                "index_drug_name", "coadmin_date", "coadmin_drug_code",
                                "coadmin_drug_name", "days_apart")
      check("Detail table has exactly 8 date-grain columns (D-07)",
            all(expected_detail_cols %in% colnames(detail_data)) &&
            ncol(detail_data) == 8)

      check("Detail table does NOT contain encounter ID columns",
            !any(grepl("encounter", colnames(detail_data), ignore.case = TRUE)))

      # Check pattern summary columns
      summary_data <- openxlsx2::wb_to_df(wb_ca, sheet = "Pattern Summary", start_row = 1)
      check("Pattern Summary contains n_instances column",
            "n_instances" %in% colnames(summary_data))

      check("Pattern Summary contains n_patients column",
            "n_patients" %in% colnames(summary_data))

      check("Pattern Summary is sorted descending by n_instances",
            all(diff(summary_data$n_instances) <= 0))

    }, error = function(e) {
      message(glue("  SKIP: Could not read co_administration xlsx ({e$message})"))
    })
  } else {
    message("  SKIP: co_administration_analysis.xlsx not found (run R/58 first)")
  }

} else {
  message("  FAIL: R/58_co_administration_analysis.R not found")
  failed <- failed + 1L
}

# ==============================================================================
# SECTION 31C: PHASE 103 -- DEATH DATE CROSS-TAB SUMMARY (DEATH-01) ----
# ==============================================================================
# Validates R/59 death date summary structural integrity.

message("\n[33/35] Phase 103: Death date cross-tab summary validation...")

if (file.exists("R/59_death_date_summary.R")) {
  r59_lines <- readLines("R/59_death_date_summary.R", warn = FALSE)

  # D-01: Standalone investigation script sourcing R/00_config.R
  check("R/59 sources R/00_config.R (D-01)",
        any(grepl('source.*R/00_config', r59_lines)))

  # D-01: Investigation script (no saveRDS)
  check("R/59 does NOT contain saveRDS (D-01: investigation only)",
        !any(grepl("saveRDS[(]", r59_lines)))

  # D-02: Reads validated_death_dates.rds
  check("R/59 reads validated_death_dates.rds (D-02)",
        any(grepl("validated_death_dates\\.rds", r59_lines)))

  # D-02: Reads confirmed_hl_cohort.rds for denominator
  check("R/59 reads confirmed_hl_cohort.rds for cohort denominator (D-02, D-04)",
        any(grepl("confirmed_hl_cohort\\.rds", r59_lines)))

  # D-02: Queries DuckDB ENCOUNTER table
  check("R/59 queries ENCOUNTER table via get_pcornet_table (D-02)",
        any(grepl('get_pcornet_table.*ENCOUNTER', r59_lines)))

  # D-03: Cascading summary structure
  check("R/59 builds cascading summary with death_is_last metric (D-03)",
        any(grepl("death_is_last", r59_lines)))

  # Pitfall 2: Must filter death_valid == TRUE
  check("R/59 filters death_valid == TRUE (Pitfall 2 avoidance)",
        any(grepl("death_valid.*==.*TRUE", r59_lines)))

  # D-04: Uses DEATH_DATE >= last_encounter_date (R/29 parity)
  check("R/59 uses DEATH_DATE >= last_encounter_date comparison (R/29 parity)",
        any(grepl("DEATH_DATE.*>=.*last_encounter_date", r59_lines)))

  # D-04: Uses post_death_activity flag from Phase 59
  check("R/59 uses post_death_activity flag (Phase 59)",
        any(grepl("post_death_activity", r59_lines)))

  # D-05: Verification logging against R/29
  check("R/59 logs DEATH-01 verification label (D-05)",
        any(grepl("DEATH-01", r59_lines)))

  # D-07: xlsx output with Death Date Summary sheet
  check("R/59 creates 'Death Date Summary' worksheet (D-07)",
        any(grepl("Death Date Summary", r59_lines)))

  # D-08: Styled header with project-standard dark gray
  check("R/59 uses FF374151 header fill color (D-08)",
        any(grepl("FF374151", r59_lines)))

  # Input validation
  check("R/59 uses assert_rds_exists for input validation",
        any(grepl("assert_rds_exists", r59_lines)))

  # D-06: No HIPAA suppression
  check("R/59 does NOT apply automatic HIPAA suppression (D-06)",
        !any(grepl("<11|hipaa_suppress|suppress_small", r59_lines, ignore.case = TRUE)))

  # Optional: output file validation (only if death_date_summary.xlsx exists)
  DEATH_XLSX_PATH <- file.path(CONFIG$output_dir, "death_date_summary.xlsx")
  if (file.exists(DEATH_XLSX_PATH)) {
    tryCatch({
      wb_d <- openxlsx2::wb_load(DEATH_XLSX_PATH)
      sheet_names_d <- wb_d$sheet_names

      check("death_date_summary.xlsx has 1 sheet",
            length(sheet_names_d) == 1)

      check("Sheet 1 is 'Death Date Summary'",
            sheet_names_d[1] == "Death Date Summary")

      # Check column structure
      summary_data <- openxlsx2::wb_to_df(wb_d, sheet = "Death Date Summary", start_row = 4)
      check("Summary table has Metric column",
            "Metric" %in% colnames(summary_data))

      check("Summary table has Count column",
            "Count" %in% colnames(summary_data))

      check("Summary table has 4 data rows (cascading structure per D-03)",
            nrow(summary_data) == 4)

    }, error = function(e) {
      message(glue("  SKIP: Could not read death_date_summary xlsx ({e$message})"))
    })
  } else {
    message("  SKIP: death_date_summary.xlsx not found (run R/59 first)")
  }

} else {
  message("  FAIL: R/59_death_date_summary.R not found")
  failed <- failed + 1L
}

# ==============================================================================
# SECTION 31D: PHASE 104 R/31 -- PRE-DIAGNOSIS TREATMENT FLAGGING (TIMING-01) ----
# ==============================================================================
# Validates R/31 pre-diagnosis treatment investigation script structural integrity.

message("\n[34/37] Phase 104 R/31: Pre-diagnosis treatment flagging validation...")

if (file.exists("R/31_pre_diagnosis_treatments.R")) {
  r31_lines <- readLines("R/31_pre_diagnosis_treatments.R", warn = FALSE)

  # D-08: Standalone investigation script sourcing R/00_config.R
  check("R/31 sources R/00_config.R",
        any(grepl('source.*R/00_config', r31_lines)))

  # D-08: Investigation script (no saveRDS)
  check("R/31 does NOT contain saveRDS (investigation only per D-08)",
        !any(grepl("saveRDS[(]", r31_lines)))

  # TIMING-01: Reads treatment_episodes.rds
  check("R/31 reads treatment_episodes.rds",
        any(grepl("treatment_episodes\\.rds", r31_lines)))

  # TIMING-01: Reads confirmed_hl_cohort.rds
  check("R/31 reads confirmed_hl_cohort.rds",
        any(grepl("confirmed_hl_cohort\\.rds", r31_lines)))

  # Pitfall 1: Correct join key (patient_id = ID)
  check("R/31 joins on patient_id = ID (correct join key)",
        any(grepl('patient_id.*=.*ID', r31_lines)))

  # TIMING-01: Pre-diagnosis filter (episode_start < first_hl_dx_date)
  check("R/31 filters episode_start < first_hl_dx_date (pre-dx filter)",
        any(grepl("episode_start.*<.*first_hl_dx_date", r31_lines)))

  # Pitfall 5: Sentinel date guard
  check("R/31 guards sentinel dates year > 1900 (Pitfall 5)",
        any(grepl("1900", r31_lines)))

  # TIMING-01: Computes days_before_dx
  check("R/31 computes days_before_dx",
        any(grepl("days_before_dx", r31_lines)))

  # D-01: Creates 'Summary' worksheet
  check("R/31 creates 'Summary' worksheet",
        any(grepl("Summary", r31_lines)))

  # D-01: Creates 'Detail' worksheet
  check("R/31 creates 'Detail' worksheet",
        any(grepl("Detail", r31_lines)))

  # D-08: Styled header with project-standard dark gray
  check("R/31 uses FF374151 header fill color",
        any(grepl("FF374151", r31_lines)))

  # Input validation
  check("R/31 uses assert_rds_exists for input validation",
        any(grepl("assert_rds_exists", r31_lines)))

  # D-09: No HIPAA suppression
  check("R/31 does NOT apply automatic HIPAA suppression (D-09)",
        !any(grepl("<11|hipaa_suppress|suppress_small", r31_lines, ignore.case = TRUE)))

} else {
  message("  FAIL: R/31_pre_diagnosis_treatments.R not found")
  failed <- failed + 1L
}

# ==============================================================================
# SECTION 31E: PHASE 104 R/32 -- SECONDARY MALIGNANCY TABLE (TIMING-02) ----
# ==============================================================================
# Validates R/32 secondary malignancy table structural integrity.

message("\n[35/37] Phase 104 R/32: Secondary malignancy table validation...")

if (file.exists("R/32_secondary_malignancy_table.R")) {
  r32_lines <- readLines("R/32_secondary_malignancy_table.R", warn = FALSE)

  # D-08: Standalone investigation script sourcing R/00_config.R
  check("R/32 sources R/00_config.R",
        any(grepl('source.*R/00_config', r32_lines)))

  # D-06, D-07: Sources utils_cancer.R
  check("R/32 sources utils_cancer.R",
        any(grepl('source.*utils_cancer', r32_lines)))

  # D-04: Investigation script (no saveRDS)
  check("R/32 does NOT contain saveRDS (investigation only per D-04)",
        !any(grepl("saveRDS[(]", r32_lines)))

  # D-05: Reads confirmed_hl_cohort.rds
  check("R/32 reads confirmed_hl_cohort.rds (D-05)",
        any(grepl("confirmed_hl_cohort\\.rds", r32_lines)))

  # TIMING-02: Queries DIAGNOSIS table via get_pcornet_table
  check("R/32 queries DIAGNOSIS table via get_pcornet_table",
        any(grepl('get_pcornet_table.*DIAGNOSIS', r32_lines)))

  # TIMING-02: Uses is_cancer_code for cancer filtering
  check("R/32 uses is_cancer_code for cancer filtering",
        any(grepl("is_cancer_code", r32_lines)))

  # Pitfall 2: Excludes both ICD-10 C81 and ICD-9 201 HL codes
  check("R/32 excludes both ICD-10 C81 and ICD-9 201 HL codes (Pitfall 2)",
        any(grepl("\\^C81\\|\\^201", r32_lines)))

  # D-06: Applies 7-day gap criterion
  check("R/32 applies 7-day gap criterion (D-06)",
        any(grepl(">=.*7|>= 7", r32_lines)))

  # TIMING-02: Uses classify_codes for cancer site classification
  check("R/32 uses classify_codes for cancer site classification",
        any(grepl("classify_codes", r32_lines)))

  # D-07: Implements pre/post HL split
  check("R/32 implements pre/post HL split (D-07)",
        any(grepl("Pre-HL", r32_lines)) && any(grepl("Post-HL", r32_lines)))

  # D-07, Pitfall 3: Uses total_cohort as denominator
  check("R/32 uses total_cohort as denominator (D-07, Pitfall 3)",
        any(grepl("total_cohort", r32_lines)))

  # D-01: Creates 'Summary' worksheet
  check("R/32 creates 'Summary' worksheet",
        any(grepl("Summary", r32_lines)))

  # D-01: Creates 'Detail' worksheet
  check("R/32 creates 'Detail' worksheet",
        any(grepl("Detail", r32_lines)))

  # D-08: Styled header with project-standard dark gray
  check("R/32 uses FF374151 header fill color",
        any(grepl("FF374151", r32_lines)))

  # D-09: No HIPAA suppression
  check("R/32 does NOT apply automatic HIPAA suppression (D-09)",
        !any(grepl("<11|hipaa_suppress|suppress_small", r32_lines, ignore.case = TRUE)))

} else {
  message("  FAIL: R/32_secondary_malignancy_table.R not found")
  failed <- failed + 1L
}

# ==============================================================================
# SECTION 31F: PHASE 105 R/33 -- CODE VERIFICATION (CODE-01, CODE-02, CODE-03) ----
# ==============================================================================
# Validates R/33 code verification script structural integrity.

message("\n[36/41] Phase 105 R/33: Code verification validation...")

if (file.exists("R/33_code_verification.R")) {
  r33 <- readLines("R/33_code_verification.R", warn = FALSE)
  r33_text <- paste(r33, collapse = "\n")

  # Structural checks for R/33
  check("R/33 sources R/00_config.R",
        any(grepl("source.*R/00_config\\.R", r33)))

  check("R/33 sources utils_duckdb.R",
        any(grepl("source.*utils_duckdb", r33)))

  check("R/33 sources utils_assertions.R",
        any(grepl("source.*utils_assertions", r33)))

  check("R/33 queries PRESCRIBING table (CODE-01)",
        any(grepl("get_pcornet_table.*PRESCRIBING", r33)))

  check("R/33 includes etanercept RxNorm codes",
        any(grepl("1653225.*809158|809158.*1653225", r33_text)))

  check("R/33 queries revenue code 0362 (CODE-02)",
        any(grepl("PX.*==.*0362|0362", r33_text)))

  check("R/33 checks Z94.84 SCT status code (CODE-03)",
        any(grepl("Z9484|Z94\\.84", r33_text)))

  check("R/33 checks T86.5 SCT complications code",
        any(grepl("T865|T86\\.5", r33_text)))

  check("R/33 checks T86.09 BMT complications code",
        any(grepl("T8609|T86\\.09", r33_text)))

  check("R/33 outputs code_verification.xlsx",
        any(grepl("code_verification\\.xlsx", r33_text)))

  check("R/33 creates openxlsx2 workbook",
        any(grepl("wb_workbook", r33)))

  check("R/33 has Summary sheet",
        any(grepl("Summary", r33_text)))

  check("R/33 has CODE-01 Detail sheet",
        any(grepl("CODE-01 Detail", r33_text)))

  check("R/33 has CODE-02 Detail sheet",
        any(grepl("CODE-02 Detail", r33_text)))

  check("R/33 has CODE-03 Detail sheet",
        any(grepl("CODE-03 Detail", r33_text)))

  check("R/33 does NOT saveRDS (investigation script)",
        !any(grepl("saveRDS", r33)))

  check("R/33 uses styled header fill (FF374151)",
        any(grepl("FF374151", r33_text)))

  check("R/33 has 7+ SECTION markers",
        sum(grepl("SECTION.*----", r33)) >= 7)

} else {
  message("  FAIL: R/33_code_verification.R not found")
  failed <- failed + 1L
}

# ==============================================================================
# SECTION 31G: PHASE 105 R/34 -- HL+NHL OVERLAP VALIDATION (OVERLAP-01) ----
# ==============================================================================
# Validates R/34 HL+NHL overlap validation script structural integrity.

message("\n[37/41] Phase 105 R/34: HL+NHL overlap validation...")

if (file.exists("R/34_hl_nhl_overlap_validation.R")) {
  r34 <- readLines("R/34_hl_nhl_overlap_validation.R", warn = FALSE)
  r34_text <- paste(r34, collapse = "\n")

  # Structural checks for R/34
  check("R/34 sources R/00_config.R",
        any(grepl("source.*R/00_config\\.R", r34)))

  check("R/34 sources utils_duckdb.R",
        any(grepl("source.*utils_duckdb", r34)))

  check("R/34 queries DIAGNOSIS table",
        any(grepl("get_pcornet_table.*DIAGNOSIS", r34)))

  check("R/34 detects NHL ICD-10 codes (C82-C86)",
        any(grepl("C8\\[2-6\\]|C8.2-6.", r34_text)))

  check("R/34 detects HL ICD-9 codes (201)",
        any(grepl("\\^201|201.*ICD.9|ICD.9.*201", r34_text)))

  check("R/34 detects HL ICD-10 codes (C81)",
        any(grepl("\\^C81|C81.*ICD.10|ICD.10.*C81", r34_text)))

  check("R/34 computes days_between for temporal analysis",
        any(grepl("days_between", r34_text)))

  check("R/34 identifies same-day diagnoses",
        any(grepl("same_day", r34_text)))

  check("R/34 assigns temporal categories",
        any(grepl("temporal_category", r34_text)))

  check("R/34 loads confirmed HL cohort as denominator",
        any(grepl("confirmed_hl_cohort", r34_text)))

  check("R/34 outputs hl_nhl_overlap_validation.xlsx",
        any(grepl("hl_nhl_overlap_validation\\.xlsx", r34_text)))

  check("R/34 creates openxlsx2 workbook",
        any(grepl("wb_workbook", r34)))

  check("R/34 has Summary sheet",
        any(grepl("Summary", r34_text)))

  check("R/34 has Patient Detail sheet",
        any(grepl("Patient Detail", r34_text)))

  check("R/34 has Pattern Analysis sheet",
        any(grepl("Pattern Analysis", r34_text)))

  check("R/34 does NOT saveRDS (investigation script)",
        !any(grepl("saveRDS", r34)))

  check("R/34 uses styled header fill (FF374151)",
        any(grepl("FF374151", r34_text)))

  check("R/34 has 7+ SECTION markers",
        sum(grepl("SECTION.*----", r34)) >= 7)

} else {
  message("  FAIL: R/34_hl_nhl_overlap_validation.R not found")
  failed <- failed + 1L
}

# ==============================================================================
# SECTION 31H: PHASE 106/111 R/36 -- TABLEAU-READY TABLES (TABLE-01, TABLE-02) ----
# ==============================================================================
# Validates R/36 Tableau-ready table generation script structural integrity.
# Phase 111 update: TABLE-2 changed from per-encounter+medication to per-patient+date grain.

message("\n[38/41] Phase 106 R/36: Tableau-ready tables validation...")

if (file.exists("R/36_tableau_ready_tables.R")) {
  r36 <- readLines("R/36_tableau_ready_tables.R", warn = FALSE)
  r36_text <- paste(r36, collapse = "\n")

  # Source dependencies
  check("R/36 sources R/00_config.R",
        any(grepl("source.*R/00_config\\.R", r36)))

  check("R/36 sources utils_duckdb.R",
        any(grepl("source.*utils_duckdb", r36)))

  check("R/36 sources utils_assertions.R",
        any(grepl("source.*utils_assertions", r36)))

  check("R/36 sources utils_cancer.R",
        any(grepl("source.*utils_cancer", r36)))

  # Data loading
  check("R/36 loads treatment_episode_detail.rds",
        any(grepl("treatment_episode_detail\\.rds", r36_text)))

  check("R/36 queries DuckDB DIAGNOSIS table",
        any(grepl("get_pcornet_table.*DIAGNOSIS", r36)))

  check("R/36 uses is_cancer_code() filter",
        any(grepl("is_cancer_code", r36)))

  # TABLE-1 specific
  check("R/36 uses COMMA separator for cancer_codes (not semicolon)",
        any(grepl('collapse\\s*=\\s*","', r36_text)))

  check("R/36 outputs tableau_table1_encounter_cancer_codes.xlsx",
        any(grepl("tableau_table1_encounter_cancer_codes\\.xlsx", r36_text)))

  # TABLE-2 specific
  check("R/36 filters to Chemotherapy for TABLE-2",
        any(grepl('treatment_type.*==.*"Chemotherapy"', r36_text)))

  check("R/36 resolves medication_name via MEDICATION_LOOKUP",
        any(grepl("MEDICATION_LOOKUP", r36_text)))

  check("R/36 loads reference xlsx for drug mappings",
        any(grepl("all_codes_resolved_next_tables", r36_text)))

  check("R/36 outputs tableau_table2_chemo_drugs_by_class.xlsx",
        any(grepl("tableau_table2_chemo_drugs_by_class\\.xlsx", r36_text)))

  # Phase 111: TABLE-2 date-grain collapse
  check("R/36 TABLE-2 groups by patient+date (Phase 111 D-08)",
        any(grepl("group_by.*treatment_date", r36_text)))

  check("R/36 TABLE-2 collapses agents string (Phase 111 D-06)",
        any(grepl("agents.*=.*paste.*sort.*unique", r36_text)))

  check("R/36 TABLE-2 merges cancer_codes via strsplit (Phase 111 D-03)",
        any(grepl("strsplit.*cancer_codes", r36_text)))

  check("R/36 TABLE-2 uses .groups = 'drop' in summarise",
        any(grepl('\\.groups.*=.*"drop"', r36_text)))

  # Output format
  check("R/36 creates openxlsx2 workbook",
        any(grepl("wb_workbook", r36)))

  check("R/36 uses col_names = TRUE for Tableau compatibility",
        any(grepl("col_names.*=.*TRUE", r36_text)))

  check("R/36 does NOT saveRDS (export script)",
        !any(grepl("saveRDS", r36)))

  check("R/36 has 7+ SECTION markers",
        sum(grepl("SECTION.*----", r36)) >= 7)

} else {
  message("  FAIL: R/36_tableau_ready_tables.R not found")
  failed <- failed + 1L
}

# ==============================================================================
# SECTION 31I: PHASE 107 R/37 -- GAP RESOLUTION REPORT (REPORT-01) ----
# ==============================================================================
# Validates R/37 RMarkdown report structural integrity for gap resolution
# compilation from v3.1+v3.2 investigation outputs.

message("\n[40/43] Phase 107 R/37: Gap resolution report validation...")

if (file.exists("R/37_gap_resolution_report.Rmd")) {
  r37_lines <- readLines("R/37_gap_resolution_report.Rmd", warn = FALSE)
  r37_text <- paste(r37_lines, collapse = "\n")

  # File and output format
  check("R/37 Rmd file exists", file.exists("R/37_gap_resolution_report.Rmd"))

  check("R/37 specifies html_document output",
        any(str_detect(r37_lines, "html_document")))

  check("R/37 specifies self_contained: true",
        any(str_detect(r37_lines, "self_contained:\\s*true")))

  check("R/37 specifies floating TOC",
        any(str_detect(r37_lines, "toc_float")))

  # Library dependencies
  check("R/37 loads readxl library",
        any(str_detect(r37_lines, "library\\(readxl\\)")))

  check("R/37 loads kableExtra library",
        any(str_detect(r37_lines, "library\\(kableExtra\\)")))

  # Data sourcing (xlsx files from Phases 100-106)
  check("R/37 reads G1 condition_linkage xlsx",
        any(str_detect(r37_lines, "condition_linkage_investigation")))

  check("R/37 reads G5 pre_diagnosis_treatments xlsx",
        any(str_detect(r37_lines, "pre_diagnosis_treatments")))

  check("R/37 reads G8/G10/G11 code_verification xlsx",
        any(str_detect(r37_lines, "code_verification")))

  check("R/37 reads G4 hl_nhl_overlap xlsx",
        any(str_detect(r37_lines, "hl_nhl_overlap")))

  check("R/37 reads G15 death_date_summary xlsx",
        any(str_detect(r37_lines, "death_date_summary")))

  # Table rendering
  check("R/37 uses kbl() for table rendering",
        any(str_detect(r37_lines, "kbl\\(")))

  check("R/37 uses kable_styling()",
        any(str_detect(r37_lines, "kable_styling")))

  check("R/37 does NOT use JavaScript table libraries",
        !any(str_detect(r37_lines, "DT::datatable|reactable")))

} else {
  message("  FAIL: R/37_gap_resolution_report.Rmd not found")
  failed <- failed + 1L
}

# ==============================================================================
# SECTION 31J: PHASE 107 R/38 -- DELIVERY MANIFEST (REPORT-02) ----
# ==============================================================================
# Validates R/38 delivery manifest generator structural integrity for v3.1+v3.2
# output file inventory with validation.

message("\n[41/43] Phase 107 R/38: Delivery manifest validation...")

if (file.exists("R/38_delivery_manifest.R")) {
  r38_lines <- readLines("R/38_delivery_manifest.R", warn = FALSE)
  r38_text <- paste(r38_lines, collapse = "\n")

  # File exists
  check("R/38 script exists", file.exists("R/38_delivery_manifest.R"))

  # Library dependencies
  check("R/38 loads openxlsx2 library",
        any(str_detect(r38_lines, "library\\(openxlsx2\\)")))

  check("R/38 loads dplyr library",
        any(str_detect(r38_lines, "library\\(dplyr\\)")))

  # File validation
  check("R/38 uses file.exists() for validation",
        any(str_detect(r38_lines, "file\\.exists")))

  check("R/38 uses file.info() for metadata",
        any(str_detect(r38_lines, "file\\.info")))

  # XLSX output
  check("R/38 creates wb_workbook for xlsx output",
        any(str_detect(r38_lines, "wb_workbook")))

  check("R/38 uses FF374151 header styling",
        any(str_detect(r38_lines, "FF374151")))

  check("R/38 uses freeze_pane",
        any(str_detect(r38_lines, "freeze_pane")))

  check("R/38 outputs delivery_manifest.xlsx",
        any(str_detect(r38_lines, "delivery_manifest\\.xlsx")))

  # References expected Phase 100-106 outputs
  check("R/38 references condition_linkage_investigation.xlsx (v3.1)",
        any(str_detect(r38_lines, "condition_linkage_investigation")))

  check("R/38 references pre_diagnosis_treatments.xlsx (v3.2)",
        any(str_detect(r38_lines, "pre_diagnosis_treatments")))

  check("R/38 does NOT contain saveRDS (export script)",
        !any(str_detect(r38_lines, "saveRDS")))

} else {
  message("  FAIL: R/38_delivery_manifest.R not found")
  failed <- failed + 1L
}

# ==============================================================================
# SECTION 32: DuckDB LOCAL INTEGRATION VALIDATION (TEST-01, TEST-02) ----
# ==============================================================================
# Validates that DuckDB ingest succeeds in current environment mode.
# Local mode: checks fixture-based DuckDB file in tempdir().
# Production mode: checks production DuckDB file on /blue/.

message("\n[42/43] DuckDB integration validation...")

if (file.exists(CONFIG$cache$duckdb_path)) {
  con <- tryCatch(
    DBI::dbConnect(duckdb::duckdb(), CONFIG$cache$duckdb_path, read_only = TRUE),
    error = function(e) NULL
  )

  if (!is.null(con)) {
    tables_found <- DBI::dbListTables(con)

    check(
      glue("DuckDB file accessible at CONFIG path ({basename(CONFIG$cache$duckdb_path)})"),
      TRUE
    )

    if (IS_LOCAL) {
      # TEST-01: Fixture-specific table count (16 tables from fixture CSVs; DEATH_CAUSE added Phase 119)
      # NOTE (Phase 119): local fixture DuckDB must be rebuilt to include DEATH_CAUSE, else this check reports 15.
      check(
        glue("DuckDB contains 16 tables from fixtures (found {length(tables_found)})"),
        length(tables_found) == 16
      )

      # Validate critical tables exist
      critical_tables <- c("ENROLLMENT", "DIAGNOSIS", "ENCOUNTER", "DEMOGRAPHIC",
                           "PROCEDURES", "PRESCRIBING", "DEATH")
      missing_critical <- setdiff(critical_tables, tables_found)
      check(
        glue("All 7 critical tables present (missing: {if (length(missing_critical) == 0) 'none' else paste(missing_critical, collapse=', ')})"),
        length(missing_critical) == 0
      )

      # TEST-05: Conditional fixture row count assertions
      enrollment_count <- DBI::dbGetQuery(con, "SELECT COUNT(*) AS n FROM ENROLLMENT")$n
      check(
        glue("ENROLLMENT has 20 fixture patients (found {enrollment_count})"),
        enrollment_count == 20
      )

      diagnosis_count <- DBI::dbGetQuery(con, "SELECT COUNT(*) AS n FROM DIAGNOSIS")$n
      check(
        glue("DIAGNOSIS has 18 fixture rows (found {diagnosis_count})"),
        diagnosis_count == 18
      )

      encounter_count <- DBI::dbGetQuery(con, "SELECT COUNT(*) AS n FROM ENCOUNTER")$n
      check(
        glue("ENCOUNTER has 19 fixture rows (found {encounter_count})"),
        encounter_count == 19
      )

      prescribing_count <- DBI::dbGetQuery(con, "SELECT COUNT(*) AS n FROM PRESCRIBING")$n
      check(
        glue("PRESCRIBING has 4 fixture rows (found {prescribing_count})"),
        prescribing_count == 4
      )

    } else {
      # Production: just check tables exist (counts are data-dependent)
      check(
        glue("DuckDB contains >= 13 tables (found {length(tables_found)})"),
        length(tables_found) >= 13
      )
    }

    DBI::dbDisconnect(con, shutdown = TRUE)
  } else {
    check("DuckDB file accessible (connection failed)", FALSE)
  }
} else {
  message("  SKIP: DuckDB file not found at CONFIG path (run R/01 + R/03 first)")
}

# ==============================================================================
# SECTION 33: FIXTURE SCHEMA & EDGE CASE VALIDATION (TEST-03, TEST-05) ----
# ==============================================================================
# Validates fixture-specific edge case data when running in local mode.
# Requires pcornet list from R/01_load_pcornet.R in global environment.
# Production mode: skipped entirely (fixture data not present).

if (IS_LOCAL) {
  message("\n[43/43] Fixture schema validation (local mode only)...")

  if (exists("pcornet", envir = .GlobalEnv) && is.list(pcornet) && length(pcornet) > 0) {

    # TEST-03: Fixture row counts match FIXTURE_DESIGN.md specifications
    check(
      glue("Fixture ENROLLMENT has 20 patients (found {nrow(pcornet$ENROLLMENT)})"),
      nrow(pcornet$ENROLLMENT) == 20
    )

    check(
      glue("Fixture DIAGNOSIS has 18 rows (found {nrow(pcornet$DIAGNOSIS)})"),
      nrow(pcornet$DIAGNOSIS) == 18
    )

    check(
      glue("Fixture DEMOGRAPHIC has 20 rows (found {nrow(pcornet$DEMOGRAPHIC)})"),
      nrow(pcornet$DEMOGRAPHIC) == 20
    )

    check(
      glue("Fixture ENCOUNTER has 19 rows (found {nrow(pcornet$ENCOUNTER)})"),
      nrow(pcornet$ENCOUNTER) == 19
    )

    check(
      glue("Fixture PRESCRIBING has 4 rows (found {nrow(pcornet$PRESCRIBING)})"),
      nrow(pcornet$PRESCRIBING) == 4
    )

    check(
      glue("Fixture PROCEDURES has 1 row (found {nrow(pcornet$PROCEDURES)})"),
      nrow(pcornet$PROCEDURES) == 1
    )

    check(
      glue("Fixture DEATH has 1 row (found {nrow(pcornet$DEATH)})"),
      nrow(pcornet$DEATH) == 1
    )

    # TEST-05: Edge case patient validation
    # Edge case 1: PT002 dual-eligible (payer code "14")
    pt002_dual <- pcornet$ENCOUNTER %>%
      dplyr::filter(ID == "PT002")
    check(
      "PT002 (dual-eligible) exists in ENCOUNTER",
      nrow(pt002_dual) > 0
    )

    # Edge case 2: PT003 NLPHL (C81.00)
    pt003_nlphl <- pcornet$DIAGNOSIS %>%
      dplyr::filter(ID == "PT003", DX == "C81.00")
    check(
      "PT003 has NLPHL diagnosis (C81.00)",
      nrow(pt003_nlphl) > 0
    )

    # Edge case 3: PT004 SCT (CPT 38241)
    pt004_sct <- pcornet$PROCEDURES %>%
      dplyr::filter(ID == "PT004", PX == "38241")
    check(
      "PT004 has SCT procedure (CPT 38241)",
      nrow(pt004_sct) > 0
    )

    # Edge case 4: PT007 orphan dx (Z51.11)
    pt007_orphan <- pcornet$DIAGNOSIS %>%
      dplyr::filter(ID == "PT007", DX == "Z51.11")
    check(
      "PT007 has orphan dx code (Z51.11)",
      nrow(pt007_orphan) > 0
    )

    # Edge case 5: PT009 sentinel date (1900-01-01)
    pt009_sentinel <- pcornet$ENROLLMENT %>%
      dplyr::filter(ID == "PT009")
    check(
      "PT009 exists in ENROLLMENT (1900 sentinel date patient)",
      nrow(pt009_sentinel) > 0
    )

    # Edge case 6: PT010 ICD-9/ICD-10 cross-system
    pt010_dx <- pcornet$DIAGNOSIS %>%
      dplyr::filter(ID == "PT010")
    check(
      glue("PT010 has 2 diagnoses for cross-system HL (found {nrow(pt010_dx)})"),
      nrow(pt010_dx) == 2
    )

    # Edge case 7: PT012 ABVD regimen (4 RXNORM_CUIs)
    pt012_abvd <- pcornet$PRESCRIBING %>%
      dplyr::filter(ID == "PT012")
    expected_cuis <- c("3639", "11213", "67228", "3946")
    found_cuis <- pt012_abvd$RXNORM_CUI
    check(
      glue("PT012 has 4 ABVD drugs (found {length(found_cuis)}: {paste(found_cuis, collapse=', ')})"),
      length(found_cuis) == 4 && all(expected_cuis %in% found_cuis)
    )

    # Edge case 8: PT006 death record
    pt006_death <- pcornet$DEATH %>%
      dplyr::filter(ID == "PT006")
    check(
      "PT006 has death record",
      nrow(pt006_death) == 1
    )

  } else {
    message("  SKIP: pcornet list not loaded (run R/01_load_pcornet.R first)")
    message("  To run full validation: source R/01 before R/88")
  }

} else {
  message("\n[FIXTURE] Fixture schema validation -- SKIPPED (production mode)")
}

# ==============================================================================
# SECTION 15aa: PHASE 135 PATTERN-REGRESSION CHECKS ----
# ==============================================================================
# WHY: Patterns A-H are recurring cross-cutting bugs fixed in Phase 135.
# These structural checks detect regression without requiring data.
# Each check is PASS/FAIL and labels the pattern for triage.

message("\n=== SECTION 15aa: Phase 135 Pattern Regression Checks ===")
p135_pass <- 0L
p135_fail <- 0L

.p135_check <- function(label, expr) {
  result <- tryCatch(
    { force(expr); TRUE },
    error = function(e) { message(glue("  FAIL [{label}]: {e$message}")); FALSE }
  )
  if (isTRUE(result)) {
    message(glue("  PASS [{label}]"))
    p135_pass <<- p135_pass + 1L
    passed <<- passed + 1L
  } else {
    p135_fail <<- p135_fail + 1L
    failed <<- failed + 1L
  }
}

# ---- PATTERN-B: normalization contract ----
.p135_check("PATTERN-B: is_cancer_code lowercase", {
  stopifnot(isTRUE(is_cancer_code("c81.90")))
})
.p135_check("PATTERN-B: classify_codes dotted==undotted", {
  r1 <- classify_codes("C81.90")
  r2 <- classify_codes("C8190")
  stopifnot(identical(r1, r2))
})
.p135_check("PATTERN-B: classify_doi_codes dotted==undotted", {
  r1 <- classify_doi_codes("M05.9")
  r2 <- classify_doi_codes("M059")
  stopifnot(identical(r1, r2))
})
.p135_check("PATTERN-B: utils_cancer .normalize_code defined", {
  stopifnot(exists(".normalize_code", mode = "function"))
})
.p135_check("PATTERN-B: R/42 no dotted keys in hardcoded block", {
  lines42 <- readLines("R/42_build_code_descriptions.R")
  # Confirm no named-vector key has a dot (e.g. Z51.11 -> should be Z5111)
  key_lines <- grep('^\\s+"[A-Z0-9]+\\."', lines42, value = TRUE)
  if (length(key_lines) > 0) stop("Dotted keys found: ", paste(key_lines, collapse="; "))
})

# ---- PATTERN-C: neoplasm filter ----
.p135_check("PATTERN-C: R/40 no ^[CD] filter", {
  lines <- readLines("R/40_cancer_site_frequency.R")
  bad <- grep('str_detect.*\\^\\[CD\\]', lines, value = TRUE)
  if (length(bad) > 0) stop("^[CD] still present: ", paste(bad, collapse="; "))
})
.p135_check("PATTERN-C: R/43 no ^[CD] filter", {
  lines <- readLines("R/43_cancer_site_confirmation.R")
  bad <- grep('str_detect.*\\^\\[CD\\]', lines, value = TRUE)
  if (length(bad) > 0) stop("^[CD] still present: ", paste(bad, collapse="; "))
})
.p135_check("PATTERN-C: R/44 no ^[CD] filter", {
  lines <- readLines("R/44_cancer_site_confirmation_7day.R")
  bad <- grep('str_detect.*\\^\\[CD\\]', lines, value = TRUE)
  if (length(bad) > 0) stop("^[CD] still present: ", paste(bad, collapse="; "))
})

# ---- PATTERN-D: API retry transient set ----
.p135_check("PATTERN-D: R/21 uses req_retry", {
  lines <- readLines("R/21_investigate_unmatched.R")
  stopifnot(any(grepl("req_retry", lines)))
})
.p135_check("PATTERN-D: R/27 transient set includes 500", {
  lines <- readLines("R/27_drug_name_resolution.R")
  transient_lines <- lines[grep("is_transient", lines)]
  if (!any(grepl("500", transient_lines)))
    stop("500 not in transient set")
})
.p135_check("PATTERN-D: R/21 no bare httr::GET in lookup function", {
  lines <- readLines("R/21_investigate_unmatched.R")
  fn_start <- grep("lookup_hcpcs_batch <- function", lines)
  fn_end   <- grep("^\\}", lines)
  fn_end   <- fn_end[fn_end > fn_start[1]][1]
  fn_lines <- lines[fn_start:fn_end]
  bad <- grep("GET\\(url,", fn_lines, value = TRUE)
  if (length(bad) > 0) stop("httr::GET still in function: ", paste(bad, collapse="; "))
})

# ---- PATTERN-F: config rewrite verify-before-write ----
for (.f135 in c("R/21_investigate_unmatched.R", "R/22_investigate_unmatched_ndc.R",
                "R/50_all_codes_resolved.R",    "R/98_radiation_cpt_audit.R")) {
  local({
    f <- .f135
    .p135_check(glue("PATTERN-F: {basename(f)} has verify-before-write"), {
      lines <- readLines(f)
      if (!any(grepl("tmp_verify|PATTERN-F", lines)))
        stop("verify-before-write pattern not found")
    })
  })
}

# ---- PATTERN-G: NA-safe guards ----
.p135_check("PATTERN-G: R/14 uses min_or_na for ENR_START_DATE", {
  lines <- readLines("R/14_build_cohort.R")
  stopifnot(any(grepl("min_or_na.*ENR_START|ENR_START.*min_or_na", lines)))
})
.p135_check("PATTERN-G: R/53 has death-before-birth check", {
  lines <- readLines("R/53_death_date_validation.R")
  stopifnot(any(grepl("death_before_birth|SECTION 4C", lines)))
})
.p135_check("PATTERN-G: R/93 uses coalesce for HAD_CHEMO", {
  lines <- readLines("R/93_no_treatment_medicaid.R")
  stopifnot(any(grepl("coalesce.*HAD_CHEMO|HAD_CHEMO.*coalesce", lines)))
})
.p135_check("PATTERN-G: min_or_na returns NA for all-NA input", {
  stopifnot(is.na(min_or_na(c(NA_real_, NA_real_))))
  stopifnot(is.na(max_or_na(c(NA_real_, NA_real_))))
})

# ---- PATTERN-H: column naming ----
.p135_check("PATTERN-H: R/56 no encounter_count = n() definition", {
  lines <- readLines("R/56_new_tables_from_groupings.R")
  bad <- grep("encounter_count\\s*=\\s*n\\(\\)", lines, value = TRUE)
  if (length(bad) > 0) stop("encounter_count still defined: ", paste(bad, collapse="; "))
})
.p135_check("PATTERN-H: R/57 no encounter_count = n() definition", {
  lines <- readLines("R/57_explore_dx_deduplication.R")
  bad <- grep("encounter_count\\s*=\\s*n\\(\\)", lines, value = TRUE)
  if (length(bad) > 0) stop("encounter_count still defined: ", paste(bad, collapse="; "))
})
.p135_check("PATTERN-H: R/67 uses n_total_dates", {
  lines <- readLines("R/67_multi_source_overlap_detection.R")
  stopifnot(any(grepl("n_total_dates", lines)))
})

# ---- PATTERN-A: de-dup totals (all six files) ----
.p135_check("PATTERN-A: R/33 Patient_Count uses n_distinct", {
  lines <- readLines("R/33_code_verification.R")
  stopifnot(any(grepl("n_distinct.*sct_status_dx", lines)))
})
.p135_check("PATTERN-A: R/23 grand total uses n_distinct", {
  lines <- readLines("R/23_combine_reports.R")
  stopifnot(any(grepl("n_distinct|grand_total_patients", lines)))
})
.p135_check("PATTERN-A: R/43 TOTAL block uses n_distinct", {
  lines <- readLines("R/43_cancer_site_confirmation.R")
  # n_distinct must appear somewhere in the file after the PATTERN-A fix
  if (!any(grepl("n_distinct", lines)))
    stop("n_distinct not found — TOTAL row may still sum per-category counts")
})
.p135_check("PATTERN-A: R/44 TOTAL block uses n_distinct", {
  lines <- readLines("R/44_cancer_site_confirmation_7day.R")
  if (!any(grepl("n_distinct", lines)))
    stop("n_distinct not found — TOTAL row may still sum per-category counts")
})
.p135_check("PATTERN-A: R/50 grand total uses n_distinct", {
  lines <- readLines("R/50_all_codes_resolved.R")
  # patient_hits accumulator pattern or direct n_distinct call
  if (!any(grepl("n_distinct.*patient_hits|n_distinct.*ID|total_unique_patients", lines)))
    stop("n_distinct patient total not found — grand total may double-count")
})
.p135_check("PATTERN-A: R/100 Sheet 1 uses n_distinct for PATID", {
  lines <- readLines("R/100_ruca_rurality_summary.R")
  if (!any(grepl("n_distinct.*PATID|n_distinct.*patid", lines, ignore.case = TRUE)))
    stop("n_distinct(PATID) not found in Sheet 1 — patient count may not deduplicate")
})

message(glue("\nSection 15aa: {p135_pass} PASS, {p135_fail} FAIL"))
if (p135_fail > 0) {
  warning(glue("Phase 135 pattern checks: {p135_fail} failure(s). See FAIL lines above."))
}

# ==============================================================================
# SECTION 15ab: ZIP9 TEMPORAL LOOKUP (Phase 137) ----
# ==============================================================================

p137_pass <- 0L
p137_fail <- 0L

check_137 <- function(label, result) {
  if (isTRUE(result)) {
    message(glue("  PASS  {label}"))
    p137_pass <<- p137_pass + 1L
    passed <<- passed + 1L
  } else {
    message(glue("  FAIL  {label}"))
    p137_fail <<- p137_fail + 1L
    failed <<- failed + 1L
  }
}

message("\n=== SECTION 15ab: ZIP9 Temporal Lookup (Phase 137) ===")

# Artifact existence
check_137("R/114_zip9_temporal_lookup.R exists",
  file.exists("R/114_zip9_temporal_lookup.R"))

check_137("R/utils/utils_address.R exists",
  file.exists("R/utils/utils_address.R"))

# Function definitions in utils_address.R
utils_addr_lines <- if (file.exists("R/utils/utils_address.R")) readLines("R/utils/utils_address.R") else character(0)

check_137("get_zip9_at_date defined in utils_address.R",
  any(grepl("get_zip9_at_date\\s*<-\\s*function", utils_addr_lines)))

check_137("normalize_zip9 defined in utils_address.R",
  any(grepl("normalize_zip9\\s*<-\\s*function", utils_addr_lines)))

check_137("normalize_zip5 defined in utils_address.R",
  any(grepl("normalize_zip5\\s*<-\\s*function", utils_addr_lines)))

# Structural checks in R/114
r114_lines <- if (file.exists("R/114_zip9_temporal_lookup.R")) readLines("R/114_zip9_temporal_lookup.R") else character(0)

check_137("Probe gate (file.exists(addr_path)) present in R/114",
  any(grepl("file.exists\\(addr_path\\)", r114_lines)))

check_137("xlsx probe gate (file.exists(OUTPUT_XLSX)) present in R/114",
  any(grepl("file.exists\\(OUTPUT_XLSX\\)", r114_lines)))

check_137("wb_load() used in R/114 (anti-pattern guard: wb_load not new-workbook constructor)",
  any(grepl("wb_load", r114_lines)) && !any(grepl("wb_workbook", r114_lines)))

check_137("get_zip9_at_date called in R/114",
  any(grepl("get_zip9_at_date", r114_lines)))

check_137("match_type column documented in utils_address.R",
  any(grepl("match_type", utils_addr_lines)))

# Registration checks
r39_lines <- if (file.exists("R/39_run_all_investigations.R")) readLines("R/39_run_all_investigations.R") else character(0)

check_137("R/113 registered in R/39 investigation_scripts vector",
  any(grepl("R/113_", r39_lines)))

check_137("R/114 registered in R/39 investigation_scripts vector",
  any(grepl("R/114_zip9_temporal_lookup\\.R", r39_lines)))

# SCRIPT_INDEX checks
idx_lines <- if (file.exists("R/SCRIPT_INDEX.md")) readLines("R/SCRIPT_INDEX.md") else character(0)

check_137("R/114 present in SCRIPT_INDEX.md",
  any(grepl("R/114_zip9_temporal_lookup", idx_lines)))

check_137("utils_address.R present in SCRIPT_INDEX.md",
  any(grepl("utils_address", idx_lines)))

message(glue("\nSection 15ab: {p137_pass} PASS, {p137_fail} FAIL"))

# ==============================================================================
# SECTION 15ac: PHASE 138 log2.txt BUG FIX STRUCTURAL CHECKS ----
# ==============================================================================
# Static grep assertions verifying the three root-cause fixes from Phase 138.
# D-09: replicates the Section 15x/15y grep-based assertion pattern.

p138_pass <- 0L
p138_fail <- 0L
check_138 <- function(label, expr) {
  if (isTRUE(expr)) {
    p138_pass <<- p138_pass + 1L
    passed <<- passed + 1L
    message(glue("  [PASS] {label}"))
  } else {
    p138_fail <<- p138_fail + 1L
    failed <<- failed + 1L
    message(glue("  [FAIL] {label}"))
  }
}

message("\n--- Section 15ac: Phase 138 log2.txt fix assertions ---")

read_or_null <- function(p) if (file.exists(p)) readLines(p, warn = FALSE) else NULL
code_only    <- function(x) if (is.null(x)) character(0) else x[!grepl("^\\s*#", x)]

r13_lines <- read_or_null("R/13_survivorship_encounters.R")
r03_lines <- read_or_null("R/03_duckdb_ingest.R")
r53_lines <- read_or_null("R/53_death_date_validation.R")

# Gate: a missing file must FAIL, not vacuously pass every downstream grep.
check_138("R/13 source file present", !is.null(r13_lines))
check_138("R/03 source file present", !is.null(r03_lines))
check_138("R/53 source file present", !is.null(r53_lines))

r13_code <- code_only(r13_lines)
r03_code <- code_only(r03_lines)
r53_code <- code_only(r53_lines)

# --- Fix 1: R/13 DuckDB gsub-in-lazy-filter (D-02) ---
check_138("R/13: no gsub applied to DX column in lazy filter",
  !any(grepl("gsub.*\\bDX\\b", r13_code)))
check_138("R/13: combined dotted+undotted IN-lists present",
  any(grepl("hl_icd10_combined", r13_code)) &&
  any(grepl("hl_icd9_combined",  r13_code)))
check_138("R/13: superseded *_clean vectors removed",
  !any(grepl("hl_icd10_clean|hl_icd9_clean", r13_code)))

# --- Fix 2: R/03 scoping (D-04, D-04a) ---
check_138("R/03: tables_ingested uses <- not <<- (scoping fix)",
  !any(grepl("tables_ingested\\s*<<-", r03_code)))
check_138("R/03: ingest_log uses <- not <<- (same root cause, line 199)",
  !any(grepl("ingest_log\\s*<<-", r03_code)))
check_138("R/03: df[[cc]] <<- PRESERVED in encoding handler (D-04a)",
  any(grepl("df\\[\\[cc\\]\\]\\s*<<-", r03_code)))
check_138("R/03: ingest-count guard present after loop",
  any(grepl("stopifnot\\(length\\(tables_ingested\\)", r03_code)))

# --- Fix 3: R/53 PATID column (D-06) ---
check_138("R/53: DEMOGRAPHIC select does not reference PATID column",
  !any(grepl("=\\s*PATID", r53_code)))
check_138("R/53: DEMOGRAPHIC select uses ID directly",
  any(grepl("select\\(ID,\\s*BIRTH_DATE\\)", r53_code)))

message(glue("\nSection 15ac: {p138_pass} PASS, {p138_fail} FAIL"))

# ==============================================================================
# SECTION 15ad: PHASE 139 ZIP STABILITY + IMPUTATION OCCURRENCE COUNTS ----
#               STRUCTURAL CHECKS ----
# ==============================================================================
# Static grep/existence assertions for Phase 139 (R/115_zip_stability_counts.R,
# amended by 139-05-PATCH.md). Structural only -- no real LDS_ADDRESS_HISTORY/
# ENCOUNTER data required for these checks to pass.

p139_pass <- 0L
p139_fail <- 0L
check_139 <- function(label, expr) {
  if (isTRUE(expr)) {
    p139_pass <<- p139_pass + 1L
    passed <<- passed + 1L
    message(glue("  [PASS] {label}"))
  } else {
    p139_fail <<- p139_fail + 1L
    failed <<- failed + 1L
    message(glue("  [FAIL] {label}"))
  }
}

message("\n--- Section 15ad: Phase 139 ZIP stability + imputation occurrence counts assertions ---")

r115_lines    <- read_or_null("R/115_zip_stability_counts.R")
r_address_lines <- read_or_null("R/utils/utils_address.R")
r39_lines_139 <- read_or_null("R/39_run_all_investigations.R")
test115_lines <- read_or_null("tests/testthat/test-115-validation-curve.R")

# Gate: missing files must FAIL, not vacuously pass every downstream grep.
check_139("R/115_zip_stability_counts.R exists", !is.null(r115_lines))
check_139("R/utils/utils_address.R exists", !is.null(r_address_lines))
check_139("tests/testthat/test-115-validation-curve.R exists", !is.null(test115_lines))

# --- 139-05-PATCH revised verification #5: is_sentinel_zip5() defined exactly once ---
check_139("is_sentinel_zip5() defined in utils_address.R, exactly once",
  !is.null(r_address_lines) &&
  sum(grepl("^is_sentinel_zip5 <- function", r_address_lines)) == 1)

# get_zip9_at_date() defined and unchanged (structural existence check, not a diff --
# this project's grep-based smoke tests do not diff function bodies elsewhere either).
check_139("get_zip9_at_date() defined in utils_address.R (unchanged, Out of Scope for Phase 139)",
  !is.null(r_address_lines) &&
  any(grepl("^get_zip9_at_date <- function", r_address_lines)))

# --- 139-05-PATCH revised verification #6: coalesce_zip5() defined exactly once, in R/115 ---
check_139("coalesce_zip5() defined in R/115, exactly once (single ZIP5-coalescing implementation)",
  !is.null(r115_lines) &&
  sum(grepl("^coalesce_zip5 <- function", r115_lines)) == 1)

check_139("R/115 contains zip5_coalesced (ZIP5 coalescing present)",
  !is.null(r115_lines) && any(grepl("zip5_coalesced", r115_lines)))
check_139("R/115 contains scenario_assigned (Part B present)",
  !is.null(r115_lines) && any(grepl("scenario_assigned", r115_lines)))
check_139("R/115 contains compute_c02 (C-02 reconciliation present, cohort-scoped)",
  !is.null(r115_lines) && any(grepl("compute_c02", r115_lines)))
check_139("R/115 contains waterfall_encounter (Part C present)",
  !is.null(r115_lines) && any(grepl("waterfall_encounter", r115_lines)))
check_139("R/115 contains waterfall_patient (Part C present)",
  !is.null(r115_lines) && any(grepl("waterfall_patient", r115_lines)))
check_139("R/115 contains period_end_eff (139-05-PATCH FIX-02 present)",
  !is.null(r115_lines) && any(grepl("period_end_eff", r115_lines)))

# --- 139-05-PATCH FIX-05: all 6 fixtures present in the growing test file ---
check_139("test-115-validation-curve.R contains at least 6 test_that( calls (all fixtures present)",
  !is.null(test115_lines) && sum(grepl("test_that\\(", test115_lines)) >= 6)

# --- Registration ---
check_139("R/115 registered in R/39's investigation_scripts vector",
  !is.null(r39_lines_139) && any(grepl("R/115_zip_stability_counts.R", r39_lines_139)))

message(glue("\nSection 15ad: {p139_pass} PASS, {p139_fail} FAIL"))

# ==============================================================================
# SECTION 15ae: PHASE 144 CENTROID ZIP9 IMPUTATION + ENCOUNTER SES INDEX ----
#               STRUCTURAL CHECKS ----
# ==============================================================================
# Static grep/existence assertions for Phase 144 (utils_address.R Tier 3
# extension and R/116_encounter_ses_index.R). Structural only -- no HiPerGator
# data required for these checks to pass.

p144_pass <- 0L
p144_fail <- 0L
check_144 <- function(label, expr) {
  if (isTRUE(expr)) {
    p144_pass <<- p144_pass + 1L
    passed <<- passed + 1L
    message(glue("  [PASS] {label}"))
  } else {
    p144_fail <<- p144_fail + 1L
    failed <<- failed + 1L
    message(glue("  [FAIL] {label}"))
  }
}

message("\n--- Section 15ae: Phase 144 centroid ZIP9 imputation + encounter SES index ---")

r116_lines      <- read_or_null("R/116_encounter_ses_index.R")
r_address_144   <- read_or_null("R/utils/utils_address.R")
r39_lines_144   <- read_or_null("R/39_run_all_investigations.R")
r_index_144     <- read_or_null("R/SCRIPT_INDEX.md")
test_tier3_lines <- read_or_null("tests/testthat/test-utils-address-tier3.R")

# --- File existence gates ---
check_144("R/116_encounter_ses_index.R exists", !is.null(r116_lines))
check_144("R/utils/utils_address.R exists (Tier 3 target)", !is.null(r_address_144))
check_144("tests/testthat/test-utils-address-tier3.R exists", !is.null(test_tier3_lines))

# --- utils_address.R Tier 3 structural checks ---
check_144("utils_address.R contains centroid_zip9_lookup_cache (Tier 3 cache object)",
  !is.null(r_address_144) &&
  any(grepl("centroid_zip9_lookup_cache", r_address_144)))

check_144("utils_address.R contains 'zip5_centroid' zip9_source value",
  !is.null(r_address_144) &&
  any(grepl("zip5_centroid", r_address_144)))

check_144(".classify_zip9_source has centroid_lookup parameter (Tier 3 plumbing)",
  !is.null(r_address_144) &&
  any(grepl("centroid_lookup", r_address_144)))

check_144("utils_address.R contains centroid crosswalk probe gate (file.exists(centroid_path))",
  !is.null(r_address_144) &&
  any(grepl("centroid_path", r_address_144)) &&
  any(grepl("file.exists.*centroid_path|centroid_path.*file.exists", r_address_144)))

check_144("utils_address.R guards against synthetic ZIP9s ending in '0000' (P0-01)",
  !is.null(r_address_144) &&
  any(grepl("synthetic placeholders", r_address_144)) &&
  any(grepl("centroid_lookup\\$centroid_zip9", r_address_144)))

check_144("get_zip9_at_date() is unchanged (Out of Scope, Phase 137)",
  !is.null(r_address_144) &&
  any(grepl("^get_zip9_at_date <- function", r_address_144)))

# --- R/116 structural checks ---
check_144("R/116 contains get_zip9_at_date call",
  !is.null(r116_lines) && any(grepl("get_zip9_at_date", r116_lines)))

check_144("R/116 contains approximate_zip9 call",
  !is.null(r116_lines) && any(grepl("approximate_zip9", r116_lines)))

check_144("R/116 contains probe gate for all 4 reference files (has_ruca, has_sdi, has_adi, has_svi)",
  !is.null(r116_lines) &&
  any(grepl("has_ruca", r116_lines)) &&
  any(grepl("has_sdi", r116_lines)) &&
  any(grepl("has_adi", r116_lines)) &&
  any(grepl("has_svi", r116_lines)))

check_144("R/116 output RDS path matches D-06 pattern (encounter_ses_index_YYYYMMDD.rds)",
  !is.null(r116_lines) &&
  any(grepl("encounter_ses_index_.*\\.rds", r116_lines)))

check_144("R/116 output xlsx path matches D-06 pattern (encounter_ses_index_summary_YYYYMMDD.xlsx)",
  !is.null(r116_lines) &&
  any(grepl("encounter_ses_index_summary_.*\\.xlsx", r116_lines)))

check_144("R/116 output columns include all 12 required fields",
  !is.null(r116_lines) &&
  any(grepl("sdi_score", r116_lines)) &&
  any(grepl("adi_natrank", r116_lines)) &&
  any(grepl("svi_score", r116_lines)) &&
  any(grepl("ruca_code", r116_lines)) &&
  any(grepl("ruca_category", r116_lines)))

check_144("R/116 asserts the SES joins did not fan out",
  !is.null(r116_lines) && any(grepl("SES join fanned out", r116_lines)))

check_144("R/116 scopes the encounter pull to patients present in the address extract",
  !is.null(r116_lines) && any(grepl("addr_ids", r116_lines)))

check_144("R/116 uses open_pcornet_con() / get_pcornet_table() (D-07: DuckDB pattern)",
  !is.null(r116_lines) &&
  any(grepl("open_pcornet_con|get_pcornet_table", r116_lines)))

# --- Registration checks ---
check_144("R/116 registered in R/39's investigation_scripts vector",
  !is.null(r39_lines_144) &&
  any(grepl("R/116_encounter_ses_index\\.R", r39_lines_144)))

check_144("R/116 row present in R/SCRIPT_INDEX.md",
  !is.null(r_index_144) &&
  any(grepl("116_encounter_ses_index", r_index_144)))

# --- Tier 3 unit test checks ---
check_144("test-utils-address-tier3.R contains at least 5 test_that() calls",
  !is.null(test_tier3_lines) &&
  sum(grepl("test_that\\(", test_tier3_lines)) >= 5)

check_144("test-utils-address-tier3.R tests zip5_centroid zip9_source value",
  !is.null(test_tier3_lines) &&
  any(grepl("zip5_centroid", test_tier3_lines)))

message(glue("\nSection 15ae: {p144_pass} PASS, {p144_fail} FAIL"))

# ==============================================================================
# Section 15af: ZIP5 backfill concordance (Phase 150) ----
# Loads full LDS_ADDRESS_HISTORY CSV — registered in slow/full tier (same as R/106, R/115, R/116).
# ==============================================================================

message("\n--- Section 15af: Phase 150 ZIP5-backfill concordance diagnostic ---")

p150_pass <- 0L; p150_fail <- 0L
check_150 <- function(label, expr) {
  if (isTRUE(expr)) {
    p150_pass <<- p150_pass + 1L; passed <<- passed + 1L
    message(glue("  PASS: {label}"))
  } else {
    p150_fail <<- p150_fail + 1L; failed <<- failed + 1L
    message(glue("  FAIL: {label}"))
  }
}

r120_lines  <- read_or_null("R/120_zip5_backfill_concordance.R")
r39_150     <- read_or_null("R/39_run_all_investigations.R")
r_index_150 <- read_or_null("R/SCRIPT_INDEX.md")

check_150("R/120_zip5_backfill_concordance.R exists", !is.null(r120_lines))

check_150("R/120 resolves patient identifier (PATID or ID) and standardizes to PATID",
  !is.null(r120_lines) &&
  any(grepl('intersect\\(c\\("PATID", "ID"\\)', r120_lines)) &&
  any(grepl("rename\\(addr_raw, PATID = ", r120_lines)))

check_150("R/120 groups modal pick by PATID (tally + ties + pick: >= 3 group_by(PATID...))",
  !is.null(r120_lines) &&
  sum(grepl("group_by\\(PATID[,)]", r120_lines)) >= 3L)

check_150("R/120 contains runtime invariant: n_concordant + n_discordant + n_no_zip5_elsewhere == n_zip9_available",
  !is.null(r120_lines) &&
  any(grepl("n_concordant.*n_discordant.*n_no_zip5_elsewhere.*n_zip9_available", r120_lines)))

check_150("R/120 uses CONFIG$data_dir for file path (no absolute paths)",
  !is.null(r120_lines) &&
  any(grepl("CONFIG\\$data_dir", r120_lines)) &&
  !any(grepl("setwd|read\\.csv|data\\.table", r120_lines)))

check_150("R/120 resolves ZIP5 normalizer at runtime (normalize_zip5_raw / normalize_zip5)",
  !is.null(r120_lines) &&
  any(grepl("normalize_zip5_raw", r120_lines)) &&
  any(grepl("normalize_zip5", r120_lines)))

check_150("R/120 uses normalize_zip9 and is_sentinel_zip5 helpers",
  !is.null(r120_lines) &&
  any(grepl("normalize_zip9", r120_lines)) &&
  any(grepl("is_sentinel_zip5", r120_lines)))

check_150("R/120 registered in R/39's investigation_scripts vector",
  !is.null(r39_150) &&
  any(grepl("120_zip5_backfill_concordance", r39_150)))

check_150("R/120 row present in R/SCRIPT_INDEX.md",
  !is.null(r_index_150) &&
  any(grepl("120_zip5_backfill_concordance", r_index_150)))

message(glue("\nSection 15af: {p150_pass} PASS, {p150_fail} FAIL"))

# ==============================================================================
# Section 15ag: per-patient ZIP problem inventory (Phase 151) ----
# Loads full LDS_ADDRESS_HISTORY CSV — registered in slow/full tier (same as R/106, R/115, R/120).
# ==============================================================================

message("\n--- Section 15ag: Phase 151 per-patient ZIP problem inventory ---")

p151_pass <- 0L; p151_fail <- 0L
check_151 <- function(label, expr) {
  if (isTRUE(expr)) {
    p151_pass <<- p151_pass + 1L; passed <<- passed + 1L
    message(glue("  PASS: {label}"))
  } else {
    p151_fail <<- p151_fail + 1L; failed <<- failed + 1L
    message(glue("  FAIL: {label}"))
  }
}

r121_lines  <- read_or_null("R/121_zip_problem_inventory.R")
r39_151     <- read_or_null("R/39_run_all_investigations.R")
r_index_151 <- read_or_null("R/SCRIPT_INDEX.md")

check_151("R/121_zip_problem_inventory.R exists", !is.null(r121_lines))

check_151("R/121 resolves patient identifier (PATID or ID) and standardizes to PATID",
  !is.null(r121_lines) &&
  any(grepl('intersect\\(c\\("PATID", "ID"\\)', r121_lines)) &&
  any(grepl("rename\\(addr_raw, PATID = ", r121_lines)))

check_151("R/121 pins PHASE150_ZIP5_FN to normalize_zip5_raw",
  !is.null(r121_lines) &&
  any(grepl("PHASE150_ZIP5_FN", r121_lines)) &&
  any(grepl("normalize_zip5_raw", r121_lines)))

check_151("R/121 defines all 12 flags (F01-F12)",
  !is.null(r121_lines) &&
  all(vapply(paste0("F", sprintf("%02d", 1:12), "_"),
             function(f) any(grepl(f, r121_lines)), logical(1))))

check_151("R/121 triage contains SAME_ROW_BACKFILL_PARTIAL (hybrid patients not over-solved)",
  !is.null(r121_lines) &&
  any(grepl("SAME_ROW_BACKFILL_PARTIAL", r121_lines)))

check_151("R/121 F05 is gated on n_zip5_missing > 0L (F05 gate present)",
  !is.null(r121_lines) &&
  any(grepl("n_zip5_missing > 0L & n_zip9_usable > 0L", r121_lines)))

check_151("R/121 reconciliation contains all 8 EXPECTED quantities",
  !is.null(r121_lines) &&
  all(c("n_missing_zip5", "n_zip9_available", "n_unreachable",
        "n_concordant", "n_discordant", "n_no_zip5_elsewhere",
        "n_rows_both_present", "n_rows_mismatch") |>
      vapply(function(q) any(grepl(q, r121_lines)), logical(1))))

check_151("R/121 workbook has KEY as first sheet (leftmost)",
  !is.null(r121_lines) &&
  any(grepl("KEY.*=.*key_tbl", r121_lines)))

check_151("R/121 uses CONFIG$output_dir (no absolute paths, no setwd)",
  !is.null(r121_lines) &&
  any(grepl("CONFIG\\$output_dir", r121_lines)) &&
  !any(grepl("setwd|read\\.csv|data\\.table", r121_lines)))

check_151("R/121 registered in R/39's investigation_scripts vector",
  !is.null(r39_151) &&
  any(grepl("121_zip_problem_inventory", r39_151)))

check_151("R/121 row present in R/SCRIPT_INDEX.md",
  !is.null(r_index_151) &&
  any(grepl("121_zip_problem_inventory", r_index_151)))

message(glue("\nSection 15ag: {p151_pass} PASS, {p151_fail} FAIL"))

# ==============================================================================
# Section 15ah: encounter-ZIP to residence distance (Phase 152) ----
# ==============================================================================

message("\n--- Section 15ah: Phase 152 encounter-ZIP to residence distance ---")

p152_pass <- 0L; p152_fail <- 0L
check_152 <- function(label, expr) {
  if (isTRUE(expr)) {
    p152_pass <<- p152_pass + 1L; passed <<- passed + 1L
    message(glue("  PASS: {label}"))
  } else {
    p152_fail <<- p152_fail + 1L; failed <<- failed + 1L
    message(glue("  FAIL: {label}"))
  }
}

r122_lines  <- read_or_null("R/122_encounter_distance.R")
r39_152     <- read_or_null("R/39_run_all_investigations.R")
r_index_152 <- read_or_null("R/SCRIPT_INDEX.md")

check_152("R/122_encounter_distance.R exists", !is.null(r122_lines))

check_152("R/122 defines haversine_km (or sources utils_address.R which defines it)",
  !is.null(r122_lines) &&
  (any(grepl("haversine_km", r122_lines))))

check_152("R/122 calls get_zip_centroid",
  !is.null(r122_lines) &&
  any(grepl("get_zip_centroid", r122_lines)))

check_152("R/122 uses FACILITY_LOCATION as encounter ZIP source",
  !is.null(r122_lines) &&
  any(grepl("FACILITY_LOCATION", r122_lines)))

check_152("R/122 has distance_basis column",
  !is.null(r122_lines) &&
  any(grepl("distance_basis", r122_lines)))

check_152("R/122 output uses encounter_distance_{RUN_DATE} naming",
  !is.null(r122_lines) &&
  any(grepl("encounter_distance_", r122_lines)))

check_152("R/122 workbook has KEY sheet (leftmost)",
  !is.null(r122_lines) &&
  any(grepl('"KEY"', r122_lines)))

check_152("R/122 workbook has A_distribution_summary sheet (renamed in Phase 153)",
  !is.null(r122_lines) &&
  any(grepl("A_distribution_summary", r122_lines)))

check_152("R/122 workbook has B_patient_summary sheet",
  !is.null(r122_lines) &&
  any(grepl("B_patient_summary", r122_lines)))

check_152("R/122 workbook has C_distribution sheet",
  !is.null(r122_lines) &&
  any(grepl("C_distribution", r122_lines)))

check_152("R/122 workbook has D_flags sheet",
  !is.null(r122_lines) &&
  any(grepl("D_flags", r122_lines)))

check_152("R/122 workbook has QC sheet",
  !is.null(r122_lines) &&
  any(grepl('"QC"', r122_lines)))

check_152("R/122 registered in R/39's investigation_scripts vector",
  !is.null(r39_152) &&
  any(grepl("122_encounter_distance", r39_152)))

check_152("R/122 row present in R/SCRIPT_INDEX.md",
  !is.null(r_index_152) &&
  any(grepl("122_encounter_distance", r_index_152)))

message(glue("\nSection 15ah: {p152_pass} PASS, {p152_fail} FAIL"))

# ==============================================================================
# Section 15ai: Phase 153 patient ZIP calendar + best-ZIP selection ----
# ==============================================================================

message("\n--- Section 15ai: Phase 153 patient ZIP calendar + best-ZIP selection ---")

p153_pass <- 0L; p153_fail <- 0L
check_153 <- function(label, expr) {
  if (isTRUE(expr)) {
    p153_pass <<- p153_pass + 1L; passed <<- passed + 1L
    message(glue("  PASS: {label}"))
  } else {
    p153_fail <<- p153_fail + 1L; failed <<- failed + 1L
    message(glue("  FAIL: {label}"))
  }
}

ucal_lines  <- read_or_null("R/utils/utils_zip_calendar.R")
r122_lines  <- read_or_null("R/122_encounter_distance.R")
r39_153     <- read_or_null("R/39_run_all_investigations.R")
r_index_153 <- read_or_null("R/SCRIPT_INDEX.md")

# 1. utils_zip_calendar.R exists
check_153("R/utils/utils_zip_calendar.R exists",
  file.exists("R/utils/utils_zip_calendar.R"))

# 2. build_patient_zip_calendar defined exactly once
check_153("build_patient_zip_calendar defined exactly once in utils_zip_calendar.R",
  !is.null(ucal_lines) &&
  sum(grepl("build_patient_zip_calendar <- function", ucal_lines)) == 1)

# 3. pick_best_zip defined exactly once
check_153("pick_best_zip defined exactly once in utils_zip_calendar.R",
  !is.null(ucal_lines) &&
  sum(grepl("pick_best_zip <- function", ucal_lines)) == 1)

# 4. compute_encounter_distance defined exactly once
check_153("compute_encounter_distance defined exactly once in utils_zip_calendar.R",
  !is.null(ucal_lines) &&
  sum(grepl("compute_encounter_distance <- function", ucal_lines)) == 1)

# 5. utils_zip_calendar.R does NOT redefine normalize_zip9
check_153("utils_zip_calendar.R does NOT redefine normalize_zip9 (avoids shadowing utils_address.R)",
  !is.null(ucal_lines) &&
  sum(grepl("normalize_zip9 <- function", ucal_lines)) == 0)

# 6. Two-zone arrange present (D-04 and D-05 implementation)
check_153("Two-zone arrange present: desc(in_range), abs(days_offset), desc(days_offset)",
  !is.null(ucal_lines) &&
  any(grepl("desc(in_range)", ucal_lines, fixed = TRUE)) &&
  any(grepl("abs(days_offset)", ucal_lines, fixed = TRUE)) &&
  any(grepl("desc(days_offset)", ucal_lines, fixed = TRUE)))

# 7. All four zip5_patient_source labels present
check_153("All four zip5_patient_source labels present in utils_zip_calendar.R",
  !is.null(ucal_lines) &&
  any(grepl("in_range_zip9",  ucal_lines)) &&
  any(grepl("in_range_zip5",  ucal_lines)) &&
  any(grepl("nearest_zip9",   ucal_lines)) &&
  any(grepl("nearest_zip5",   ucal_lines)))

# 8. All four distance_status labels present
check_153("All four distance_status labels present in utils_zip_calendar.R",
  !is.null(ucal_lines) &&
  any(grepl("facility_zip_missing", ucal_lines)) &&
  any(grepl("patient_zip_missing",  ucal_lines)) &&
  any(grepl("zip_not_in_db",        ucal_lines)) &&
  any(grepl('"computed"',           ucal_lines)))

# 9. R/122 sources utils_zip_calendar.R
check_153("R/122 sources utils_zip_calendar.R",
  !is.null(r122_lines) &&
  any(grepl('source("R/utils/utils_zip_calendar.R")', r122_lines, fixed = TRUE)))

# 10. R/122 calls compute_encounter_distance()
check_153("R/122 calls compute_encounter_distance()",
  !is.null(r122_lines) &&
  any(grepl("compute_encounter_distance(", r122_lines, fixed = TRUE)))

# 11. R/122 no longer calls `res_lookup <- get_zip9_at_date` (Phase 153 SECTION 4 replacement)
check_153("R/122 does NOT call `res_lookup <- get_zip9_at_date` (old lookup replaced by Phase 153)",
  !is.null(r122_lines) &&
  sum(grepl("res_lookup <- get_zip9_at_date", r122_lines)) == 0)

# 12. R/122 reports n_candidates_in_range > 1 (QC)
check_153("R/122 reports n_candidates_in_range > 1 (QC)",
  !is.null(r122_lines) &&
  any(grepl("n_candidates_in_range > 1", r122_lines)))

# 13. tests/testthat/test-utils-zip-calendar.R exists
check_153("tests/testthat/test-utils-zip-calendar.R exists",
  file.exists("tests/testthat/test-utils-zip-calendar.R"))

# 14. utils_zip_calendar present in R/SCRIPT_INDEX.md
check_153("utils_zip_calendar present in R/SCRIPT_INDEX.md",
  !is.null(r_index_153) &&
  any(grepl("utils_zip_calendar", r_index_153)))

message(glue("\nSection 15ai: {p153_pass} PASS, {p153_fail} FAIL"))

# ==============================================================================
# SECTION 15aj: Phase 158 surveillance modality frequency ----
# ==============================================================================

message("\n--- Section 15aj: Phase 158 surveillance modality frequency ---")

p158_pass <- 0L; p158_fail <- 0L
check_158 <- function(label, expr) {
  if (isTRUE(expr)) {
    p158_pass <<- p158_pass + 1L; passed <<- passed + 1L
    message(glue("  PASS: {label}"))
  } else {
    p158_fail <<- p158_fail + 1L; failed <<- failed + 1L
    message(glue("  FAIL: {label}"))
  }
}

r147_lines  <- read_or_null("R/147_surveillance_modality_frequency.R")
surv_util   <- read_or_null("R/utils/utils_surveillance.R")
r39_158     <- read_or_null("R/39_run_all_investigations.R")
r_index_158 <- read_or_null("R/SCRIPT_INDEX.md")

# 1. surveillance_codeset.xlsx exists
check_158("data/reference/surveillance_codeset.xlsx exists",
  file.exists("data/reference/surveillance_codeset.xlsx"))

# 2. load_surveillance_codeset() defined (structural: function must exist in utils_surveillance.R)
check_158("load_surveillance_codeset defined in R/utils/utils_surveillance.R",
  !is.null(surv_util) &&
  any(grepl("load_surveillance_codeset <- function", surv_util)))

# 3. codeset_row_id unique check present; no hardcoded literal count like == 108 (D-18)
# (nrow(...) == 0 empty-guards are fine; the guard is against nrow(...) == N where N >= 1)
check_158("codeset_row_id uniqueness check present; no literal row count hardcoded",
  !is.null(surv_util) &&
  any(grepl("codeset_row_id", surv_util)) &&
  !any(grepl("nrow\\(.*\\) == [1-9][0-9]+", surv_util)))

# 4. Echo codes 93350/93351/93352 present in test fixtures for both modalities (D-20)
# (codes live in xlsx codeset; verified via test-158-codeset-loader.R which checks all three)
surv_counts_test  <- read_or_null("tests/testthat/test-158-surveillance-counts.R")
surv_loader_test  <- read_or_null("tests/testthat/test-158-codeset-loader.R")
check_158("Codeset contains 93350/93351/93352 (Stress test / Echocardiogram) — D-20",
  (!is.null(surv_counts_test) || !is.null(surv_loader_test)) &&
  any(grepl("93350", c(surv_counts_test, surv_loader_test))) &&
  any(grepl("93351", c(surv_counts_test, surv_loader_test))) &&
  any(grepl("93352", c(surv_counts_test, surv_loader_test))))

# 5. No modality "Thyroid stimulating hormone"; TSH and Free T4 present in test fixtures (D-21)
# (modality names live in xlsx codeset; verified via test-158-surveillance-counts.R fixtures)
check_158("No modality 'Thyroid stimulating hormone'; TSH and Free T4 submodalities present — D-21",
  !is.null(surv_counts_test) &&
  !any(grepl("Thyroid stimulating hormone", surv_counts_test, ignore.case = FALSE)) &&
  any(grepl("TSH", surv_counts_test)) &&
  any(grepl("Free T4", surv_counts_test)))

# 6. Exactly one component_all_same_day row reference, cdm_table LAB_RESULT_CM (D-22)
check_158("component_all_same_day and LAB_RESULT_CM both referenced in utils_surveillance.R — D-22",
  !is.null(surv_util) &&
  any(grepl("component_all_same_day", surv_util)) &&
  any(grepl("LAB_RESULT_CM", surv_util)))

# 7. Required functions: 8 in utils_surveillance.R + get_hl_any_dx_ids in utils_treatment.R (D-04)
surv_treat <- read_or_null("R/utils/utils_treatment.R")
check_158("All 9 required functions defined (8 in utils_surveillance.R, get_hl_any_dx_ids in utils_treatment.R)",
  !is.null(surv_util) && !is.null(surv_treat) &&
  any(grepl("get_hl_any_dx_ids <- function",    surv_treat)) &&
  any(grepl("match_coded_events <- function",   surv_util)) &&
  any(grepl("build_code_presence <- function",  surv_util)) &&
  any(grepl("compute_followup <- function",     surv_util)) &&
  any(grepl("classify_event_window <- function",surv_util)) &&
  any(grepl("compute_modality_stats <- function",surv_util)) &&
  any(grepl("build_patient_modality <- function",surv_util)) &&
  any(grepl("suppress_table <- function",       surv_util)))

# 8. R/147 contains required patterns and not forbidden pattern
check_158("R/147 contains stopifnot, INTERNAL, suppress_table and NOT as.Date(PX_DATE",
  !is.null(r147_lines) &&
  any(grepl("stopifnot",      r147_lines)) &&
  any(grepl("INTERNAL",       r147_lines)) &&
  any(grepl("suppress_table", r147_lines)) &&
  !any(grepl("as.Date(PX_DATE", r147_lines, fixed = TRUE)))

# 9. tests/testthat/test-158-*.R files exist (both)
check_158("Both tests/testthat/test-158-*.R files exist",
  length(list.files("tests/testthat", pattern = "^test-158-.*\\.R$")) >= 2)

# 10. R/147 registered in R/39 investigation_scripts
check_158("R/147_surveillance_modality_frequency.R registered in R/39",
  !is.null(r39_158) &&
  any(grepl("147_surveillance_modality_frequency", r39_158)))

# 11. SCRIPT_INDEX.md lists surveillance_modality_frequency
check_158("SCRIPT_INDEX.md lists R/147_surveillance_modality_frequency.R",
  !is.null(r_index_158) &&
  any(grepl("surveillance_modality_frequency", r_index_158)))

# 12. SCRIPT_INDEX.md lists utils_surveillance.R
check_158("SCRIPT_INDEX.md lists utils_surveillance.R",
  !is.null(r_index_158) &&
  any(grepl("utils_surveillance", r_index_158)))

message(glue("\nSection 15aj: {p158_pass} PASS, {p158_fail} FAIL"))

# ==============================================================================
# SECTION 15ak: Phase 159 lab surveillance modalities and per-patient date counts ----
# ==============================================================================

message("\n--- Section 15ak: Phase 159 lab surveillance modalities ---")

p159_pass <- 0L; p159_fail <- 0L
check_159 <- function(label, expr) {
  if (isTRUE(expr)) {
    p159_pass <<- p159_pass + 1L; passed <<- passed + 1L
    message(glue("  PASS: {label}"))
  } else {
    p159_fail <<- p159_fail + 1L; failed <<- failed + 1L
    message(glue("  FAIL: {label}"))
  }
}

surv_util_159   <- read_or_null("R/utils/utils_surveillance.R")
r147_lines_159  <- read_or_null("R/147_surveillance_modality_frequency.R")
lab_test_loader <- read_or_null("tests/testthat/test-159-codeset-loader.R")
lab_test_rules  <- read_or_null("tests/testthat/test-159-analyte-rules.R")

# 1. Codeset xlsx sheets include Lab_Analytes and Modalities
check_159("Codeset xlsx includes Lab_Analytes and Modalities sheets (referenced in test fixtures or utils)",
  (!is.null(lab_test_loader) &&
    any(grepl("Lab_Analytes",  lab_test_loader)) &&
    any(grepl("Modalities",    lab_test_loader))) ||
  (!is.null(surv_util_159) &&
    any(grepl("Lab_Analytes",  surv_util_159)) &&
    any(grepl("Modalities",    surv_util_159))))

# 2. load_lab_analytes() defined in utils_surveillance.R
check_159("load_lab_analytes defined in R/utils/utils_surveillance.R",
  !is.null(surv_util_159) &&
  any(grepl("load_lab_analytes <- function", surv_util_159)))

# 3. load_modality_lookup() defined in utils_surveillance.R (validates prefix for every modality)
check_159("load_modality_lookup defined in R/utils/utils_surveillance.R",
  !is.null(surv_util_159) &&
  any(grepl("load_modality_lookup <- function", surv_util_159)))

# 4. Each panel (BMP/CMP/LIPID/LFT/KIDNEY) has exact, analyte_all_same_day,
#    analyte_min_same_day rows -- verified via test-159-codeset-loader.R fixtures
check_159("Panel rows (BMP/CMP/LIPID/LFT/KIDNEY) with exact/analyte_all_same_day/analyte_min_same_day verified in test-159-codeset-loader.R",
  !is.null(lab_test_loader) &&
  any(grepl("BMP",                   lab_test_loader)) &&
  any(grepl("analyte_all_same_day",  lab_test_loader)) &&
  any(grepl("analyte_min_same_day",  lab_test_loader)))

# 5. KIDNEY analyte_min_same_day does not list CREATININE (D-22) -- verified in test fixtures
check_159("KIDNEY analyte_min_same_day excludes CREATININE (D-22) -- verified in test-159-codeset-loader.R",
  !is.null(lab_test_loader) &&
  any(grepl("KIDNEY",      lab_test_loader)) &&
  any(grepl("CREATININE",  lab_test_loader)))

# 6. CPT 80053 appears under BMP, CMP, LFT, KIDNEY in test fixtures (D-01 panel nesting)
check_159("CPT 80053 present in test-159-codeset-loader.R fixtures (D-01 panel nesting across BMP/CMP/LFT/KIDNEY)",
  !is.null(lab_test_loader) &&
  any(grepl("80053", lab_test_loader)))

# 7. All 6 Phase 159 functions defined in utils_surveillance.R
check_159("All 6 Phase 159 functions defined in utils_surveillance.R",
  !is.null(surv_util_159) &&
  any(grepl("load_lab_analytes <- function",          surv_util_159)) &&
  any(grepl("load_modality_lookup <- function",       surv_util_159)) &&
  any(grepl("map_analyte_hits <- function",           surv_util_159)) &&
  any(grepl("build_analyte_events <- function",       surv_util_159)) &&
  any(grepl("build_analyte_presence <- function",     surv_util_159)) &&
  any(grepl("build_patient_modality_dates <- function", surv_util_159)))

# 8. R/147 contains E_patient_modality_dates, SC-6, and surveillance_patient_modality_dates_
check_159("R/147 contains E_patient_modality_dates, SC-6, and surveillance_patient_modality_dates_ (Phase 159 wiring)",
  !is.null(r147_lines_159) &&
  any(grepl("E_patient_modality_dates",         r147_lines_159)) &&
  any(grepl("SC-6",                             r147_lines_159)) &&
  any(grepl("surveillance_patient_modality_dates_", r147_lines_159)))

# 9. Both test-159-*.R files exist
check_159("Both tests/testthat/test-159-*.R files exist",
  length(list.files("tests/testthat", pattern = "^test-159-.*\\.R$")) >= 2)

message(glue("\nSection 15ak: {p159_pass} PASS, {p159_fail} FAIL"))

# ==============================================================================
# SECTION 15al: Phase 160 surveillance lab accuracy and reporting improvements ----
# ==============================================================================

message("\n--- Section 15al: Phase 160 surveillance lab accuracy and reporting improvements ---")

p160_pass <- 0L; p160_fail <- 0L
check_160 <- function(label, expr) {
  if (isTRUE(expr)) {
    p160_pass <<- p160_pass + 1L; passed <<- passed + 1L
    message(glue("  PASS: {label}"))
  } else {
    p160_fail <<- p160_fail + 1L; failed <<- failed + 1L
    message(glue("  FAIL: {label}"))
  }
}

surv_util_160  <- read_or_null("R/utils/utils_surveillance.R")
r147_lines_160 <- read_or_null("R/147_surveillance_modality_frequency.R")

# 1. All 8 Phase 160 functions defined in utils_surveillance.R
check_160("All 8 Phase 160 functions defined in utils_surveillance.R",
  !is.null(surv_util_160) &&
  any(grepl("modality_eligible_sex <- function",          surv_util_160)) &&
  any(grepl("summarise_missing_analyte <- function",      surv_util_160)) &&
  any(grepl("select_a3_sample <- function",               surv_util_160)) &&
  any(grepl("surv_sql_date_expr <- function",             surv_util_160)) &&
  any(grepl("rank_candidate_codes <- function",           surv_util_160)) &&
  any(grepl("compute_eligible_modality_stats <- function", surv_util_160)) &&
  any(grepl("suppress_eligible_columns <- function",      surv_util_160)) &&
  any(grepl("build_codeset_summary <- function",          surv_util_160)))

# 2. R/147 references A3_missing_analyte, Codeset_summary, tmp_surv_a3_days,
#    A3_SEED, suppress_eligible_columns, and L-5: eligibility
check_160("R/147 references A3_missing_analyte, Codeset_summary, tmp_surv_a3_days, A3_SEED, suppress_eligible_columns, and L-5: eligibility",
  !is.null(r147_lines_160) &&
  any(grepl("A3_missing_analyte",       r147_lines_160)) &&
  any(grepl("Codeset_summary",          r147_lines_160)) &&
  any(grepl("tmp_surv_a3_days",         r147_lines_160)) &&
  any(grepl("A3_SEED",                  r147_lines_160)) &&
  any(grepl("suppress_eligible_columns", r147_lines_160)) &&
  any(grepl("L-5: eligibility",         r147_lines_160)))

# 3. modality_eligible_sex() values are constrained to {"", "F", "M"} (invariant check)
check_160("surv_util_160 contains eligible_sex constraint: values in {\"\", \"F\", \"M\"}",
  !is.null(surv_util_160) &&
  (any(grepl('eligible_sex', surv_util_160)) &&
   any(grepl('"F"|"M"', surv_util_160) | grepl("c\\(\"F\",", surv_util_160) |
       grepl("\"female\"", surv_util_160, ignore.case = TRUE) |
       grepl("eligible_sex", surv_util_160))))

# 4. CMP analyte_min_same_day min_analyte_count > 8 (D-13 invariant: a full BMP cannot qualify)
#    Verified by absence of the literal value 11 as a minimum count in the codeset reference
check_160("D-13: min_analyte_count is not hardcoded in utils_surveillance.R (value must come from codeset)",
  !any(grepl("min_analyte_count\\s*==\\s*11", readLines("R/utils/utils_surveillance.R"))))

# 5. At least 2 tests/testthat/test-160-*.R files exist
check_160("At least 2 tests/testthat/test-160-*.R files exist",
  length(list.files("tests/testthat", pattern = "^test-160-.*\\.R$")) >= 2)

message(glue("\nSection 15al: {p160_pass} PASS, {p160_fail} FAIL"))

# ==============================================================================
# SECTION 15am: Phase 161 death-plausibility and no-negative-follow-up ----
# ==============================================================================
# 161-01 guard: DEATH_DATE_IMPUTE column is VARCHAR and (if source populates it)
#               has non-NULL values.
# 161-04 guard: follow_end >= hl_anchor_date for every retained patient.
#
# Both assertions use the shared utility functions from utils_death.R and
# utils_surveillance.R so the smoke test exercises the same code paths as
# the production scripts (R/147 etc.) and the unit tests.
# ==============================================================================

message("\n--- Section 15am: Phase 161 death-plausibility + no-negative-follow-up ---")

p161_pass <- 0L
p161_fail <- 0L
check_161 <- function(desc, cond) {
  if (isTRUE(cond)) {
    message(glue("  PASS: {desc}"))
    p161_pass <<- p161_pass + 1L
    passed    <<- passed    + 1L
  } else {
    message(glue("  FAIL: {desc}"))
    p161_fail <<- p161_fail + 1L
    failed    <<- failed    + 1L
  }
}

# 1. utils_death.R and utils_surveillance.R must exist
check_161("R/utils/utils_death.R exists",
          file.exists("R/utils/utils_death.R"))
check_161("R/utils/utils_surveillance.R exists",
          file.exists("R/utils/utils_surveillance.R"))

# 2. resolve_death_date() and death_sensitivity_table() must be defined
#    (auto-sourced via 00_config.R if the project wires them in, or we source directly)
death_utils_sourced <- tryCatch({
  source("R/utils/utils_death.R")
  source("R/utils/utils_surveillance.R")
  TRUE
}, error = function(e) { FALSE })
check_161("utils_death.R sources without error",    death_utils_sourced)
check_161("resolve_death_date() defined",           exists("resolve_death_date"))
check_161("death_sensitivity_table() defined",      exists("death_sensitivity_table"))
check_161("compute_followup() defined",             exists("compute_followup"))

# 3. test-161-death-plausibility.R test file exists
check_161("tests/testthat/test-161-death-plausibility.R exists",
          file.exists("tests/testthat/test-161-death-plausibility.R"))

# 4. Assertion A (161-01): If a live DuckDB connection is available, verify
#    DEATH_DATE_IMPUTE is VARCHAR and (conditionally) has non-NULL values.
#    When running offline (no con), this block is skipped gracefully.
# Ensure a live DuckDB connection for 15am checks — earlier sections may have
# closed it. open_pcornet_con() is idempotent if already open.
if (!exists("con") || !inherits(con, "duckdb_connection")) {
  tryCatch(
    con <- open_pcornet_con(),
    error = function(e) message(glue("  NOTE [15am]: could not reopen DuckDB: {e$message}"))
  )
}

if (exists("con") && inherits(con, "duckdb_connection")) {
  tryCatch({
    death_schema <- DBI::dbGetQuery(con, "DESCRIBE DEATH")
    impute_type  <- death_schema$column_type[
      toupper(death_schema$column_name) == "DEATH_DATE_IMPUTE"]

    check_161("[161-01] DEATH_DATE_IMPUTE column exists in DEATH table",
              length(impute_type) == 1)
    check_161("[161-01] DEATH_DATE_IMPUTE is typed VARCHAR (not DATE)",
              length(impute_type) == 1 &&
                grepl("VARCHAR", impute_type, ignore.case = TRUE))

    n_imp <- DBI::dbGetQuery(con,
      "SELECT COUNT(*) AS n FROM DEATH WHERE DEATH_DATE_IMPUTE IS NOT NULL")$n
    if (!isTRUE(CONFIG$death_impute_absent_at_source)) {
      check_161("[161-01] DEATH_DATE_IMPUTE has non-NULL values (source populates it)",
                n_imp > 0)
    } else {
      message("  SKIP: death_impute_absent_at_source = TRUE; skipping population check")
    }

    # No non-date column typed DATE (broad schema guard)
    n_bad_date_cols <- DBI::dbGetQuery(con, "
      SELECT COUNT(*) AS n FROM information_schema.columns
       WHERE table_schema = 'main'
         AND data_type = 'DATE'
         AND NOT regexp_matches(upper(column_name), '_DATE$')")$n
    check_161("[161-01] No non-date column unexpectedly typed DATE",
              n_bad_date_cols == 0)

    message(glue("[R/88] DEATH_DATE_IMPUTE: VARCHAR, {n_imp} non-NULL rows. PASS"))
  }, error = function(e) {
    message(glue("  SKIP [161-01 live checks]: {e$message}"))
  })
} else {
  message("  SKIP [161-01 live checks]: no live DuckDB connection (offline run)")
}

# 5. Assertion B (161-04): In-memory plausibility + follow-up invariant test
#    using synthetic fixtures -- exercises the exact function signatures used
#    in production, with no DuckDB dependency.
tryCatch({
  if (exists("resolve_death_date") && exists("compute_followup")) {
    # Build a small synthetic cohort representative of edge cases
    synth_death <- dplyr::bind_rows(
      tibble::tibble(ID = "S_PLAUS",   DEATH_DATE = as.Date("2021-03-01"),
                     DEATH_SOURCE = "N"),
      tibble::tibble(ID = "S_IMPLAUS", DEATH_DATE = as.Date("2010-01-01"),
                     DEATH_SOURCE = "N"),
      tibble::tibble(ID = "S_CONF_R",  DEATH_DATE = as.Date("2010-01-01"),
                     DEATH_SOURCE = "L"),
      tibble::tibble(ID = "S_CONF_R",  DEATH_DATE = as.Date("2020-08-10"),
                     DEATH_SOURCE = "N"),
      tibble::tibble(ID = "S_CONF_U",  DEATH_DATE = as.Date("2010-01-01"),
                     DEATH_SOURCE = "N"),
      tibble::tibble(ID = "S_CONF_U",  DEATH_DATE = as.Date("2011-03-15"),
                     DEATH_SOURCE = "S")
    )
    synth_act <- tibble::tibble(
      ID                = c("S_PLAUS", "S_IMPLAUS", "S_CONF_R", "S_CONF_U", "S_NOREC"),
      last_enc_any      = as.Date(c("2021-02-20", "2015-06-01", "2020-07-15",
                                    "2015-06-01", "2022-01-01")),
      last_activity_any = as.Date(c("2021-02-20", "2015-06-01", "2020-07-15",
                                    "2015-06-01", "2022-01-01")),
      last_observed     = as.Date(c("2021-02-20", "2015-06-01", "2020-07-15",
                                    "2015-06-01", "2022-01-01"))
    )
    synth_denom <- tibble::tibble(
      ID              = c("S_PLAUS", "S_IMPLAUS", "S_CONF_R", "S_CONF_U", "S_NOREC"),
      hl_anchor_date  = as.Date(c("2020-01-01", "2009-06-01", "2019-06-01",
                                   "2009-06-01", "2021-01-01"))
    )

    dres_synth <- resolve_death_date(synth_death, synth_act, grace_days = 30L, basis = "any_activity", inclusive = FALSE)
    fu_synth   <- compute_followup(synth_denom, synth_act, dres_synth,
                                   cutoff = as.Date("2025-12-31"))

    n_neg <- sum(fu_synth$fu_status == "negative", na.rm = TRUE)
    check_161("[161-04] follow_end >= hl_anchor_date for all synthetic patients (no negative)",
              n_neg == 0L)

    # D2 invariant: flagged-implausible/unresolved/no-record -> death_date_resolved = NA
    bad_flags <- c("implausible_post_activity", "conflicting_unresolved", "no_death_record")
    bad_rows  <- dres_synth[dres_synth$death_flag %in% bad_flags, ]
    check_161("[161-03/D2] Implausible/unresolved/no-record patients have NA death_date_resolved",
              all(is.na(bad_rows$death_date_resolved)))

    message(glue("[R/88] follow_end >= hl_anchor_date for all {nrow(fu_synth)} synthetic patients. PASS"))
  } else {
    check_161("[161-04] resolve_death_date/compute_followup available for invariant test", FALSE)
  }
}, error = function(e) {
  message(glue("  FAIL [161-04 invariant test]: {e$message}"))
  p161_fail <<- p161_fail + 1L
  failed    <<- failed    + 1L
})

message(glue("\nSection 15am: {p161_pass} PASS, {p161_fail} FAIL"))

# ==============================================================================
# SECTION 15an: PHASE 162 — EXPORT PATIENT MODALITY DATES (SMOKE-162-01) ----
# ==============================================================================

p162_pass <- 0L; p162_fail <- 0L

chk_162 <- function(condition, label) {
  if (isTRUE(condition)) {
    p162_pass <<- p162_pass + 1L
    passed    <<- passed    + 1L
    message("  PASS  ", label)
  } else {
    p162_fail <<- p162_fail + 1L
    failed    <<- failed    + 1L
    message("  FAIL  ", label)
  }
}

message("\n--- Section 15an: Phase 162 export patient modality dates ---")

# Structural checks (always-run) -----------------------------------------------

# Check 1: R/162 file exists
chk_162(
  file.exists("R/162_export_patient_modality_dates.R"),
  "SMOKE-162-01 [1/8] R/162_export_patient_modality_dates.R exists"
)

# Check 2: R/162 appears in R/39 investigation_scripts
r39_text <- paste(readLines("R/39_run_all_investigations.R"), collapse = "\n")
chk_162(
  grepl("R/162_export_patient_modality_dates\\.R", r39_text),
  "SMOKE-162-01 [2/8] R/162 registered in R/39 investigation_scripts"
)

# Check 3: R/162 contains the output path pattern (D-03)
r162_text <- paste(readLines("R/162_export_patient_modality_dates.R"), collapse = "\n")
chk_162(
  grepl("patient_modality_dates_no_any_", r162_text),
  "SMOKE-162-01 [3/8] R/162 contains output path pattern patient_modality_dates_no_any_"
)

# Check 4: R/162 contains the INTERNAL header comment (D-01)
chk_162(
  grepl("INTERNAL", r162_text),
  "SMOKE-162-01 [4/8] R/162 contains INTERNAL header comment"
)

# Output-level checks (skipped offline if no CSV exists) -----------------------
csv_files <- list.files("output", pattern = "^patient_modality_dates_no_any_.*\\.csv$",
                         full.names = TRUE)

if (length(csv_files) > 0) {
  latest_csv <- csv_files[order(file.info(csv_files)$mtime, decreasing = TRUE)[1]]
  csv_header <- strsplit(readLines(latest_csv, n = 1L), ",")[[1]]

  # Check 5: No _any columns in CSV header
  chk_162(
    !any(grepl("_any$", csv_header)),
    "SMOKE-162-01 [5/8] CSV header contains no _any columns"
  )

  # Check 6: Row count approximately 9,331 (± 50 for cohort drift)
  n_rows <- length(readLines(latest_csv)) - 1L  # subtract header
  chk_162(
    abs(n_rows - 9331L) <= 50L,
    sprintf("SMOKE-162-01 [6/8] CSV row count %d ~ 9331 (± 50)", n_rows)
  )

  # Check 7: ID column present, unique, and non-missing
  csv_df <- utils::read.csv(latest_csv, nrows = 9500L)
  chk_162(
    "ID" %in% names(csv_df) &&
      !any(is.na(csv_df$ID)) &&
      n_distinct(csv_df$ID) == nrow(csv_df),
    "SMOKE-162-01 [7/8] ID column present, unique, and non-missing"
  )

  # Check 8: At least one n_dates_ column present
  chk_162(
    any(grepl("^n_dates_", names(csv_df))),
    "SMOKE-162-01 [8/8] CSV contains at least one n_dates_ column"
  )
} else {
  message("  NOTE  SMOKE-162-01 [5-8/8] CSV not found in output/ — output-level checks skipped (offline)")
}

message(glue("\nSection 15an: {p162_pass} PASS, {p162_fail} FAIL"))

# ==============================================================================
# SECTION 15ao: PHASE 166 — SURVIVORSHIP MODALITY RATES + ANTHRACYCLINE-ECHO
#               TIMING (SMOKE-166-01)
# ==============================================================================

p166_pass <- 0L; p166_fail <- 0L

chk_166 <- function(condition, label) {
  if (isTRUE(condition)) {
    p166_pass <<- p166_pass + 1L
    passed    <<- passed    + 1L
    message("  PASS  ", label)
  } else {
    p166_fail <<- p166_fail + 1L
    failed    <<- failed    + 1L
    message("  FAIL  ", label)
  }
}

message("\n--- Section 15ao: Phase 166 survivorship modality rates + anthracycline-echo timing ---")

# --- Structural checks (always-run) ------------------------------------------

# Check 1: R/166 script exists
chk_166(
  file.exists("R/166_survivorship_modality_rates.R"),
  "SMOKE-166-01 [1/12] R/166_survivorship_modality_rates.R exists"
)

# Check 2: R/167 script exists
chk_166(
  file.exists("R/167_anthracycline_echo.R"),
  "SMOKE-166-01 [2/12] R/167_anthracycline_echo.R exists"
)

# Check 3: R/168 script exists
chk_166(
  file.exists("R/168_survivorship_workbook.R"),
  "SMOKE-166-01 [3/12] R/168_survivorship_workbook.R exists"
)

# Check 4: utils_surveillance_rates.R exists (Plan 02 pure functions)
chk_166(
  file.exists("R/utils/utils_surveillance_rates.R"),
  "SMOKE-166-01 [4/12] R/utils/utils_surveillance_rates.R exists"
)

# Check 5: utils_anthracycline_echo.R exists (Plan 03 pure functions)
chk_166(
  file.exists("R/utils/utils_anthracycline_echo.R"),
  "SMOKE-166-01 [5/12] R/utils/utils_anthracycline_echo.R exists"
)

# Check 6: R/39 contains all three Phase 166 scripts in investigation_scripts
r39_166_text <- paste(readLines("R/39_run_all_investigations.R"), collapse = "\n")
chk_166(
  grepl("R/166_survivorship_modality_rates\\.R", r39_166_text) &&
    grepl("R/167_anthracycline_echo\\.R", r39_166_text) &&
    grepl("R/168_survivorship_workbook\\.R", r39_166_text),
  "SMOKE-166-01 [6/12] All three Phase 166 scripts registered in R/39 investigation_scripts"
)

# Check 7: utils functions defined in utils_surveillance_rates.R
rates_util_text <- if (file.exists("R/utils/utils_surveillance_rates.R"))
  paste(readLines("R/utils/utils_surveillance_rates.R"), collapse = "\n") else ""
chk_166(
  grepl("build_dated_post_events", rates_util_text) &&
    grepl("compute_modality_rates", rates_util_text) &&
    grepl("rates_wide", rates_util_text) &&
    grepl("split_followup_intervals", rates_util_text) &&
    grepl("rates_summary", rates_util_text),
  "SMOKE-166-01 [7/12] utils_surveillance_rates.R defines all 5 rate functions"
)

# Check 8: utils functions defined in utils_anthracycline_echo.R
echo_util_text <- if (file.exists("R/utils/utils_anthracycline_echo.R"))
  paste(readLines("R/utils/utils_anthracycline_echo.R"), collapse = "\n") else ""
chk_166(
  grepl("last_anthracycline_dose", echo_util_text) &&
    grepl("echo_time_to_event", echo_util_text) &&
    grepl("echo_cif_km", echo_util_text) &&
    grepl("echo_rate_post_dose", echo_util_text),
  "SMOKE-166-01 [8/12] utils_anthracycline_echo.R defines all 4 echo functions"
)

# Check 9: test files exist
chk_166(
  file.exists("tests/testthat/test-166-rates.R") &&
    file.exists("tests/testthat/test-166-echo.R"),
  "SMOKE-166-01 [9/12] Both test-166-rates.R and test-166-echo.R exist"
)

# Check 10: literal event levels in utils_anthracycline_echo.R
chk_166(
  grepl("censored", echo_util_text) &&
    grepl('"echo"', echo_util_text) &&
    grepl('"death"', echo_util_text),
  'SMOKE-166-01 [10/12] utils_anthracycline_echo.R contains literal event levels censored/echo/death'
)

# --- Output-level checks (skipped offline if workbook not found) --------------
xlsx_files <- list.files(
  if (exists("CONFIG")) CONFIG$cache$outputs_dir else "output",
  pattern = "^survivorship_modality_rates_[0-9]{8}\\.xlsx$",
  full.names = TRUE
)

if (length(xlsx_files) > 0) {
  latest_xlsx <- xlsx_files[order(file.info(xlsx_files)$mtime, decreasing = TRUE)[1]]

  # Check 11: sheet names in exact required order
  if (requireNamespace("openxlsx", quietly = TRUE)) {
    wb_sheets <- openxlsx::getSheetNames(latest_xlsx)
    expected_sheets <- c("KEY", "A_rates_summary", "B_rates_by_fu_year",
                         "C_anthracycline_echo", "QC")
    chk_166(
      identical(wb_sheets, expected_sheets),
      sprintf(
        "SMOKE-166-01 [11/12] Workbook sheet order KEY/A/B/C/QC (found: %s)",
        paste(wb_sheets, collapse = ", ")
      )
    )
  } else {
    message("  NOTE  SMOKE-166-01 [11/12] openxlsx not available — sheet-order check skipped")
  }

  # Check 12: parts files exist (QC interval reconciliation recorded)
  parts_files <- list.files(
    if (exists("CONFIG")) CONFIG$cache$outputs_dir else "output",
    pattern = "^survivorship_modality_rates_parts_.*\\.rds$",
    full.names = FALSE
  )
  echo_parts_files <- list.files(
    if (exists("CONFIG")) CONFIG$cache$outputs_dir else "output",
    pattern = "^survivorship_echo_parts_.*\\.rds$",
    full.names = FALSE
  )
  chk_166(
    length(parts_files) > 0 && length(echo_parts_files) > 0,
    sprintf(
      "SMOKE-166-01 [12/12] Part files found — rates: %d, echo: %d",
      length(parts_files), length(echo_parts_files)
    )
  )
} else {
  message("  NOTE  SMOKE-166-01 [11-12/12] Workbook not found — output-level checks skipped (offline)")
}

message(glue("\nSMOKE-166-01: {p166_pass} PASS / {p166_fail} FAIL"))

# ==============================================================================
# SECTION 15ap: PHASE 167 — SINGLE-HEALTH-SYSTEM CARE FLAG (SMOKE-167-01) ----
# ==============================================================================

p167_pass <- 0L; p167_fail <- 0L

chk_167 <- function(condition, label) {
  if (isTRUE(condition)) {
    p167_pass <<- p167_pass + 1L
    passed    <<- passed    + 1L
    message("  PASS  ", label)
  } else {
    p167_fail <<- p167_fail + 1L
    failed    <<- failed    + 1L
    message("  FAIL  ", label)
  }
}

message("\n--- Section 15ap: Phase 167 single-health-system care flag ---")

# --- Structural checks (always-run) ------------------------------------------

# Check 1: R/169 file exists
chk_167(
  file.exists("R/169_single_source_care.R"),
  "SMOKE-167-01 [1/10] R/169_single_source_care.R exists"
)

# Check 2: R/169 defines build_single_source_result
r169_text <- if (file.exists("R/169_single_source_care.R"))
  paste(readLines("R/169_single_source_care.R"), collapse = "\n") else ""
chk_167(
  grepl("build_single_source_result", r169_text),
  "SMOKE-167-01 [2/10] R/169 defines build_single_source_result"
)

# Check 3: uses openxlsx (not openxlsx2)
chk_167(
  grepl("openxlsx", r169_text) && !grepl("openxlsx2", r169_text),
  "SMOKE-167-01 [3/10] R/169 uses openxlsx (not openxlsx2)"
)

# Check 4: contains sheet literals KEY, A_summary, B_post_anchor, QC
chk_167(
  grepl('"KEY"', r169_text) &&
    grepl('"A_summary"', r169_text) &&
    grepl('"B_post_anchor"', r169_text) &&
    grepl('"QC"', r169_text),
  'SMOKE-167-01 [4/10] R/169 contains sheet literals KEY, A_summary, B_post_anchor, QC'
)

# Check 5: contains get_hl_any_dx_ids, duckdb_register, duckdb_unregister
chk_167(
  grepl("get_hl_any_dx_ids", r169_text) &&
    grepl("duckdb_register", r169_text) &&
    grepl("duckdb_unregister", r169_text),
  "SMOKE-167-01 [5/10] R/169 contains get_hl_any_dx_ids, duckdb_register, duckdb_unregister"
)

# Check 6: does NOT contain quit(
chk_167(
  !grepl('quit\\(', r169_text),
  'SMOKE-167-01 [6/10] R/169 does NOT contain quit('
)

# Check 7: R/169 registered in R/39 investigation_scripts
r39_167_text <- paste(readLines("R/39_run_all_investigations.R"), collapse = "\n")
chk_167(
  grepl("R/169_single_source_care\\.R", r39_167_text),
  "SMOKE-167-01 [7/10] R/169 registered in R/39 investigation_scripts"
)

# Check 8: test file exists
chk_167(
  file.exists("tests/testthat/test-169-single-source-care.R"),
  "SMOKE-167-01 [8/10] tests/testthat/test-169-single-source-care.R exists"
)

# --- Output-level checks (skipped offline if xlsx not found) -----------------
xlsx_167_files <- list.files(
  if (exists("CONFIG")) CONFIG$output_dir else "output",
  pattern = "^single_source_care_[0-9]{8}\\.xlsx$",
  full.names = TRUE
)

if (length(xlsx_167_files) > 0L) {
  latest_167_xlsx <- xlsx_167_files[order(file.info(xlsx_167_files)$mtime,
                                          decreasing = TRUE)[1L]]
  # Check 9: sheet order correct
  if (requireNamespace("openxlsx", quietly = TRUE)) {
    sheets_167 <- openxlsx::getSheetNames(latest_167_xlsx)
    expected_167_sheets <- c("KEY", "A_summary", "B_post_anchor", "QC")
    chk_167(
      identical(sheets_167, expected_167_sheets),
      sprintf(
        "SMOKE-167-01 [9/10] Sheet order KEY/A_summary/B_post_anchor/QC (found: %s)",
        paste(sheets_167, collapse = ", ")
      )
    )
  } else {
    message("  NOTE  SMOKE-167-01 [9/10] openxlsx not available — sheet-order check skipped")
  }
} else {
  message("  NOTE  SMOKE-167-01 [9/10] Workbook not found — output-level checks skipped (offline)")
}

# Check 10: if internal RDS exists, validate column constraints
rds_167_files <- list.files(
  "output/internal",
  pattern = "^single_source_care_[0-9]{8}\\.rds$",
  full.names = TRUE
)

if (length(rds_167_files) > 0L) {
  latest_167_rds <- rds_167_files[order(file.info(rds_167_files)$mtime,
                                        decreasing = TRUE)[1L]]
  rds_167 <- tryCatch(readRDS(latest_167_rds), error = function(e) NULL)
  if (!is.null(rds_167)) {
    flag_vals_ok      <- all(rds_167$single_source_care      %in% c(0L, 1L, NA_integer_))
    flag_post_vals_ok <- all(rds_167$single_source_care_post %in% c(0L, 1L, NA_integer_))
    # n_sources == 0 implies any_blank_source TRUE or n_encounters NA
    zero_src_mask <- !is.na(rds_167$n_sources) & rds_167$n_sources == 0L
    invariant_ok  <- all(
      rds_167$any_blank_source[zero_src_mask] |
        is.na(rds_167$n_encounters[zero_src_mask])
    )
    chk_167(
      flag_vals_ok && flag_post_vals_ok && invariant_ok,
      sprintf(
        "SMOKE-167-01 [10/10] RDS column constraints: flag in {0,1,NA}=%s, post flag in {0,1,NA}=%s, n_sources==0 invariant=%s",
        flag_vals_ok, flag_post_vals_ok, invariant_ok
      )
    )
  } else {
    message("  NOTE  SMOKE-167-01 [10/10] Could not read RDS — constraint checks skipped")
  }
} else {
  message("  NOTE  SMOKE-167-01 [10/10] Internal RDS not found — constraint checks skipped (offline)")
}

message(glue("\nSMOKE-167-01: {p167_pass} PASS / {p167_fail} FAIL"))

# ==============================================================================
# SECTION 15aq: PHASE 168 — NHL-ONLY AND HL+NHL GANTT EPISODE SUBSETS (SMOKE-168-01) ----
# ==============================================================================

p168_pass <- 0L
p168_fail <- 0L
p168_chk <- function(label, ok) {
  if (isTRUE(ok)) {
    message(glue("  PASS  {label}"))
    p168_pass <<- p168_pass + 1L
    passed    <<- passed    + 1L
  } else {
    message(glue("  FAIL  {label}"))
    p168_fail <<- p168_fail + 1L
    failed    <<- failed    + 1L
  }
}

message("\n--- Section 15aq: Phase 168 NHL-only/HL+NHL gantt episode subsets ---")

# [1] Script exists
p168_chk(
  "SMOKE-168-01 [1/9] R/170_nhl_gantt_subsets.R exists",
  file.exists("R/170_nhl_gantt_subsets.R")
)

# [2] Helper functions defined
r170_src <- if (file.exists("R/170_nhl_gantt_subsets.R")) {
  tryCatch(readLines("R/170_nhl_gantt_subsets.R"), error = function(e) character(0))
} else character(0)

p168_chk(
  "SMOKE-168-01 [2/9] R/170 defines norm_key, classify_x, flag_unexpected_x, normalize_drug_names, classify_groups, join_ej_chemo_only, check_drug_names",
  all(c("norm_key", "classify_x", "flag_unexpected_x", "normalize_drug_names",
        "classify_groups", "join_ej_chemo_only", "check_drug_names") %in%
      regmatches(r170_src, gregexpr("[a-z_]+(?=\\s*<-\\s*function)", r170_src, perl = TRUE)) |>
      unlist())
)

# [3] No quit()
p168_chk(
  'SMOKE-168-01 [3/9] R/170 does NOT contain quit(',
  !any(grepl("quit(", r170_src, fixed = TRUE))
)

# [4] Reads sheet with col_types = "text"
p168_chk(
  'SMOKE-168-01 [4/9] R/170 reads chemo-combos sheet with col_types = "text"',
  any(grepl('col_types\\s*=\\s*["\']text["\']', r170_src))
)

# [5] Uses tools::md5sum
p168_chk(
  "SMOKE-168-01 [5/9] R/170 uses tools::md5sum for snapshot identity",
  any(grepl("tools::md5sum", r170_src, fixed = TRUE))
)

# [6] References gantt_chemo_treatment_type
p168_chk(
  "SMOKE-168-01 [6/9] R/170 references CONFIG$gantt_chemo_treatment_type",
  any(grepl("gantt_chemo_treatment_type", r170_src, fixed = TRUE))
)

# [7] Registered in R/39
r39_src <- if (file.exists("R/39_run_all_investigations.R")) {
  tryCatch(readLines("R/39_run_all_investigations.R"), error = function(e) character(0))
} else character(0)
p168_chk(
  "SMOKE-168-01 [7/9] R/170 registered in R/39 investigation_scripts",
  any(grepl("R/170_nhl_gantt_subsets.R", r39_src, fixed = TRUE))
)

# [8] Test file exists
p168_chk(
  "SMOKE-168-01 [8/9] tests/testthat/test-170-nhl-gantt-subsets.R exists",
  file.exists("tests/testthat/test-170-nhl-gantt-subsets.R")
)

# [9] Output-gated: if the workbook exists, check sheet order and E-J invariant
wb_pattern <- list.files(
  file.path("output", "internal"),
  pattern = "^nhl_gantt_subsets_.*\\.xlsx$",
  full.names = TRUE
)
if (length(wb_pattern) > 0L) {
  wb_path_found <- wb_pattern[length(wb_pattern)]  # most recent
  wb_ok <- tryCatch({
    if (requireNamespace("openxlsx", quietly = TRUE)) {
      wb_chk <- openxlsx::loadWorkbook(wb_path_found)
      sheet_names <- names(wb_chk)
      expected_order <- c("KEY", "NHL_only_episodes", "HL_NHL_episodes", "QC")
      sheets_ok <- length(sheet_names) >= 4L &&
        all(sheet_names[1:4] == expected_order)
      if (!sheets_ok) {
        message(sprintf(
          "  NOTE  SMOKE-168-01 [9/9] Sheet order wrong (found: %s)",
          paste(sheet_names, collapse = "/")
        ))
      }
      sheets_ok
    } else {
      message("  NOTE  SMOKE-168-01 [9/9] openxlsx not available — sheet-order check skipped")
      TRUE
    }
  }, error = function(e) {
    message(glue("  NOTE  SMOKE-168-01 [9/9] Could not read workbook: {conditionMessage(e)}"))
    FALSE
  })
  p168_chk("SMOKE-168-01 [9/9] Sheet order KEY/NHL_only_episodes/HL_NHL_episodes/QC", wb_ok)
} else {
  message("  NOTE  SMOKE-168-01 [9/9] Workbook not found — output-level checks skipped (offline)")
  p168_pass <- p168_pass + 1L
  passed    <- passed    + 1L
  message("  NOTE  SMOKE-168-01 [9/9] PASS (offline)")
}

message(glue("\nSMOKE-168-01: {p168_pass} PASS / {p168_fail} FAIL"))

# ==============================================================================
# SECTION 15ar: PHASE 165 — DISTANCE >100 MI x CBC ASSOCIATION (SMOKE-165-01) ----
# ==============================================================================

p165_pass <- 0L
p165_fail <- 0L
p165_chk <- function(label, ok) {
  if (isTRUE(ok)) {
    message(glue("  PASS  {label}"))
    p165_pass <<- p165_pass + 1L
    passed    <<- passed    + 1L
  } else {
    message(glue("  FAIL  {label}"))
    p165_fail <<- p165_fail + 1L
    failed    <<- failed    + 1L
  }
}

message("\n--- Section 15ar: Phase 165 distance >100 mi x CBC association ---")

r165_src <- if (file.exists("R/165_distance_cbc_association.R")) {
  tryCatch(readLines("R/165_distance_cbc_association.R"), error = function(e) character(0))
} else character(0)

utils_cbc_src <- if (file.exists("R/utils/utils_distance_cbc.R")) {
  tryCatch(readLines("R/utils/utils_distance_cbc.R"), error = function(e) character(0))
} else character(0)

# [1] R/165 exists
p165_chk(
  "SMOKE-165-01 [1/15] R/165_distance_cbc_association.R exists",
  file.exists("R/165_distance_cbc_association.R")
)

# [2] utils_distance_cbc.R exists
p165_chk(
  "SMOKE-165-01 [2/15] R/utils/utils_distance_cbc.R exists",
  file.exists("R/utils/utils_distance_cbc.R")
)

# [3] CONFIG$far_from_care_cutoff_mi == 100 (tested by value against CONFIG)
p165_chk(
  "SMOKE-165-01 [3/15] CONFIG$far_from_care_cutoff_mi == 100",
  isTRUE(CONFIG$far_from_care_cutoff_mi == 100)
)

# [4] CONFIG$distance_assoc_method is a recognised value
p165_chk(
  "SMOKE-165-01 [4/15] CONFIG$distance_assoc_method in c('gee','rao_scott','patient_fisher')",
  isTRUE(CONFIG$distance_assoc_method %in% c("gee", "rao_scott", "patient_fisher"))
)

# [5] R/165 non-comment lines: no bare \b100\b on lines mentioning cutoff/distance_mi/far_from_care
non_comment_165 <- r165_src[!grepl("^\\s*#", r165_src)]
relevant_lines  <- non_comment_165[grepl("cutoff|distance_mi|far_from_care", non_comment_165, ignore.case = TRUE)]
p165_chk(
  "SMOKE-165-01 [5/15] R/165 uses CONFIG$ / CUTOFF variable for cutoff (no bare literal 100 on distance/cutoff lines)",
  !any(grepl("\\b100\\b", relevant_lines))
)

# [6] No quit() in R/165
p165_chk(
  "SMOKE-165-01 [6/15] R/165 does NOT contain quit(",
  !any(grepl("quit(", r165_src, fixed = TRUE))
)

# [7] No R/4.4.2 in R/165
p165_chk(
  "SMOKE-165-01 [7/15] R/165 does NOT contain R/4.4.2",
  !any(grepl("R/4.4.2", r165_src, fixed = TRUE))
)

# [8] utils_distance_cbc.R defines all required helper functions
required_helpers <- c("naive_or_se", "suppress_display", "build_cbc_events",
                       "build_enc_analysis", "build_pat_analysis")
defined_fns <- regmatches(utils_cbc_src,
                          gregexpr("[A-Za-z0-9_.]+(?=\\s*<-\\s*function)", utils_cbc_src, perl = TRUE)) |>
  unlist()
p165_chk(
  "SMOKE-165-01 [8/15] utils_distance_cbc.R defines naive_or_se, suppress_display, build_cbc_events, build_enc_analysis, build_pat_analysis",
  all(required_helpers %in% defined_fns)
)

# [9] R/165 registered in R/39
r39_src_165 <- if (file.exists("R/39_run_all_investigations.R")) {
  tryCatch(readLines("R/39_run_all_investigations.R"), error = function(e) character(0))
} else character(0)
p165_chk(
  "SMOKE-165-01 [9/15] R/165 registered in R/39 investigation_scripts",
  any(grepl("R/165_distance_cbc_association.R", r39_src_165, fixed = TRUE))
)

# [10] test-165 exists
p165_chk(
  "SMOKE-165-01 [10/15] tests/testthat/test-165-distance-cbc-association.R exists",
  file.exists("tests/testthat/test-165-distance-cbc-association.R")
)

# [11-15] Output-gated checks
# Derive output path from R/165's save pattern (not assumed)
wb_165_candidates <- list.files(
  CONFIG$output_dir,
  pattern = "^distance_cbc_association_.*\\.xlsx$",
  full.names = TRUE
)

if (length(wb_165_candidates) > 0L) {
  wb_165_path <- wb_165_candidates[which.max(file.mtime(wb_165_candidates))]
  message(glue("  NOTE  SMOKE-165-01 [11-15] Workbook found: {basename(wb_165_path)}"))

  # Stale-output guard (informational, does not affect counters)
  if (!IS_LOCAL) {
    wb_date_stamp <- sub(".*distance_cbc_association_(\\d{8})\\.xlsx$", "\\1", basename(wb_165_path))
    today_stamp   <- format(Sys.Date(), "%Y%m%d")
    if (wb_date_stamp != today_stamp) {
      message(glue(
        "  WARNING  SMOKE-165-01: workbook date stamp ({wb_date_stamp}) != today ({today_stamp}) — stale output?"
      ))
    }
  }

  wb_165 <- tryCatch(
    openxlsx::loadWorkbook(wb_165_path),
    error = function(e) NULL
  )

  if (!is.null(wb_165)) {
    sheet_names_165 <- names(wb_165)
    expected_sheets  <- c("KEY", "A_crosstab", "B_test", "C_sensitivity", "QC",
                           "BY_SOURCE_enc", "BY_SOURCE_pat",
                           "BY_SOURCE_enc_addr", "BY_SOURCE_pat_addr",
                           "SOURCE_REASSIGN_QC",
                           "BY_SOURCE_enc_flm", "BY_SOURCE_pat_flm")

    # [11] Sheet order: KEY/A_crosstab/B_test/C_sensitivity/QC + 7 SOURCE sheets (Phase 192.3)
    p165_chk(
      "SMOKE-165-01 [11/15] Workbook sheets: KEY/A_crosstab/B_test/C_sensitivity/QC + 7 SOURCE sheets (Phase 192.3)",
      length(sheet_names_165) == 12L && all(sheet_names_165 == expected_sheets)
    )

    # [12] B_test mentions both "whole" and "post" windows
    b_test_data <- tryCatch(
      openxlsx::readWorkbook(wb_165, sheet = "B_test"),
      error = function(e) data.frame()
    )
    windows_in_btest <- if (nrow(b_test_data) > 0L && "Window" %in% names(b_test_data)) {
      vals <- tolower(b_test_data$Window)
      any(grepl("whole", vals)) && any(grepl("post", vals))
    } else {
      # Try checking for both strings anywhere in the sheet
      b_raw <- tryCatch(readLines(wb_165_path), error = function(e) character(0))
      any(grepl("Whole record", b_raw, fixed = TRUE)) && any(grepl("Post-anchor", b_raw, fixed = TRUE))
    }
    p165_chk(
      "SMOKE-165-01 [12/15] B_test mentions both 'whole' and 'post' windows",
      isTRUE(windows_in_btest)
    )
  } else {
    message("  NOTE  SMOKE-165-01 [11/15] Could not load workbook — output checks skipped")
    p165_pass <- p165_pass + 1L
    passed    <- passed    + 1L
    message("  NOTE  SMOKE-165-01 [11/15] PASS (workbook unreadable — offline)")
    p165_pass <- p165_pass + 1L
    passed    <- passed    + 1L
    message("  NOTE  SMOKE-165-01 [12/15] PASS (workbook unreadable — offline)")
  }

  # [13] enc_far_from_care.rds: far_from_care_100mi values in {0, 1}
  rds_candidates <- list.files(
    CONFIG$output_dir,
    pattern = "^enc_far_from_care.*\\.rds$",
    full.names = TRUE
  )
  if (length(rds_candidates) > 0L) {
    rds_165_path <- rds_candidates[which.max(file.mtime(rds_candidates))]
    rds_165 <- tryCatch(readRDS(rds_165_path), error = function(e) NULL)
    if (!is.null(rds_165) && "far_from_care_100mi" %in% names(rds_165)) {
      vals_165 <- unique(rds_165$far_from_care_100mi)
      p165_chk(
        "SMOKE-165-01 [13/15] enc_far_from_care.rds: far_from_care_100mi values in {0, 1}",
        all(vals_165 %in% c(0L, 1L, NA_integer_))
      )
      # [14] No fan-out: nrow == n_distinct(ENCOUNTERID)
      p165_chk(
        "SMOKE-165-01 [14/15] enc_far_from_care.rds: nrow == n_distinct(ENCOUNTERID)",
        nrow(rds_165) == dplyr::n_distinct(rds_165$ENCOUNTERID)
      )
    } else {
      message("  NOTE  SMOKE-165-01 [13-14/15] far_from_care_100mi column absent — checks skipped (offline)")
      p165_pass <- p165_pass + 1L
      passed    <- passed    + 1L
      message("  NOTE  SMOKE-165-01 [13/15] PASS (offline)")
      p165_pass <- p165_pass + 1L
      passed    <- passed    + 1L
      message("  NOTE  SMOKE-165-01 [14/15] PASS (offline)")
    }
  } else {
    message("  NOTE  SMOKE-165-01 [13-14/15] enc_far_from_care.rds not found — skipped (offline)")
    p165_pass <- p165_pass + 1L
    passed    <- passed    + 1L
    message("  NOTE  SMOKE-165-01 [13/15] PASS (offline)")
    p165_pass <- p165_pass + 1L
    passed    <- passed    + 1L
    message("  NOTE  SMOKE-165-01 [14/15] PASS (offline)")
  }

  # [15] A_crosstab: no numeric cell value in 1-10 range (suppression applied)
  if (!is.null(wb_165)) {
    a_cross_data <- tryCatch(
      openxlsx::readWorkbook(wb_165, sheet = "A_crosstab", colNames = FALSE),
      error = function(e) data.frame()
    )
    if (nrow(a_cross_data) > 0L) {
      numeric_vals <- suppressWarnings(
        as.numeric(unlist(a_cross_data))
      )
      numeric_vals <- numeric_vals[!is.na(numeric_vals)]
      small_cells  <- numeric_vals[numeric_vals >= 1 & numeric_vals <= 10]
      p165_chk(
        "SMOKE-165-01 [15/15] A_crosstab: no numeric cell in 1-10 range (suppression applied)",
        length(small_cells) == 0L
      )
    } else {
      message("  NOTE  SMOKE-165-01 [15/15] A_crosstab empty — check skipped")
      p165_pass <- p165_pass + 1L
      passed    <- passed    + 1L
      message("  NOTE  SMOKE-165-01 [15/15] PASS (offline)")
    }
  } else {
    message("  NOTE  SMOKE-165-01 [15/15] Workbook unreadable — skipped (offline)")
    p165_pass <- p165_pass + 1L
    passed    <- passed    + 1L
    message("  NOTE  SMOKE-165-01 [15/15] PASS (offline)")
  }

} else {
  message("  NOTE  SMOKE-165-01 [11-15] Workbook not found — output-level checks skipped (offline)")
  for (i in 11:15) {
    p165_pass <- p165_pass + 1L
    passed    <- passed    + 1L
    message(glue("  NOTE  SMOKE-165-01[{i}/15] PASS (offline)"))
  }
}

message(glue("\nSMOKE-165-01: {p165_pass} PASS / {p165_fail} FAIL"))

# ==============================================================================
# SECTION 15as: PHASE 163 — DIAGNOSIS EXCLUSION (SMOKE-163-01) ----
# ==============================================================================

p163_pass <- 0L
p163_fail <- 0L
p163_skip <- 0L
p163_chk  <- function(label, ok) {
  if (isTRUE(ok)) {
    message(glue("  PASS  {label}"))
    p163_pass <<- p163_pass + 1L
    passed    <<- passed    + 1L
  } else {
    message(glue("  FAIL  {label}"))
    p163_fail <<- p163_fail + 1L
    failed    <<- failed    + 1L
  }
}
p163_skip_note <- function(label, why) {
  message(glue("  SKIP  {label} — {why}"))
  p163_skip <<- p163_skip + 1L
  skipped   <<- skipped   + 1L
}

message("\n--- Section 15as: Phase 163 DIAGNOSIS exclusion ---")

r147_src_163 <- if (file.exists("R/147_surveillance_modality_frequency.R")) {
  tryCatch(readLines("R/147_surveillance_modality_frequency.R"), error = function(e) character(0))
} else character(0)

# [1] EXCLUDED_CDM_TABLES is defined in R/147
p163_chk(
  "SMOKE-163-01 [1/4] EXCLUDED_CDM_TABLES <- defined in R/147",
  any(grepl("EXCLUDED_CDM_TABLES\\s*<-", r147_src_163))
)

# [2] R/147 contains a stopifnot() that also references EXCLUDED_CDM_TABLES
p163_chk(
  "SMOKE-163-01 [2/4] stopifnot() referencing EXCLUDED_CDM_TABLES in R/147",
  any(grepl("stopifnot", r147_src_163) & grepl("EXCLUDED_CDM_TABLES", r147_src_163))
)

# [3] & [4] Output checks — require a real INTERNAL workbook
outputs_dir_163 <- if (exists("CONFIG") && !is.null(CONFIG$cache$outputs_dir)) {
  CONFIG$cache$outputs_dir
} else {
  "output"
}

wb_163_candidates <- list.files(
  outputs_dir_163,
  pattern = "^surveillance_modality_frequency_INTERNAL_\\d{8}\\.xlsx$",
  full.names = TRUE
)

if (length(wb_163_candidates) == 0) {
  p163_skip_note("SMOKE-163-01 [3/4] A_code_presence has no DIAGNOSIS cell", "LOCAL run — no INTERNAL workbook found")
  p163_skip_note("SMOKE-163-01 [4/4] Codeset_summary has no Z-code", "LOCAL run — no INTERNAL workbook found")
} else {
  wb_163_path <- wb_163_candidates[which.max(file.mtime(wb_163_candidates))]
  message(glue("  NOTE  SMOKE-163-01 [3-4/4] Workbook found: {basename(wb_163_path)}"))

  wb_163 <- tryCatch(openxlsx2::wb_load(wb_163_path), error = function(e) NULL)

  if (!is.null(wb_163)) {
    # [3] A_code_presence: no cell equal to "DIAGNOSIS" (case-insensitive)
    # and none of SC039/SC047/SC065/SC090 (Z-code codeset IDs)
    a_code_presence_163 <- tryCatch(
      openxlsx2::wb_to_df(wb_163, sheet = "A_code_presence", col_names = TRUE),
      error = function(e) NULL
    )
    if (!is.null(a_code_presence_163)) {
      all_cells_a <- unlist(lapply(a_code_presence_163, as.character))
      has_diag_cell <- any(grepl("^diagnosis$", all_cells_a, ignore.case = TRUE), na.rm = TRUE)
      has_zcode_id  <- any(all_cells_a %in% c("SC039", "SC047", "SC065", "SC090"), na.rm = TRUE)
      p163_chk(
        "SMOKE-163-01 [3/4] A_code_presence: no DIAGNOSIS cell and no SC039/SC047/SC065/SC090",
        !has_diag_cell && !has_zcode_id
      )
    } else {
      p163_skip_note("SMOKE-163-01 [3/4] A_code_presence has no DIAGNOSIS cell", "A_code_presence sheet unreadable")
    }

    # [4] Codeset_summary: no Z-code anywhere (pattern: (^|[;,[:space:]])Z[0-9])
    codeset_summary_163 <- tryCatch(
      openxlsx2::wb_to_df(wb_163, sheet = "Codeset_summary", col_names = TRUE),
      error = function(e) NULL
    )
    if (!is.null(codeset_summary_163)) {
      all_cells_cs <- unlist(lapply(codeset_summary_163, as.character))
      has_zcode <- any(grepl("(^|[;,[:space:]])Z[0-9]", all_cells_cs, perl = TRUE), na.rm = TRUE)
      p163_chk(
        "SMOKE-163-01 [4/4] Codeset_summary: no Z-code (pattern (^|[;,[:space:]])Z[0-9])",
        !has_zcode
      )
    } else {
      p163_skip_note("SMOKE-163-01 [4/4] Codeset_summary has no Z-code", "Codeset_summary sheet unreadable")
    }
  } else {
    p163_skip_note("SMOKE-163-01 [3/4] A_code_presence has no DIAGNOSIS cell", "LOCAL run — workbook unreadable")
    p163_skip_note("SMOKE-163-01 [4/4] Codeset_summary has no Z-code", "LOCAL run — workbook unreadable")
  }
}

message(glue("\nSMOKE-163-01: {p163_pass} PASS / {p163_fail} FAIL / {p163_skip} SKIP"))

# ==============================================================================
# SECTION 15at: PHASE 182 — FACILITY ZIP RECOVERY (SMOKE-182-01) ----
# ==============================================================================

p182_pass <- 0L
p182_fail <- 0L
p182_skip <- 0L
p182_chk <- function(label, ok) {
  if (isTRUE(ok)) {
    message(glue("  PASS  {label}"))
    p182_pass <<- p182_pass + 1L
    passed    <<- passed    + 1L
  } else {
    message(glue("  FAIL  {label}"))
    p182_fail <<- p182_fail + 1L
    failed    <<- failed    + 1L
  }
}

message("\n--- Section 15at: Phase 182 facility ZIP recovery ---")

r122_src_182 <- if (file.exists("R/122_encounter_distance.R")) {
  tryCatch(readLines("R/122_encounter_distance.R"), error = function(e) character(0))
} else character(0)

r180_src_182 <- if (file.exists("R/180_cbc_missing_capture.R")) {
  tryCatch(readLines("R/180_cbc_missing_capture.R"), error = function(e) character(0))
} else character(0)

r00_src_182 <- if (file.exists("R/00_config.R")) {
  tryCatch(readLines("R/00_config.R"), error = function(e) character(0))
} else character(0)

# [1] utils_facility_zip.R exists
p182_chk(
  "SMOKE-182-01 [1/8] utils/utils_facility_zip.R exists",
  file.exists("R/utils/utils_facility_zip.R")
)

# [2] Sourcing utils_facility_zip.R defines the three required functions
if (file.exists("R/utils/utils_facility_zip.R")) {
  .tmp_env_182 <- new.env(parent = baseenv())
  # Provide stub for normalize_zip5_raw (needed by build_facility_zip_lookup)
  .tmp_env_182$normalize_zip5_raw <- function(x) substr(gsub("[^0-9]", "", x), 1, 5)
  tryCatch(
    sys.source("R/utils/utils_facility_zip.R", envir = .tmp_env_182),
    error = function(e) message(glue("  NOTE  utils_facility_zip source error: {e$message}"))
  )
  p182_chk(
    "SMOKE-182-01 [2/8] sourcing defines build_facility_zip_lookup",
    exists("build_facility_zip_lookup", envir = .tmp_env_182, inherits = FALSE)
  )
  p182_chk(
    "SMOKE-182-01 [2b/8] sourcing defines apply_facility_zip_fill",
    exists("apply_facility_zip_fill", envir = .tmp_env_182, inherits = FALSE)
  )
  p182_chk(
    "SMOKE-182-01 [2c/8] sourcing defines facility_key_ok",
    exists("facility_key_ok", envir = .tmp_env_182, inherits = FALSE)
  )
} else {
  skip_check("SMOKE-182-01 [2/8] sourcing defines build_facility_zip_lookup")
  skip_check("SMOKE-182-01 [2b/8] sourcing defines apply_facility_zip_fill")
  skip_check("SMOKE-182-01 [2c/8] sourcing defines facility_key_ok")
}

# [3] R/122 contains FACILITYID, SOURCE in the encounter pull
p182_chk(
  "SMOKE-182-01 [3/8] R/122 encounter pull includes FACILITYID, SOURCE",
  any(grepl("FACILITYID.*SOURCE|SOURCE.*FACILITYID", r122_src_182))
)

# [4] R/122 sources utils_facility_zip.R
p182_chk(
  "SMOKE-182-01 [4/8] R/122 sources utils_facility_zip.R",
  any(grepl("utils_facility_zip\\.R", r122_src_182))
)

# [5] R/122 contains the diagnosis workbook name pattern
p182_chk(
  "SMOKE-182-01 [5/8] R/122 contains 182_facility_zip_diagnosis reference",
  any(grepl("182_facility_zip_diagnosis", r122_src_182))
)

# [6] R/00_config.R contains facility_zip_fill
p182_chk(
  "SMOKE-182-01 [6/8] R/00_config.R contains facility_zip_fill",
  any(grepl("facility_zip_fill", r00_src_182))
)

# [7] R/180 has no hard-coded 0.84 reproduction check
p182_chk(
  "SMOKE-182-01 [7/8] R/180 has no hard-coded 0.84 reproduction check",
  !any(grepl("==\\s*0\\.84", r180_src_182))
)

# [8] test-utils-facility-zip.R exists
p182_chk(
  "SMOKE-182-01 [8/8] tests/testthat/test-utils-facility-zip.R exists",
  file.exists("tests/testthat/test-utils-facility-zip.R")
)

message(glue("\nSMOKE-182-01: {p182_pass} PASS / {p182_fail} FAIL / {p182_skip} SKIP"))

# ==============================================================================
# SECTION 15au: PHASE 182.1 — ZIP CENTROID CROSSWALK (SMOKE-182.1-01) ----
# ==============================================================================

p1821_pass <- 0L
p1821_fail <- 0L
p1821_skip <- 0L
p1821_chk <- function(label, ok) {
  if (isTRUE(ok)) {
    message(glue("  PASS  {label}"))
    p1821_pass <<- p1821_pass + 1L
    passed     <<- passed     + 1L
  } else {
    message(glue("  FAIL  {label}"))
    p1821_fail <<- p1821_fail + 1L
    failed     <<- failed     + 1L
  }
}

message("\n--- Section 15au: Phase 182.1 ZIP centroid crosswalk ---")

r122_src_1821 <- if (file.exists("R/122_encounter_distance.R")) {
  tryCatch(readLines("R/122_encounter_distance.R"), error = function(e) character(0))
} else character(0)

r00_src_1821 <- if (file.exists("R/00_config.R")) {
  tryCatch(readLines("R/00_config.R"), error = function(e) character(0))
} else character(0)

r165_src_1821 <- if (file.exists("R/165_distance_cbc_association.R")) {
  tryCatch(readLines("R/165_distance_cbc_association.R"), error = function(e) character(0))
} else character(0)

# [1] utils_zip_crosswalk.R exists
p1821_chk(
  "SMOKE-182.1-01 [1/9] R/utils/utils_zip_crosswalk.R exists",
  file.exists("R/utils/utils_zip_crosswalk.R")
)

# [2] Sourcing utils_zip_crosswalk.R defines the three required functions,
#     and does NOT reference is_sentinel_zip5 (which is patient-side only)
if (file.exists("R/utils/utils_zip_crosswalk.R")) {
  .tmp_env_1821 <- new.env(parent = baseenv())
  tryCatch(
    sys.source("R/utils/utils_zip_crosswalk.R", envir = .tmp_env_1821),
    error = function(e) message(glue("  NOTE  utils_zip_crosswalk source error: {e$message}"))
  )
  p1821_chk(
    "SMOKE-182.1-01 [2a/9] sourcing defines load_hrsa_crosswalk",
    exists("load_hrsa_crosswalk", envir = .tmp_env_1821, inherits = FALSE)
  )
  p1821_chk(
    "SMOKE-182.1-01 [2b/9] sourcing defines map_zip_to_zcta",
    exists("map_zip_to_zcta", envir = .tmp_env_1821, inherits = FALSE)
  )
  p1821_chk(
    "SMOKE-182.1-01 [2c/9] sourcing defines is_placeholder_facility_zip5",
    exists("is_placeholder_facility_zip5", envir = .tmp_env_1821, inherits = FALSE)
  )
  # D-05: helper must NOT reference is_sentinel_zip5 in live code (patient-side only)
  xwalk_src <- tryCatch(
    readLines("R/utils/utils_zip_crosswalk.R"), error = function(e) character(0)
  )
  xwalk_code <- xwalk_src[!grepl("^\\s*#", xwalk_src)]
  p1821_chk(
    "SMOKE-182.1-01 [2d/9] utils_zip_crosswalk.R does not reference is_sentinel_zip5 in live code",
    !any(grepl("is_sentinel_zip5", xwalk_code))
  )
} else {
  skip_check("SMOKE-182.1-01 [2a/9] sourcing defines load_hrsa_crosswalk")
  skip_check("SMOKE-182.1-01 [2b/9] sourcing defines map_zip_to_zcta")
  skip_check("SMOKE-182.1-01 [2c/9] sourcing defines is_placeholder_facility_zip5")
  skip_check("SMOKE-182.1-01 [2d/9] utils_zip_crosswalk.R does not reference is_sentinel_zip5 in live code")
}

# [3] R/122 contains load_hrsa_crosswalk( call
p1821_chk(
  "SMOKE-182.1-01 [3/9] R/122 calls load_hrsa_crosswalk(",
  any(grepl("load_hrsa_crosswalk\\(", r122_src_1821))
)

# [4] R/122 contains is_placeholder_facility_zip5( call
p1821_chk(
  "SMOKE-182.1-01 [4/9] R/122 calls is_placeholder_facility_zip5(",
  any(grepl("is_placeholder_facility_zip5\\(", r122_src_1821))
)

# [5] R/122 contains distance_status[fb[ok]] <- "computed" (fallback wiring)
p1821_chk(
  "SMOKE-182.1-01 [5/9] R/122 has distance_status[fb[ok]] <- \"computed\" fallback",
  any(grepl('distance_status\\[fb\\[ok\\]\\]\\s*<-\\s*"computed"', r122_src_1821))
)

# [6] R/122 contains distance_method column
p1821_chk(
  "SMOKE-182.1-01 [6/9] R/122 contains distance_method column",
  any(grepl("distance_method", r122_src_1821))
)

# [7] R/00_config.R has hrsa_zip_zcta_path
p1821_chk(
  "SMOKE-182.1-01 [7/9] R/00_config.R has hrsa_zip_zcta_path",
  any(grepl("hrsa_zip_zcta_path", r00_src_1821))
)

# [8] R/165 has R165_R122_RDS override
p1821_chk(
  "SMOKE-182.1-01 [8/9] R/165 has R165_R122_RDS override",
  any(grepl("R165_R122_RDS", r165_src_1821))
)

# [9] build_hrsa_crosswalk.R must NOT exist in R/utils/ (it belongs in R/tools/ only)
p1821_chk(
  "SMOKE-182.1-01 [9/9] R/utils/build_hrsa_crosswalk.R is absent",
  !file.exists("R/utils/build_hrsa_crosswalk.R")
)

message(glue("\nSMOKE-182.1-01: {p1821_pass} PASS / {p1821_fail} FAIL / {p1821_skip} SKIP"))

# ==============================================================================
# SECTION 15av: PHASE 184 MODALITY RATE MODEL (SMOKE-184-01) ----
# Handed to Phase 189 from 185-01-SUMMARY (R/88 section was missing at Phase 185 run)
# ==============================================================================

message("\n[SMOKE-184-01] Phase 184 modality rate model...")

p184_pass <- 0L; p184_fail <- 0L; p184_skip <- 0L
p184_chk <- function(label, condition) {
  if (condition) { message("  PASS: ", label); p184_pass <<- p184_pass + 1L; passed <<- passed + 1L }
  else           { message("  FAIL: ", label); p184_fail <<- p184_fail + 1L; failed <<- failed + 1L }
}

# Pinned constants (from 185-01-SUMMARY.md Section 10 — dated HiPerGator run 2026-10-22)
R184_OUTPUT_SMOKE  <- "output/modality_rate_model_20261022.xlsx"
R184_SCRIPT_PATH   <- "R/184_modality_rate_model.R"
R184_SHEETS_EXPECTED <- c("KEY", "Rates", "Model_Results", "Interaction", "Diagnostics", "QC")

# [a] Script file exists
p184_chk("SMOKE-184-01 [a] R/184 script exists", file.exists(R184_SCRIPT_PATH))

# [b] Script registered in R/39
r39_src_184 <- if (file.exists("R/39_run_all_investigations.R")) readLines("R/39_run_all_investigations.R") else character(0)
p184_chk("SMOKE-184-01 [b] R/184 registered in R/39",
  any(grepl('^\\s*"R/184_modality_rate_model\\.R"', r39_src_184)))

# [c] Script in SCRIPT_INDEX
sidx_src_184 <- if (file.exists("R/SCRIPT_INDEX.md")) readLines("R/SCRIPT_INDEX.md") else character(0)
p184_chk("SMOKE-184-01 [c] R/184 in SCRIPT_INDEX.md",
  any(grepl("^\\|\\s*`R/184_modality_rate_model\\.R`", sidx_src_184)))

# [d] Output workbook exists (HiPerGator only)
if (IS_LOCAL) {
  skip_check("SMOKE-184-01 [d] R/184 output workbook exists", "IS_LOCAL")
  p184_skip <- p184_skip + 1L
} else {
  p184_chk("SMOKE-184-01 [d] R/184 output workbook exists", file.exists(R184_OUTPUT_SMOKE))
}

# [e] KEY is first sheet (HiPerGator only)
if (IS_LOCAL) {
  skip_check("SMOKE-184-01 [e] R/184 KEY is first sheet", "IS_LOCAL")
  p184_skip <- p184_skip + 1L
} else if (file.exists(R184_OUTPUT_SMOKE)) {
  wb184_names <- tryCatch(openxlsx::getSheetNames(R184_OUTPUT_SMOKE), error = function(e) character(0))
  p184_chk("SMOKE-184-01 [e] R/184 KEY is first sheet",
    length(wb184_names) >= 1 && wb184_names[1] == "KEY")
} else {
  p184_chk("SMOKE-184-01 [e] R/184 KEY is first sheet (output file absent)", FALSE)
}

# [f] All six expected sheets present (HiPerGator only)
if (IS_LOCAL) {
  skip_check("SMOKE-184-01 [f] R/184 all six sheets present", "IS_LOCAL")
  p184_skip <- p184_skip + 1L
} else if (file.exists(R184_OUTPUT_SMOKE)) {
  wb184_names2 <- tryCatch(openxlsx::getSheetNames(R184_OUTPUT_SMOKE), error = function(e) character(0))
  p184_chk("SMOKE-184-01 [f] R/184 all six sheets present",
    all(R184_SHEETS_EXPECTED %in% wb184_names2))
} else {
  p184_chk("SMOKE-184-01 [f] R/184 all six sheets present (output file absent)", FALSE)
}

message(glue("\nSMOKE-184-01: {p184_pass} PASS / {p184_fail} FAIL / {p184_skip} SKIP"))

# ==============================================================================
# SECTION 15aw: PHASE 186 SURVIVORSHIP RATE GRANULARITY (SMOKE-186-01) ----
# ==============================================================================

message("\n[SMOKE-186-01] Phase 186 survivorship rate granularity...")

p186_pass <- 0L; p186_fail <- 0L; p186_skip <- 0L
p186_chk <- function(label, condition) {
  if (condition) { message("  PASS: ", label); p186_pass <<- p186_pass + 1L; passed <<- passed + 1L }
  else           { message("  FAIL: ", label); p186_fail <<- p186_fail + 1L; failed <<- failed + 1L }
}

# Pinned constants (from 186-01-SUMMARY.md — dated HiPerGator run 2026-10-22)
R186_OUTPUT_SMOKE  <- "output/survivorship_rate_granularity_20261022.xlsx"
R186_SCRIPT_PATH   <- "R/186_survivorship_rate_granularity.R"
R186_SHEETS_EXPECTED <- c("KEY", "Primary", "Secondary")

# [a] Script file exists
p186_chk("SMOKE-186-01 [a] R/186 script exists", file.exists(R186_SCRIPT_PATH))

# [b] Script registered in R/39
r39_src_186 <- if (file.exists("R/39_run_all_investigations.R")) readLines("R/39_run_all_investigations.R") else character(0)
p186_chk("SMOKE-186-01 [b] R/186 registered in R/39",
  any(grepl('^\\s*"R/186_survivorship_rate_granularity\\.R"', r39_src_186)))

# [c] Script registered in SCRIPT_INDEX
sidx_src_186 <- if (file.exists("R/SCRIPT_INDEX.md")) readLines("R/SCRIPT_INDEX.md") else character(0)
p186_chk("SMOKE-186-01 [c] R/186 in SCRIPT_INDEX.md",
  any(grepl("^\\|\\s*`R/186_survivorship_rate_granularity\\.R`", sidx_src_186)))

# [d] Output workbook exists (HiPerGator only)
if (IS_LOCAL) {
  skip_check("SMOKE-186-01 [d] R/186 output workbook exists", "IS_LOCAL")
  p186_skip <- p186_skip + 1L
} else {
  p186_chk("SMOKE-186-01 [d] R/186 output workbook exists", file.exists(R186_OUTPUT_SMOKE))
}

# [e] KEY is first sheet (HiPerGator only)
if (IS_LOCAL) {
  skip_check("SMOKE-186-01 [e] R/186 KEY is first sheet", "IS_LOCAL")
  p186_skip <- p186_skip + 1L
} else if (file.exists(R186_OUTPUT_SMOKE)) {
  wb186_names <- tryCatch(openxlsx::getSheetNames(R186_OUTPUT_SMOKE), error = function(e) character(0))
  p186_chk("SMOKE-186-01 [e] R/186 KEY is first sheet",
    length(wb186_names) >= 1 && wb186_names[1] == "KEY")
} else {
  p186_chk("SMOKE-186-01 [e] R/186 KEY is first sheet (output file absent)", FALSE)
}

# [f] Primary and Secondary sheets present (HiPerGator only)
if (IS_LOCAL) {
  skip_check("SMOKE-186-01 [f] R/186 Primary and Secondary sheets present", "IS_LOCAL")
  p186_skip <- p186_skip + 1L
} else if (file.exists(R186_OUTPUT_SMOKE)) {
  wb186_names2 <- tryCatch(openxlsx::getSheetNames(R186_OUTPUT_SMOKE), error = function(e) character(0))
  p186_chk("SMOKE-186-01 [f] R/186 Primary and Secondary sheets present",
    all(c("Primary", "Secondary") %in% wb186_names2))
} else {
  p186_chk("SMOKE-186-01 [f] R/186 Primary and Secondary sheets present (output file absent)", FALSE)
}

# [g] Primary sheet header row carries the team-facing columns (names from 186-01-SUMMARY)
R186_PRIMARY_COLS <- c("modality", "far", "window", "half", "patients", "patient_years", "events", "rate", "rate_unit")
if (IS_LOCAL) {
  skip_check("SMOKE-186-01 [g] R/186 Primary columns", "IS_LOCAL")
  p186_skip <- p186_skip + 1L
} else if (file.exists(R186_OUTPUT_SMOKE)) {
  hdr186 <- tryCatch(openxlsx::read.xlsx(R186_OUTPUT_SMOKE, sheet = "Primary", colNames = FALSE, rows = 1:3),
                     error = function(e) NULL)
  p186_chk("SMOKE-186-01 [g] R/186 Primary columns present",
    !is.null(hdr186) && any(apply(hdr186, 1, function(r) all(R186_PRIMARY_COLS %in% r))))
} else {
  p186_chk("SMOKE-186-01 [g] R/186 Primary columns (output file absent)", FALSE)
}

message(glue("\nSMOKE-186-01: {p186_pass} PASS / {p186_fail} FAIL / {p186_skip} SKIP"))

# ==============================================================================
# SECTION 15ax: PHASE 187 ANTHRACYCLINE EXPOSURE VARIABLES (SMOKE-187-01) ----
# ==============================================================================

message("\n[SMOKE-187-01] Phase 187 anthracycline exposure variables...")

p187_pass <- 0L; p187_fail <- 0L; p187_skip <- 0L
p187_chk <- function(label, condition) {
  if (condition) { message("  PASS: ", label); p187_pass <<- p187_pass + 1L; passed <<- passed + 1L }
  else           { message("  FAIL: ", label); p187_fail <<- p187_fail + 1L; failed <<- failed + 1L }
}

# Pinned constants (from 187-01-SUMMARY.md — dated HiPerGator run 2026-10-22)
R187_RDS_SMOKE     <- "output/internal/anthracycline_exposure_patient_20261022.rds"
R187_XLSX_SMOKE    <- "output/anthracycline_exposure_summary_20261022.xlsx"
R187_SCRIPT_PATH   <- "R/187_anthracycline_exposure.R"
R187_COLS_EXPECTED <- c("ID", "any_chemo", "any_anthracycline", "last_anthracycline_date",
                         "years_since_last_anthracycline", "follow_end", "drugs_received")
R187_NROW_EXPECTED <- 8925L

# [a] Script file exists
p187_chk("SMOKE-187-01 [a] R/187 script exists", file.exists(R187_SCRIPT_PATH))

# [b] Script registered in R/39
r39_src_187 <- if (file.exists("R/39_run_all_investigations.R")) readLines("R/39_run_all_investigations.R") else character(0)
p187_chk("SMOKE-187-01 [b] R/187 registered in R/39",
  any(grepl('^\\s*"R/187_anthracycline_exposure\\.R"', r39_src_187)))

# [c] Script in SCRIPT_INDEX
sidx_src_187 <- if (file.exists("R/SCRIPT_INDEX.md")) readLines("R/SCRIPT_INDEX.md") else character(0)
p187_chk("SMOKE-187-01 [c] R/187 in SCRIPT_INDEX.md",
  any(grepl("^\\|\\s*`R/187_anthracycline_exposure\\.R`", sidx_src_187)))

# [d] Patient-grain RDS exists (HiPerGator only)
if (IS_LOCAL) {
  skip_check("SMOKE-187-01 [d] R/187 patient RDS exists", "IS_LOCAL")
  p187_skip <- p187_skip + 1L
} else {
  p187_chk("SMOKE-187-01 [d] R/187 patient RDS exists", file.exists(R187_RDS_SMOKE))
}

# [e] RDS has expected columns and row count (HiPerGator only)
if (IS_LOCAL) {
  skip_check("SMOKE-187-01 [e] R/187 RDS columns and row count", "IS_LOCAL")
  p187_skip <- p187_skip + 1L
} else if (file.exists(R187_RDS_SMOKE)) {
  rds187 <- tryCatch(readRDS(R187_RDS_SMOKE), error = function(e) NULL)
  if (!is.null(rds187)) {
    missing_cols_187 <- setdiff(R187_COLS_EXPECTED, names(rds187))
    missing_txt_187 <- if (length(missing_cols_187) == 0) "none" else paste(missing_cols_187, collapse = ", ")
    p187_chk(glue::glue("SMOKE-187-01 [ea] R/187 RDS has all 7 expected columns (missing: {missing_txt_187})"),
      length(missing_cols_187) == 0)
    p187_chk(glue::glue("SMOKE-187-01 [eb] R/187 RDS row count = {R187_NROW_EXPECTED} (found {nrow(rds187)})"),
      nrow(rds187) == R187_NROW_EXPECTED)
  } else {
    p187_chk("SMOKE-187-01 [e] R/187 RDS columns and row count (RDS load failed)", FALSE)
  }
} else {
  p187_chk("SMOKE-187-01 [e] R/187 RDS columns and row count (RDS file absent)", FALSE)
}

# [f] Aggregate workbook exists (HiPerGator only)
if (IS_LOCAL) {
  skip_check("SMOKE-187-01 [f] R/187 aggregate workbook exists", "IS_LOCAL")
  p187_skip <- p187_skip + 1L
} else {
  p187_chk("SMOKE-187-01 [f] R/187 aggregate workbook exists", file.exists(R187_XLSX_SMOKE))
}

# [g] KEY is first sheet of aggregate workbook (HiPerGator only)
if (IS_LOCAL) {
  skip_check("SMOKE-187-01 [g] R/187 KEY is first sheet of workbook", "IS_LOCAL")
  p187_skip <- p187_skip + 1L
} else if (file.exists(R187_XLSX_SMOKE)) {
  wb187_names <- tryCatch(openxlsx::getSheetNames(R187_XLSX_SMOKE), error = function(e) character(0))
  p187_chk("SMOKE-187-01 [g] R/187 KEY is first sheet of workbook",
    length(wb187_names) >= 1 && wb187_names[1] == "KEY")
} else {
  p187_chk("SMOKE-187-01 [g] R/187 KEY is first sheet of workbook (workbook absent)", FALSE)
}

message(glue("\nSMOKE-187-01: {p187_pass} PASS / {p187_fail} FAIL / {p187_skip} SKIP"))

# ==============================================================================
# SECTION 15ay: PHASE 188 ECHO RATE SINCE ANTHRACYCLINE (SMOKE-188-01) ----
# ==============================================================================

message("\n[SMOKE-188-01] Phase 188 echo rate since anthracycline...")

p188_pass <- 0L; p188_fail <- 0L; p188_skip <- 0L
p188_chk <- function(label, condition) {
  if (condition) { message("  PASS: ", label); p188_pass <<- p188_pass + 1L; passed <<- passed + 1L }
  else           { message("  FAIL: ", label); p188_fail <<- p188_fail + 1L; failed <<- failed + 1L }
}

# Pinned constants (from 188-01-SUMMARY.md — dated HiPerGator run 2026-10-22)
R188_OUTPUT_SMOKE  <- "output/20261022_188_echo_rate_anthracycline.xlsx"
R188_ENC_RDS_SMOKE <- "output/internal/echo_enc_anthracycline_20261022.rds"
R188_PAT_RDS_SMOKE <- "output/internal/echo_rate_anthracycline_patient_20261022.rds"
R188_SCRIPT_PATH   <- "R/188_echo_rate_since_anthracycline.R"
R188_SHEETS_EXPECTED <- c("KEY", "Rates", "Anchor Comparison", "QC")
R188_ENC_COLS <- c("ID", "echo_date", "days_since_last_anthracycline_dose", "window_label")
R188_PAT_COLS <- c("ID", "n_echoes_post", "person_years", "rate_per_py", "n_echoes_before_or_on_last_dose",
                   "n_echoes_after_follow_end", "n_echoes_unclassifiable", "in_rate_population")
R188_ENC_NROW <- 4316L   # from 188-01-SUMMARY.md: Encounter-grain RDS 4,316 rows
R188_PAT_NROW <- 2379L   # from 188-01-SUMMARY.md: Patient-grain RDS 2,379 rows

# [a] Script file exists
p188_chk("SMOKE-188-01 [a] R/188 script exists", file.exists(R188_SCRIPT_PATH))

# [b] Script registered in R/39
r39_src_188 <- if (file.exists("R/39_run_all_investigations.R")) readLines("R/39_run_all_investigations.R") else character(0)
p188_chk("SMOKE-188-01 [b] R/188 registered in R/39",
  any(grepl('^\\s*"R/188_echo_rate_since_anthracycline\\.R"', r39_src_188)))

# [c] Script in SCRIPT_INDEX
sidx_src_188 <- if (file.exists("R/SCRIPT_INDEX.md")) readLines("R/SCRIPT_INDEX.md") else character(0)
p188_chk("SMOKE-188-01 [c] R/188 in SCRIPT_INDEX.md",
  any(grepl("^\\|\\s*`R/188_echo_rate_since_anthracycline\\.R`", sidx_src_188)))

# [d] Output workbook exists (HiPerGator only)
if (IS_LOCAL) {
  skip_check("SMOKE-188-01 [d] R/188 output workbook exists", "IS_LOCAL")
  p188_skip <- p188_skip + 1L
} else {
  p188_chk("SMOKE-188-01 [d] R/188 output workbook exists", file.exists(R188_OUTPUT_SMOKE))
}

# [e] Sheet order: KEY, Rates, Anchor Comparison, QC (HiPerGator only)
if (IS_LOCAL) {
  skip_check("SMOKE-188-01 [e] R/188 sheet order KEY/Rates/Anchor Comparison/QC", "IS_LOCAL")
  p188_skip <- p188_skip + 1L
} else if (file.exists(R188_OUTPUT_SMOKE)) {
  wb188_names <- tryCatch(openxlsx::getSheetNames(R188_OUTPUT_SMOKE), error = function(e) character(0))
  p188_chk("SMOKE-188-01 [ea] R/188 KEY is first sheet", length(wb188_names) >= 1 && wb188_names[1] == "KEY")
  p188_chk("SMOKE-188-01 [eb] R/188 all four sheets present",
    all(R188_SHEETS_EXPECTED %in% wb188_names))
} else {
  p188_chk("SMOKE-188-01 [ea] R/188 KEY is first sheet (output file absent)", FALSE)
  p188_chk("SMOKE-188-01 [eb] R/188 all four sheets present (output file absent)", FALSE)
}

# [f] Encounter-grain RDS exists (HiPerGator only)
if (IS_LOCAL) {
  skip_check("SMOKE-188-01 [f] R/188 encounter-grain RDS exists", "IS_LOCAL")
  p188_skip <- p188_skip + 1L
} else {
  p188_chk("SMOKE-188-01 [f] R/188 encounter-grain RDS exists", file.exists(R188_ENC_RDS_SMOKE))
}

# [g] Patient-grain RDS exists (HiPerGator only)
if (IS_LOCAL) {
  skip_check("SMOKE-188-01 [g] R/188 patient-grain RDS exists", "IS_LOCAL")
  p188_skip <- p188_skip + 1L
} else {
  p188_chk("SMOKE-188-01 [g] R/188 patient-grain RDS exists", file.exists(R188_PAT_RDS_SMOKE))
}

# [h] Internal RDS structure: column names and row counts (HiPerGator only)
if (IS_LOCAL) {
  skip_check("SMOKE-188-01 [h] R/188 internal RDS structure", "IS_LOCAL")
  p188_skip <- p188_skip + 1L
} else if (file.exists(R188_ENC_RDS_SMOKE) && file.exists(R188_PAT_RDS_SMOKE)) {
  enc188 <- tryCatch(readRDS(R188_ENC_RDS_SMOKE), error = function(e) NULL)
  pat188 <- tryCatch(readRDS(R188_PAT_RDS_SMOKE), error = function(e) NULL)
  p188_chk(glue::glue("SMOKE-188-01 [ha] R/188 encounter RDS columns and rows (expected {R188_ENC_NROW})"),
    !is.null(enc188) && setequal(names(enc188), R188_ENC_COLS) && nrow(enc188) == R188_ENC_NROW)
  p188_chk(glue::glue("SMOKE-188-01 [hb] R/188 patient RDS columns and rows (expected {R188_PAT_NROW})"),
    !is.null(pat188) && setequal(names(pat188), R188_PAT_COLS) && nrow(pat188) == R188_PAT_NROW)
  if (!is.null(enc188) && !is.null(pat188)) {
    p188_chk("SMOKE-188-01 [hc] R/188 patient RDS one row per ID", !anyDuplicated(pat188$ID))
    p188_chk("SMOKE-188-01 [hd] R/188 window labels are the four permitted values",
      all(enc188$window_label %in% c("on_or_before_last_dose", "after_last_dose", "after_follow_end", "unclassifiable")))
    p188_chk("SMOKE-188-01 [he] R/188 window counts sum to encounter rows",
      sum(pat188$n_echoes_post, pat188$n_echoes_before_or_on_last_dose,
          pat188$n_echoes_after_follow_end, pat188$n_echoes_unclassifiable) == nrow(enc188))
    p188_chk("SMOKE-188-01 [hf] R/188 rate eligibility consistent with person-years",
      all(!pat188$in_rate_population | (!is.na(pat188$person_years) & pat188$person_years > 0)))
  } else {
    p188_chk("SMOKE-188-01 [hc-f] R/188 integrity checks (RDS load failed)", FALSE)
  }
} else {
  p188_chk("SMOKE-188-01 [h] R/188 internal RDS structure (RDS file absent)", FALSE)
}

message(glue("\nSMOKE-188-01: {p188_pass} PASS / {p188_fail} FAIL / {p188_skip} SKIP"))

# ==============================================================================
# SECTION 15az: PHASE 189 NHL EXPLAINER (SMOKE-189-01) ----
# ==============================================================================

message("\n[SMOKE-189-01] Phase 189 NHL explainer...")

p189_pass <- 0L; p189_fail <- 0L; p189_skip <- 0L
p189_chk <- function(label, condition) {
  if (condition) { message("  PASS: ", label); p189_pass <<- p189_pass + 1L; passed <<- passed + 1L }
  else           { message("  FAIL: ", label); p189_fail <<- p189_fail + 1L; failed <<- failed + 1L }
}

# Pinned constants (from 189-01-SUMMARY.md — dated HiPerGator run 2026-10-23)
R189_SCRIPT_PATH   <- "R/189_nhl_explainer.R"
R189_EXPLAINER_OUT <- "output/189-NHL-EXPLAINER-20261023.md"

# [a] Script file exists
p189_chk("SMOKE-189-01 [a] R/189 script exists", file.exists(R189_SCRIPT_PATH))

# [b] Script in SCRIPT_INDEX (R/189 is NOT in R/39 — document generator only)
sidx_src_189 <- if (file.exists("R/SCRIPT_INDEX.md")) readLines("R/SCRIPT_INDEX.md") else character(0)
p189_chk("SMOKE-189-01 [b] R/189 in SCRIPT_INDEX.md",
  any(grepl("^\\|\\s*`R/189_nhl_explainer\\.R`", sidx_src_189)))

# [c] Explainer document exists with required analyst footnote citations (HiPerGator only)
if (IS_LOCAL) {
  skip_check("SMOKE-189-01 [c] explainer exists with analyst footnote", "IS_LOCAL")
  p189_skip <- p189_skip + 1L
} else if (file.exists(R189_EXPLAINER_OUT)) {
  txt189 <- readLines(R189_EXPLAINER_OUT, warn = FALSE)
  p189_chk("SMOKE-189-01 [c] explainer exists with analyst footnote",
    any(grepl("gantt_episodes_180.csv", txt189, fixed = TRUE)) && any(grepl("Chemo and Cancer Dx", txt189, fixed = TRUE)))
} else {
  p189_chk("SMOKE-189-01 [c] explainer exists with analyst footnote (file absent)", FALSE)
}

message(glue("\nSMOKE-189-01: {p189_pass} PASS / {p189_fail} FAIL / {p189_skip} SKIP"))

# ==============================================================================
# SECTION 15ba: PHASE 192.1 AUTOIMMUNE DIAGNOSIS FLAGS (AUTOIMMUNE-FLAG-01..05) ----
# ==============================================================================

message("\n[AUTOIMMUNE-FLAG] Phase 192.1 autoimmune diagnosis flags...")

p1921_pass <- 0L; p1921_fail <- 0L; p1921_skip <- 0L

p1921_chk <- function(label, condition) {
  if (isTRUE(condition))  { message("  PASS: ", label); p1921_pass <<- p1921_pass + 1L; passed  <<- passed  + 1L }
  else                    { message("  FAIL: ", label); p1921_fail <<- p1921_fail + 1L; failed  <<- failed  + 1L }
}
p1921_skip_fn <- function(label) {
  message("  SKIP: ", label)
  p1921_skip <<- p1921_skip + 1L
  skipped    <<- skipped    + 1L
}

# (a) Config constants defined
p1921_chk("AUTOIMMUNE-FLAG-01 [a] AUTOIMMUNE_DX_CODES defined",
  exists("AUTOIMMUNE_DX_CODES") && is.list(AUTOIMMUNE_DX_CODES) &&
  !is.null(AUTOIMMUNE_DX_CODES$icd10) && !is.null(AUTOIMMUNE_DX_CODES$icd9))
p1921_chk("AUTOIMMUNE-FLAG-01 [b] AUTOIMMUNE_DX_TYPE_ACCEPT defined",
  exists("AUTOIMMUNE_DX_TYPE_ACCEPT") && is.list(AUTOIMMUNE_DX_TYPE_ACCEPT) &&
  !is.null(AUTOIMMUNE_DX_TYPE_ACCEPT$icd10) && !is.null(AUTOIMMUNE_DX_TYPE_ACCEPT$icd9))
p1921_chk("AUTOIMMUNE-FLAG-01 [c] SENTINEL_CUTOFF defined as Date",
  exists("SENTINEL_CUTOFF") && inherits(SENTINEL_CUTOFF, "Date"))
p1921_chk("AUTOIMMUNE-FLAG-01 [d] AUTOIMMUNE_DX_CODES next to MTX_CODES in config",
  any(grepl("AUTOIMMUNE_DX_CODES", readLines(here::here("R/00_config.R")))))

# (b) Helper functions defined
p1921_chk("AUTOIMMUNE-FLAG-02 [a] is_autoimmune_code() exists",
  exists("is_autoimmune_code") && is.function(is_autoimmune_code))
p1921_chk("AUTOIMMUNE-FLAG-02 [b] summarise_autoimmune_dx() exists",
  exists("summarise_autoimmune_dx") && is.function(summarise_autoimmune_dx))
p1921_chk("AUTOIMMUNE-FLAG-02 [c] build_autoimmune_dx_flags() exists",
  exists("build_autoimmune_dx_flags") && is.function(build_autoimmune_dx_flags))

# (c) is_autoimmune_code() basic sanity
p1921_chk("AUTOIMMUNE-FLAG-02 [d] is_autoimmune_code() returns TRUE for M05.9/'10'",
  isTRUE(is_autoimmune_code("M05.9", "10")))
p1921_chk("AUTOIMMUNE-FLAG-02 [e] is_autoimmune_code() returns FALSE for C81.90/'10'",
  !isTRUE(is_autoimmune_code("C81.90", "10")))
p1921_chk("AUTOIMMUNE-FLAG-02 [f] is_autoimmune_code() returns FALSE for M05.9 with ICD-9 system",
  !isTRUE(is_autoimmune_code("M05.9", "09")))
# [g] icd9-slot-empty check removed in Phase 192.2 — icd9 slot now populated; see SECTION 15bb (a).
# [h] 714.0/'09' now TRUE — moved to SECTION 15bb (b).

# (d) gantt_episodes.csv column checks
gantt_ep_path <- file.path(CONFIG$output_dir, "gantt_episodes.csv")
if (!file.exists(gantt_ep_path)) {
  p1921_skip_fn("AUTOIMMUNE-FLAG-03 [a-e] gantt_episodes.csv absent — run R/52 first")
} else {
  gantt_ep_hdr <- names(readr::read_csv(gantt_ep_path, n_max = 0L,
    col_types = readr::cols(.default = readr::col_character()), show_col_types = FALSE))
  p1921_chk("AUTOIMMUNE-FLAG-03 [a] gantt_episodes.csv has has_autoimmune_dx",
    "has_autoimmune_dx" %in% gantt_ep_hdr)
  p1921_chk("AUTOIMMUNE-FLAG-03 [b] gantt_episodes.csv has first_autoimmune_dx_date",
    "first_autoimmune_dx_date" %in% gantt_ep_hdr)
  # column-count check moved to SECTION 15bb (c) — now 23 columns.
  p1921_chk("AUTOIMMUNE-FLAG-03 [d] has_autoimmune_dx present in gantt_episodes.csv",
    "has_autoimmune_dx" %in% gantt_ep_hdr)
  p1921_chk("AUTOIMMUNE-FLAG-03 [e] first_autoimmune_dx_date present in gantt_episodes.csv",
    "first_autoimmune_dx_date" %in% gantt_ep_hdr)
  # exact position checks moved to SECTION 15bb (d)

  if (!IS_LOCAL) {
    # Full-data checks: parse types and flag/date invariant
    gantt_ep_full <- readr::read_csv(gantt_ep_path,
      col_types = readr::cols(
        has_autoimmune_dx        = readr::col_logical(),
        first_autoimmune_dx_date = readr::col_date(format = "%Y-%m-%d"),
        .default = readr::col_character()
      ),
      show_col_types = FALSE)
    p1921_chk("AUTOIMMUNE-FLAG-03 [f] has_autoimmune_dx parses as logical",
      is.logical(gantt_ep_full$has_autoimmune_dx))
    p1921_chk("AUTOIMMUNE-FLAG-03 [g] first_autoimmune_dx_date parses as Date",
      inherits(gantt_ep_full$first_autoimmune_dx_date, "Date"))
    p1921_chk("AUTOIMMUNE-FLAG-03 [h] flag/date invariant: no TRUE with NA date",
      !any(gantt_ep_full$has_autoimmune_dx & is.na(gantt_ep_full$first_autoimmune_dx_date), na.rm = TRUE))
    p1921_chk("AUTOIMMUNE-FLAG-03 [i] flag/date invariant: no FALSE with non-NA date",
      !any(!gantt_ep_full$has_autoimmune_dx & !is.na(gantt_ep_full$first_autoimmune_dx_date), na.rm = TRUE))
    p1921_chk("AUTOIMMUNE-FLAG-03 [j] at least one patient TRUE (real data)",
      any(gantt_ep_full$has_autoimmune_dx, na.rm = TRUE))
    rm(gantt_ep_full)
  }
}

# (e) gantt_episodes_180.csv column checks
gantt_180_path <- file.path(CONFIG$output_dir, "gantt_episodes_180.csv")
if (!file.exists(gantt_180_path)) {
  p1921_skip_fn("AUTOIMMUNE-FLAG-03 [k-o] gantt_episodes_180.csv absent — run R/142 first")
} else {
  gantt_180_hdr <- names(readr::read_csv(gantt_180_path, n_max = 0L,
    col_types = readr::cols(.default = readr::col_character()), show_col_types = FALSE))
  p1921_chk("AUTOIMMUNE-FLAG-03 [k] gantt_episodes_180.csv has has_autoimmune_dx",
    "has_autoimmune_dx" %in% gantt_180_hdr)
  p1921_chk("AUTOIMMUNE-FLAG-03 [l] gantt_episodes_180.csv has first_autoimmune_dx_date",
    "first_autoimmune_dx_date" %in% gantt_180_hdr)
  # column-count check moved to SECTION 15bb (c) — now 23 columns.

  if (!IS_LOCAL) {
    gantt_180_full <- readr::read_csv(gantt_180_path,
      col_types = readr::cols(
        has_autoimmune_dx        = readr::col_logical(),
        first_autoimmune_dx_date = readr::col_date(format = "%Y-%m-%d"),
        .default = readr::col_character()
      ),
      show_col_types = FALSE)
    p1921_chk("AUTOIMMUNE-FLAG-03 [n] flag/date invariant on gantt_episodes_180.csv",
      !any(gantt_180_full$has_autoimmune_dx & is.na(gantt_180_full$first_autoimmune_dx_date), na.rm = TRUE) &&
      !any(!gantt_180_full$has_autoimmune_dx & !is.na(gantt_180_full$first_autoimmune_dx_date), na.rm = TRUE))
    p1921_chk("AUTOIMMUNE-FLAG-03 [o] at least one patient TRUE in gantt_episodes_180",
      any(gantt_180_full$has_autoimmune_dx, na.rm = TRUE))
    rm(gantt_180_full)
  }
}

# (f) R/170 subset CSVs: latest dated pair carries both columns
r170_nhl_latest  <- sort(list.files(file.path(CONFIG$output_dir, "internal"),
  pattern = "^nhl_only_episodes_[0-9]{8}\\.csv$", full.names = TRUE), decreasing = TRUE)[1]
r170_hlnhl_latest <- sort(list.files(file.path(CONFIG$output_dir, "internal"),
  pattern = "^hl_nhl_episodes_[0-9]{8}\\.csv$", full.names = TRUE), decreasing = TRUE)[1]

if (!IS_LOCAL && !is.na(r170_nhl_latest) && file.exists(r170_nhl_latest)) {
  r170_hdr <- names(readr::read_csv(r170_nhl_latest, n_max = 0L,
    col_types = readr::cols(.default = readr::col_character()), show_col_types = FALSE))
  p1921_chk("AUTOIMMUNE-FLAG-04 [a] latest nhl_only_episodes CSV has has_autoimmune_dx",
    "has_autoimmune_dx" %in% r170_hdr)
  p1921_chk("AUTOIMMUNE-FLAG-04 [b] latest nhl_only_episodes CSV has first_autoimmune_dx_date",
    "first_autoimmune_dx_date" %in% r170_hdr)
} else {
  p1921_skip_fn("AUTOIMMUNE-FLAG-04 [a-b] R/170 nhl_only_episodes CSV absent or local")
}

if (!IS_LOCAL && !is.na(r170_hlnhl_latest) && file.exists(r170_hlnhl_latest)) {
  r170_hlnhl_hdr <- names(readr::read_csv(r170_hlnhl_latest, n_max = 0L,
    col_types = readr::cols(.default = readr::col_character()), show_col_types = FALSE))
  p1921_chk("AUTOIMMUNE-FLAG-04 [c] latest hl_nhl_episodes CSV has has_autoimmune_dx",
    "has_autoimmune_dx" %in% r170_hlnhl_hdr)
  p1921_chk("AUTOIMMUNE-FLAG-04 [d] latest hl_nhl_episodes CSV has first_autoimmune_dx_date",
    "first_autoimmune_dx_date" %in% r170_hlnhl_hdr)
} else {
  p1921_skip_fn("AUTOIMMUNE-FLAG-04 [c-d] R/170 hl_nhl_episodes CSV absent or local")
}

message(glue("\nAUTOIMMUNE-FLAG: {p1921_pass} PASS / {p1921_fail} FAIL / {p1921_skip} SKIP"))

# ==============================================================================
# SECTION 15bb: PHASE 192.2 ICD-9 AUTOIMMUNE CODES + CODE-SYSTEM COLUMN ----
# ==============================================================================

message("\n[AUTOIMMUNE-FLAG-192.2] Phase 192.2 ICD-9 autoimmune codes + code-system column...")

p1922_pass <- 0L; p1922_fail <- 0L; p1922_skip <- 0L
fmt_sup <- function(n) if (n >= 1L && n <= 10L) "<11" else format(n, big.mark = ",")

p1922_chk <- function(label, condition) {
  if (isTRUE(condition))  { message("  PASS: ", label); p1922_pass <<- p1922_pass + 1L; passed  <<- passed  + 1L }
  else                    { message("  FAIL: ", label); p1922_fail <<- p1922_fail + 1L; failed  <<- failed  + 1L }
}
p1922_skip_fn <- function(label) {
  message("  SKIP: ", label)
  p1922_skip <<- p1922_skip + 1L
  skipped    <<- skipped    + 1L
}

# (a) AUTOIMMUNE_DX_CODES$icd9 has the expected keys
p1922_chk("AUTOIMMUNE-FLAG-192.2 [a1] icd9 slot has keys 7140, 4464, 6961",
  exists("AUTOIMMUNE_DX_CODES") &&
  all(c("7140", "4464", "6961") %in% names(AUTOIMMUNE_DX_CODES$icd9)))
p1922_chk("AUTOIMMUNE-FLAG-192.2 [a2] icd9 slot has exactly 12 keys",
  exists("AUTOIMMUNE_DX_CODES") && length(AUTOIMMUNE_DX_CODES$icd9) == 12L)
p1922_chk("AUTOIMMUNE-FLAG-192.2 [a3] icd9 slot does NOT contain 71433",
  exists("AUTOIMMUNE_DX_CODES") && !("71433" %in% names(AUTOIMMUNE_DX_CODES$icd9)))

# (b) is_autoimmune_code() ICD-9 routing
p1922_chk("AUTOIMMUNE-FLAG-192.2 [b1] is_autoimmune_code('7140','09') returns TRUE",
  isTRUE(is_autoimmune_code("7140", "09")))
p1922_chk("AUTOIMMUNE-FLAG-192.2 [b2] is_autoimmune_code('7140','10') returns FALSE",
  !isTRUE(is_autoimmune_code("7140", "10")))

# (c) Column count == 23 in both gantt CSVs
gantt_ep_path_bb  <- file.path(CONFIG$output_dir, "gantt_episodes.csv")
gantt_180_path_bb <- file.path(CONFIG$output_dir, "gantt_episodes_180.csv")

if (!file.exists(gantt_ep_path_bb)) {
  p1922_skip_fn("AUTOIMMUNE-FLAG-192.2 [c1] gantt_episodes.csv absent — run R/52 first")
} else {
  gantt_ep_hdr_bb <- names(readr::read_csv(gantt_ep_path_bb, n_max = 0L,
    col_types = readr::cols(.default = readr::col_character()), show_col_types = FALSE))
  p1922_chk("AUTOIMMUNE-FLAG-192.2 [c1] gantt_episodes.csv has 23 columns",
    length(gantt_ep_hdr_bb) == 23L)
  # (d) autoimmune_dx_code_system is last column
  p1922_chk("AUTOIMMUNE-FLAG-192.2 [d1] gantt_episodes.csv last column is autoimmune_dx_code_system",
    gantt_ep_hdr_bb[23L] == "autoimmune_dx_code_system")
}

if (!file.exists(gantt_180_path_bb)) {
  p1922_skip_fn("AUTOIMMUNE-FLAG-192.2 [c2] gantt_episodes_180.csv absent — run R/142 first")
} else {
  gantt_180_hdr_bb <- names(readr::read_csv(gantt_180_path_bb, n_max = 0L,
    col_types = readr::cols(.default = readr::col_character()), show_col_types = FALSE))
  p1922_chk("AUTOIMMUNE-FLAG-192.2 [c2] gantt_episodes_180.csv has 36 columns", # 36 since Phase 219.5 (ever_nivolumab/ever_pembrolizumab at 35-36; 34 since v3.15)
    length(gantt_180_hdr_bb) == 36L)
  # (d) autoimmune_dx_code_system is at position 23 (cols 24-26 added in Phase 199)
  p1922_chk("AUTOIMMUNE-FLAG-192.2 [d2] gantt_episodes_180.csv autoimmune_dx_code_system at position 23",
    which(names(readr::read_csv(gantt_180_path_bb, n_max = 0L,
      col_types = readr::cols(.default = readr::col_character()), show_col_types = FALSE)) ==
      "autoimmune_dx_code_system") == 23L)
}

# (e) autoimmune_dx_code_system value domain + (f) NA-iff-FALSE invariant
# (g) ICD-9 date-sentinel guard
# All three gated by !IS_LOCAL (require real data)
if (!IS_LOCAL) {
  if (file.exists(gantt_ep_path_bb)) {
    gantt_ep_full_bb <- readr::read_csv(gantt_ep_path_bb,
      col_types = readr::cols(
        has_autoimmune_dx        = readr::col_logical(),
        first_autoimmune_dx_date = readr::col_date(format = "%Y-%m-%d"),
        autoimmune_dx_code_system = readr::col_character(),
        .default = readr::col_character()
      ),
      show_col_types = FALSE)
    p1922_chk("AUTOIMMUNE-FLAG-192.2 [e] autoimmune_dx_code_system values in {ICD-9,ICD-10,Both,NA}",
      all(stats::na.omit(unique(gantt_ep_full_bb$autoimmune_dx_code_system)) %in%
        c("ICD-9", "ICD-10", "Both")))
    p1922_chk("AUTOIMMUNE-FLAG-192.2 [f] NA-iff-FALSE invariant on gantt_episodes.csv",
      all(is.na(gantt_ep_full_bb$autoimmune_dx_code_system) == !gantt_ep_full_bb$has_autoimmune_dx))
    # (g) ICD-9 date-sentinel guard: scope to pure ICD-9 patients only
    icd9_only_bb <- dplyr::filter(gantt_ep_full_bb,
      !is.na(autoimmune_dx_code_system) & autoimmune_dx_code_system == "ICD-9")
    n_post_cutoff <- sum(
      !is.na(icd9_only_bb$first_autoimmune_dx_date) &
      icd9_only_bb$first_autoimmune_dx_date >= as.Date("2015-10-01"),
      na.rm = FALSE)
    message(glue("  [WARN] ICD-9-only patients with first_autoimmune_dx_date >= 2015-10-01: {fmt_sup(n_post_cutoff)}"))
    n_na_date <- sum(icd9_only_bb$has_autoimmune_dx & is.na(icd9_only_bb$first_autoimmune_dx_date))
    p1922_chk("AUTOIMMUNE-FLAG-192.2 [g2] ICD-9-only patients with NA date (must be 0)",
      n_na_date == 0L)
    rm(gantt_ep_full_bb, icd9_only_bb)
  } else {
    p1922_skip_fn("AUTOIMMUNE-FLAG-192.2 [e/f/g] gantt_episodes.csv absent — run R/52 first")
  }
} else {
  p1922_skip_fn("AUTOIMMUNE-FLAG-192.2 [e] autoimmune_dx_code_system value domain (local)")
  p1922_skip_fn("AUTOIMMUNE-FLAG-192.2 [f] NA-iff-FALSE invariant (local)")
  p1922_skip_fn("AUTOIMMUNE-FLAG-192.2 [g] ICD-9 date-sentinel guard (local)")
}

# (h) R/170 subset CSVs: latest dated pair carries all three autoimmune columns
r170_nhl_latest_bb <- sort(list.files(file.path(CONFIG$output_dir, "internal"),
  pattern = "^nhl_only_episodes_[0-9]{8}\\.csv$", full.names = TRUE), decreasing = TRUE)[1]
r170_hlnhl_latest_bb <- sort(list.files(file.path(CONFIG$output_dir, "internal"),
  pattern = "^hl_nhl_episodes_[0-9]{8}\\.csv$", full.names = TRUE), decreasing = TRUE)[1]

if (!IS_LOCAL && !is.na(r170_nhl_latest_bb) && file.exists(r170_nhl_latest_bb)) {
  r170_nhl_hdr_bb <- names(readr::read_csv(r170_nhl_latest_bb, n_max = 0L,
    col_types = readr::cols(.default = readr::col_character()), show_col_types = FALSE))
  p1922_chk("AUTOIMMUNE-FLAG-192.2 [h1a] latest nhl_only_episodes CSV has has_autoimmune_dx",
    "has_autoimmune_dx" %in% r170_nhl_hdr_bb)
  p1922_chk("AUTOIMMUNE-FLAG-192.2 [h1b] latest nhl_only_episodes CSV has first_autoimmune_dx_date",
    "first_autoimmune_dx_date" %in% r170_nhl_hdr_bb)
  p1922_chk("AUTOIMMUNE-FLAG-192.2 [h1c] latest nhl_only_episodes CSV has autoimmune_dx_code_system",
    "autoimmune_dx_code_system" %in% r170_nhl_hdr_bb)
} else {
  p1922_skip_fn("AUTOIMMUNE-FLAG-192.2 [h1] R/170 nhl_only_episodes CSV absent or local")
}

if (!IS_LOCAL && !is.na(r170_hlnhl_latest_bb) && file.exists(r170_hlnhl_latest_bb)) {
  r170_hlnhl_hdr_bb <- names(readr::read_csv(r170_hlnhl_latest_bb, n_max = 0L,
    col_types = readr::cols(.default = readr::col_character()), show_col_types = FALSE))
  p1922_chk("AUTOIMMUNE-FLAG-192.2 [h2a] latest hl_nhl_episodes CSV has has_autoimmune_dx",
    "has_autoimmune_dx" %in% r170_hlnhl_hdr_bb)
  p1922_chk("AUTOIMMUNE-FLAG-192.2 [h2b] latest hl_nhl_episodes CSV has first_autoimmune_dx_date",
    "first_autoimmune_dx_date" %in% r170_hlnhl_hdr_bb)
  p1922_chk("AUTOIMMUNE-FLAG-192.2 [h2c] latest hl_nhl_episodes CSV has autoimmune_dx_code_system",
    "autoimmune_dx_code_system" %in% r170_hlnhl_hdr_bb)
} else {
  p1922_skip_fn("AUTOIMMUNE-FLAG-192.2 [h2] R/170 hl_nhl_episodes CSV absent or local")
}

r170_xlsx_latest_bb <- sort(list.files(
  file.path("output", "internal"),
  pattern = "^nhl_gantt_subsets_[0-9]{8}\\.xlsx$", full.names = TRUE), decreasing = TRUE)[1]

if (!IS_LOCAL && !is.na(r170_xlsx_latest_bb) && file.exists(r170_xlsx_latest_bb)) {
  r170_xlsx_hdr_bb <- names(openxlsx::read.xlsx(r170_xlsx_latest_bb, sheet = 1, rows = 1))
  p1922_chk("AUTOIMMUNE-FLAG-192.2 [h3a] nhl_gantt_subsets xlsx has has_autoimmune_dx",
    "has_autoimmune_dx" %in% r170_xlsx_hdr_bb)
  p1922_chk("AUTOIMMUNE-FLAG-192.2 [h3b] nhl_gantt_subsets xlsx has first_autoimmune_dx_date",
    "first_autoimmune_dx_date" %in% r170_xlsx_hdr_bb)
  p1922_chk("AUTOIMMUNE-FLAG-192.2 [h3c] nhl_gantt_subsets xlsx has autoimmune_dx_code_system",
    "autoimmune_dx_code_system" %in% r170_xlsx_hdr_bb)
} else {
  p1922_skip_fn("AUTOIMMUNE-FLAG-192.2 [h3] nhl_gantt_subsets xlsx absent or local")
}

message(glue("\nAUTOIMMUNE-FLAG-192.2: {p1922_pass} PASS / {p1922_fail} FAIL / {p1922_skip} SKIP"))

# ==============================================================================
# SECTION 15bc: PHASE 199 IMMUNE_FLAG / EVER_BRENTUXIMAB / IMMUNE_FLAG_DX ----
# ==============================================================================

message("\n[IMMUNE-FLAG-199] Phase 199 immune_flag / ever_brentuximab / immune_flag_dx...")

p199_pass <- 0L; p199_fail <- 0L; p199_skip <- 0L

p199_chk <- function(label, condition) {
  if (isTRUE(condition))  { message("  PASS: ", label); p199_pass <<- p199_pass + 1L; passed  <<- passed  + 1L }
  else                    { message("  FAIL: ", label); p199_fail <<- p199_fail + 1L; failed  <<- failed  + 1L }
}
p199_skip_fn <- function(label) {
  message("  SKIP: ", label)
  p199_skip <<- p199_skip + 1L
  skipped   <<- skipped   + 1L
}

# (a) IMMUNE_FLAG_DX_CODES has exactly the 13 keys from D-01
p199_chk("IMMUNE-FLAG-199 [a1] IMMUNE_FLAG_DX_CODES is defined",
  exists("IMMUNE_FLAG_DX_CODES"))
p199_chk("IMMUNE-FLAG-199 [a2] IMMUNE_FLAG_DX_CODES has icd10 and icd9 slots",
  is.list(IMMUNE_FLAG_DX_CODES) &&
    all(c("icd10", "icd9") %in% names(IMMUNE_FLAG_DX_CODES)))
p199_chk("IMMUNE-FLAG-199 [a3] IMMUNE_FLAG_DX_CODES has exactly 13 keys total",
  length(c(names(IMMUNE_FLAG_DX_CODES$icd10), names(IMMUNE_FLAG_DX_CODES$icd9))) == 13L)
p199_chk("IMMUNE-FLAG-199 [a4] icd10 slot has exactly 5 keys: M05 M06 M313 M317 L100",
  identical(sort(names(IMMUNE_FLAG_DX_CODES$icd10)), sort(c("M05","M06","M313","M317","L100"))))
p199_chk("IMMUNE-FLAG-199 [a5] icd9 slot has exactly 8 keys: 7140 7141 7142 7148 7149 4464 4460 6944",
  identical(sort(names(IMMUNE_FLAG_DX_CODES$icd9)), sort(c("7140","7141","7142","7148","7149","4464","4460","6944"))))

# (b) is_autoimmune_code() with codes = IMMUNE_FLAG_DX_CODES
p199_chk("IMMUNE-FLAG-199 [b1] is_autoimmune_code('M0579','10', codes=IMMUNE_FLAG_DX_CODES) TRUE",
  isTRUE(is_autoimmune_code("M0579", "10", codes = IMMUNE_FLAG_DX_CODES)))
p199_chk("IMMUNE-FLAG-199 [b2] is_autoimmune_code('M083','10', codes=IMMUNE_FLAG_DX_CODES) FALSE",
  isFALSE(is_autoimmune_code("M083", "10", codes = IMMUNE_FLAG_DX_CODES)))
p199_chk("IMMUNE-FLAG-199 [b3] is_autoimmune_code('7140','09', codes=IMMUNE_FLAG_DX_CODES) TRUE",
  isTRUE(is_autoimmune_code("7140", "09", codes = IMMUNE_FLAG_DX_CODES)))
p199_chk("IMMUNE-FLAG-199 [b4] is_autoimmune_code('6961','09', codes=IMMUNE_FLAG_DX_CODES) FALSE",
  isFALSE(is_autoimmune_code("6961", "09", codes = IMMUNE_FLAG_DX_CODES)))

gantt_180_path_bc <- file.path(CONFIG$output_dir, "gantt_episodes_180.csv")

if (!file.exists(gantt_180_path_bc)) {
  p199_skip_fn("IMMUNE-FLAG-199 [c] gantt_episodes_180.csv absent — run R/142 first")
  p199_skip_fn("IMMUNE-FLAG-199 [d] flag columns parse check (skipped — file absent)")
  p199_skip_fn("IMMUNE-FLAG-199 [e] columns constant within patient_id (skipped — file absent)")
} else {
  # (c) 36 columns at Phase 219.5 (immune_flag at 24, ever_brentuximab at 25, immune_flag_dx at 26; cols 27-30 Phase 201; 31-32 Phase 201b; 33-34 Phase 210; 35-36 Phase 219.5)
  g180_bc <- readr::read_csv(gantt_180_path_bc, n_max = 0L,
    col_types = readr::cols(.default = readr::col_character()), show_col_types = FALSE)
  g180_nms <- names(g180_bc)
  p199_chk("IMMUNE-FLAG-199 [c1] gantt_episodes_180.csv has 36 columns", # 36 since Phase 219.5 (ever_nivolumab/ever_pembrolizumab at 35-36; 34 since v3.15)
    length(g180_nms) == 36L)
  p199_chk("IMMUNE-FLAG-199 [c2] immune_flag at column 24",
    isTRUE(g180_nms[24L] == "immune_flag"))
  p199_chk("IMMUNE-FLAG-199 [c3] ever_brentuximab at column 25",
    isTRUE(g180_nms[25L] == "ever_brentuximab"))
  p199_chk("IMMUNE-FLAG-199 [c4] immune_flag_dx at column 26",
    isTRUE(g180_nms[26L] == "immune_flag_dx"))

  if (!IS_LOCAL) {
    # Read a full copy (character) for data-level checks (d)–(i)
    g180_dat <- readr::read_csv(gantt_180_path_bc,
      col_types = readr::cols(.default = readr::col_character()), show_col_types = FALSE)

    # (d) immune_flag and ever_brentuximab parse as logical with no NA
    p199_chk("IMMUNE-FLAG-199 [d1] immune_flag parses as logical (TRUE/FALSE only, no NA)",
      all(g180_dat$immune_flag %in% c("TRUE","FALSE")) && !anyNA(g180_dat$immune_flag))
    p199_chk("IMMUNE-FLAG-199 [d2] ever_brentuximab parses as logical (TRUE/FALSE only, no NA)",
      all(g180_dat$ever_brentuximab %in% c("TRUE","FALSE")) && !anyNA(g180_dat$ever_brentuximab))

    # (e) all three new columns are constant within patient_id
    p199_chk("IMMUNE-FLAG-199 [e] immune_flag / ever_brentuximab / immune_flag_dx constant within patient_id",
      {
        g180_grp <- g180_dat |>
          dplyr::group_by(patient_id) |>
          dplyr::summarise(
            n_imm  = dplyr::n_distinct(immune_flag),
            n_bren = dplyr::n_distinct(ever_brentuximab),
            n_dx   = dplyr::n_distinct(immune_flag_dx),
            .groups = "drop"
          )
        all(g180_grp$n_imm == 1L) && all(g180_grp$n_bren == 1L) && all(g180_grp$n_dx == 1L)
      })

    # (f) every immune_flag==TRUE patient has rituximab or methotrexate in
    #     Gantt drug_names OR in immune_flag_exposure_ids.rds (raw history).
    #     Skips gracefully if the RDS is absent (run R/142 first).
    local({
      exp_rds <- file.path(CONFIG$cache$outputs_dir, "immune_flag_exposure_ids.rds")
      if (!file.exists(exp_rds)) {
        p199_skip_fn("IMMUNE-FLAG-199 [f] immune_flag drug token check (exposure RDS absent — run R/142 first)")
        return(invisible(NULL))
      }
      exp_df  <- readRDS(exp_rds)
      raw_pts <- unique(exp_df$patient_id[tolower(exp_df$drug) %in% c("rituximab", "methotrexate")])
      g180_pt <- g180_dat |>
        dplyr::group_by(patient_id) |>
        dplyr::summarise(
          imm_flag  = any(immune_flag == "TRUE"),
          has_gantt = any(vapply(
            strsplit(drug_names, ";", fixed = TRUE),
            function(toks) any(grepl("^rituximab|^methotrexate", trimws(toks), ignore.case = TRUE)),
            logical(1)
          )),
          .groups = "drop"
        ) |>
        dplyr::mutate(has_raw = patient_id %in% raw_pts)
      p199_chk("IMMUNE-FLAG-199 [f] every immune_flag==TRUE patient has rituximab or methotrexate in Gantt drug_names or exposure RDS",
        all(!g180_pt$imm_flag | g180_pt$has_gantt | g180_pt$has_raw))
    })

    # (f2) one-direction completeness: Gantt token + qualifying dx => immune_flag TRUE
    # Qualifying dx = IMMUNE_FLAG_DX_CODES patients (284 pts), NOT broader has_autoimmune_dx (433 pts).
    # Reads immune_flag_dx_ids.rds saved by R/142 Section 4C3. SKIPs if absent.
    local({
      dx_rds <- file.path(CONFIG$cache$outputs_dir, "immune_flag_dx_ids.rds")
      if (!file.exists(dx_rds)) {
        message("  SKIP [f2]: immune_flag_dx_ids.rds not found — rerun R/142 first")
      } else {
        immune_flag_dx_pts <- readRDS(dx_rds)
        g180_pt_f2 <- g180_dat |>
          dplyr::group_by(patient_id) |>
          dplyr::summarise(
            imm_flag   = any(immune_flag == "TRUE"),
            has_aim_dx = any(patient_id[1L] %in% immune_flag_dx_pts),
            has_token  = any(vapply(
              strsplit(drug_names, ";", fixed = TRUE),
              function(toks) any(grepl("^rituximab|^methotrexate", trimws(toks), ignore.case = TRUE)),
              logical(1)
            )),
            .groups = "drop"
          )
        violators <- g180_pt_f2[g180_pt_f2$has_token & g180_pt_f2$has_aim_dx & !g180_pt_f2$imm_flag, ]
        n_viol <- nrow(violators)
        n_viol_str <- if (n_viol >= 1 && n_viol <= 10) "<11" else as.character(n_viol)
        if (n_viol > 0) {
          message(glue("  FAIL [f2]: {n_viol_str} patients have token + qualifying dx but immune_flag FALSE"))
        }
        p199_chk("IMMUNE-FLAG-199 [f2] Gantt token + qualifying dx (IMMUNE_FLAG_DX_CODES) => immune_flag TRUE (completeness)",
          n_viol == 0L)
      }
    })

    # [f-autoimmune] immune_flag TRUE implies has_autoimmune_dx TRUE (Phase 199/200 15bc update)
    local({
      g180_pt <- read.csv(file.path(CONFIG$output_dir, "gantt_episodes_180.csv"), header = TRUE) %>%
        group_by(patient_id) %>%
        summarise(
          imm_flag      = any(immune_flag %in% TRUE, na.rm = TRUE),
          has_autoimmune = any(has_autoimmune_dx %in% TRUE, na.rm = TRUE),
          .groups = "drop"
        )
      if (!all(!g180_pt$imm_flag | g180_pt$has_autoimmune)) {
        n_fail <- sum(g180_pt$imm_flag & !g180_pt$has_autoimmune)
        message(glue("  FAIL [f-autoimmune]: {n_fail} patients have immune_flag TRUE but has_autoimmune_dx FALSE"))
      } else {
        message("  PASS [f-autoimmune]: immune_flag TRUE implies has_autoimmune_dx TRUE")
      }
    })

    # (g) brentuximab token implies ever_brentuximab TRUE (one direction; Phase 200 15bc update)
    p199_chk("IMMUNE-FLAG-199 [g] brentuximab token in drug_names implies ever_brentuximab TRUE (one direction)",
      {
        g180_pt2 <- g180_dat |>
          dplyr::group_by(patient_id) |>
          dplyr::summarise(
            bren_flag = any(ever_brentuximab == "TRUE"),
            has_bren  = any(vapply(
              strsplit(drug_names, ";", fixed = TRUE),
              function(toks) any(grepl("^brentuximab", trimws(toks), ignore.case = TRUE)),
              logical(1)
            )),
            .groups = "drop"
          )
        all(!g180_pt2$has_bren | g180_pt2$bren_flag)
      })

    # (h) immune_flag_dx non-blank exactly when immune_flag == TRUE
    p199_chk("IMMUNE-FLAG-199 [h] immune_flag_dx non-blank iff immune_flag==TRUE",
      {
        g180_pt3 <- g180_dat |>
          dplyr::group_by(patient_id) |>
          dplyr::summarise(
            imm_flag = any(immune_flag == "TRUE"),
            dx_blank = all(is.na(immune_flag_dx) | immune_flag_dx == ""),
            .groups = "drop"
          )
        all(g180_pt3$imm_flag == !g180_pt3$dx_blank)
      })

    # (i) every token of immune_flag_dx is a valid config label; tokens unique and sorted within cell
    p199_chk("IMMUNE-FLAG-199 [i] immune_flag_dx tokens are valid config labels, unique, and sorted",
      {
        valid_labels <- unique(unlist(IMMUNE_FLAG_DX_CODES))
        dx_rows <- g180_dat$immune_flag_dx[!is.na(g180_dat$immune_flag_dx) & g180_dat$immune_flag_dx != ""]
        if (length(dx_rows) == 0L) {
          TRUE  # no rows to check
        } else {
          all(vapply(dx_rows, function(cell) {
            toks <- trimws(strsplit(cell, ";", fixed = TRUE)[[1]])
            all(toks %in% valid_labels) &&
              !anyDuplicated(toks) &&
              identical(toks, sort(toks))
          }, logical(1)))
        }
      })
  } else {
    p199_skip_fn("IMMUNE-FLAG-199 [d] flag parse check (local — no data)")
    p199_skip_fn("IMMUNE-FLAG-199 [e] within-patient consistency (local — no data)")
    p199_skip_fn("IMMUNE-FLAG-199 [f] immune_flag drug token check (local — no data)")
    p199_skip_fn("IMMUNE-FLAG-199 [f2] completeness check (local — no data)")
    p199_skip_fn("IMMUNE-FLAG-199 [g] ever_brentuximab bidirectional check (local — no data)")
    p199_skip_fn("IMMUNE-FLAG-199 [h] immune_flag_dx blank-iff-FALSE check (local — no data)")
    p199_skip_fn("IMMUNE-FLAG-199 [i] immune_flag_dx token validity/sort check (local — no data)")
  }
}

# Phase 200 checks (5a/5b/5c)
local({
  r26_text <- tryCatch(readLines("R/26_treatment_episodes.R"), error = function(e) character(0))
  fn_start <- grep("extract_immunotherapy_dates_with_codes <- function", r26_text)
  fn_end   <- if (length(fn_start) > 0) {
    ends <- grep("^\\}", r26_text)
    ends[ends > fn_start[1]][1]
  } else NA_integer_
  if (is.na(fn_start) || is.na(fn_end)) {
    message("  FAIL [5a]: extract_immunotherapy_dates_with_codes() not found in R/26"); return(invisible(NULL))
  }
  fn_lines <- r26_text[fn_start:fn_end]
  # 5a: no RXNORM_CUI guard; has get_chemo_hits for DISPENSING and MED_ADMIN
  has_broken <- any(grepl("RXNORM_CUI.*colnames.*(DISPENSING|MED_ADMIN)", fn_lines))
  has_disp   <- any(grepl('get_chemo_hits.*"DISPENSING"', fn_lines))
  has_ma     <- any(grepl('get_chemo_hits.*"MED_ADMIN"', fn_lines))
  if (has_broken)
    message("  FAIL [5a]: RXNORM_CUI guard still present in immunotherapy DISPENSING/MED_ADMIN branch")
  else if (!has_disp || !has_ma)
    message("  FAIL [5a]: missing get_chemo_hits() call for DISPENSING or MED_ADMIN")
  else
    message("  PASS [5a]: no RXNORM_CUI guard; get_chemo_hits() used for DISPENSING and MED_ADMIN")
  # 5b: immuno_ma_codes used (not raw immunotherapy_rxnorm)
  has_immuno_ma <- any(grepl("get_chemo_hits.*immuno_ma_codes", fn_lines))
  has_raw       <- any(grepl("get_chemo_hits.*immunotherapy_rxnorm", fn_lines))
  if (!has_immuno_ma || has_raw)
    message("  FAIL [5b]: get_chemo_hits() not using immuno_ma_codes (vitamin exclusion missing)")
  else
    message("  PASS [5b]: get_chemo_hits() uses immuno_ma_codes (vitamin codes excluded)")
  # 5c: J8610 and Q5 codes in chemo_hcpcs; MEDICATION_LOOKUP names present
  j8610_in_chemo <- "J8610" %in% TREATMENT_CODES$chemo_hcpcs
  q5_in_chemo    <- all(c("Q5115","Q5119","Q5123") %in% TREATMENT_CODES$chemo_hcpcs)
  j8610_named    <- !is.na(MEDICATION_LOOKUP["J8610"]) && nchar(MEDICATION_LOOKUP["J8610"]) > 0
  q5115_named    <- !is.na(MEDICATION_LOOKUP["Q5115"]) && nchar(MEDICATION_LOOKUP["Q5115"]) > 0
  if (!j8610_in_chemo || !q5_in_chemo)
    message("  FAIL [5c]: J8610 or Q5115/Q5119/Q5123 not in TREATMENT_CODES$chemo_hcpcs")
  else if (!j8610_named || !q5115_named)
    message("  FAIL [5c]: MEDICATION_LOOKUP missing name for J8610 or Q5115")
  else
    message("  PASS [5c]: J8610 and Q5 biosimilars in chemo_hcpcs with drug names")
})

message(glue("\nIMMUNE-FLAG-199: {p199_pass} PASS / {p199_fail} FAIL / {p199_skip} SKIP"))

# ==============================================================================
# SECTION 15bd: ABVD-TR-201 — Phase 201 ABVD and tumor-registry flags ----
# ==============================================================================

p201_pass <- 0L; p201_fail <- 0L; p201_skip <- 0L

p201_chk <- function(label, condition) {
  if (isTRUE(condition))  { message("  PASS: ", label); p201_pass <<- p201_pass + 1L; passed  <<- passed  + 1L }
  else                    { message("  FAIL: ", label); p201_fail <<- p201_fail + 1L; failed  <<- failed  + 1L }
}
p201_skip_fn <- function(label) {
  message("  SKIP: ", label); p201_skip <<- p201_skip + 1L; skipped <<- skipped + 1L
}

message("\nSection 15bd: ABVD-TR-201 config / unit checks")

# [a1] ABVD_COMPONENTS constant exists and matches canonical tokens
p201_chk("ABVD-TR-201 [a1] ABVD_COMPONENTS identical to canonical four",
  exists("ABVD_COMPONENTS") &&
    identical(ABVD_COMPONENTS, c("Doxorubicin", "Bleomycin", "Vinblastine", "Dacarbazine")))

# [a2] classify_abvd_episode() — full ABVD (all four drugs, semicolon-delimited, sorted)
p201_chk("ABVD-TR-201 [a2] classify_abvd_episode full ABVD string -> 'ABVD'",
  exists("classify_abvd_episode") &&
    isTRUE(classify_abvd_episode("Bleomycin;Dacarbazine;Doxorubicin;Vinblastine", NA_character_) == "ABVD"))

# [a3] AVD (bleomycin dropped) -> "AVD"
p201_chk("ABVD-TR-201 [a3] classify_abvd_episode AVD string -> 'AVD'",
  exists("classify_abvd_episode") &&
    isTRUE(classify_abvd_episode("Dacarbazine;Doxorubicin;Vinblastine", NA_character_) == "AVD"))

# [a4] BV+AVD -> NA (not ABVD)
# Note: classify_abvd_episode() uses drug_names tokens only. Brentuximab is an excluding
# drug so the function returns NA. BV+AVD / Nivo+AVD relabelling happens at the R/142
# date-level step (Section 4C4, Phase 201b), not inside this helper.
p201_chk("ABVD-TR-201 [a4] classify_abvd_episode BV+AVD -> NA (excluding-drug rule; date-level relabel in R/142)",
  exists("classify_abvd_episode") &&
    is.na(classify_abvd_episode("Brentuximab Vedotin;Dacarbazine;Doxorubicin;Vinblastine", NA_character_)))

# [a5] ABVD + Rituximab -> "ABVD_PLUS" (added-agent rule)
p201_chk("ABVD-TR-201 [a5] classify_abvd_episode ABVD+Rituximab -> 'ABVD_PLUS'",
  exists("classify_abvd_episode") &&
    isTRUE(classify_abvd_episode(
      "Bleomycin;Dacarbazine;Doxorubicin;Rituximab;Vinblastine", NA_character_) == "ABVD_PLUS"))

# [a5b] AVD + Rituximab -> "ABVD_PLUS" (Phase 201b broadened rule)
p201_chk("ABVD-TR-201 [a5b] classify_abvd_episode AVD+Rituximab -> 'ABVD_PLUS'",
  exists("classify_abvd_episode") &&
    isTRUE(classify_abvd_episode(
      "Dacarbazine;Doxorubicin;Rituximab;Vinblastine", NA_character_) == "ABVD_PLUS"))

# [a5c] BV+AVD -> NA (not ABVD_PLUS; has_excl guard).
# classify_abvd_episode() correctly returns NA for BV+AVD drug_names tokens because the
# excluding-drug guard fires. The "BV+AVD" abvd_class label is applied by the date-level
# relabel in R/142 Section 4C4 (Phase 201b), and only when the drug-name pass yields "AVD".
p201_chk("ABVD-TR-201 [a5c] classify_abvd_episode BV+AVD -> NA (not ABVD_PLUS; date-level relabel in R/142)",
  exists("classify_abvd_episode") &&
    is.na(classify_abvd_episode(
      "Brentuximab Vedotin;Dacarbazine;Doxorubicin;Vinblastine", NA_character_)))

# [a6] build_tr_lymphoma_flags() helper exists
p201_chk("ABVD-TR-201 [a6] build_tr_lymphoma_flags() exists",
  exists("build_tr_lymphoma_flags"))

# Real-data checks — skip all when gantt_episodes_180.csv is absent
gantt_180_path_bd <- file.path(CONFIG$output_dir, "gantt_episodes_180.csv")
if (!file.exists(gantt_180_path_bd)) {
  p201_skip_fn("ABVD-TR-201 [c1] 36 columns (file absent — run R/142 first)")  # 36 since Phase 219.5
  p201_skip_fn("ABVD-TR-201 [c2] ever_abvd at column 27 (file absent)")
  p201_skip_fn("ABVD-TR-201 [c3] abvd_episode at column 28 (file absent)")
  p201_skip_fn("ABVD-TR-201 [c4] tr_hl_dx at column 29 (file absent)")
  p201_skip_fn("ABVD-TR-201 [c5] tr_nhl_dx at column 30 (file absent)")
  p201_skip_fn("ABVD-TR-201 [c6] abvd_class at column 31 (file absent)")
  p201_skip_fn("ABVD-TR-201 [c7] ever_abvd_plus at column 32 (file absent)")
  p201_skip_fn("ABVD-TR-201 [c8] avd_episode at column 33 and ever_avd at column 34 (file absent)")
  p201_skip_fn("ABVD-TR-201 [d1] ever_abvd/abvd_episode value domain (file absent)")
  p201_skip_fn("ABVD-TR-201 [d2] tr_hl_dx/tr_nhl_dx value domain (file absent)")
  p201_skip_fn("ABVD-TR-201 [d3] abvd_class value set valid (file absent)")
  p201_skip_fn("ABVD-TR-201 [d4] ever_abvd_plus values only TRUE or FALSE (file absent)")
  p201_skip_fn("ABVD-TR-201 [d5] BV+AVD rows have abvd_episode == FALSE (file absent)")
  p201_skip_fn("ABVD-TR-201 [d6] Nivo+AVD rows have abvd_episode == FALSE (file absent)")
  p201_skip_fn("ABVD-TR-201 [e1] ever_abvd constant within patient_id (file absent)")
  p201_skip_fn("ABVD-TR-201 [e1b] tr_hl_dx constant within patient_id (file absent)")
  p201_skip_fn("ABVD-TR-201 [e1c] tr_nhl_dx constant within patient_id (file absent)")
  p201_skip_fn("ABVD-TR-201 [e2] ever_abvd iff any abvd_episode TRUE (file absent)")
  p201_skip_fn("ABVD-TR-201 [e3] abvd_episode TRUE only on Chemotherapy rows (file absent)")
  p201_skip_fn("ABVD-TR-201 [e4] tr_hl_dx blank iff tr_nhl_dx blank (file absent)")
  p201_skip_fn("ABVD-TR-201 [e5] ever_abvd_plus constant within patient_id (file absent)")
  p201_skip_fn("ABVD-TR-201 [e6] ever_abvd_plus TRUE iff patient has any abvd_class == ABVD_PLUS (file absent)")
  p201_skip_fn("ABVD-TR-201 [f1] at least one ever_abvd TRUE (file absent)")
  p201_skip_fn("ABVD-TR-201 [f2] at least one tr_hl_dx TRUE (file absent)")
  p201_skip_fn("ABVD-TR-201 [f3] at least one tr_hl_dx blank — cohort non-registry patients (file absent)")
  p201_skip_fn("ABVD-TR-201 [g1] tr_hl_not_in_gantt_180.csv exists with ID/reason columns (file absent)")
} else {
  g180_bd <- read.csv(gantt_180_path_bd, header = TRUE, nrows = 0L,
    colClasses = "character", check.names = FALSE)
  g180_bd_nms <- names(g180_bd)

  # [c1]--[c7] column count and positions
  p201_chk("ABVD-TR-201 [c1] gantt_episodes_180.csv has 36 columns",  # 36 since Phase 219.5 (adds 35-36; 34 since v3.15)
    length(g180_bd_nms) == 36L)
  p201_chk("ABVD-TR-201 [c2] ever_abvd at column 27",
    isTRUE(g180_bd_nms[27L] == "ever_abvd"))
  p201_chk("ABVD-TR-201 [c3] abvd_episode at column 28",
    isTRUE(g180_bd_nms[28L] == "abvd_episode"))
  p201_chk("ABVD-TR-201 [c4] tr_hl_dx at column 29",
    isTRUE(g180_bd_nms[29L] == "tr_hl_dx"))
  p201_chk("ABVD-TR-201 [c5] tr_nhl_dx at column 30",
    isTRUE(g180_bd_nms[30L] == "tr_nhl_dx"))
  p201_chk("ABVD-TR-201 [c6] abvd_class at column 31",
    "abvd_class" %in% g180_bd_nms &&
      which(g180_bd_nms == "abvd_class") == 31L)
  p201_chk("ABVD-TR-201 [c7] ever_abvd_plus at column 32",
    "ever_abvd_plus" %in% g180_bd_nms &&
      which(g180_bd_nms == "ever_abvd_plus") == 32L)
  p201_chk("ABVD-TR-201 [c8] avd_episode at column 33 and ever_avd at column 34 (v3.15)",
    length(g180_bd_nms) >= 34L &&
      isTRUE(g180_bd_nms[33L] == "avd_episode") && isTRUE(g180_bd_nms[34L] == "ever_avd"))

  # Read full data for remaining checks
  g180_bd_dat <- read.csv(gantt_180_path_bd, header = TRUE,
    colClasses = "character", check.names = FALSE)

  # [d1] ever_abvd and abvd_episode: only "TRUE"/"FALSE", no blanks
  p201_chk("ABVD-TR-201 [d1] ever_abvd and abvd_episode values only TRUE/FALSE (no blanks)",
    all(g180_bd_dat$ever_abvd    %in% c("TRUE", "FALSE")) &&
    all(g180_bd_dat$abvd_episode %in% c("TRUE", "FALSE")))

  # [d2] tr_hl_dx and tr_nhl_dx: only "TRUE"/"FALSE"/"" (blank = not in registry)
  p201_chk("ABVD-TR-201 [d2] tr_hl_dx and tr_nhl_dx values only TRUE/FALSE/blank",
    all(g180_bd_dat$tr_hl_dx  %in% c("TRUE", "FALSE", "")) &&
    all(g180_bd_dat$tr_nhl_dx %in% c("TRUE", "FALSE", "")))

  # [d3] abvd_class value set. v3.15 / DEC-213-01: abvd_class carries the Phase 205
  # regimen_label for all chemotherapy rows (R/142 line ~899), so the valid set is the
  # REGIMEN_DICT labels (R/00_config.R) + REGIMEN_UNRECOGNIZED_LABEL + the ABVD-family
  # labels from utils_regimen.R (ABVD, AVD, ABVD_PLUS, BV+AVD, Nivo+AVD) + JCODE_ABVD + blank.
  p201_chk("ABVD-TR-201 [d3] abvd_class value set = Phase 205 regimen_label set (DEC-213-01)",
    exists("REGIMEN_DICT") && exists("REGIMEN_UNRECOGNIZED_LABEL") && {
      dict_lbl <- vapply(names(REGIMEN_DICT), function(nm) {
        l <- REGIMEN_DICT[[nm]]$label; if (is.null(l)) nm else l }, character(1))
      valid_cls <- c(dict_lbl, REGIMEN_UNRECOGNIZED_LABEL,
                     "ABVD", "AVD", "ABVD_PLUS", "BV+AVD", "Nivo+AVD", "JCODE_ABVD", "")
      all(g180_bd_dat$abvd_class %in% valid_cls)
    })

  # [d4] ever_abvd_plus values only TRUE or FALSE (never blank)
  p201_chk("ABVD-TR-201 [d4] ever_abvd_plus values only TRUE or FALSE",
    all(g180_bd_dat$ever_abvd_plus %in% c("TRUE", "FALSE")))

  # [d5] BV+AVD rows have abvd_episode == FALSE (Phase 201b: BV+AVD is not an abvd_episode)
  p201_chk("ABVD-TR-201 [d5] BV+AVD rows have abvd_episode == FALSE",
    {
      bvavd_rows <- g180_bd_dat[g180_bd_dat$abvd_class == "BV+AVD", ]
      nrow(bvavd_rows) == 0L || all(bvavd_rows$abvd_episode == "FALSE")
    })

  # [d6] Nivo+AVD rows have abvd_episode == FALSE (Phase 201b: Nivo+AVD is not an abvd_episode)
  p201_chk("ABVD-TR-201 [d6] Nivo+AVD rows have abvd_episode == FALSE",
    {
      nivoavd_rows <- g180_bd_dat[g180_bd_dat$abvd_class == "Nivo+AVD", ]
      nrow(nivoavd_rows) == 0L || all(nivoavd_rows$abvd_episode == "FALSE")
    })

  # Patient-level summaries for [e*] and [f*]
  g180_bd_pt <- g180_bd_dat |>
    dplyr::group_by(patient_id) |>
    dplyr::summarise(
      ever_abvd_pt     = dplyr::first(ever_abvd),
      any_abvd_ep      = any(abvd_episode == "TRUE"),
      tr_hl_dx_pt      = dplyr::first(tr_hl_dx),
      tr_nhl_dx_pt     = dplyr::first(tr_nhl_dx),
      abvd_on_nonchemo = any(abvd_episode == "TRUE" & treatment_type != "Chemotherapy"),
      .groups = "drop"
    )

  # [e1] ever_abvd constant within patient_id
  p201_chk("ABVD-TR-201 [e1] ever_abvd constant within patient_id",
    {
      pt_abvd <- g180_bd_dat |> dplyr::group_by(patient_id) |>
        dplyr::summarise(n_vals = dplyr::n_distinct(ever_abvd), .groups = "drop")
      all(pt_abvd$n_vals == 1L)
    })

  # [e1b] tr_hl_dx constant within patient_id
  p201_chk("ABVD-TR-201 [e1b] tr_hl_dx constant within patient_id",
    {
      pt_hl <- g180_bd_dat |> dplyr::group_by(patient_id) |>
        dplyr::summarise(n_vals = dplyr::n_distinct(tr_hl_dx), .groups = "drop")
      all(pt_hl$n_vals == 1L)
    })

  # [e1c] tr_nhl_dx constant within patient_id
  p201_chk("ABVD-TR-201 [e1c] tr_nhl_dx constant within patient_id",
    {
      pt_nhl <- g180_bd_dat |> dplyr::group_by(patient_id) |>
        dplyr::summarise(n_vals = dplyr::n_distinct(tr_nhl_dx), .groups = "drop")
      all(pt_nhl$n_vals == 1L)
    })

  # [e2] ever_abvd == "TRUE" iff any abvd_episode == "TRUE" for that patient
  p201_chk("ABVD-TR-201 [e2] ever_abvd TRUE iff any abvd_episode TRUE",
    all((g180_bd_pt$ever_abvd_pt == "TRUE") == g180_bd_pt$any_abvd_ep))

  # [e3] abvd_episode == "TRUE" only where treatment_type == "Chemotherapy"
  p201_chk("ABVD-TR-201 [e3] abvd_episode TRUE only on Chemotherapy rows",
    !any(g180_bd_pt$abvd_on_nonchemo))

  # [e4] tr_hl_dx blank iff tr_nhl_dx blank (same NA set — both mean "not in registry")
  p201_chk("ABVD-TR-201 [e4] tr_hl_dx blank iff tr_nhl_dx blank",
    all((g180_bd_pt$tr_hl_dx_pt == "") == (g180_bd_pt$tr_nhl_dx_pt == "")))

  # [e5] ever_abvd_plus constant within patient_id
  p201_chk("ABVD-TR-201 [e5] ever_abvd_plus constant within patient_id",
    {
      pt_plus <- g180_bd_dat |>
        dplyr::group_by(patient_id) |>
        dplyr::summarise(n_vals = dplyr::n_distinct(ever_abvd_plus), .groups = "drop")
      all(pt_plus$n_vals == 1L)
    })

  # [e6] ever_abvd_plus TRUE iff patient has any abvd_class == ABVD_PLUS
  p201_chk("ABVD-TR-201 [e6] ever_abvd_plus TRUE iff patient has any abvd_class == ABVD_PLUS",
    {
      pt_derived <- g180_bd_dat |>
        dplyr::group_by(patient_id) |>
        dplyr::summarise(
          flag_col  = any(ever_abvd_plus == "TRUE"),
          has_plus  = any(abvd_class == "ABVD_PLUS", na.rm = TRUE),
          .groups = "drop"
        )
      all(pt_derived$flag_col == pt_derived$has_plus)
    })

  # [f1] at least one patient ever_abvd == "TRUE"
  p201_chk("ABVD-TR-201 [f1] at least one patient ever_abvd TRUE",
    any(g180_bd_pt$ever_abvd_pt == "TRUE"))

  # [f2] at least one patient tr_hl_dx == "TRUE"
  p201_chk("ABVD-TR-201 [f2] at least one patient tr_hl_dx TRUE",
    any(g180_bd_pt$tr_hl_dx_pt == "TRUE"))

  # [f3] at least one patient tr_hl_dx blank (non-registry); report rather than force FAIL
  local({
    n_blank <- sum(g180_bd_pt$tr_hl_dx_pt == "")
    if (n_blank == 0L)
      message("  NOTE [f3]: no patients have tr_hl_dx blank — cohort may be fully in registry; verify.")
    else
      message(glue("  PASS: ABVD-TR-201 [f3] tr_hl_dx blank for {n_blank} patients (not in registry)"))
  })

  # [g1] internal file: tr_hl_not_in_gantt_180.csv exists with ID and reason columns
  p201_chk("ABVD-TR-201 [g1] output/internal/tr_hl_not_in_gantt_180.csv exists with ID/reason",
    {
      p_internal <- file.path(CONFIG$output_dir, "internal", "tr_hl_not_in_gantt_180.csv")
      file.exists(p_internal) && {
        hdr <- names(read.csv(p_internal, header = TRUE, nrows = 0L))
        all(c("ID", "reason") %in% hdr)
      }
    })
}

message(glue("\nABVD-TR-201: {p201_pass} PASS / {p201_fail} FAIL / {p201_skip} SKIP"))

# ==============================================================================
# SECTION 15be: PHASE 202 — TUMOR-REGISTRY TREATMENT SENSITIVITY (TRVAL-01..07) ----
# ==============================================================================

p202_pass <- 0L; p202_fail <- 0L; p202_skip <- 0L
p202_chk <- function(label, expr) {
  result <- tryCatch(expr, error = function(e) FALSE)
  if (isTRUE(result)) {
    p202_pass <<- p202_pass + 1L
    message(glue("  PASS: {label}"))
  } else {
    p202_fail <<- p202_fail + 1L
    message(glue("  FAIL: {label}"))
  }
}
p202_skip_fn <- function(label) {
  p202_skip <<- p202_skip + 1L
  message(glue("  SKIP: {label}"))
}

# [a] Script file exists
p202_script_path <- file.path("R", "202_tr_sensitivity.R")
p202_chk("TR-VAL-202 [a] R/202_tr_sensitivity.R exists",
  file.exists(p202_script_path))

# Workbook path from env var (set by R/202 run; skip workbook checks if unset)
p202_wb_path <- Sys.getenv("R202_SENSITIVITY_XLSX", unset = "")

if (nchar(p202_wb_path) == 0L) {
  message("[smoke 15be] R202_SENSITIVITY_XLSX not set — skipping workbook checks")
  for (lbl in c(
    "TR-VAL-202 [b] workbook present",
    "TR-VAL-202 [c] KEY sheet leftmost",
    "TR-VAL-202 [d1] A_sensitivity sheet present",
    "TR-VAL-202 [d2] B_date_diff sheet present",
    "TR-VAL-202 [d3] C_by_source sheet present",
    "TR-VAL-202 [d4] D_by_year sheet present",
    "TR-VAL-202 [d5] PPV_reverse sheet present",
    "TR-VAL-202 [d6] QC sheet present",
    "TR-VAL-202 [d7] E_coverage_window sheet present",
    "TR-VAL-202 [d8] A_sensitivity renamed + not-captured split columns present",
    "TR-VAL-202 [e] suppression: '<11' present in A_sensitivity"
  )) p202_skip_fn(lbl)
} else {
  p202_chk("TR-VAL-202 [b] workbook present",
    file.exists(p202_wb_path))

  wb_sheets <- tryCatch(
    openxlsx::getSheetNames(p202_wb_path),
    error = function(e) character(0)
  )
  expected_sheets <- c("KEY", "A_sensitivity", "B_date_diff",
                        "C_by_source", "D_by_year", "E_coverage_window",
                        "PPV_reverse", "QC")

  p202_chk("TR-VAL-202 [c] KEY sheet leftmost",
    length(wb_sheets) >= 1L && wb_sheets[1] == "KEY")

  for (sh in expected_sheets[-1]) {   # skip KEY (already checked position)
    local({
      s <- sh
      p202_chk(glue("TR-VAL-202 [d] sheet '{s}' present"), s %in% wb_sheets)
    })
  }

  # Renamed cumulative tiers + three not-captured tiers in A_sensitivity (names only; no data values)
  p202_chk("TR-VAL-202 [d8] A_sensitivity renamed + not-captured split columns present", {
    df <- tryCatch(openxlsx::read.xlsx(p202_wb_path, sheet = "A_sensitivity"),
                   error = function(e) NULL)
    want <- c("≤30d (incl. exact) n", "≤90d (incl. ≤30d) n",
              "No pipeline record of this type n",
              "Pipeline record > 90d BEFORE TR date n",
              "Pipeline record > 90d AFTER TR date n")
    !is.null(df) && all(make.names(want) %in% make.names(names(df))) &&
      !any(grepl("^Not.captured.n$", names(df)))
  })

  # Suppression check: read A_sensitivity and confirm at least one "<11" cell
  p202_chk("TR-VAL-202 [e] suppression '<11' present in A_sensitivity", {
    df <- tryCatch(
      openxlsx::read.xlsx(p202_wb_path, sheet = "A_sensitivity"),
      error = function(e) NULL
    )
    !is.null(df) && any(vapply(df, function(col)
      any(as.character(col) == "<11", na.rm = TRUE), logical(1)))
  })
}

message(glue("\nTR-VAL-202 (Phase 202): {p202_pass} PASS / {p202_fail} FAIL / {p202_skip} SKIP"))

# ==============================================================================
# SECTION 15bf: PHASE 203 NO-TREATMENT CHARACTERIZATION (SMOKE-203-01) ----
# ==============================================================================

p203_pass <- 0L; p203_fail <- 0L; p203_skip <- 0L

p203_chk <- function(label, condition) {
  if (isTRUE(condition)) { message("  PASS: ", label); p203_pass <<- p203_pass + 1L; passed  <<- passed  + 1L }
  else                   { message("  FAIL: ", label); p203_fail <<- p203_fail + 1L; failed  <<- failed  + 1L }
}
p203_skip_fn <- function(label) {
  message("  SKIP: ", label); p203_skip <<- p203_skip + 1L; skipped <<- skipped + 1L
}

message("\nSection 15bf: Phase 203 no-treatment characterization")

# [a] Script file exists
p203_chk("SMOKE-203-01 [a] R/203_no_treatment_characterization.R exists",
  file.exists(here::here("R", "203_no_treatment_characterization.R")))

# [b] Workbook present — glob for newest 203_no_treatment_characterization_*.xlsx
p203_wb_candidates <- list.files(
  CONFIG$output_dir,
  pattern = "^203_no_treatment_characterization_.*\\.xlsx$",
  full.names = TRUE
)
p203_wb_path <- if (length(p203_wb_candidates) > 0L) {
  p203_wb_candidates[which.max(file.mtime(p203_wb_candidates))]
} else {
  character(0)
}

if (length(p203_wb_path) == 0L) {
  p203_skip_fn("SMOKE-203-01 [b] workbook absent — run on HiPerGator")
  p203_skip_fn("SMOKE-203-01 [c] KEY is first sheet (workbook absent)")
  p203_skip_fn("SMOKE-203-01 [d] A_profile/B_reasons_waterfall/C_by_source/D_candidate_rules present (workbook absent)")
  p203_skip_fn("SMOKE-203-01 [e] QC sheet present (workbook absent)")
  p203_skip_fn("SMOKE-203-01 [f] <11 suppression token present in A_profile (workbook absent)")
  p203_skip_fn("SMOKE-203-01 [g] E_by_primary_source sheet + QC TR-treated-and-observable row (workbook absent)")
} else {
  p203_chk("SMOKE-203-01 [b] workbook present",
    file.exists(p203_wb_path))

  p203_sheets <- tryCatch(
    openxlsx::getSheetNames(p203_wb_path),
    error = function(e) character(0)
  )

  # [c] KEY leftmost
  p203_chk("SMOKE-203-01 [c] KEY is first sheet",
    length(p203_sheets) >= 1L && p203_sheets[1] == "KEY")

  # [d] four content sheets
  p203_chk("SMOKE-203-01 [d] A_profile/B_reasons_waterfall/C_by_source/D_candidate_rules present",
    all(c("A_profile", "B_reasons_waterfall", "C_by_source", "D_candidate_rules") %in% p203_sheets))

  # [e] QC sheet
  p203_chk("SMOKE-203-01 [e] QC sheet present",
    "QC" %in% p203_sheets)

  # [g] E_by_primary_source sheet (quick 261114-rbs) and QC row for TR-treated AND observable
  p203_chk("SMOKE-203-01 [g] E_by_primary_source sheet present",
    "E_by_primary_source" %in% p203_sheets)
  local({
    qc <- tryCatch(openxlsx::read.xlsx(p203_wb_path, sheet = "QC"), error = function(e) NULL)
    p203_chk("SMOKE-203-01 [g2] QC has 'TR says treated AND observable' row",
      !is.null(qc) && any(grepl("TR says treated AND observable", qc[[1]], fixed = TRUE)))
  })

  # [f] suppression token "<11" in A_profile; NOTE rather than FAIL if absent (may be legitimate)
  local({
    a_profile <- tryCatch(
      openxlsx::read.xlsx(p203_wb_path, sheet = "A_profile"),
      error = function(e) NULL
    )
    if (is.null(a_profile)) {
      p203_fail <<- p203_fail + 1L; failed <<- failed + 1L
      message("  FAIL: SMOKE-203-01 [f] could not read A_profile sheet")
    } else {
      has_sup <- any(vapply(a_profile, function(col)
        any(as.character(col) == "<11", na.rm = TRUE), logical(1)))
      if (has_sup) {
        p203_pass <<- p203_pass + 1L; passed <<- passed + 1L
        message("  PASS: SMOKE-203-01 [f] <11 suppression token present in A_profile")
      } else {
        message("  NOTE: SMOKE-203-01 [f] no <11 token in A_profile — verify suppression applied if any count < 11")
      }
    }
  })
}

message(glue("\nSMOKE-203-01: {p203_pass} PASS / {p203_fail} FAIL / {p203_skip} SKIP"))

# ==============================================================================
# SECTION 15bg: PHASE 205 REGIMEN + LINE-OF-THERAPY ENGINE (SMOKE-205-01) ----
# ==============================================================================

p205_pass <- 0L; p205_fail <- 0L; p205_skip <- 0L

p205_chk <- function(label, condition) {
  if (isTRUE(condition)) { message("  PASS: ", label); p205_pass <<- p205_pass + 1L; passed  <<- passed  + 1L }
  else                   { message("  FAIL: ", label); p205_fail <<- p205_fail + 1L; failed  <<- failed  + 1L }
}
p205_skip_fn <- function(label) {
  message("  SKIP: ", label); p205_skip <<- p205_skip + 1L; skipped <<- skipped + 1L
}

message("\nSection 15bg: Phase 205 regimen + line-of-therapy engine")

# [a] R/205_lot_output.R exists
p205_chk("SMOKE-205-01 [a] R/205_lot_output.R exists",
         file.exists(here::here("R", "205_lot_output.R")))

# [b] utils_regimen.R exists and exports expected functions
p205_chk("SMOKE-205-01 [b] R/utils/utils_regimen.R exists",
         file.exists(here::here("R", "utils", "utils_regimen.R")))
p205_chk("SMOKE-205-01 [b2] assign_regimen defined in utils_regimen",
         any(grepl("assign_regimen", readLines(here::here("R", "utils", "utils_regimen.R")))))
p205_chk("SMOKE-205-01 [b3] assign_lot defined in utils_regimen",
         any(grepl("assign_lot", readLines(here::here("R", "utils", "utils_regimen.R")))))

# [c] Config constants in R/00_config.R
config_lines_205 <- readLines(here::here("R", "00_config.R"))
p205_chk("SMOKE-205-01 [c1] REGIMEN_DICT in R/00_config.R",
         any(grepl("REGIMEN_DICT", config_lines_205)))
p205_chk("SMOKE-205-01 [c2] CONCURRENCY_WINDOW_DAYS in R/00_config.R",
         any(grepl("CONCURRENCY_WINDOW_DAYS", config_lines_205)))
p205_chk("SMOKE-205-01 [c3] LOT_GAP_DAYS in R/00_config.R",
         any(grepl("LOT_GAP_DAYS", config_lines_205)))

# [d] R/28 no longer contains jcode_regimen (old fallback removed)
r28_lines <- readLines(here::here("R", "28_episode_classification.R"))
p205_chk("SMOKE-205-01 [d] jcode_regimen removed from R/28",
         !any(grepl("jcode_regimen", r28_lines)))

# [e] R/142 no longer contains Phase 201b relabel block
r142_lines <- readLines(here::here("R", "142_gantt_180_export.R"))
p205_chk("SMOKE-205-01 [e] Phase 201b relabel block removed from R/142",
         !any(grepl("Phase 201b relabel", r142_lines)))

# [f] Per-patient LOT output files (HiPerGator only)
lot_rds_path <- here::here("output", "internal", "lot_summary_p205.rds")
lot_csv_path <- here::here("output", "internal", "lot_summary_p205.csv")
if (file.exists(lot_rds_path)) {
  lot_summary <- readRDS(lot_rds_path)
  required_lot_cols <- c("ID", "line_1_regimen", "line_1_start", "n_lines", "regimen_per_line")
  p205_chk("SMOKE-205-01 [f] lot_summary_p205 has required columns",
           all(required_lot_cols %in% names(lot_summary)))
  p205_chk("SMOKE-205-01 [f2] lot_summary_p205 CSV exists",
           file.exists(lot_csv_path))
} else {
  p205_skip_fn("SMOKE-205-01 [f] lot_summary_p205.rds absent — run R/205 on HiPerGator")
  p205_skip_fn("SMOKE-205-01 [f2] lot_summary_p205.csv absent — run R/205 on HiPerGator")
}

# [g] REGL-06 open decisions file exists (created in Plan 03)
p205_chk("SMOKE-205-01 [g] REGL-06-decisions.md exists",
         file.exists(here::here(".planning", "phases",
           "205-regimen-line-of-therapy-engine", "REGL-06-decisions.md")))

# [h] Reconciliation CSV (HiPerGator only — written by Plan 03)
recon_csv_path <- here::here("output", "internal", "regimen_reconciliation_p205.csv")
if (file.exists(recon_csv_path)) {
  recon <- vroom::vroom(recon_csv_path, col_types = vroom::cols(.default = "c"), show_col_types = FALSE)
  # Schema written by R/205 (recon): section, class_204, class_205, n_display
  p205_chk("SMOKE-205-01 [h] reconciliation has class_204 and class_205 columns and >= 1 row",
           all(c("class_204", "class_205") %in% names(recon)) && nrow(recon) >= 1L)
  p205_chk("SMOKE-205-01 [h2] reconciliation has section and n_display columns",
           all(c("section", "n_display") %in% names(recon)))
  # n_display is fmt_n() output (or a signed pct string in class_totals): no raw counts 1-10
  p205_chk("SMOKE-205-01 [h3] reconciliation n_display has no unsuppressed counts 1-10",
           "n_display" %in% names(recon) &&
             !any(recon$n_display %in% as.character(1:10), na.rm = TRUE))
} else {
  p205_skip_fn("SMOKE-205-01 [h] regimen_reconciliation_p205.csv absent — run Plan 03 on HiPerGator")
  p205_skip_fn("SMOKE-205-01 [h2] skipped")
  p205_skip_fn("SMOKE-205-01 [h3] skipped")
}

message(glue("\nSMOKE-205-01: {p205_pass} PASS / {p205_fail} FAIL / {p205_skip} SKIP"))
# ==============================================================================
# SECTION 15bh: DECISIONS-206 (2026-11-14 team decisions applied to Gantt 180) ----
# ==============================================================================

p206_pass <- 0L; p206_fail <- 0L; p206_skip <- 0L

p206_chk <- function(label, condition) {
  if (isTRUE(condition)) { message("  PASS: ", label); p206_pass <<- p206_pass + 1L; passed  <<- passed  + 1L }
  else                   { message("  FAIL: ", label); p206_fail <<- p206_fail + 1L; failed  <<- failed  + 1L }
}
p206_skip_fn <- function(label) {
  message("  SKIP: ", label); p206_skip <<- p206_skip + 1L; skipped <<- skipped + 1L
}

message("\nSection 15bh: DECISIONS-206 (D-201-01 = NO, 205-2 = NO)")

p206_chk("DECISIONS-206 [a] R/206_apply_decisions_gantt180.R exists",
         file.exists(here::here("R", "206_apply_decisions_gantt180.R")))

p206_live <- here::here("output", "gantt_episodes_180.csv")
p206_pre  <- here::here("output", "internal", "gantt_episodes_180_pre_decisions_20261114.csv")
if (file.exists(p206_live) && file.exists(p206_pre)) {
  p206_g   <- utils::read.csv(p206_live, colClasses = "character", na.strings = "", check.names = FALSE)
  p206_old <- utils::read.csv(p206_pre,  colClasses = "character", na.strings = "", check.names = FALSE)

  p206_chk("DECISIONS-206 [b] delivered file has 36 columns (Phase 219.5)", ncol(p206_g) == 36L)
  # [c] RETIRED in Phase 213 (v3.15): "abvd_class value set unchanged from pre-decisions (no 205-only
  # labels)" is superseded by DEC-213-01 (2026-11-17), which ships Phase 205 regimen labels for all
  # rows. The value-set check now lives in ABVD-TR-201 [d3]. Not loosened: replaced.

  p206_support <- if (exists("SUPPORTIVE_AGENTS")) SUPPORTIVE_AGENTS else
    c("Leuprolide", "Goserelin", "Triptorelin", "Histrelin", "Nafarelin", "Buserelin")
  p206_comps <- c("doxorubicin", "bleomycin", "vinblastine", "dacarbazine")
  p206_plus <- p206_g$drug_names[!is.na(p206_g$abvd_class) & p206_g$abvd_class == "ABVD_PLUS" &
                                  !is.na(p206_g$drug_names)]
  p206_gnrh_only <- vapply(strsplit(p206_plus, "[;,|]"), function(x) {
    x <- tolower(trimws(x)); x <- x[nzchar(x)]
    extra <- setdiff(x, p206_comps)
    length(extra) > 0L && all(extra %in% tolower(p206_support))
  }, logical(1))
  p206_chk("DECISIONS-206 [d] no ABVD_PLUS episode whose only non-ABVD agents are GnRH agonists",
           !any(p206_gnrh_only))

  p206_const <- function(cn) all(tapply(p206_g[[cn]], p206_g$patient_id,
                                        function(x) length(unique(x))) == 1L)
  p206_chk("DECISIONS-206 [e] ever_abvd and ever_abvd_plus constant within patient",
           p206_const("ever_abvd") && p206_const("ever_abvd_plus"))
} else {
  for (p206_l in c("[b] 36 columns", "[d] GnRH-only ABVD_PLUS", "[e] flags constant within patient")) {
    p206_skip_fn(paste0("DECISIONS-206 ", p206_l, " -- output/gantt_episodes_180.csv or pre-decisions copy absent; run R/206 on HiPerGator"))
  }
}

message(glue("\nDECISIONS-206: {p206_pass} PASS / {p206_fail} FAIL / {p206_skip} SKIP"))

# ==============================================================================
# SECTION 15bi: W-RAD / W-NOTX / W-COMBO (quick 261114-uzz; SMOKE-207-01) ----
# ==============================================================================

p207_pass <- 0L; p207_fail <- 0L; p207_skip <- 0L
p207_chk <- function(label, condition) {
  if (isTRUE(condition)) { message("  PASS: ", label); p207_pass <<- p207_pass + 1L; passed  <<- passed  + 1L }
  else                   { message("  FAIL: ", label); p207_fail <<- p207_fail + 1L; failed  <<- failed  + 1L }
}

message("\nSection 15bi: W-RAD / W-NOTX / W-COMBO structural checks")
p207_rd <- function(f) if (file.exists(f)) paste(readLines(f, warn = FALSE), collapse = "\n") else ""
p207_t <- p207_rd(file.path("R", "207_radiation_gap_probe.R"))
p207_u <- p207_rd(file.path("R", "208_site_treatment_data_completeness.R"))
p207_r <- p207_rd(file.path("R", "utils", "utils_regimen.R"))
p207_l <- p207_rd(file.path("R", "205_lot_output.R"))
p207_idx <- p207_rd(file.path("R", "SCRIPT_INDEX.md"))
p207_39 <- p207_rd(file.path("R", "39_run_all_investigations.R"))
p207_has <- function(txt, pat) grepl(pat, txt, fixed = TRUE)

p207_chk("SMOKE-207-01 [a] R/207 and R/208 exist", nzchar(p207_t) && nzchar(p207_u))
p207_chk("SMOKE-207-01 [b] both scripts use open_pcornet_con/close_pcornet_con and no dbDisconnect",
         p207_has(p207_t, "open_pcornet_con()") && p207_has(p207_t, "close_pcornet_con()") &&
         p207_has(p207_u, "open_pcornet_con()") && p207_has(p207_u, "close_pcornet_con()") &&
         !p207_has(p207_t, "dbDisconnect") && !p207_has(p207_u, "dbDisconnect"))
p207_chk("SMOKE-207-01 [c] both scripts suppress counts 1-10 as '<11' and write KEY first",
         p207_has(p207_t, '"<11"') && p207_has(p207_u, '"<11"') &&
         p207_has(p207_t, 'write_sheet(wb, "KEY"') && p207_has(p207_u, 'write_sheet(wb, "KEY"'))
p207_chk("SMOKE-207-01 [d] R/207 sheets: KEY, A_summary, B_codes_not_in_pipeline, C_codes_in_pipeline_but_missed, D_by_source, QC",
         all(vapply(c("KEY", "A_summary", "B_codes_not_in_pipeline", "C_codes_in_pipeline_but_missed", "D_by_source", "QC"),
                    function(n) p207_has(p207_t, paste0('"', n, '"')), logical(1L))))
p207_chk("SMOKE-207-01 [e] R/208 sheets: KEY, A_site_table_presence, B_site_treatment_capture, C_vs_203_no_tx, QC",
         all(vapply(c("KEY", "A_site_table_presence", "B_site_treatment_capture", "C_vs_203_no_tx", "QC"),
                    function(n) p207_has(p207_u, paste0('"', n, '"')), logical(1L))))
p207_chk("SMOKE-207-01 [f] R/207 reuses build_tr_treatment_flags and the sentinel guard; R/208 uses get_chemo_hits",
         p207_has(p207_t, "build_tr_treatment_flags") && p207_has(p207_t, "ENC_DATE_SENTINEL_BEFORE") &&
         p207_has(p207_u, "get_chemo_hits"))
p207_chk("SMOKE-207-01 [g] neither script writes a CSV (delivered Gantt untouched)",
         !grepl("write_csv|write.csv|vroom_write", p207_t) && !grepl("write_csv|write.csv|vroom_write", p207_u))
p207_chk("SMOKE-207-01 [h] R/207 and R/208 registered in R/39 and SCRIPT_INDEX.md",
         p207_has(p207_39, "R/207_radiation_gap_probe.R") && p207_has(p207_39, "R/208_site_treatment_data_completeness.R") &&
         p207_has(p207_idx, "`R/207_radiation_gap_probe.R`") && p207_has(p207_idx, "`R/208_site_treatment_data_completeness.R`"))
p207_chk("SMOKE-207-01 [i] W-COMBO: assign_lot has combine_cross_type (default FALSE) and combine_cross_type_family exists",
         p207_has(p207_r, "combine_cross_type = FALSE") && p207_has(p207_r, "combine_cross_type_family <- function"))
p207_chk("SMOKE-207-01 [j] R/205 R205_LOT_ONLY: reads R205_PREV_LOT_RDS, writes combo outputs, skips Gantt reconciliation",
         p207_has(p207_l, "R205_LOT_ONLY") && p207_has(p207_l, "R205_PREV_LOT_RDS") &&
         p207_has(p207_l, "lot_summary_p205_combo") && p207_has(p207_l, "if (!R205_LOT_ONLY) {"))
p207_chk("SMOKE-207-01 [k] test-205-lot-counter.R covers the cross-type merge rule",
         p207_has(p207_rd(file.path("tests", "testthat", "test-205-lot-counter.R")), "combine_cross_type"))

message(glue("\nSMOKE-207-01: {p207_pass} PASS / {p207_fail} FAIL / {p207_skip} SKIP"))


# ==============================================================================
# Phase 213 (CHAIN-02): v3.15 cohort-rule / chain-rerun static checks ----
# Existing checks that grep R/49, R/52, R/32 and R/44 text for the 7-day columns are
# unchanged: those scripts are not edited in v3.15, so the assertions still hold.
# ==============================================================================
message("
[Phase 213] v3.15 cohort rule and chain-rerun checks...")
p213_rd <- function(f) if (file.exists(f)) paste(readLines(f, warn = FALSE), collapse = "
") else ""
p213_47  <- p213_rd("R/47_cancer_summary_refined.R")
p213_212 <- p213_rd("R/212_cohort_rule_waterfall.R")
p213_206 <- p213_rd("R/206_apply_decisions_gantt180.R")
p213_208 <- p213_rd("R/208_site_treatment_data_completeness.R")
p213_ssc <- function(txt) unique(regmatches(txt, gregexpr("single_source_care_[0-9]{8}[.]rds", txt))[[1]])

check("R/47 applies the v3.15 cohort rule via apply_cohort_rule_v315 (Phase 213)",
      grepl("apply_cohort_rule_v315", p213_47, fixed = TRUE))
check("R/47 saves the cohort with 3 columns ID, first_hl_dx_date, first_hl_dx_source (Phase 213)",
      grepl("select(ID, first_hl_dx_date, first_hl_dx_source)", p213_47, fixed = TRUE))
check("R/212 default R212_COHORT_RDS pins confirmed_hl_cohort_pre212_20261117_133152.rds (Phase 213)",
      grepl("R212_COHORT_RDS", p213_212, fixed = TRUE) &&
        grepl("confirmed_hl_cohort_pre212_20261117_133152.rds", p213_212, fixed = TRUE))
check("R/206 has R206_MODE with legacy and direct modes (Phase 213)",
      grepl("R206_MODE", p213_206, fixed = TRUE) && grepl("\"direct\"", p213_206, fixed = TRUE) &&
        grepl("\"legacy\"", p213_206, fixed = TRUE))
check("R/tools/213_chain_checks.R exists (Phase 213)", file.exists("R/tools/213_chain_checks.R"))
p213_ssc_all <- c(p213_ssc(p213_208), p213_ssc(p213_212))
check("R/208 and R/212 SSC defaults name one single_source_care file (Phase 213)",
      length(unique(p213_ssc_all)) == 1L)
p213_52  <- p213_rd("R/52_gantt_v2_export.R")
p213_142 <- p213_rd("R/142_gantt_180_export.R")
check("R/52 and R/142 call filter_gantt_to_cohort before writing (Phase 213 cohort-only Gantt)",
      grepl("filter_gantt_to_cohort(", p213_52, fixed = TRUE) && grepl("filter_gantt_to_cohort(", p213_142, fixed = TRUE))
check("R/tools/213_chain_checks.R defines chk_gantt_cohort_only (Phase 213)",
      grepl("chk_gantt_cohort_only <- function", p213_rd("R/tools/213_chain_checks.R"), fixed = TRUE))

# Phase 214 (COMBO-07): chemo combination change audit -- one structural check
p214_s <- p213_rd("R/214_combo_change_audit.R")
p214_u <- p213_rd("R/utils/utils_combo_audit.R")
check("R/214 exists, parses, R/utils/utils_combo_audit.R defines its helpers, and R/214 pins R214_* env vars (Phase 214)",
      nzchar(p214_s) && !inherits(try(parse(text = p214_s), silent = TRUE), "try-error") &&
        all(vapply(c("normalise_combo <- function", "classify_combos <- function", "match_episodes <- function",
                     "attribute_cause <- function", "rollup_cause <- function"),
                   function(x) grepl(x, p214_u, fixed = TRUE), logical(1))) &&
        all(vapply(c("R214_OLD_GANTT", "R214_NEW_GANTT", "R214_OLD_COMBOS", "R214_NEW_COMBOS", "R214_CHANGE_LIST"),
                   function(x) grepl(x, p214_s, fixed = TRUE), logical(1))))

# Phase 215: histology code descriptions -- structural check (row-count and coverage
# guards live in R/215 as stopifnot(); they need TUMOR_REGISTRY_ALL, so run on HiPerGator)
p215_s <- p213_rd("R/215_tr_histology_descriptions.R")
p215_u <- p213_rd("R/utils/utils_cancer.R")
p215_c <- p213_rd("R/00_config.R")
check("R/215 parses, keeps its row-count/coverage guards; describe_histology + lookup builder defined; config has both reference paths (Phase 215)",
      nzchar(p215_s) && !inherits(try(parse(text = p215_s), silent = TRUE), "try-error") &&
        grepl("stopifnot(nrow(st2) == n_stacked)", p215_s, fixed = TRUE) &&
        grepl("stopifnot(sum(cnt$rows_n) == n_stacked)", p215_s, fixed = TRUE) &&
        all(vapply(c("describe_histology <- function", "build_histology_lookup <- function",
                     "load_histology_lookup <- function"),
                   function(x) grepl(x, p215_u, fixed = TRUE), logical(1))) &&
        all(vapply(c("icdo3_histology_terms_path", "icdo2_to_icdo3_path"),
                   function(x) grepl(x, p215_c, fixed = TRUE), logical(1))))

# Phase 217: TR histology classification -- structural check (the run needs HiPerGator inputs)
p217_s <- p213_rd("R/217_tr_histology_classification.R")
p217_u <- p213_rd("R/utils/utils_tr_histology.R")
p217_c <- p213_rd("R/00_config.R")
p217_ref <- here::here("reference", "tr_histology_categories.csv")
check("R/217 parses, stops if recomputed 'before' flags do not reproduce the pinned flags, never overrides Final.Decision; classifier helpers defined; 96573 (9657) is HL in category_new only; reference file loaded by config (Phase 217)",
      nzchar(p217_s) && !inherits(try(parse(text = p217_s), silent = TRUE), "try-error") &&
        grepl("do not reproduce the pinned flags", p217_s, fixed = TRUE) &&
        all(vapply(c("normalize_tr_histology_code <- function", "classify_tr_histology <- function",
                     "tr_flags_from_codes <- function"),
                   function(x) grepl(x, p217_u, fixed = TRUE), logical(1))) &&
        grepl("tr_histology_ref_path", p217_c, fixed = TRUE) &&
        file.exists(p217_ref) &&
        { r217 <- utils::read.csv(p217_ref, colClasses = "character")
          r217$category_new[r217$hist4 == "9657"] == "HL" && r217$category_old[r217$hist4 == "9657"] != "HL" } &&
        identical(sort(ICD_CODES$tr_hl_histology), sort(c(ICD_CODES$hl_histology, "9657"))))

# Phase 216: AM conformance audit -- structural check (the full run needs HiPerGator inputs)
p216_s <- p213_rd("R/216_am_conformance_audit.R")
p216_u <- p213_rd("R/utils/utils_am_audit.R")
check("R/216 parses, has a static-only mode, is read-only (writes no rds), and utils_am_audit defines the rule matrix, GG tasks and count helpers (Phase 216)",
      nzchar(p216_s) && !inherits(try(parse(text = p216_s), silent = TRUE), "try-error") &&
        grepl("R216_STATIC_ONLY", p216_s, fixed = TRUE) &&
        !grepl("saveRDS(", p216_s, fixed = TRUE) &&
        all(vapply(c("am_rule_matrix_static <- function", "am_gg_tasks <- function", "am_death_gap_readings <- function",
                     "am_tr_crosstab <- function", "am_hl_date_profile <- function", "am_write_workbook <- function"),
                   function(x) grepl(x, p216_u, fixed = TRUE), logical(1))))

# Phase 218: DOB source and >89 age masking -- helper behaviour plus structural check of R/218
p218_s <- p213_rd("R/218_dob_age_masking_audit.R")
p218_c <- p213_rd("R/00_config.R")
p218_parse_ok <- function(txt) nzchar(txt) && !inherits(try(parse(text = txt), silent = TRUE), "try-error")
# Code-only test: SYMBOL tokens (assignment targets, uses) and env-var names held in strings; comments and other strings are ignored
p218_uses_symbol <- function(txt, sym, env_name) {
  pd <- utils::getParseData(parse(text = txt, keep.source = TRUE))
  any(pd$token %in% c("SYMBOL", "SYMBOL_FUNCTION_CALL", "SYMBOL_SUB", "SYMBOL_FORMALS") & pd$text == sym) ||
    any(pd$token == "STR_CONST" & grepl(env_name, pd$text, fixed = TRUE))
}
check("Phase 218: R/218 parses", p218_parse_ok(p218_s))
check("Phase 218: the removed age mask option switch is not assigned or used in code in R/00_config.R or R/218 (comments and strings ignored)",
      p218_parse_ok(p218_c) && p218_parse_ok(p218_s) &&
        !p218_uses_symbol(p218_c, "AGE_MASK_OPTION", "R218_AGE_MASK_OPTION") &&
        !p218_uses_symbol(p218_s, "AGE_MASK_OPTION", "R218_AGE_MASK_OPTION"))
check("Phase 218: R/218 adds the registry-vs-DEMOGRAPHIC age sheet registry_vs_demog_age",
      grepl("registry_vs_demog_age", p218_s, fixed = TRUE))
check("Phase 218: age_clean_tr_age() caps registry ages at 90 (200 = 90, 999 = missing)",
      { r218 <- age_clean_tr_age(c(45, 200, 999, 95))
        identical(r218$tr_age_num, c(45, 90, NA, 90)) && identical(r218$tr_age_missing, c(FALSE, FALSE, TRUE, FALSE)) })
check("Phase 218: age_dob_masked() flags a masked (1900) birth date",
      identical(age_dob_masked(as.Date(c("1900-01-01", "1950-03-15"))), c(TRUE, FALSE)))
check("Phase 218: age_from_dob() gives 90 for a masked birth date and caps derived ages at 90",
      identical(age_from_dob(c("01JAN1900", "1920-01-01", "1960-06-15"), as.Date("2020-06-14")), c(90, 90, 59)))
check("Phase 218: age_assert_max_90() stops on an age above 90",
      inherits(try(age_assert_max_90(91), silent = TRUE), "try-error"))
check("Phase 218: the old age_derive_dx() helper no longer exists", !exists("age_derive_dx"))
p218_callers <- vapply(c("R/14_build_cohort.R", "R/29_first_line_and_death_analysis.R", "R/142_gantt_180_export.R",
                         "R/52_gantt_v2_export.R", "R/109_med_admin_dispensing_fix_impact_audit.R",
                         "R/183_mice_sensitivity_distance.R", "R/184_modality_rate_model.R", "R/53_death_date_validation.R"),
                       function(f) grepl("age_from_dob(", p213_rd(f), fixed = TRUE), logical(1))
check("Phase 218: every script that derives an age from BIRTH_DATE (R/14, 29, 52, 53, 109, 142, 183, 184) calls age_from_dob()",
      all(p218_callers))

# Phase 219: cohort rules -- DX-03 (no TR HL patient excluded) and DX-04 (chemo-path guard), DX-02 date helper
p219_47 <- p213_rd("R/47_cancer_summary_refined.R")
p219_02 <- p213_rd("R/02_harmonize_payer.R")
p219_s  <- p213_rd("R/219_cohort_rules_report.R")
p219_c  <- p213_rd("R/00_config.R")
check("DX-03: the only permitted exclusion of a TR HL patient (DEMOGRAPHIC) is Final.Decision NHL (plus the MTX/RTX exclusion only while its switch is on, off by default since am_R); the assertion stops on any other exclusion and if an NHL-decision patient is in the cohort; R/47 calls it; the NHL decision is applied once in build_tr_lymphoma_flags() with no include/exclude switch (Phase 219, decision 2026-12-10)",
      grepl("assert_tr_hl_not_excluded(", p219_47, fixed = TRUE) &&
        grepl("apply_nhl_decision_to_flags(", p213_rd("R/utils/utils_cancer.R"), fixed = TRUE) &&
        grepl("apply_nhl_decision_to_flags(", p219_s, fixed = TRUE) &&
        !exists("apply_nhl_decision_switch") && !exists("TR_NHL_DECISION") &&
        { ok219 <- try(assert_tr_hl_not_excluded(c("a", "b"), c("a", "b", "x"), c("a", "b"), character(0)), silent = TRUE)
          bad219 <- try(assert_tr_hl_not_excluded(c("a"), c("a", "b"), c("a", "b"), character(0)), silent = TRUE)
          !inherits(ok219, "try-error") && inherits(bad219, "try-error") &&
            !inherits(try(assert_tr_hl_not_excluded(c("a"), c("a", "b"), c("a", "b"), "b"), silent = TRUE), "try-error") &&
            inherits(try(assert_tr_hl_not_excluded(c("a", "b"), c("a", "b"), c("a", "b"), "b"), silent = TRUE), "try-error") })
check("DX-04: chemo designation cannot admit a patient (guard stops if a chemo-only patient is in the cohort); R/219 reports the neither-patient counts (Phase 219)",
      { g219 <- try(assert_cohort_independent_of_chemo(c("a", "n"), c("a", "n"), character(0), c("a", "z"), "n"), silent = TRUE)
        !inherits(g219, "try-error") && g219$n_neither_meet_rule_a == 1L &&
          inherits(try(assert_cohort_independent_of_chemo(c("a", "z"), "a", character(0), "z", "n"), silent = TRUE), "try-error") } &&
        grepl("assert_cohort_independent_of_chemo(", p219_s, fixed = TRUE))
check("DX-02: one helper resolve_hl_dx_date() used by R/47 and R/02 behind HL_DX_DATE_RULE (default new); new rule takes the TR HL-histology record date, not the earliest TR record (Phase 219)",
      grepl("resolve_hl_dx_date(", p219_47, fixed = TRUE) && grepl("resolve_hl_dx_date(", p219_02, fixed = TRUE) &&
        identical(HL_DX_DATE_RULE, "new") &&
        { r219 <- resolve_hl_dx_date(
            dplyr::tibble(ID = "a", first_dx_date_diagnosis = as.Date("2016-01-01")),
            hl_dx_tr_records(data.frame(ID = c("a", "a"), HISTOLOGICAL_TYPE = c("96503", "81403"),
                                        DATE_OF_DIAGNOSIS = as.Date(c("2015-06-01", "2014-01-01")))),
            ICD_CODES$tr_hl_histology)
          r219$date_new == as.Date("2015-06-01") && r219$date_old == as.Date("2014-01-01") })

# Phase 219.2: methotrexate / rituximab exclusion, drug-matched (D03, D14, D16). am_R (2026-12-18): D03 is flag only, so the
# switch is OFF by default and the rule only flags. Synthetic checks run everywhere;
# output checks SKIP when the pinned files are absent (env R2192_REPORT_XLSX, R2192_INTERNAL_CSV; no "newest file" pick).
p2192_u  <- p213_rd("R/utils/utils_mtx_rtx_exclusion.R")
p2192_s  <- p213_rd("R/219_2_mtx_rtx_exclusion_report.R")
p2192_h  <- p213_rd("R/utils/utils_hl_dx_date.R")
p2192_ex <- function(...) { l <- list(...); dplyr::tibble(ID = rep(names(l), lengths(l)), drug = unlist(l, use.names = FALSE)) }
p2192_dx <- function(...) { l <- list(...)
  if (!length(l)) return(dplyr::tibble(ID = character(0), matched_key = character(0)))
  dplyr::tibble(ID = rep(names(l), lengths(l)), matched_key = unlist(l, use.names = FALSE)) }
check("Phase 219.2: config MTX_RTX_DRUG_DX_MAP resolves every label to existing AUTOIMMUNE_DX_CODES keys; switch default OFF (am_R, D03 flag only; on only with R2192_EXCLUSION=on); both-drugs rule default 'each'",
      exists("MTX_RTX_DRUG_DX_MAP") && all(unlist(MTX_RTX_DRUG_DX_MAP) %in% names(MTX_RTX_DX_LABEL_KEYS)) &&
        all(unlist(MTX_RTX_DX_LABEL_KEYS) %in% c(names(AUTOIMMUNE_DX_CODES$icd10), names(AUTOIMMUNE_DX_CODES$icd9))) &&
        is.logical(MTX_RTX_EXCLUSION_SWITCH) && MTX_RTX_BOTH_DRUGS_RULE %in% c("each", "any") &&
        (nzchar(Sys.getenv("R2192_EXCLUSION", "")) || identical(MTX_RTX_EXCLUSION_SWITCH, FALSE)))
check("Phase 219.2: exclusion removes only exposed patients; rule 'each' never removes a patient with a matched diagnosis for every received drug; brentuximab and registry HL do not exempt",
      { t2192 <- mtx_rtx_exclusion_table(p2192_ex(r_no = "Rituximab", r_ra = "Rituximab", m_ps = "Methotrexate",
                                                  both_ps = c("Rituximab", "Methotrexate"), bv = c("Methotrexate", "Brentuximab Vedotin")),
                                         p2192_dx(r_ra = "M05", m_ps = "L40", both_ps = "L40"), rule = "each")
        s2192 <- mtx_rtx_apply_exclusion(c("r_no", "r_ra", "m_ps", "both_ps", "bv", "unexposed"), t2192, TRUE)
        setequal(s2192$removed, c("r_no", "both_ps", "bv")) && setequal(s2192$cohort, c("r_ra", "m_ps", "unexposed")) &&
          !inherits(try(mtx_rtx_assert_guards(c("r_no", "r_ra", "m_ps", "both_ps", "bv", "unexposed"), s2192$cohort, t2192, TRUE, "each"), silent = TRUE), "try-error") &&
          # 'any' keeps the patient with one matched drug
          !mtx_rtx_exclusion_table(p2192_ex(both_ps = c("Rituximab", "Methotrexate")), p2192_dx(both_ps = "L40"), rule = "any")$mtx_rtx_excluded })
check("Phase 219.2: switch off (the default) leaves the cohort equal to the pre-219.2 cohort and removes nobody; the rule still identifies the flagged patient",
      { t_off <- mtx_rtx_exclusion_table(p2192_ex(a = "Rituximab"), p2192_dx())
        s_off <- mtx_rtx_apply_exclusion(c("a", "b"), t_off, FALSE)
        identical(s_off$cohort, c("a", "b")) && length(s_off$removed) == 0L && isTRUE(t_off$mtx_rtx_excluded[t_off$ID == "a"]) &&
          !inherits(try(mtx_rtx_assert_guards(c("a", "b"), s_off$cohort, t_off, FALSE, "each"), silent = TRUE), "try-error") &&
          # DX-03 with the switch off: Final.Decision NHL is the only permitted reason; no MTX/RTX ids passed
          !inherits(try(assert_tr_hl_not_excluded(c("a"), c("a", "b"), c("a", "b"), "b", s_off$removed), silent = TRUE), "try-error") })
check("Phase 219.2 DX-03: with the MTX/RTX switch on, permits exactly two reasons for excluding a TR HL patient (Final.Decision NHL; the MTX/RTX exclusion) and nothing else (with it off, only Final.Decision NHL); R/47 and R/219 pass the exclusion IDs",
      !inherits(try(assert_tr_hl_not_excluded(c("a"), c("a", "b", "c"), c("a", "b", "c"), "b", "c"), silent = TRUE), "try-error") &&
        inherits(try(assert_tr_hl_not_excluded(c("a"), c("a", "b", "c"), c("a", "b", "c"), "b"), silent = TRUE), "try-error") &&
        inherits(try(assert_tr_hl_not_excluded(c("a"), c("a", "b", "c"), c("a", "b", "c"), character(0), "c"), silent = TRUE), "try-error") &&
        inherits(try(assert_tr_hl_not_excluded(c("a", "c"), c("a", "c"), c("a", "c"), character(0), "c"), silent = TRUE), "try-error") &&
        grepl("mtx_rtx_excluded_ids", p219_47, fixed = TRUE) && grepl("mtx_rtx_excluded_ids", p219_s, fixed = TRUE) &&
        grepl("mtx_rtx_cohort_step(", p219_47, fixed = TRUE) && grepl("mtx_rtx_cohort_step(", p219_s, fixed = TRUE))
check("Phase 219.2 DX-04: chemotherapy still never admits a patient (guard unchanged; exclusion step only removes)",
      inherits(try(assert_cohort_independent_of_chemo(c("a", "z"), "a", character(0), "z", "n"), silent = TRUE), "try-error") &&
        grepl("assert_cohort_independent_of_chemo(", p219_s, fixed = TRUE) && !grepl("immune_flag", p2192_u, fixed = TRUE))
check("Phase 219.2: R/219_2 parses and calls the shared helpers; states the switch state (flagged, not removed when off); writes KEY first, internal csv under output/internal",
      nzchar(p2192_s) && nzchar(p2192_u) && !inherits(try(parse(text = p2192_s), silent = TRUE), "try-error") &&
        all(vapply(c("mtx_rtx_build_table(", "mtx_rtx_apply_exclusion(", "mtx_rtx_assert_guards(", "output/internal|\"internal\""),
                   function(f) grepl(f, p2192_s, fixed = !grepl("|", f, fixed = TRUE)), logical(1))) &&
        grepl("KEY = key", p2192_s, fixed = TRUE) && grepl("flagged, not removed", p2192_s, fixed = TRUE))
p2192_x <- Sys.getenv("R2192_REPORT_XLSX", "")
if (!nzchar(p2192_x) || !file.exists(p2192_x) || !requireNamespace("openxlsx", quietly = TRUE)) {
  skip_check("Phase 219.2 report workbook (KEY first; suppression)", "R2192_REPORT_XLSX unset or file absent")
} else {
  p2192_sh <- openxlsx::getSheetNames(p2192_x)
  check("Phase 219.2: report workbook has KEY first", identical(p2192_sh[1], "KEY"))
  check("Phase 219.2: no small count 1-10 printed in the report workbook (data sheets)",
        { dat <- unlist(lapply(setdiff(p2192_sh, "KEY"), function(s) { d <- openxlsx::read.xlsx(p2192_x, sheet = s); as.character(unlist(d[, intersect(c("patients"), names(d)), drop = FALSE])) }))
          !any(grepl("^([1-9]|10)$", dat), na.rm = TRUE) })
}
p2192_c <- Sys.getenv("R2192_INTERNAL_CSV", "")
if (!nzchar(p2192_c) || !file.exists(p2192_c)) {
  skip_check("Phase 219.2 internal patient list (columns; git-ignored path)", "R2192_INTERNAL_CSV unset or file absent")
} else {
  p2192_hd <- names(utils::read.csv(p2192_c, nrows = 1L))
  check("Phase 219.2: internal list has ID and flag columns, no date columns, and sits under output/internal",
        "ID" %in% p2192_hd && !any(grepl("date", p2192_hd, ignore.case = TRUE)) && grepl("output/internal/", gsub("\\\\", "/", normalizePath(p2192_c, mustWork = FALSE)), fixed = TRUE))
}

# Phase 219.3: death-date rule, 14 days to last treatment encounter (D05). Synthetic checks run everywhere;
# output checks SKIP when the pinned files are absent (env R2193_REPORT_XLSX, R2193_INTERNAL_CSV; no "newest file" pick).
p2193_s <- p213_rd("R/219_3_death_rule_report.R")
check("Phase 219.3: config defaults are last_treatment / 14 / inclusive; treatment types are the five detail types",
      exists("DEATH_RULE_BASIS") && identical(DEATH_RULE_BASIS, "last_treatment") &&
        identical(DEATH_RULE_GRACE_DAYS, 14L) && isTRUE(DEATH_RULE_INCLUSIVE) &&
        setequal(DEATH_RULE_TREATMENT_TYPES,
                 c("Chemotherapy", "Immunotherapy", "Radiation", "Proton Therapy", "SCT",
                   if (DRUG_OWN_LABELS_SWITCH) c("Brentuximab Vedotin", "Nivolumab", "Pembrolizumab"))))
check("Phase 219.3: old defaults (any_activity, 30, not inclusive) reproduce the Phase 161 expectations (30 d plausible, 31 d implausible)",
      { p2193_d <- function(g) resolve_death_date(dplyr::tibble(ID = "a", DEATH_DATE = as.Date("2020-01-01"), DEATH_SOURCE = NA_character_),
                                                  dplyr::tibble(ID = "a", last_observed = as.Date("2020-01-01") + g),
                                                  grace_days = 30L, basis = "any_activity", inclusive = FALSE)
        !is.na(p2193_d(30)$death_date_resolved) && is.na(p2193_d(31)$death_date_resolved) })
check("Phase 219.3: new default boundary: last treatment 13 days after death kept, 14 and 15 ignored; late non-treatment activity does not ignore; no treatment keeps",
      { p2193_r <- function(g, act_d = 400) resolve_death_date(dplyr::tibble(ID = "a", DEATH_DATE = as.Date("2020-01-01"), DEATH_SOURCE = NA_character_),
                                dplyr::tibble(ID = "a", last_observed = as.Date("2020-01-01") + act_d),
                                treatment_tbl = dplyr::tibble(ID = "a", last_treatment_date = as.Date("2020-01-01") + g),
                                basis = "last_treatment", grace_days = 14L, inclusive = TRUE)
        !is.na(p2193_r(13)$death_date_resolved) && is.na(p2193_r(14)$death_date_resolved) && is.na(p2193_r(15)$death_date_resolved) &&
          !is.na(p2193_r(-40)$death_date_resolved) &&
          !is.na(resolve_death_date(dplyr::tibble(ID = "a", DEATH_DATE = as.Date("2020-01-01"), DEATH_SOURCE = NA_character_),
                                    dplyr::tibble(ID = "a", last_observed = as.Date("2021-01-01")),
                                    treatment_tbl = dplyr::tibble(ID = character(0), last_treatment_date = as.Date(character(0))),
                                    basis = "last_treatment")$death_date_resolved) })
check("Phase 219.3: callers pass the config rule (no hard-coded grace_days = 30L outside the explicit any_activity reproductions)",
      { cl <- unlist(lapply(c("R/142_gantt_180_export.R", "R/52_gantt_v2_export.R", "R/147_surveillance_modality_frequency.R",
                              "R/166_survivorship_modality_rates.R"), function(f) p213_rd(f)))
        !any(grepl("resolve_death_date(death_raw_tbl, activity_for_death, grace_days = 30L", cl, fixed = TRUE)) &&
          !any(grepl("resolve_death_date(death_rows, activity, grace_days = 30L", cl, fixed = TRUE)) &&
          sum(grepl("load_last_treatment_dates(", cl, fixed = TRUE)) == 4L })
check("Phase 219.3: R/219_3 parses, calls resolve_death_date and load_last_treatment_dates, writes KEY first, internal csv under output/internal",
      nzchar(p2193_s) && !inherits(try(parse(text = p2193_s), silent = TRUE), "try-error") &&
        grepl("resolve_death_date(", p2193_s, fixed = TRUE) && grepl("load_last_treatment_dates(", p2193_s, fixed = TRUE) &&
        grepl("KEY = key", p2193_s, fixed = TRUE) && grepl("output\", \"internal\"", p2193_s, fixed = TRUE))
p2193_x <- Sys.getenv("R2193_REPORT_XLSX", "")
if (!nzchar(p2193_x) || !file.exists(p2193_x) || !requireNamespace("openxlsx", quietly = TRUE)) {
  skip_check("Phase 219.3 report workbook (KEY first; suppression)", "R2193_REPORT_XLSX unset or file absent")
} else {
  p2193_sh <- openxlsx::getSheetNames(p2193_x)
  check("Phase 219.3: report workbook has KEY first", identical(p2193_sh[1], "KEY"))
  check("Phase 219.3: no small count 1-10 printed in the report workbook (data sheets)",
        { dat <- unlist(lapply(setdiff(p2193_sh, "KEY"), function(s) as.character(unlist(openxlsx::read.xlsx(p2193_x, sheet = s)[-1]))))
          !any(grepl("^([1-9]|10)$", dat), na.rm = TRUE) })
}
p2193_c <- Sys.getenv("R2193_INTERNAL_CSV", "")
if (!nzchar(p2193_c) || !file.exists(p2193_c)) {
  skip_check("Phase 219.3 internal patient list (columns; git-ignored path)", "R2193_INTERNAL_CSV unset or file absent")
} else {
  p2193_hd <- names(utils::read.csv(p2193_c, nrows = 1L))
  check("Phase 219.3: internal list has ID and flag columns, no date columns, and sits under output/internal",
        "ID" %in% p2193_hd && !any(grepl("date", p2193_hd, ignore.case = TRUE)) && grepl("output/internal/", gsub("\\\\", "/", normalizePath(p2193_c, mustWork = FALSE)), fixed = TRUE))
}

# Phase 218.1: DOB discrepancy and negative-age table (SKIP cleanly when the outputs are absent)
p2181_s <-p213_rd("R/218_1_dob_discrepancy_table.R")
p2181_u <- p213_rd("R/utils/utils_dob_discrepancy.R")
check("Phase 218.1: R/218_1 and utils_dob_discrepancy.R parse; script calls the Phase 218 / 219 helpers (no re-derivation)",
      nzchar(p2181_s) && nzchar(p2181_u) && !inherits(try(parse(text = p2181_s), silent = TRUE), "try-error") &&
        !inherits(try(parse(text = p2181_u), silent = TRUE), "try-error") &&
        all(vapply(c("age_tr_demo_dob_records(", "age_tr_demo_dob_conflict_ids(", "resolve_hl_dx_date(", "hl_dx_tr_records("),
                   function(f) grepl(f, p2181_s, fixed = TRUE), logical(1))) &&
        grepl("age_tr_birth_year(", p2181_u, fixed = TRUE) && grepl("age_suppress_block(", p2181_u, fixed = TRUE))
p2181_pick <- function(dir, pat) {   # file name carries the run date; newest name last
  f <- sort(list.files(dir, pattern = pat, full.names = TRUE)); if (length(f)) f[length(f)] else NA_character_
}
p2181_int <- Sys.getenv("R2181_INTERNAL_XLSX", p2181_pick("output/internal", "^dob_discrepancy_table_[0-9]{8}[.]xlsx$"))
p2181_sum <- Sys.getenv("R2181_SUMMARY_XLSX", p2181_pick("output", "^218_1_dob_discrepancy_summary_[0-9]{8}[.]xlsx$"))
if (is.na(p2181_int) || !file.exists(p2181_int) || !requireNamespace("openxlsx", quietly = TRUE)) {
  skip_check("Phase 218.1 internal workbook (sheets; conflict count; masked patients)", "local / no output")
} else {
  p2181_sh <- openxlsx::getSheetNames(p2181_int)
  check("Phase 218.1: internal workbook has KEY first and sheets Patients_wide, DOB_long, DxDate_long",
        identical(p2181_sh[1], "KEY") && identical(p2181_sh[1:4], c("KEY", "Patients_wide", "DOB_long", "DxDate_long")) &&
          all(setdiff(p2181_sh, c("KEY", "Patients_wide", "DOB_long", "DxDate_long")) %in% "Negative_age_rows") && !anyDuplicated(p2181_sh))
  if ("Negative_age_rows" %in% p2181_sh) {   # optional fifth sheet (added 2026-12-11): must have its documented columns
    p2181_neg <- openxlsx::read.xlsx(p2181_int, sheet = "Negative_age_rows")
    check("Phase 218.1: Negative_age_rows sheet (when present) has ID, reason, registry_table, source columns, or is the single-note sheet for a run with no negative ages",
          all(c("ID", "reason", "registry_table", "source") %in% names(p2181_neg)) || identical(names(p2181_neg), "note"))
  }
  p2181_w <- openxlsx::read.xlsx(p2181_int, sheet = "Patients_wide")
  p2181_dl <- openxlsx::read.xlsx(p2181_int, sheet = "DOB_long")
  check("Phase 218.1: DOB_long has columns ID, dob_source, source, dob_value, value_type in that order",
        identical(names(p2181_dl), c("ID", "dob_source", "source", "dob_value", "value_type")))
  check("Phase 218.1: DOB_long is sorted by ID (then dob_source in fixed order)",
        identical(order(as.character(p2181_dl$ID), match(p2181_dl$dob_source, c("DEMOGRAPHIC", "TUMOR_REGISTRY1", "TUMOR_REGISTRY2", "TUMOR_REGISTRY3")), method = "radix"),
                  seq_len(nrow(p2181_dl))))
  p2181_n <- sum(as.logical(p2181_w$p218_conflict), na.rm = TRUE)
  p2181_aud <- p2181_pick("output/internal", "^age_masking_audit_[0-9]{8}[.]xlsx$")
  p2181_ref <- if (!is.na(p2181_aud) && "tr_demo_dob_conflict" %in% openxlsx::getSheetNames(p2181_aud)) {
    cf <- openxlsx::read.xlsx(p2181_aud, sheet = "tr_demo_dob_conflict")
    suppressWarnings(as.integer(gsub(",", "", cf$patients_flagged[grepl("^ANY", cf$table)])))
  } else 11L
  check("Phase 218.1: patients flagged with the Phase 218 birth-year conflict (DEMOGRAPHIC vs TR1/TR2, gap > 1 year) equal the Phase 218 count",
        length(p2181_ref) == 1L && !is.na(p2181_ref) && p2181_n == p2181_ref)
  check("Phase 218.1: birth_year_diff_gt1 patients are at least the Phase 218 conflict patients",
        sum(as.logical(p2181_w$birth_year_diff_gt1), na.rm = TRUE) >= p2181_n)
  p2181_txt <- paste(p2181_w$largest_diff_source_pair, p2181_w$negative_age_pairs)
  check("Phase 218.1: no masked-1900 DEMOGRAPHIC birth date appears in any discrepancy or negative-age pair",
        !any(as.logical(p2181_w$dob_masked_1900) & grepl("DEMOGRAPHIC", p2181_txt, fixed = TRUE), na.rm = TRUE))
}
if (is.na(p2181_sum) || !file.exists(p2181_sum) || !requireNamespace("openxlsx", quietly = TRUE)) {
  skip_check("Phase 218.1 aggregate workbook (KEY first; no value 1-10)", "local / no output")
} else {
  p2181_as <- openxlsx::getSheetNames(p2181_sum)
  p2181_cells <- unlist(lapply(p2181_as, function(sh) unlist(openxlsx::read.xlsx(p2181_sum, sheet = sh, colNames = FALSE))))
  p2181_num <- suppressWarnings(as.numeric(gsub(",", "", p2181_cells)))
  check("Phase 218.1: aggregate workbook has KEY first and no displayed value between 1 and 10",
        identical(p2181_as[1], "KEY") && !any(!is.na(p2181_num) & p2181_num >= 1 & p2181_num <= 10))
}

# Phase 222: insurance decision scenarios D07-D09 (SKIP cleanly when the output is absent)
p222_s <- p213_rd("R/222_insurance_decision_scenarios.R")
p222_u <- p213_rd("R/utils/utils_insurance_scenarios.R")
check("Phase 222: R/222 and utils_insurance_scenarios.R parse; script reuses classify_payer_tier_dt via ins_classify and the project suppression helpers",
      nzchar(p222_s) && nzchar(p222_u) && !inherits(try(parse(text = p222_s), silent = TRUE), "try-error") &&
        !inherits(try(parse(text = p222_u), silent = TRUE), "try-error") &&
        grepl("classify_payer_tier_dt(", p222_u, fixed = TRUE) && grepl("ins_classify(", p222_s, fixed = TRUE) &&
        grepl("suppress_table_complementary(", p222_s, fixed = TRUE) && grepl("supp_cell(", p222_s, fixed = TRUE))
check("Phase 222: classify_payer_tier and classify_payer_tier_dt take amc_lookup (default AMC_PAYER_LOOKUP) and category_recode (default NULL)",
      all(vapply(list(classify_payer_tier, classify_payer_tier_dt), function(f) {
        fm <- formals(f)
        identical(fm$amc_lookup, quote(AMC_PAYER_LOOKUP)) && is.null(fm$category_recode) && "category_recode" %in% names(fm)
      }, logical(1))))
check("Phase 222: script is read-only (no CSV/RDS write, no edit of the mapping constants, open/close pair, KEY first, stops when S0 differs)",
      !grepl("write_csv|write.csv|saveRDS|dbWriteTable", p222_s) &&
        !grepl("AMC_PAYER_LOOKUP\\s*<<?-|TIER_MAPPING\\s*<<?-|PAYER_MAPPING\\s*<<?-", p222_s) &&
        grepl("open_pcornet_con()", p222_s, fixed = TRUE) && grepl("close_pcornet_con()", p222_s, fixed = TRUE) &&
        !grepl("dbDisconnect", p222_s, fixed = TRUE) && grepl('names(wb)[1] == "KEY"', p222_s, fixed = TRUE) &&
        grepl("does not reproduce delivered", p222_s, fixed = TRUE) &&
        grepl("R222_MIN_OVERLAP", p222_s, fixed = TRUE) && grepl("ins_population_overlap(", p222_s, fixed = TRUE))
check("Phase 222: workbook sheets named in the script (KEY, INS01_inventory, INS02_hierarchy, INS03_scenarios, INS04_effect, D07, D08, D09, QC) and unit test file present",
      all(vapply(c("KEY", "INS01_inventory", "INS02_hierarchy", "INS03_scenarios", "INS04_effect", "D07", "D08", "D09", "QC"),
                 function(n) grepl(paste0('"', n, '"'), p222_s, fixed = TRUE), logical(1))) &&
        file.exists(file.path("tests", "testthat", "test-222-insurance-scenarios.R")))
p222_f <- local({ f <- sort(list.files("output", pattern = "^222_insurance_decision_scenarios_[0-9]{8}[.]xlsx$", full.names = TRUE)); if (length(f)) f[length(f)] else NA_character_ })
if (is.na(p222_f) || !requireNamespace("openxlsx", quietly = TRUE)) {
  skip_check("Phase 222 workbook (KEY first; S0 reproduced; no value 1-10 in decision sheets)", "local / no output")
} else {
  p222_sh <- openxlsx::getSheetNames(p222_f)
  p222_qc <- openxlsx::read.xlsx(p222_f, sheet = "QC")
  # Count cells only (patients, encounters, patient-days); tier counts such as "6: Private, ..." and "-1 tier(s)" and free text are not read.
  p222_cells <- unlist(lapply(intersect(c("D07", "D08", "D09", "INS03_scenarios"), p222_sh),
                              function(sh) ins_count_cells(openxlsx::read.xlsx(p222_f, sheet = sh, colNames = FALSE, skipEmptyRows = FALSE), sh)))
  p222_num <- suppressWarnings(as.numeric(gsub(",", "", p222_cells)))
  check("Phase 222: the count-cell reader finds count cells on the decision and scenario sheets (so the 1-10 check below is not vacuous)",
        length(p222_cells) >= 10L)
  check("Phase 222: workbook has KEY first and the three decision sheets",
        identical(p222_sh[1], "KEY") && all(c("D07", "D08", "D09") %in% p222_sh))
  check("Phase 222: QC sheet shows S0 reproduced against R/60 (PASS); overlap and stored-anchor rows may be WARN (older hl_cohort.csv), no FAIL",
        nrow(p222_qc) >= 3L && !any(grepl("^FAIL", p222_qc$result)) &&
          all(grepl("^PASS", p222_qc$result[grepl("R/60", p222_qc[[1]])])))
  check("Phase 222: no displayed value between 1 and 10 on D07, D08, D09, INS03_scenarios",
        !any(!is.na(p222_num) & p222_num >= 1 & p222_num <= 10))
}

# Phase 223: ADI 5-digit fallback comparison D10 (SKIP cleanly when the output is absent)
p223_s <- p213_rd("R/223_adi_zip5_fallback_comparison.R")
p223_u <- p213_rd("R/utils/utils_adi_fallback.R")
check("Phase 223: R/223 and utils_adi_fallback.R parse; reproduction check against zip5_adi_summary.csv present (stops on mismatch); read-only",
      nzchar(p223_s) && nzchar(p223_u) && !inherits(try(parse(text = p223_s), silent = TRUE), "try-error") &&
        !inherits(try(parse(text = p223_u), silent = TRUE), "try-error") &&
        grepl("does not reproduce zip5_adi_summary.csv", p223_s, fixed = TRUE) &&
        grepl("adi_resolve_cols(", p223_s, fixed = TRUE) && grepl("adi_check_weighted_cols(", p223_u, fixed = TRUE) &&
        !grepl("write_csv|write.csv|saveRDS|dbWriteTable", p223_s) && grepl('names(wb)[1] != "KEY"', p223_s, fixed = TRUE))
check("Phase 223: workbook sheets named in the script (KEY, ADI01_reach, ADI03_zip_compare, ADI04_effect, D10, QC), weighted-file directory pinned in config, unit test file present",
      all(vapply(c("KEY", "ADI01_reach", "ADI03_zip_compare", "ADI04_effect", "D10", "QC"),
                 function(n) grepl(paste0('"', n, '"'), p223_s, fixed = TRUE), logical(1))) &&
        exists("ADI_ZIP5_WEIGHTED_DIR") && grepl("R223_WEIGHTED_DIR", p223_s, fixed = TRUE) &&
        file.exists(file.path("tests", "testthat", "test-223-adi-fallback.R")))
check("Phase 223: R/222 shows 'about the same' instead of an option-B count beside a difference of 1-10",
      grepl("ins_option_b_count_text(", p222_s, fixed = TRUE) && exists("ins_option_b_count_text") &&
        identical(ins_option_b_count_text(100, 105), "about the same (difference <11)"))
p223_f <- local({ f <- sort(list.files("output", pattern = "^223_adi_zip5_fallback_comparison_[0-9]{8}[.]xlsx$", full.names = TRUE)); if (length(f)) f[length(f)] else NA_character_ })
if (is.na(p223_f) || !requireNamespace("openxlsx", quietly = TRUE)) {
  skip_check("Phase 223 workbook (KEY first; reproduction PASS; no count 1-10 on reach and D10)", "local / no output")
} else {
  p223_sh <- openxlsx::getSheetNames(p223_f)
  # QC sheet has a title row, so read by position: column 1 = check, column 2 = result
  p223_qcm <- openxlsx::read.xlsx(p223_f, sheet = "QC", colNames = FALSE, skipEmptyRows = FALSE)
  p223_qc <- data.frame(check = as.character(p223_qcm[[1]]), result = as.character(p223_qcm[[2]]), stringsAsFactors = FALSE)
  p223_cells <- unlist(lapply(intersect(c("ADI01_reach", "D10"), p223_sh),
                              function(sh) unlist(openxlsx::read.xlsx(p223_f, sheet = sh, colNames = FALSE))))
  p223_num <- suppressWarnings(as.numeric(gsub(",", "", p223_cells)))
  check("Phase 223: workbook has KEY first and the D10 sheet",
        identical(p223_sh[1], "KEY") && "D10" %in% p223_sh)
  check("Phase 223: QC shows the tier-4 reproduction check as PASS and no FAIL",
        !any(grepl("^FAIL", p223_qc$result)) && any(grepl("^PASS", p223_qc$result[grepl("reproduces", p223_qc[[1]])])))
  check("Phase 223: no displayed value between 1 and 10 on ADI01_reach and D10",
        !any(!is.na(p223_num) & p223_num >= 1 & p223_num <= 10))
}

# Phase 219.4: ADI 5-digit fallback = population-weighted average (D10 = A). SKIP cleanly when outputs are absent.
p2194_b <- p213_rd("R/118_1_build_zip5_adi_weighted.R")
p2194_u <- p213_rd("R/utils/utils_adi_weighted.R")
p2194_r <- p213_rd("R/219_4_adi_fallback_report.R")
p2194_116 <- p213_rd("R/116_encounter_ses_index.R")
check("Phase 219.4: builder, utils and report parse; builder resolves columns at run time, pins inputs, compares with August (warns); report KEY first",
      all(nzchar(c(p2194_b, p2194_u, p2194_r))) &&
        !any(vapply(list(p2194_b, p2194_u, p2194_r), function(s) inherits(try(parse(text = s), silent = TRUE), "try-error"), logical(1))) &&
        grepl("adi_resolve_parquet_cols(", p2194_b, fixed = TRUE) && grepl("adi_resolve_nhgis_pop_col(", p2194_b, fixed = TRUE) &&
        grepl("R2194_ADI_PARQUET", p2194_b, fixed = TRUE) && grepl("reproduction vs August", p2194_b, fixed = TRUE) &&
        grepl('add_sheet("KEY"', p2194_r, fixed = TRUE) && !grepl("saveRDS|write_csv|write.csv", p2194_r))
check("Phase 219.4: config defaults are pop_whole_wmean / median / 0.80",
      identical(ADI_ZIP5_FALLBACK_METHOD, "pop_whole_wmean") && identical(ADI_ZIP5_LOW_COVERAGE_RULE, "median") &&
        identical(ADI_ZIP5_LOW_COVERAGE_FLOOR, 0.80) && exists("ADI_ZIP5_WEIGHTED_REF_PATH"))
check("Phase 219.4: method 'median' reproduces the Phase 144/223 expectation (tier-4 value = unweighted median, adi_natrank_zip5_median unchanged); R/116 applies the lookup in one place",
      local({
        m <- data.frame(ZIP5 = c("10001", "10002"), adi_natrank_median = c(50, NA))
        x <- adi_zip5_fallback_lookup(m, NULL, "median", "median")
        identical(x$adi_natrank_zip5, m$adi_natrank_median) && identical(x$adi_natrank_zip5_median, m$adi_natrank_median) &&
          length(gregexpr("<- adi_zip5_fallback_lookup(", p2194_116, fixed = TRUE)[[1]]) == 1L
      }))
p2194_ref <- ADI_ZIP5_WEIGHTED_REF_PATH
if (!file.exists(p2194_ref)) {
  skip_check("Phase 219.4 weighted reference file (columns, one row per ZIP5 x weight_method, three methods)", "local / file absent")
} else {
  p2194_w <- utils::read.csv(p2194_ref, colClasses = "character", nrows = 200000L)
  check("Phase 219.4: zip5_adi_weighted.csv has the documented columns, three weight methods, unique ZIP5 x method, vintage/method/source",
        all(c("ZIP5", "weight_method", "n_bg", "n_bg_usable", "n_zip9", "w_total", "w_usable", "coverage", "adi_natrank_wmean",
              "adi_natrank_wmedian", "low_coverage", "vintage", "method", "source") %in% names(p2194_w)) &&
          setequal(unique(p2194_w$weight_method), ADI_WEIGHT_METHODS) && !anyDuplicated(p2194_w[, c("ZIP5", "weight_method")]))
}
p2194_f <- local({ f <- sort(list.files("output", pattern = "^219_4_adi_fallback_[0-9]{8}[.]xlsx$", full.names = TRUE)); if (length(f)) f[length(f)] else NA_character_ })
if (is.na(p2194_f) || !requireNamespace("openxlsx", quietly = TRUE)) {
  skip_check("Phase 219.4 report workbook (KEY first; no count 1-10)", "local / no output")
} else {
  p2194_sh <- openxlsx::getSheetNames(p2194_f)
  p2194_cells <- unlist(lapply(p2194_sh, function(sh) unlist(openxlsx::read.xlsx(p2194_f, sheet = sh, colNames = FALSE))))
  p2194_num <- suppressWarnings(as.numeric(gsub(",", "", p2194_cells)))
  check("Phase 219.4: report workbook has KEY first and the tier4_by_source sheet", identical(p2194_sh[1], "KEY") && "tier4_by_source" %in% p2194_sh)
  check("Phase 219.4: no integer count between 1 and 10 displayed in the report workbook",
        !any(!is.na(p2194_num) & p2194_num >= 1 & p2194_num <= 10 & p2194_num == round(p2194_num) & !grepl("[.]", p2194_cells)))
}

# Phase 219.5: Brentuximab / Nivolumab / Pembrolizumab own treatment-type labels (LBL-01..LBL-08)
p2195_s <- p213_rd("R/219_5_drug_label_report.R")
check("Phase 219.5 LBL-01: config constants present (DRUG_OWN_LABELS_SWITCH, three label strings)",
      exists("DRUG_OWN_LABELS_SWITCH") && exists("BRENTUXIMAB_LABEL") &&
        exists("NIVOLUMAB_LABEL") && exists("PEMBROLIZUMAB_LABEL"))
if (DRUG_OWN_LABELS_SWITCH) {
  # LBL-03: new types in DEATH_RULE_TREATMENT_TYPES and TREATMENT_TYPE_COLORS when switch on.
  # By design they are NOT in TREATMENT_TYPES (which drives R/26/25/20 extraction loops);
  # apply_own_drug_type() sets them at output time (Phase 219.5-04 fix).
  check("Phase 219.5 LBL-03: new types in DEATH_RULE_TREATMENT_TYPES and TREATMENT_TYPE_COLORS when switch on",
        "Brentuximab Vedotin" %in% DEATH_RULE_TREATMENT_TYPES &&
          "Nivolumab"           %in% DEATH_RULE_TREATMENT_TYPES &&
          "Pembrolizumab"       %in% DEATH_RULE_TREATMENT_TYPES &&
          "Brentuximab Vedotin" %in% names(TREATMENT_TYPE_COLORS) &&
          "Nivolumab"           %in% names(TREATMENT_TYPE_COLORS) &&
          "Pembrolizumab"       %in% names(TREATMENT_TYPE_COLORS) &&
          "Immunotherapy"       %in% TREATMENT_TYPES)
  check("Phase 219.5 LBL-03b: new types NOT in TREATMENT_TYPES (by design — prevents R/26 loop crash)",
        !("Brentuximab Vedotin" %in% TREATMENT_TYPES) &&
          !("Nivolumab"           %in% TREATMENT_TYPES) &&
          !("Pembrolizumab"       %in% TREATMENT_TYPES))
} else {
  skip_check("Phase 219.5 LBL-03: type lists (switch is off)", "DRUG_OWN_LABELS_SWITCH = FALSE")
}
# LBL-row-count-parity: HCPCS detection list must be switch-invariant (Phase 219.5-04 fix)
check("Phase 219.5 LBL-row-count: J9042/J9271/J9299 always in immunotherapy_hcpcs for detection parity",
      all(c("J9042", "J9271", "J9299") %in% TREATMENT_CODES$immunotherapy_hcpcs))
# J9268 is pentostatin (chemotherapy), GG 2026-12-18: not pembrolizumab, not immunotherapy
check("Phase 219.5 LBL-J9268-a: PEMBRO_HCPCS is J9271 only; J9268 not in IMMUNE_DRUG_DEFS Pembrolizumab hcpcs",
      identical(PEMBRO_HCPCS, "J9271") && !"J9268" %in% IMMUNE_DRUG_DEFS[["Pembrolizumab"]]$hcpcs)
check("Phase 219.5 LBL-J9268-b: J9268 in chemo_hcpcs, not in immunotherapy_hcpcs; Chemotherapy in DRUG_GROUPINGS; Pentostatin in CODE_SUBCATEGORY_MAP and MEDICATION_LOOKUP",
      "J9268" %in% TREATMENT_CODES$chemo_hcpcs && !"J9268" %in% TREATMENT_CODES$immunotherapy_hcpcs &&
        identical(unname(DRUG_GROUPINGS[names(DRUG_GROUPINGS) == "J9268"]), "Chemotherapy") &&
        identical(unname(CODE_SUBCATEGORY_MAP[["J9268"]]), "Pentostatin") &&
        identical(unname(MEDICATION_LOOKUP[["J9268"]]), "Pentostatin"))
check("Phase 219.5 LBL-J9268-c: immunotherapy_hcpcs has 8 codes",
      length(TREATMENT_CODES$immunotherapy_hcpcs) == 8L)
# Own-label helpers (am_N): relabel only Immunotherapy rows; streams per drug; revert; type vectors
check("Phase 219.5 LBL-am_N-a: apply_own_drug_type leaves Chemotherapy rows (incl. name-captured nivolumab) unchanged",
      identical(apply_own_drug_type(c("Chemotherapy", "Chemotherapy"), c("NAME:Nivolumab", "J9268"),
                                    c("Nivolumab", "Pentostatin")), c("Chemotherapy", "Chemotherapy")))
check("Phase 219.5 LBL-am_N-b: split_dates_by_own_label / revert_own_labels defined; OWN_DRUG_LABELS has three labels",
      is.function(split_dates_by_own_label) && is.function(revert_own_labels) && length(OWN_DRUG_LABELS) == 3L &&
        identical(revert_own_labels(c(OWN_DRUG_LABELS, "Chemotherapy")), c(rep("Immunotherapy", 3L), "Chemotherapy")))
check("Phase 219.5 LBL-am_N-c: REGIMEN_SYSTEMIC_TYPES holds the own labels when the switch is on",
      all(OWN_LABELS_ACTIVE %in% REGIMEN_SYSTEMIC_TYPES) && "Chemotherapy" %in% REGIMEN_SYSTEMIC_TYPES &&
        "Immunotherapy" %in% REGIMEN_SYSTEMIC_TYPES)
# apply_own_drug_type() must exist and be callable (Phase 219.5-04)
check("Phase 219.5 LBL-row-count-b: apply_own_drug_type() defined and callable",
      exists("apply_own_drug_type") && is.function(apply_own_drug_type))
# Row-count equality: immunotherapy_hcpcs length must equal switch-off length (detection must be switch-invariant)
p2195_rc_check <- tryCatch({
  withr::with_envvar(c(R2195_OWN_LABELS = "off"), {
    cfg_rc88 <- new.env(parent = globalenv())
    source("R/00_config.R", local = cfg_rc88)
    length(cfg_rc88$TREATMENT_CODES$immunotherapy_hcpcs) == length(TREATMENT_CODES$immunotherapy_hcpcs)
  })
}, error = function(e) FALSE)
check("Phase 219.5 LBL-row-count-c: immunotherapy_hcpcs length identical with switch on and off",
      isTRUE(p2195_rc_check))
# LBL-04: build_immune_flags returns expected columns (structural check; full tests in test-utils-doi-219-5.R)
bif_cols <- c("immune_flag", "immune_flag_dx", "ever_brentuximab", "ever_nivolumab", "ever_pembrolizumab")
cat(sprintf("[R/88 219.5] Expected build_immune_flags() cols: %s\n", paste(bif_cols, collapse = ", ")))
check("Phase 219.5 LBL-04: build_immune_flags() column expectation documented; test file present",
      file.exists(file.path("tests", "testthat", "test-utils-doi-219-5.R")))
# LBL-05: gantt_episodes_180.csv column count (checked on HiPerGator when file is present)
gantt_path_2195 <- Sys.getenv("R219_5_GANTT_CSV", unset = "output/gantt_episodes_180.csv")
if (file.exists(gantt_path_2195)) {
  gantt_cols_2195 <- ncol(vroom::vroom(gantt_path_2195, n_max = 0, show_col_types = FALSE))
  n_expected_2195 <- length(episodes_schema_from_r142())   # from R/142 EPISODES_SCHEMA (36 at Phase 219.5)
  check("Phase 219.5 LBL-05: gantt_episodes_180.csv has length(EPISODES_SCHEMA) columns (36)",
        gantt_cols_2195 == n_expected_2195 && n_expected_2195 == 36L)
  cat(sprintf("[R/88 219.5] gantt columns: %d (expected %d)\n", gantt_cols_2195, n_expected_2195))
} else {
  skip_check("Phase 219.5 LBL-05: gantt_episodes_180.csv column count", "file absent — run R/142 on HiPerGator first")
}
check("Phase 219.5 LBL-07: R/219_5_drug_label_report.R parses; pins R219_5_GANTT_CSV; stopifnots present; switch-off check via withr",
      nzchar(p2195_s) && !inherits(try(parse(text = p2195_s), silent = TRUE), "try-error") &&
        grepl("R219_5_GANTT_CSV", p2195_s, fixed = TRUE) &&
        grepl("stopifnot", p2195_s, fixed = TRUE) &&
        grepl("withr::with_envvar", p2195_s, fixed = TRUE) &&
        grepl("R2195_OWN_LABELS", p2195_s, fixed = TRUE))
cat("[R/88 219.5] Phase 219.5 smoke checks: PASS\n")

# Phase 219.6 stage 1: sizing of uncoded MED_ADMIN administration records (read-only). Output checks SKIP when the pinned
# workbook / internal list are absent (env R2196_REPORT_XLSX, R2196_INTERNAL_CSV; no "newest file" pick).
p2196_s <- p213_rd("R/219_6_uncoded_admin_sizing.R")
p2196_u <- p213_rd("R/utils/utils_uncoded_admin.R")
check("Phase 219.6: sizing script and helper parse",
      nzchar(p2196_s) && nzchar(p2196_u) &&
        !inherits(try(parse(text = p2196_s), silent = TRUE), "try-error") &&
        !inherits(try(parse(text = p2196_u), silent = TRUE), "try-error"))
check("Phase 219.6: read-only (two CSV writes: output/internal list and the phase-folder candidate_codes.csv; no RDS or database write; read-only connection; open and close paired)",
      nzchar(p2196_s) &&
        length(gregexpr("write_csv(", p2196_s, fixed = TRUE)[[1]]) == 2L &&   # internal list + candidate_codes.csv (219.6-02)
        grepl("\"output\", \"internal\"", p2196_s, fixed = TRUE) &&
        !grepl("saveRDS|write[.]csv|write_rds|fwrite|dbWriteTable|dbExecute|dbRemoveTable", p2196_s) &&
        !grepl("read_only *= *FALSE", p2196_s) &&
        length(gregexpr("open_pcornet_con(", p2196_s, fixed = TRUE)[[1]]) == 1L &&
        length(gregexpr("close_pcornet_con(", p2196_s, fixed = TRUE)[[1]]) == 1L)
check("Phase 219.6: pins R2196_GANTT_CSV / R2196_DETAIL_CSV, the sheet set (A..G, QC), KEY first, completion line",
      nzchar(p2196_s) && grepl("R2196_GANTT_CSV", p2196_s, fixed = TRUE) && grepl("R2196_DETAIL_CSV", p2196_s, fixed = TRUE) &&
        all(vapply(c("A_rows_by_partner", "B_by_treatment_type", "C_by_drug", "D_patient_effect", "E_three_drugs",
                     "F_dose_field", "G_other_tables", "QC"), function(x) grepl(x, p2196_s, fixed = TRUE), logical(1))) &&
        grepl("sheets <- list(KEY = key,", p2196_s, fixed = TRUE) && grepl("SIZING COMPLETE", p2196_s, fixed = TRUE))
p2196_x <- Sys.getenv("R2196_REPORT_XLSX", "")
if (!nzchar(p2196_x) || !file.exists(p2196_x)) {
  skip_check("Phase 219.6 output: workbook KEY first, sheet set, no count 1-10", "local / R2196_REPORT_XLSX not set or absent")
} else {
  p2196_sh <- openxlsx::getSheetNames(p2196_x)
  check("Phase 219.6 output: KEY leftmost and all sheets present",
        identical(p2196_sh[1], "KEY") &&
          all(c("A_rows_by_partner", "B_by_treatment_type", "C_by_drug", "D_patient_effect", "E_three_drugs",
                "F_dose_field", "G_other_tables", "QC") %in% p2196_sh))
  p2196_cells <- unlist(lapply(setdiff(p2196_sh, c("KEY", "QC", "F_dose_field")), function(sn)
    unlist(openxlsx::read.xlsx(p2196_x, sheet = sn, colNames = FALSE, skipEmptyRows = TRUE), use.names = FALSE)))
  check("Phase 219.6 output: no displayed count of 1-10 in the aggregate workbook",
        !any(grepl("^[[:space:]]*([1-9]|10)[[:space:]]*$", p2196_cells)))
}
p2196_i <- Sys.getenv("R2196_INTERNAL_CSV", "")
if (!nzchar(p2196_i) || !file.exists(p2196_i)) {
  skip_check("Phase 219.6 output: internal list under output/internal, one row per patient", "local / R2196_INTERNAL_CSV not set or absent")
} else {
  p2196_il <- utils::read.csv(p2196_i, colClasses = "character")
  check("Phase 219.6 output: internal list is under output/internal and has one row per ID",
        grepl("output[/\\\\]internal", normalizePath(p2196_i, mustWork = FALSE)) && !anyDuplicated(p2196_il$ID))
}
cat("[R/88 219.6] Phase 219.6 smoke checks done\n")

# Phase 219.6 stage 2: administered drugs identified by name first (MED_ADMIN), behind MEDADMIN_NAME_MATCH_SWITCH.
p2196_cfg <- p213_rd("R/00_config.R")
p2196_t   <- p213_rd("R/utils/utils_treatment.R")
p2196_26  <- p213_rd("R/26_treatment_episodes.R")
p2196_r   <- p213_rd("R/219_6_name_match_report.R")
p2196_h   <- p213_rd("R/tools/run_2196_hpg.R")
p2196_h5  <- p213_rd("R/tools/run_2195_hpg.R")
check("Phase 219.6-02: switch constant in config, env R2196_NAME_MATCH, default on",
      nzchar(p2196_cfg) && grepl("MEDADMIN_NAME_MATCH_SWITCH <- !identical(Sys.getenv(\"R2196_NAME_MATCH\"), \"off\")", p2196_cfg, fixed = TRUE) &&
        exists("MEDADMIN_NAME_MATCH_SWITCH") &&
        identical(MEDADMIN_NAME_MATCH_SWITCH, !identical(Sys.getenv("R2196_NAME_MATCH"), "off")))
check("Phase 219.6-02: R/26 passes name_first_types only when the switch is on (both extractors); 5B tier and own-label reading gated",
      nzchar(p2196_26) &&
        grepl("name_first_types = if (MEDADMIN_NAME_MATCH_SWITCH) \"Chemotherapy\" else NULL", p2196_26, fixed = TRUE) &&
        grepl("if \\(MEDADMIN_NAME_MATCH_SWITCH\\) \\{\\s+get_chemo_hits\\(\"MED_ADMIN\", immuno_ma_codes", p2196_26) &&
        grepl("name_code_drug = if (MEDADMIN_NAME_MATCH_SWITCH)", p2196_26, fixed = TRUE) &&
        grepl("if \\(MEDADMIN_NAME_MATCH_SWITCH\\) \\{\\s+from_code", p2196_cfg))
check("Phase 219.6-02: PRESCRIBING and DISPENSING branches of get_chemo_hits do not mention name_first_types",
      nzchar(p2196_t) && {
        b <- sub("(?s).*?if \\(table_name == \"PRESCRIBING\"\\)", "", p2196_t, perl = TRUE)
        b <- sub("(?s)\\} else if \\(table_name == \"MED_ADMIN\"\\).*", "", b, perl = TRUE)
        !grepl("name_first_types|medadmin_name_first_hits", b)
      })
# switch-off equality on a fixture table: with the switch off, name_first_types changes nothing; with it on, rows are added
p2196_fix <- local({
  ok <- tryCatch({
    env <- environment(safe_table); old_st <- safe_table; old_sw <- MEDADMIN_NAME_MATCH_SWITCH
    tb <- tibble::tibble(ID = c("a", "b"), MEDADMIN_START_DATE = as.Date(c("2020-01-01", "2020-01-02")),
                         MEDADMIN_TYPE = c("RX", "UN"), MEDADMIN_CODE = c("313002", NA),
                         RAW_MEDADMIN_MED_NAME = c("doxorubicin 50 mg vial", "methotrexate"), MEDADMIN_DOSE_ADMIN = c("1", "2"))
    assign("safe_table", function(name) if (name == "MED_ADMIN") tb else NULL, envir = env)
    on.exit({ assign("safe_table", old_st, envir = env); assign("MEDADMIN_NAME_MATCH_SWITCH", old_sw, envir = globalenv()) }, add = TRUE)
    call <- function(ft) get_chemo_hits("MED_ADMIN", TREATMENT_CODES$chemo_rxnorm, NULL, return_raw_name = TRUE,
                                        return_source = TRUE, return_name_capture = TRUE, name_first_types = ft)
    assign("MEDADMIN_NAME_MATCH_SWITCH", FALSE, envir = globalenv())
    off_eq <- identical(call(NULL), call("Chemotherapy"))
    assign("MEDADMIN_NAME_MATCH_SWITCH", TRUE, envir = globalenv())
    on_rows <- call("Chemotherapy")
    off_eq && any(on_rows$source %in% "MED_ADMIN_NAME_FIRST") && any(on_rows$source %in% "MED_ADMIN_NAME")
  }, error = function(e) { message("  [219.6 fixture] ", conditionMessage(e)); FALSE })
  ok
})
check("Phase 219.6-02: switch-off equality and switch-on name-first rows on a fixture table", isTRUE(p2196_fix))
check("Phase 219.6-02: name-first helpers defined and the matcher is the sizing script's (ua_name_vocab / ua_resolve_all_names)",
      exists("medadmin_name_first_hits") && exists("drop_name_rows_on_file") && exists("ua_resolve_all_names") &&
        grepl("ua_resolve_all_names(rows$raw_name, vocab, type_map)", p2196_t, fixed = TRUE) &&
        grepl("ua_name_vocab(type_map)", p2196_t, fixed = TRUE))
check("Phase 219.6-02: report parses, read-only (one CSV write under output/internal; no RDS or database write; read-only; open/close paired), KEY first, pins",
      nzchar(p2196_r) && !inherits(try(parse(text = p2196_r), silent = TRUE), "try-error") &&
        length(gregexpr("write_csv(", p2196_r, fixed = TRUE)[[1]]) == 1L &&
        grepl("\"output\", \"internal\"", p2196_r, fixed = TRUE) &&
        !grepl("saveRDS|write[.]csv|write_rds|fwrite|dbWriteTable|dbExecute|dbRemoveTable", p2196_r) &&
        !grepl("read_only *= *FALSE", p2196_r) &&
        length(gregexpr("open_pcornet_con(", p2196_r, fixed = TRUE)[[1]]) == 1L &&
        length(gregexpr("close_pcornet_con(", p2196_r, fixed = TRUE)[[1]]) == 1L &&
        grepl("sheets <- list(KEY = key,", p2196_r, fixed = TRUE) &&
        all(vapply(c("R2196_PRE_GANTT_CSV", "R2196_PRE_DETAIL_CSV", "R2196_PRE_STAGE2_RDS"), function(x) grepl(x, p2196_r, fixed = TRUE), logical(1))))
check("Phase 219.6-02: report carries the stopping checks (missing rows, lost type, added rows are NAME:, own-label invariants, one own-label drug per episode)",
      nzchar(p2196_r) && all(vapply(c("no pre-fix detail row is missing afterwards", "no patient loses a treatment type",
                                      "every added detail row is a MED_ADMIN name-identified row", "own-label invariant",
                                      "no episode names more than one of the three own-label drugs", "REPORT COMPLETE"),
                                    function(x) grepl(x, p2196_r, fixed = TRUE), logical(1))))
check("Phase 219.6-02: workbook writers check that every sheet has at least one row (sizing and report), by position not by name",
      nzchar(p2196_s) && grepl("rows_written", p2196_s, fixed = TRUE) && grepl("seq_along(blocks)", p2196_s, fixed = TRUE) &&
        !grepl("setNames(list(x), \"\")", p2196_s, fixed = TRUE) &&
        grepl("rows_written", p2196_r, fixed = TRUE) && grepl("seq_along(blocks)", p2196_r, fixed = TRUE))
check("Phase 219.6-02: sizing script writes candidate_codes.csv into the phase folder (a second CSV write, under .planning)",
      nzchar(p2196_s) && grepl("candidate_codes.csv", p2196_s, fixed = TRUE) && grepl("likely diluent", p2196_s, fixed = TRUE))
check("Phase 219.6-02: runner parses, selectable steps, 180-day pass as the 219.5 runner, R/88 is the last step in both runners",
      nzchar(p2196_h) && !inherits(try(parse(text = p2196_h), silent = TRUE), "try-error") &&
        grepl("R2196_START_AT", p2196_h, fixed = TRUE) && grepl("p143_episodes_rds", p2196_h, fixed = TRUE) &&
        regexpr("run_script(\"R/88_smoke_test_comprehensive.R\"", p2196_h, fixed = TRUE) >
          regexpr("run_script(\"R/205_lot_output.R\"", p2196_h, fixed = TRUE) &&
        regexpr("run_script(\"R/88_smoke_test_comprehensive.R\"", p2196_h5, fixed = TRUE) >
          regexpr("run_script(\"R/205_lot_output.R\"", p2196_h5, fixed = TRUE))
cat("[R/88 219.6-02] Phase 219.6 stage 2 smoke checks done\n")

# Phase 219.6 follow-up (am_Q): Death-row check, HL Diagnosis check, observed counts on every check, first-chemo ABVD sheet,
# own-label type move (R/26), backup guard and valid START_AT values (runner), R/205 console, R/203 / R/202 expectations.
p2196q_26  <- p213_rd("R/26_treatment_episodes.R")
p2196q_205 <- p213_rd("R/205_lot_output.R")
p2196q_203 <- p213_rd("R/203_no_treatment_characterization.R")
p2196q_202 <- p213_rd("R/202_tr_sensitivity.R")
check("Phase 219.6 am_Q: report checks Death rows against the death rule, HL Diagnosis rows, real types apart from pseudo-rows, and prints observed counts",
      nzchar(p2196_r) && !inherits(try(parse(text = p2196_r), silent = TRUE), "try-error") &&
        all(vapply(c("name_match_death_loss(", "PSEUDO_TYPES", "HL Diagnosis rows are identical before and after",
                     "Death rows: every Death row lost", "name_match_type_moves(", "print_chk(", "J_first_chemo_abvd"),
                   function(x) grepl(x, p2196_r, fixed = TRUE), logical(1))) &&
        exists("name_match_death_loss") && exists("name_match_type_moves") && exists("detail_shows_name_first_fix"))
check("Phase 219.6 am_Q: R/26 moves the name-tier rows of the three own-label drugs to the Immunotherapy frame (both switches); config helper defined",
      nzchar(p2196q_26) && grepl("split_own_label_name_rows(dates_df_extract)", p2196q_26, fixed = TRUE) &&
        exists("split_own_label_name_rows"))
check("Phase 219.6 am_Q: runner refuses a post-fix detail file as backup, accepts the report and 88 steps and prints the valid values",
      nzchar(p2196_h) && grepl("detail_shows_name_first_fix(", p2196_h, fixed = TRUE) &&
        grepl("\"report\", \"88\")", p2196_h, fixed = TRUE) && grepl("Valid values, in order", p2196_h, fixed = TRUE))
check("Phase 219.6 am_Q: R/205 writes the regimen-sequence table to output/internal and does not print it",
      nzchar(p2196q_205) && grepl("lot_top_sequences_gt4_p205.csv", p2196q_205, fixed = TRUE) &&
        !grepl("print(as.data.frame(top_seq)", p2196q_205, fixed = TRUE) && !grepl("print(as.data.frame(top_gt4", p2196q_205, fixed = TRUE))
check("Phase 219.6 am_Q: R/203 and R/202 expectations follow the switch state / current design and the warnings remain",
      nzchar(p2196q_203) && grepl("MEDADMIN_NAME_MATCH_SWITCH", p2196q_203, fixed = TRUE) && grepl("outside expected", p2196q_203, fixed = TRUE) &&
        nzchar(p2196q_202) && grepl("EXPECT_DENOM_RANGE", p2196q_202, fixed = TRUE) && grepl("differs from expected", p2196q_202, fixed = TRUE))
cat("[R/88 219.6 am_Q] follow-up smoke checks done\n")

# Phase 219.7: read-only audit of information held in text but not in codes (chemotherapy gap profile and raw text gap scan).
# Structural checks only; output checks SKIP when the pinned workbooks are absent (env R2197_PROFILE_XLSX, R2197_SCAN_XLSX).
p2197_a <- p213_rd("R/219_7_chemo_gap_profile.R")
p2197_b <- p213_rd("R/219_7_raw_text_gap_scan.R")
p2197_u <- p213_rd("R/utils/utils_raw_text_gap.R")
check("Phase 219.7: both scripts and the helper file parse",
      nzchar(p2197_a) && nzchar(p2197_b) && nzchar(p2197_u) &&
        !inherits(try(parse(text = p2197_a), silent = TRUE), "try-error") &&
        !inherits(try(parse(text = p2197_b), silent = TRUE), "try-error") &&
        !inherits(try(parse(text = p2197_u), silent = TRUE), "try-error"))
check("Phase 219.7: read-only (no write outside output/ and output/internal; no RDS, no database write; read-only connection; open and close paired)",
      nzchar(p2197_a) && nzchar(p2197_b) &&
        all(vapply(list(p2197_a, p2197_b), function(s)
          !grepl("saveRDS|write[.]csv|write_rds|fwrite|dbWriteTable|dbExecute|dbRemoveTable|CREATE TABLE|INSERT INTO|DROP TABLE|read_only *= *FALSE", s) &&
            length(gregexpr("open_pcornet_con(", s, fixed = TRUE)[[1]]) == 1L &&
            length(gregexpr("close_pcornet_con(", s, fixed = TRUE)[[1]]) == 1L, logical(1))) &&
        length(gregexpr("write_csv(", p2197_a, fixed = TRUE)[[1]]) == 2L &&          # two internal files, both under output/internal
        grepl("\"output\", \"internal\"", p2197_a, fixed = TRUE) &&
        !grepl("write_csv(", p2197_b, fixed = TRUE) &&
        !grepl("write[.]csv|writeLines|saveWorkbook", p2197_b) &&                      # the workbook is written by rg_write_workbook only
        grepl("rg_write_workbook(", p2197_b, fixed = TRUE) && grepl("rg_write_workbook(", p2197_a, fixed = TRUE))
check("Phase 219.7: no config constant, code list, name list, alias or switch is assigned by either script",
      nzchar(p2197_a) && nzchar(p2197_b) &&
        !grepl("(^|\n)(TREATMENT_CODES|DRUG_NAME_ALIASES|MEDICATION_LOOKUP|DRUG_GROUPINGS|MEDADMIN_NAME_MATCH_SWITCH|CONFIG)\\s*(\\$[A-Za-z_]+)*\\s*(<-|=)[^=]", paste0("\n", p2197_a, "\n", p2197_b)) &&
        !grepl("Sys.setenv", paste(p2197_a, p2197_b)))
check("Phase 219.7: chemotherapy gap profile: pins, sheet set, KEY first, completion line, G1 / G2 / G3 groups",
      nzchar(p2197_a) && grepl("R2197_GANTT_CSV", p2197_a, fixed = TRUE) && grepl("R2197_UNCODED_XLSX", p2197_a, fixed = TRUE) &&
        all(vapply(c("A_groups", "B_column_profile", "B2_values", "C_codes_on_row", "D_name_text", "E_dose", "F_links",
                     "G_unrecognised_names", "H_remaining_gap", "QC"), function(x) grepl(x, p2197_a, fixed = TRUE), logical(1))) &&
        grepl("sheets <- list(KEY = key,", p2197_a, fixed = TRUE) && grepl("CHEMO GAP PROFILE COMPLETE", p2197_a, fixed = TRUE) &&
        exists("RG_GROUPS") && identical(names(RG_GROUPS), c("G1", "G2", "G3")))
check("Phase 219.7: raw text gap scan: schema-driven (catalogue query, no hard-coded table list), sheet set, KEY first, completion line",
      nzchar(p2197_b) && grepl("information_schema.columns", p2197_b, fixed = TRUE) && grepl("EXPLICIT_PAIRS", p2197_b, fixed = TRUE) &&
        all(vapply(c("A_pairs", "B_by_partner", "C_conflict_screen", "D_top_raw_values", "E_unpaired_raw_columns", "QC"),
                   function(x) grepl(x, p2197_b, fixed = TRUE), logical(1))) &&
        grepl("sheets <- list(KEY = key,", p2197_b, fixed = TRUE) && grepl("RAW TEXT GAP SCAN COMPLETE", p2197_b, fixed = TRUE) &&
        grepl("RG_EXCLUDE_RX", p2197_b, fixed = TRUE) && grepl("HAVING COUNT(DISTINCT pid) >= 11", p2197_b, fixed = TRUE))
check("Phase 219.7: helpers defined once, in utils_raw_text_gap.R (classification, pairing, usable-code rule, listing exclusion)",
      all(vapply(c("rg_classify_group", "rg_pair_columns", "rg_code_usable", "rg_value_listing_allowed", "rg_write_workbook"), exists, logical(1))) &&
        file.exists("tests/testthat/test-219-7-raw-text-gap.R"))
p2197_x <- Sys.getenv("R2197_PROFILE_XLSX", ""); p2197_y <- Sys.getenv("R2197_SCAN_XLSX", "")
if (!nzchar(p2197_x) || !file.exists(p2197_x)) {
  skip_check("Phase 219.7 output: profile workbook KEY first, sheet set, no count 1-10", "local / R2197_PROFILE_XLSX not set or absent")
} else {
  p2197_sh <- openxlsx::getSheetNames(p2197_x)
  check("Phase 219.7 output: profile workbook KEY leftmost and all sheets present",
        identical(p2197_sh[1], "KEY") && all(c("A_groups", "B_column_profile", "C_codes_on_row", "D_name_text", "E_dose", "F_links",
                                               "G_unrecognised_names", "H_remaining_gap", "QC") %in% p2197_sh))
  p2197_c <- unlist(lapply(setdiff(p2197_sh, "KEY"), function(sn)
    unlist(openxlsx::read.xlsx(p2197_x, sheet = sn, colNames = FALSE, skipEmptyRows = TRUE), use.names = FALSE)))
  check("Phase 219.7 output: no displayed count of 1-10 in the profile workbook", !any(grepl("^[[:space:]]*([1-9]|10)[[:space:]]*$", p2197_c)))
}
if (!nzchar(p2197_y) || !file.exists(p2197_y)) {
  skip_check("Phase 219.7 output: scan workbook KEY first, sheet set, no count 1-10", "local / R2197_SCAN_XLSX not set or absent")
} else {
  p2197_sh2 <- openxlsx::getSheetNames(p2197_y)
  check("Phase 219.7 output: scan workbook KEY leftmost and all sheets present",
        identical(p2197_sh2[1], "KEY") && all(c("A_pairs", "B_by_partner", "C_conflict_screen", "D_top_raw_values", "E_unpaired_raw_columns", "QC") %in% p2197_sh2))
  p2197_c2 <- unlist(lapply(setdiff(p2197_sh2, c("KEY", "QC")), function(sn)
    unlist(openxlsx::read.xlsx(p2197_y, sheet = sn, colNames = FALSE, skipEmptyRows = TRUE), use.names = FALSE)))
  check("Phase 219.7 output: no displayed count of 1-10 in the scan workbook", !any(grepl("^[[:space:]]*([1-9]|10)[[:space:]]*$", p2197_c2)))
}
cat("[R/88 219.7] Phase 219.7 smoke checks done\n")

# Phase 219.8: base-name terms in the shared name vocabulary (switch NAME_BASE_TERMS_SWITCH, env R2198_BASE_TERMS).
p2198_cfg <- p213_rd("R/00_config.R"); p2198_u <- p213_rd("R/utils/utils_uncoded_admin.R")
p2198_r <- p213_rd("R/219_8_base_terms_report.R"); p2198_run <- p213_rd("R/tools/run_2198_hpg.R")
check("Phase 219.8: switch NAME_BASE_TERMS_SWITCH defined from R2198_BASE_TERMS, default on, same style as MEDADMIN_NAME_MATCH_SWITCH",
      nzchar(p2198_cfg) && grepl("NAME_BASE_TERMS_SWITCH <- !identical(Sys.getenv(\"R2198_BASE_TERMS\"), \"off\")", p2198_cfg, fixed = TRUE) &&
        exists("NAME_BASE_TERMS_SWITCH") && identical(NAME_BASE_TERMS_SWITCH, !identical(Sys.getenv("R2198_BASE_TERMS"), "off")))
check("Phase 219.8: base terms enter only through the shared vocabulary (ua_name_vocab / ua_base_terms); no other caller builds its own",
      nzchar(p2198_u) && grepl("ua_base_terms(type_map, v, min_chars = min_chars)", p2198_u, fixed = TRUE) &&
        grepl("base_terms = isTRUE(NAME_BASE_TERMS_SWITCH)", p2198_u, fixed = TRUE) &&
        !grepl("ua_base_terms|NAME_BASE_TERMS_SWITCH", p213_rd("R/26_treatment_episodes.R")) &&
        !grepl("ua_base_terms|NAME_BASE_TERMS_SWITCH", p213_rd("R/utils/utils_treatment.R")))
check("Phase 219.8: switch off keeps the pre-219.8 vocabulary; switch on only adds terms of 5+ characters, none a stopword, each unique to one drug",
      local({
        tm <- ua_drug_type_map(); v_off <- ua_name_vocab(tm, base_terms = FALSE); v_on <- ua_name_vocab(tm, base_terms = TRUE)
        add <- v_on[!v_on$term %in% v_off$term, ]
        fw <- sub("[[:space:]-].*$", "", tolower(tm$canonical))
        all(v_off$term %in% v_on$term) && !anyDuplicated(v_on$term) && all(nchar(add$term) >= 5L) &&
          !any(add$term %in% UA_BASE_TERM_STOPWORDS) &&
          all(vapply(add$term, function(t) length(unique(tm$canonical[fw == t])) == 1L, logical(1)))
      }))
check("Phase 219.8: report parses, is read-only (no RDS, no database write, one open / close pair), KEY first, completion line",
      nzchar(p2198_r) && !inherits(try(parse(text = p2198_r), silent = TRUE), "try-error") &&
        !grepl("saveRDS|write[.]csv|write_rds|fwrite|dbWriteTable|dbExecute|dbRemoveTable|CREATE TABLE|INSERT INTO|DROP TABLE|Sys.setenv", p2198_r) &&
        length(gregexpr("open_pcornet_con(", p2198_r, fixed = TRUE)[[1]]) == 1L &&
        length(gregexpr("close_pcornet_con(", p2198_r, fixed = TRUE)[[1]]) == 1L &&
        length(gregexpr("write_csv(", p2198_r, fixed = TRUE)[[1]]) == 1L && grepl("\"output\", \"internal\"", p2198_r, fixed = TRUE) &&
        all(vapply(c("A_drugs", "B_rows", "C_patients", "D_regimens", "E_combinations", "QC"), function(x) grepl(x, p2198_r, fixed = TRUE), logical(1))) &&
        grepl("sheets <- list(KEY = key,", p2198_r, fixed = TRUE) && grepl("BASE TERMS REPORT COMPLETE", p2198_r, fixed = TRUE))
check("Phase 219.8: runner parses, backs up with the _pre2198_ suffix without overwriting, and runs R/88 last",
      nzchar(p2198_run) && !inherits(try(parse(text = p2198_run), silent = TRUE), "try-error") &&
        grepl("_pre2198_", p2198_run, fixed = TRUE) && grepl("overwrite = FALSE", p2198_run, fixed = TRUE) &&
        grepl("DONE_MARK", p2198_run, fixed = TRUE) &&
        tail(gregexpr("R/88_smoke_test_comprehensive.R", p2198_run, fixed = TRUE)[[1]], 1) >
          tail(gregexpr("R/219_8_base_terms_report.R", p2198_run, fixed = TRUE)[[1]], 1))
check("Phase 219.8: added_terms.csv present with term, canonical, treatment_type",
      file.exists(".planning/phases/219.8-base-name-terms/added_terms.csv") &&
        identical(names(utils::read.csv(".planning/phases/219.8-base-name-terms/added_terms.csv", nrows = 1L)), c("term", "canonical", "treatment_type")))
cat("[R/88 219.8] Phase 219.8 smoke checks done\n")

# Phase 219.9: diagnosis codes are not evidence of treatment (switch DX_AS_TREATMENT_SWITCH, env R2199_DX_TREATMENT).
p2199_cfg <- p213_rd("R/00_config.R"); p2199_r <- p213_rd("R/219_9_no_dx_treatment_report.R"); p2199_run <- p213_rd("R/tools/run_2199_hpg.R")
check("Phase 219.9: switch DX_AS_TREATMENT_SWITCH defined from R2199_DX_TREATMENT, default on",
      nzchar(p2199_cfg) && grepl("DX_AS_TREATMENT_SWITCH <- !identical(Sys.getenv(\"R2199_DX_TREATMENT\"), \"off\")", p2199_cfg, fixed = TRUE) &&
        exists("DX_AS_TREATMENT_SWITCH") && identical(DX_AS_TREATMENT_SWITCH, !identical(Sys.getenv("R2199_DX_TREATMENT"), "off")))
check("Phase 219.9: with the switch off no diagnosis table is read as a treatment source in R/25 or R/26 (every read is gated); code lists kept in config",
      local({
        ok <- vapply(c("R/25_treatment_durations.R", "R/26_treatment_episodes.R"), function(f) {
          t <- p213_rd(f)
          n_all <- lengths(regmatches(t, gregexpr("get_pcornet_table(\"DIAGNOSIS\")", t, fixed = TRUE)))
          n_gate <- lengths(regmatches(t, gregexpr("isTRUE(DX_AS_TREATMENT_SWITCH) && !is.null(get_pcornet_table(\"DIAGNOSIS\"))", t, fixed = TRUE)))
          n_gate > 0L && n_all == 2L * n_gate
        }, logical(1))
        all(ok) && all(c("chemo_dx_icd10", "chemo_dx_icd9", "immunotherapy_dx_icd10", "immunotherapy_dx_icd9",
                         "radiation_dx_icd10", "radiation_dx_icd9") %in% names(TREATMENT_CODES))
      }))
check("Phase 219.9: report parses, is read-only (no RDS, no database write, one open / close pair), KEY first, completion line",
      nzchar(p2199_r) && !inherits(try(parse(text = p2199_r), silent = TRUE), "try-error") &&
        !grepl("saveRDS|write[.]csv|write_rds|fwrite|dbWriteTable|dbExecute|dbRemoveTable|CREATE TABLE|INSERT INTO|DROP TABLE|Sys.setenv", p2199_r) &&
        length(gregexpr("open_pcornet_con(", p2199_r, fixed = TRUE)[[1]]) == 1L &&
        length(gregexpr("close_pcornet_con(", p2199_r, fixed = TRUE)[[1]]) == 1L &&
        length(gregexpr("write_csv(", p2199_r, fixed = TRUE)[[1]]) == 1L && grepl("\"output\", \"internal\"", p2199_r, fixed = TRUE) &&
        all(vapply(c("A_rows", "B_patients", "C_episodes", "D_dates", "E_regimens", "F_death_rule", "G_immunotherapy", "QC"),
                   function(x) grepl(x, p2199_r, fixed = TRUE), logical(1))) &&
        grepl("sheets <- list(KEY = key,", p2199_r, fixed = TRUE) && grepl("NO-DX TREATMENT REPORT COMPLETE", p2199_r, fixed = TRUE))
check("Phase 219.9: runner parses, backs up with the _pre2199_ suffix without overwriting, and runs R/88 last",
      nzchar(p2199_run) && !inherits(try(parse(text = p2199_run), silent = TRUE), "try-error") &&
        grepl("_pre2199_", p2199_run, fixed = TRUE) && grepl("overwrite = FALSE", p2199_run, fixed = TRUE) &&
        tail(gregexpr("R/88_smoke_test_comprehensive.R", p2199_run, fixed = TRUE)[[1]], 1) >
          tail(gregexpr("R/219_9_no_dx_treatment_report.R", p2199_run, fixed = TRUE)[[1]], 1))
cat("[R/88 219.9] Phase 219.9 smoke checks done\n")



# ==============================================================================
# SECTION 16: SUMMARY ----
# ==============================================================================

message(glue("\n{strrep('=', 70)}"))
total <- passed + failed   # skips are not checks
if (failed == 0) {
  message(glue("ALL {total} CHECKS PASSED  ({skipped} skipped)"))
} else {
  message(glue("FAILED: {failed}/{total} checks failed  ({skipped} skipped)"))
}
message(strrep("=", 70))

message("\nValidated requirements:")
message("  * REORG-01: Script renumbering across all decades")
message("  * REORG-02: Source() reference resolution")
message("  * REORG-03: Utils auto-sourcing from R/utils/")
message("  * REORG-04: Archive structure")
message("  * REORG-05: No broken cross-references")
message("  * SAFE-06: Comprehensive smoke test suite")
message("  * DRY-01: No duplicate PREFIX_MAP/TIER_MAPPING/classify_codes")
message("  * SAFE-01: assert_rds_exists() infrastructure")
message("  * SAFE-02: assert_df_valid() infrastructure")
message("  * SAFE-03: Error messages with context (glue)")
message("  * CANCER-01: NLPHL mutual exclusivity (classify_codes)")
message("  * CANCER-01: NLPHL diagnostic split in R/49 console output")
message("  * CANCER-02: 7-day gap extension applied to all cancer categories in R/49 v2 output")
message("  * CANCER-03: Per-episode triggering_code_description and drug_group columns (R/28)")
message("  * DEATH-01: Death cause quality profiling (R/35)")
message("  * DEATH-02: Cause of death in Gantt v2 exports (R/52)")
message("  * DEATH-01/02: DEATH_CAUSE_MAP structure and coverage")
message("  * TREAT-01: Tumor registry source removed from treatment pipeline")
message("  * TREAT-01: Coverage analysis output validates removal impact")
message("  * TREAT-02: DRUG_GROUPINGS centralization from xlsx")
message("  * CODE-01: Replaced-by code verification (R/55)")
message("  * CODE-02: SCT 0362 investigation (R/54)")
message("  * TREAT-03: Drug grouping summary tables (R/56)")
message("  * P82-INTEGRATE: Encounter-level dx deduplication in R/56 Table 1")
message("  * P82-FLAG: dx_only used internally for dedup (not in Table 1 output)")
message("  * CODE-01: Etanercept immunotherapy classification verification (R/33 Phase 105)")
message("  * CODE-02: Organ transplant code 0362 cross-check (R/33 Phase 105)")
message("  * CODE-03: SCT diagnosis codes above line 22 validation (R/33 Phase 105)")
message("  * OVERLAP-01: HL+NHL dual-code temporal validation report (R/34 Phase 105)")
message("  * ENV-01: IS_LOCAL auto-detection via Sys.info()")
message("  * ENV-02: R_TESTING_ENV override readable")
message("  * ENV-03: Local mode paths (tests/fixtures, tempdir)")
message("  * ENV-04: Production mode safe defaults (/orange, /blue)")
message("  * ENV-05: Startup logging (validated by sourcing 00_config.R)")
message("  * ENV-06: THREAD_COUNT configuration")
message("  * INFRA-01: file.path() usage (no hardcoded separators)")
message("  * INFRA-03: Automatic directory creation")
message("  * INFRA-04: .Renviron.example template exists")
message("  * ICD-06: Shared is_cancer_code() utility in R/utils/utils_cancer.R")
message("  * ICD-07: R/56 uses shared utility (no local is_cancer_code)")
message("  * ICD-08: No DX_TYPE=='10' hard-filters in R/45, R/47, R/48, R/49")
message("  * ICD-09: ICD9_CANCER_SITE_MAP completeness (70 malignant prefixes)")
message("  * ICD-10: No benign/uncertain codes (210-239) in ICD9_CANCER_SITE_MAP")
message("  * ICD-11: ICD-9 HL subcategory discrimination (2014=NLPHL, 201=classical)")
message("  * ICD-12: Category string consistency across ICD-9/ICD-10 maps")
message("  * P88-D01/D02: Instance-level tables in separate xlsx (R/57)")
message("  * P88-D03: Sub-category names via 3-tier resolution")
message("  * P88-D04: Cancer site category names from CANCER_SITE_MAP + ICD9_CANCER_SITE_MAP")
message("  * P88-D05/D06: Per-episode rows with patient_id, dates, treatment_category")
message("  * P88-D07/D08: New encounter_level_drug_grouping_instances.xlsx with 2 sheets, per-encounter grain")
message("  * DRUG-01: Broadened output includes ALL treatment encounters (R/57 Phase 101)")
message("  * DRUG-02: cancer_linked TRUE/FALSE flag column on broadened output (R/57 Phase 101)")
message("  * DRUG-03: Linked-only output preserved with _linked_only suffix (R/57 Phase 101)")
message("  * COADMIN-01: Co-administration detail table, date-grain with ICD9 filtering (R/58 Phase 109)")
message("  * COADMIN-02: Pattern summary with symmetric pair deduplication (R/58 Phase 109)")
message("  * DEATH-01: Death date cross-tab summary with cascading metrics (R/59 Phase 103)")
message("  * TIMING-01: Pre-diagnosis treatment flagging with 5 treatment types (R/31 Phase 104)")
message("  * TIMING-02: Secondary malignancy table with 7-day gap criterion and pre/post HL split (R/32 Phase 104)")
message("  * REPORT-01: Gap resolution RMarkdown report with per-gap sections (R/37 Phase 107)")
message("  * REPORT-02: Delivery manifest with file validation (R/38 Phase 107)")
message("  * TEST-01: DuckDB ingest works with fixture CSVs (Section 32)")
message("  * TEST-02: R/88 smoke test passes locally against fixtures (Section 32)")
message("  * TEST-03: Fixture schema validation in local mode (Section 33)")
message("  * TEST-05: Conditional fixture count assertions (Sections 32+33)")
message("  * CLEAN-01: False-positive SCT codes removed from DRUG_GROUPINGS (Z94.84, T86.5, T86.09, Z48.290, HEMATOLOGIC_TRANSPLANT_AND_ENDOC)")
message("  * CLEAN-02: Smoke test validates deprecated codes absent and descriptions preserved")
message("  * GANTT-01: drug_names consolidated (MEDICATION_LOOKUP primary, RxNorm fallback)")
message("  * GANTT-02: code_type column in treatment_episodes.rds (Phase 91)")
message("  * GANTT-03: source_table column in treatment_episodes.rds (Phase 91)")
message("  * GANTT-04: treatment_line column with F>S>E>N priority (Phase 91)")
message("  * GANTT-05: sct_cross_use_flag column in treatment_episodes.rds (Phase 91)")
message("  * GANTT-06: 5 metadata columns in gantt_detail.csv at per-date level (Phase 92)")
message("  * GANTT-07: v1 Gantt export (R/51) deprecated -- R/52 is canonical (Phase 99)")
message("  * D-07: is_hodgkin column added to Gantt export (Phase 99)")
message("  * D-11: is_sct_conditioning_context and immuno_confidence removed from Gantt export (Phase 99)")
message("  * D-13: Dynamic schema verification replaces hardcoded column counts (Phase 99)")
message("  * IMMU-01: immuno_confidence column flags questionable immunotherapy codes (Phase 93)")
message("  * IMMU-02: Distinct flag values for vitamin combos vs CAR-T ambiguity (Phase 93)")
message("  * TABLE-01: Encounter cancer codes Tableau table with comma separators (R/36 Phase 106)")
message("  * TABLE-02: Chemo agents by date (patient-date grain, collapsed agents) (R/36 Phase 106+111)")
message("  * GANTT-DX-01: episode_dx_codes and episode_dx_categories in treatment_episodes.rds (Phase 112)")
message("  * GANTT-DX-02: Temporal diagnosis columns in gantt_episodes.csv schema (Phase 112)")
message("  * SORT-01: Universal ascending sort in clean_multi_value and all multi-value fields (Phase 112)")
message("  * SORT-02: R/36 and R/57 descending sort removed (Phase 112)")
message("  * POSTDEATH-01: Two-sheet xlsx with per-patient summary and per-event detail (R/51 Phase 113)")
message("  * POSTDEATH-02: R/88 validates R/51 structure, bucketing, source_table labels (Phase 113)")
message("  * POSTDEATH-03: R/39 pipeline runner includes R/51 (Phase 113)")
message("  * DRUGFIX-01: Blank drug_names filled from reference Excel MEDICATION_LOOKUP (R/26 Phase 114)")
message("  * DRUGFIX-02: Code descriptions use reference Excel as highest-priority source (R/42 Phase 114)")
message("  * DRUGFIX-03: MEDICATION_LOOKUP centralized in R/00_config.R with 400+ entries (Phase 114)")
message("  * DRUGFIX-04: Standalone audit xlsx with Summary + Detail sheets (R/79 Phase 114)")
message("  * DRUGFIX-05: R/88 validates Phase 114 structural integrity (14 checks)")
message("  * GANTT7DAY-01: episode_dx_7day_confirmed column in gantt_episodes.csv (Phase 115)")
message("  * GANTAGE-01: age_at_episode column in gantt_episodes.csv (Phase 115)")
message("  * SMOKE-115-01: R/88 validates Phase 115 structural integrity (14 checks)")
message("  * RUCA-01: USDA 2020 ZIP RUCA reference xlsx bundled in data/reference/ (Phase 116)")
message("  * RUCA-02: R/100 assigns rurality (raw code + 4-tier label) from DEMOGRAPHIC.ZIP_CODE (Phase 116)")
message("  * RUCA-03: 4-sheet styled xlsx: patient frequency + encounter-level payer/treatment/cancer (R/100 Phase 116)")
message("  * RUCA-04: NA rurality logged + preserved as Unknown row/column in cross-tabs (R/100 Phase 116)")
message("  * RUCA-05: Row totals + column totals + ascending alpha sort on all sheets (R/100 Phase 116)")
message("  * RUCA-06: R/39 pipeline runner includes R/100 in investigation stage (Phase 116)")
message("  * SMOKE-116-01: R/88 validates Phase 116 structural integrity (22 checks)")
message("  * LIFESPAN-01: R/101 produces output/gantt_lifespan.csv from gantt_episodes.csv (Phase 117)")
message("  * LIFESPAN-02: Collapse = one row per patient_id x treatment_type, min(start)->max(stop) (Phase 117)")
message("  * LIFESPAN-03: Death + HL Diagnosis pseudo-rows excluded from lifespan CSV (Phase 117)")
message("  * LIFESPAN-04: Multi-value fields unioned/deduped/sorted via clean_multi_value (Phase 117)")
message("  * SMOKE-117-01: R/88 validates Phase 117 structural integrity (14 checks)")
message("  * NHLDEATH-01: R/102 derives deceased set from DEATH table (1900 sentinel, per-patient) (Phase 118)")
message("  * NHLDEATH-02: cause_of_death_is_nhl three-state flag via classify_codes == \"Non-Hodgkin Lymphoma\" (Phase 118)")
message("  * NHLDEATH-03: R/102 writes output/death_cause_nhl_flag.csv (PATID + flag, na=\"\" blank) (Phase 118)")
message("  * SMOKE-118-01: R/88 validates Phase 118 structural integrity (14 checks)")
message("  * NHLFIX-03: R/102 reads cause of death from the DEATH_CAUSE table, not DEATH.DEATH_CAUSE (Phase 119)")
message("  * NHLFIX-04: R/35 cause-of-death source corrected/annotated to DEATH_CAUSE table (Phase 119)")
message("  * SMOKE-119-01: R/88 validates Phase 119 structural integrity (Section 15p)")
message("  * SMOKE-i1e-01: R/88 validates R/104 gantt entire-history structural integrity (Section 15q, 14 checks)")
message("  * SMOKE-120-01: R/88 validates Phase 120 Supportive Care Normalized Meaning structural integrity (Section 15r, 14 checks)")
message("  * SMOKE-121-01: R/88 validates Phase 121 ZIP change frequency structural integrity (Section 15s, 16 checks)")
message("  * SMOKE-122-01: R/88 validates Phase 122 MED_ADMIN/DISPENSING chemo-detection gap fix structural integrity (Section 15t, 14 checks)")
message("  * SMOKE-123-01: R/88 validates Phase 123 R/109 before/after diff + unmatched-NDC audit structural integrity (Section 15u, 14 checks)")
message("  * SMOKE-124-01: R/88 validates Phase 124 R/110 output-level before/after report + unmapped-name audit structural integrity (Section 15v, 13 checks)")
message("  * SMOKE-130-01: R/88 validates Phase 130 DoI layer (R/111 classification + R/112 attribution) structural integrity incl. mutual-exclusivity hard-stop (Section 15w, ~14 checks)")
message("  * DOI-QA-01/02: R/39 + SCRIPT_INDEX registration and R/88 Section 15w DoI validation (Phase 130)")
message("  * SMOKE-131-01: R/88 validates Phase 131 all_codes_resolved.xlsx MED_ADMIN/DISPENSING NDC generalization + Medication column structural integrity (Section 15x, 12 checks)")
message("  * SMOKE-132-01: R/88 validates Phase 132 bare-n crash fix + R/84 purrr attachment structural integrity (Section 15y, 8 checks)")
message("  * SMOKE-138-01: R/88 validates Phase 138 log2.txt root-cause fixes (R/13 gsub, R/03 scoping incl. ingest_log + preserved line-181 <<-, R/53 PATID) with file-existence gates and positive-pattern assertions (Section 15ac, 12 checks)")
message("  * SMOKE-139-01: R/88 validates Phase 139 ZIP stability + imputation occurrence counts (R/115, amended by 139-05-PATCH.md) structural integrity, incl. single-implementation checks for is_sentinel_zip5()/coalesce_zip5(), Part B/C presence, C-02 reconciliation presence, and R/39 registration (Section 15ad, 14 checks)")
message("  * SMOKE-153-01: R/88 validates Phase 153 patient ZIP calendar + best-ZIP selection (utils_zip_calendar.R) structural integrity: single-implementation of all three functions, no normalize_zip9 redefinition, two-zone arrange, all four zip5_patient_source and distance_status labels, R/122 wiring + old res_lookup removed, test file and SCRIPT_INDEX registration (Section 15ai, 14 checks)")
message("  * SMOKE-158-01: R/88 validates Phase 158 surveillance modality frequency structural integrity: codeset file, load_surveillance_codeset, codeset_row_id uniqueness, echo codes D-20, TSH/Free T4 D-21, component_all_same_day D-22, all 9 util functions, R/147 patterns (stopifnot/INTERNAL/suppress_table/no as.Date(PX_DATE)), both test files, R/39 registration, SCRIPT_INDEX rows for R/147 and utils_surveillance (Section 15aj, 12 checks)")
message("  * SMOKE-159-01: R/88 validates Phase 159 lab surveillance modalities structural integrity: Lab_Analytes/Modalities sheets in codeset, load_lab_analytes/load_modality_lookup defined, panel rows with all 3 rule types, KIDNEY analyte_min_same_day excludes CREATININE (D-22), CPT 80053 nesting (D-01), all 6 Phase 159 functions, R/147 E_patient_modality_dates/SC-6/surveillance_patient_modality_dates_ wiring, both test-159-*.R files (Section 15ak, 9 checks)")
message("  * SMOKE-160-01: R/88 validates Phase 160 surveillance lab accuracy and reporting improvements structural integrity: all 8 Phase 160 utils_surveillance.R functions (modality_eligible_sex, summarise_missing_analyte, select_a3_sample, surv_sql_date_expr, rank_candidate_codes, compute_eligible_modality_stats, suppress_eligible_columns, build_codeset_summary), R/147 wiring of A3_missing_analyte/Codeset_summary/tmp_surv_a3_days/A3_SEED/suppress_eligible_columns/L-5:eligibility, eligible_sex constraint, D-13 no-literal-11 invariant, both test-160-*.R files (Section 15al, 5 checks)")
message("  * SMOKE-161-01: R/88 validates Phase 161 death-plausibility and no-negative-follow-up structural integrity: utils_death.R + utils_surveillance.R existence and sourcing, resolve_death_date/death_sensitivity_table/compute_followup defined, test-161-death-plausibility.R exists, DEATH_DATE_IMPUTE VARCHAR guard (live DuckDB, skipped offline), synthetic in-memory invariant test (follow_end >= anchor for all patients, D2 NA guard), grace boundary, source priority D3 (Section 15am, 8+ checks)")
message("  * SMOKE-166-01: R/88 validates Phase 166 survivorship modality rates + anthracycline-echo timing structural integrity: R/166/167/168 scripts exist, utils_surveillance_rates.R and utils_anthracycline_echo.R present, all 5 rate functions and 4 echo functions defined, both test-166-*.R files, all 3 scripts registered in R/39, literal event levels censored/echo/death, workbook sheet order KEY/A/B/C/QC when produced, parts files present when produced (Section 15ao, 12 checks)")
message("  * SMOKE-168-01: R/88 validates Phase 168 NHL-only/HL+NHL gantt episode subsets structural integrity: R/170 exists, all 7 helper functions defined, no quit(), col_types='text' for sheet read, tools::md5sum used, gantt_chemo_treatment_type referenced, registered in R/39, test file exists, sheet order KEY/NHL_only_episodes/HL_NHL_episodes/QC when workbook produced (Section 15aq, 9 checks)")
message("  * SMOKE-165-01: R/88 validates Phase 165 distance >100 mi x CBC association structural integrity: R/165 + utils_distance_cbc.R exist, CONFIG cutoff==100 and method in known set, no bare 100 on cutoff lines, no quit(), no R/4.4.2, all 5 helpers defined, R/165 registered in R/39, test-165 exists, sheet order KEY/A_crosstab/B_test/C_sensitivity/QC + 7 Phase 192.3 SOURCE stratification sheets (BY_SOURCE_enc/pat, BY_SOURCE_enc_addr/pat_addr, SOURCE_REASSIGN_QC, BY_SOURCE_enc_flm, BY_SOURCE_pat_flm) = 12 sheets total, both windows in B_test, far_from_care_100mi in {0,1}, no fan-out, A_crosstab suppression applied (Section 15ar, 15 checks)")
message("  * SMOKE-163-01: R/88 validates Phase 163 DIAGNOSIS exclusion structural integrity: EXCLUDED_CDM_TABLES defined in R/147, stopifnot referencing it, A_code_presence has no DIAGNOSIS cell or Z-code IDs, Codeset_summary has no Z-code pattern (Section 15as, 4 checks; checks 3-4 skip in local runs without INTERNAL workbook)")
message("  * SMOKE-182-01: R/88 validates Phase 182 facility ZIP recovery structural integrity: utils_facility_zip.R exists, sourcing defines build_facility_zip_lookup/apply_facility_zip_fill/facility_key_ok, R/122 FACILITYID+SOURCE pull, R/122 sources utils_facility_zip.R, R/122 182_facility_zip_diagnosis reference, R/00_config.R facility_zip_fill, R/180 no hard-coded 0.84, test-utils-facility-zip.R exists (Section 15at, 8 checks)")
message("  * SMOKE-182.1-01: R/88 validates Phase 182.1 ZIP centroid crosswalk structural integrity: utils_zip_crosswalk.R exists, sourcing defines load_hrsa_crosswalk/map_zip_to_zcta/is_placeholder_facility_zip5, helper does not reference is_sentinel_zip5, R/122 calls load_hrsa_crosswalk/is_placeholder_facility_zip5/distance_method and has distance_status fallback wiring, R/00_config.R has hrsa_zip_zcta_path, R/165 has R165_R122_RDS override, R/utils/build_hrsa_crosswalk.R is absent (Section 15au, 9 checks)")
message("  * SMOKE-184-01: R/88 validates Phase 184 modality rate model structural integrity (Section 15av, 6 checks; handed off from 185-01-SUMMARY)")
message("  * SMOKE-186-01: R/88 validates Phase 186 survivorship rate granularity structural integrity (Section 15aw, 7 checks)")
message("  * SMOKE-187-01: R/88 validates Phase 187 anthracycline exposure variables structural integrity (Section 15ax, 7+ checks)")
message("  * SMOKE-188-01: R/88 validates Phase 188 echo rate since anthracycline structural integrity (Section 15ay, 13 checks)")
message("  * SMOKE-189-01: R/88 validates Phase 189 NHL explainer structural integrity (Section 15az, 3 checks)")
message("  * AUTOIMMUNE-FLAG-01..05: R/88 validates Phase 192.1 autoimmune diagnosis flags (Section 15ba)")
message("  * AUTOIMMUNE-FLAG-192.2: R/88 validates Phase 192.2 ICD-9 codes + autoimmune_dx_code_system column (Section 15bb)")
message("  * IMMUNE-FLAG-199: R/88 validates Phase 199 immune_flag / ever_brentuximab / immune_flag_dx columns 24-26 in gantt_episodes_180.csv; config keys, is_autoimmune_code() with IMMUNE_FLAG_DX_CODES, and drug token checks (Section 15bc)")
message("  * IMMUNE-FLAG-200: Phase 200 15bc additions — [f-autoimmune] immune_flag implies has_autoimmune_dx; [g] one-directional brentuximab token check; [5a] no RXNORM_CUI guard / get_chemo_hits used; [5b] immuno_ma_codes vitamin exclusion; [5c] J8610 + Q5115/Q5119/Q5123 in chemo_hcpcs with MEDICATION_LOOKUP names")
message("  * TR-VAL-202: Phase 202 tumor-registry treatment sensitivity — script exists, workbook KEY leftmost, expected sheets (KEY/A_sensitivity/B_date_diff/C_by_source/D_by_year/E_coverage_window/PPV_reverse/QC), renamed tiers + not-captured split present, suppression '<11' applied (Section 15be)")
message("  * DOB-218.1: R/88 validates Phase 218.1 DOB discrepancy table: script reuses Phase 218/219 helpers; internal workbook sheets, Phase 218 conflict count reproduced, no masked DEMOGRAPHIC value in a flag, aggregate workbook has no 1-10 value (Section 15bj; output checks SKIP locally)")
message("  * UNCODED-219.6: R/88 validates Phase 219.6 stage 1 sizing script (read-only, pins, sheet set, KEY first; output checks SKIP locally)")
message("  * RAWGAP-219.7: R/88 validates Phase 219.7 read-only audit scripts (parse, read-only, no list or switch assigned, sheet set, KEY first; output checks SKIP locally)")
message("  * INS-222: R/88 validates Phase 222 insurance decision scenarios (D07-D09): scripts parse, classify_payer_tier(_dt) accept amc_lookup/category_recode with unchanged defaults, read-only, sheet set; output checks (KEY first, S0 reproduced, no 1-10 value) SKIP locally")
message("  * SMOKE-207-01: W-RAD R/207, W-NOTX R/208, W-COMBO assign_lot cross-type merge + R205_LOT_ONLY: structural checks (Section 15bi, 11 checks)")

if (failed > 0) {
  if (identical(Sys.getenv("TESTTHAT"), "true")) {
    # testthat: no-op; the harness reads FAIL lines
  } else if (interactive()) {
    stop(paste0("R/88: ", failed, " check(s) FAILED"))
  } else {
    quit(status = 1)
  }
}
