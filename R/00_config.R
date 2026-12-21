# ==============================================================================
# 00_config.R -- Project-wide configuration: data paths, ICD code lists, payer mapping rules, treatment codes, analysis parameters
# ==============================================================================
# [161-07 audit] Exempt: does not use DEATH_DATE for an endpoint. Configuration and path definitions only.
#
# Purpose:
#   Defines all project-wide configuration objects for the PCORnet Payer Variable
#   Investigation pipeline. Auto-sources all 8 utility modules from R/utils/ at
#   the end to provide shared functions (date parsing, attrition logging, DuckDB
#   access, ICD normalization, payer helpers, PPTX styling, snapshots, treatment
#   helpers) to every downstream script that sources this file.
#
# Inputs:
#   - None (configuration only)
#
# Outputs:
#   - None (defines configuration objects in memory)
#     - CONFIG: List with data_dir, cache paths, DuckDB paths, performance tuning
#     - PCORNET_TABLES: Vector of 16 table names to load
#     - PCORNET_PATHS: Named vector of full CSV file paths
#     - ICD_CODES: List of HL diagnosis codes (77 ICD-10 + 73 ICD-9 = 150 total)
#     - PAYER_MAPPING: AMC 8-category lookup table (direct code-to-category mapping)
#     - TREATMENT_CODES: Lists of CPT/HCPCS/NDC codes for 4 treatment types
#     - ANALYSIS_PARAMS: Thresholds for cohort filtering and HL diagnosis matching
#
# Dependencies:
#   - None (root configuration)
#   - Auto-sources R/utils/*.R at end: 8 utility modules loaded via list.files()
#
# Requirements: N/A (foundational configuration script)
#
# ==============================================================================

# ==============================================================================
# SECTION 0: ENVIRONMENT DETECTION ----
# ==============================================================================
# Auto-detect local testing (Windows) vs production HiPerGator (Linux).
# Override: Set R_TESTING_ENV=local in project-root .Renviron to force local mode.
# WHY env var first: Enables Linux VM testing without OS misdetection.
# WHY Windows default: Only Windows machines in the project are local dev boxes.
# Production safety: IS_LOCAL defaults to FALSE on Linux when env var is unset.

IS_LOCAL <- if (Sys.getenv("R_TESTING_ENV") != "") {
  # Explicit override from .Renviron or shell environment
  Sys.getenv("R_TESTING_ENV") == "local"
} else {
  # Auto-detect: Windows = local testing, Linux = HiPerGator production
  Sys.info()["sysname"] == "Windows"
}

# Log environment mode at startup (visible in RStudio console and SLURM logs)
if (IS_LOCAL) {
  message("================================================================================")
  message("LOCAL TESTING MODE")
  message("  OS: ", Sys.info()["sysname"])
  message("  Override: ", if (Sys.getenv("R_TESTING_ENV") != "") "R_TESTING_ENV=local" else "(auto-detected)")
  message("  Data: tests/fixtures/")
  message("  DuckDB: tempdir()/insurance_investigation_duckdb/pcornet_test.duckdb")
  message("  Threads: 1")
  message("================================================================================")
} else {
  message("================================================================================")
  message("PRODUCTION MODE (HiPerGator)")
  message("  OS: ", Sys.info()["sysname"])
  message("  Data: /orange/erin.mobley-hl.bcu/Mailhot_V1_20250915")
  message("  DuckDB: /blue/erin.mobley-hl.bcu/clean/duckdb/pcornet.duckdb")
  message("  Threads: ", Sys.getenv("SLURM_CPUS_PER_TASK", unset = "16"), " (SLURM allocation)")
  message("================================================================================")
}

# Thread count: 1 core locally (avoid contention), SLURM allocation on HPC
THREAD_COUNT <- if (IS_LOCAL) {
  1L
} else {
  # Read SLURM allocation, fallback to 16 (Open OnDemand RStudio default)
  as.integer(Sys.getenv("SLURM_CPUS_PER_TASK", unset = "16"))
}

# ==============================================================================
# SECTION 1: DATA PATHS ----
# ==============================================================================

# Extract date for current PCORnet CDM data pull (Mailhot_V1_20250915)
# Update this when a new extract arrives. Used for ingest log filenames.
EXTRACT_DATE <- "2025-09-15"

# Reference directory: anchored to the project root via here::here() so every
# CONFIG path that points to data/reference/ is consistent regardless of the
# caller's working directory. Same guard pattern used in utils_address.R lines
# 565-571 for the centroid crosswalk path.
.reference_dir <- if (requireNamespace("here", quietly = TRUE)) {
  here::here("data", "reference")
} else {
  file.path("data", "reference")
}

# Phase 217 (TR-06): single reference file for the TR HL / NHL histology category lists.
# Anchored to the project root (not data/, which is never committed).
.tr_histology_ref_path <- if (requireNamespace("here", quietly = TRUE)) {
  here::here("reference", "tr_histology_categories.csv")
} else {
  file.path("reference", "tr_histology_categories.csv")
}
.tr_hist_codes <- function(category, column) {
  if (!file.exists(.tr_histology_ref_path))
    stop("Missing reference file (HL/NHL histology lists): ", .tr_histology_ref_path)
  ref <- utils::read.csv(.tr_histology_ref_path, colClasses = "character", stringsAsFactors = FALSE)
  if (!all(c("hist4", column) %in% names(ref)))
    stop("tr_histology_categories.csv lacks column(s) hist4 / ", column)
  as.character(ref$hist4[ref[[column]] == category])
}

# Phase 223 (D10): population-weighted ZIP5 ADI reference files built August 2026 outside this repo
# (zip5_weighted_adi_all_methods.csv, zip5_weighted_adi.csv, ...). External reference files: NOT copied into the repo.
# Override with env R223_WEIGHTED_DIR.
ADI_ZIP5_WEIGHTED_DIR <- "/blue/erin.mobley-hl.bcu/ADI/out"

# Phase 219.4 (D10 = A, GG 2026-12-11): the Analytic Manual (ADI domain) asks for the population-weighted average ADI when only a
# 5-digit ZIP is known. Tier 4 (zip5_representative) of .classify_zip9_source reads it through adi_zip5_fallback_lookup()
# (R/utils/utils_adi_weighted.R); R/116 applies it. Reference file built by R/118_1_build_zip5_adi_weighted.R.
#   ADI_ZIP5_FALLBACK_METHOD (env R2194_ADI_METHOD): "pop_whole_wmean" (default; each block group's rank x its total population),
#     "pop_apport_wmean", "addresses_wmean", or "median" (Phase 148 behaviour: unweighted ZIP5 median, reproduces delivered values).
#   ADI_ZIP5_LOW_COVERAGE_RULE (env R2194_ADI_LOWCOV): "median" (default; weighted value missing or low coverage -> keep the
#     unweighted median and mark the row) or "na".
#   ADI_ZIP5_LOW_COVERAGE_FLOOR: usable weight / total weight below this = low coverage.
ADI_ZIP5_FALLBACK_METHOD     <- tolower(Sys.getenv("R2194_ADI_METHOD", "pop_whole_wmean"))
ADI_ZIP5_LOW_COVERAGE_RULE   <- tolower(Sys.getenv("R2194_ADI_LOWCOV", "median"))
ADI_ZIP5_LOW_COVERAGE_FLOOR  <- 0.80
ADI_ZIP5_WEIGHTED_REF_PATH   <- here::here("data", "reference", "zip5_adi_weighted.csv")
stopifnot("ADI_ZIP5_FALLBACK_METHOD must be pop_whole_wmean, pop_apport_wmean, addresses_wmean or median (env R2194_ADI_METHOD)" =
            ADI_ZIP5_FALLBACK_METHOD %in% c("pop_whole_wmean", "pop_apport_wmean", "addresses_wmean", "median"),
          "ADI_ZIP5_LOW_COVERAGE_RULE must be median or na (env R2194_ADI_LOWCOV)" =
            ADI_ZIP5_LOW_COVERAGE_RULE %in% c("median", "na"))

CONFIG <- list(
  # Data directory: tests/fixtures/ locally, /orange/ production path on HPC
  data_dir = if (IS_LOCAL) {
    file.path("tests", "fixtures")
  } else {
    "/orange/erin.mobley-hl.bcu/Mailhot_V1_20250915"
  },

  # Project directory
  project_dir = if (IS_LOCAL) {
    getwd()  # Local testing uses current working directory
  } else {
    "/blue/erin.mobley-hl.bcu/R"
  },

  # Output directory (same for both — local relative path)
  output_dir = "output",

  # Performance tuning (vroom multi-threaded CSV loading)
  performance = list(
    num_threads = THREAD_COUNT
  ),

  # ---------------------------------------------------------------------------
  # RDS Cache Settings (Phase 15)
  # ---------------------------------------------------------------------------
  # Persistent RDS cache for loaded PCORnet tables. After first CSV parse,
  # tables are serialized to .rds files. Subsequent runs load from cache
  # if the .rds file is newer than the source CSV (file.mtime() comparison).
  #
  # Local mode: Uses tempdir() for ephemeral cache (cleaned on R session exit).
  # Production: Uses /blue/ persistent storage (gitignored, 100MB-2GB per file).
  cache = list(
    cache_dir = if (IS_LOCAL) {
      file.path(tempdir(), "insurance_investigation_cache")
    } else {
      "/blue/erin.mobley-hl.bcu/clean/rds"
    },

    force_reload = FALSE, # Set to TRUE to bypass cache and re-parse all CSVs

    # Phase 15: Raw PCORnet table cache
    raw_dir = if (IS_LOCAL) {
      file.path(tempdir(), "insurance_investigation_cache", "raw")
    } else {
      "/blue/erin.mobley-hl.bcu/clean/rds/raw"
    },

    # Phase 16: Cohort filter step snapshots
    cohort_dir = if (IS_LOCAL) {
      file.path(tempdir(), "insurance_investigation_cache", "cohort")
    } else {
      "/blue/erin.mobley-hl.bcu/clean/rds/cohort"
    },

    # Phase 16: Figure/table backing data snapshots
    outputs_dir = if (IS_LOCAL) {
      file.path(tempdir(), "insurance_investigation_cache", "outputs")
    } else {
      "/blue/erin.mobley-hl.bcu/clean/rds/outputs"
    },

    # Phase 29: DuckDB file storage
    # Local: separate test database in tempdir() to avoid file locking conflicts
    # Production: /blue/ persistent storage (gitignored)
    duckdb_dir = if (IS_LOCAL) {
      file.path(tempdir(), "insurance_investigation_duckdb")
    } else {
      "/blue/erin.mobley-hl.bcu/clean/duckdb"
    },

    duckdb_path = if (IS_LOCAL) {
      file.path(tempdir(), "insurance_investigation_duckdb", "pcornet_test.duckdb")
    } else {
      "/blue/erin.mobley-hl.bcu/clean/duckdb/pcornet.duckdb"
    }
  ),

  # ---------------------------------------------------------------------------
  # Phase 152: Geospatial reference file paths
  # ---------------------------------------------------------------------------
  # Census ZCTA Gazetteer centroids (ZIP5 -> lat/lon). Tab-delimited download
  # from https://www.census.gov/geographies/reference-files/2020/geo/gazetter-file.html
  # Staged as data/reference/zcta_gazetteer_centroids.csv on HiPerGator.
  zcta_gazetteer_path   = file.path(.reference_dir, "zcta_gazetteer_centroids.csv"),

  # HRSA UDS Mapper ZIP->ZCTA crosswalk; built once by R/tools/build_hrsa_crosswalk.R
  # (uses zippeR::zi_load_crosswalk, vintage 2022 -- latest year available in
  # zippeR at build time). Read by load_hrsa_crosswalk().
  hrsa_zip_zcta_path    = file.path(.reference_dir, "hrsa_zip_zcta_2022.csv"),

  # ZIP9 block-group centroid crosswalk (built by R/122a on HiPerGator from
  # Neighborhood Atlas ZIP+4 files + TIGER block-group internal points).
  # Staged as data/reference/zip9_bg_centroid_crosswalk.csv on HiPerGator.
  zip9_bg_centroid_path = file.path(.reference_dir, "zip9_bg_centroid_crosswalk.csv"),

  # Phase 215: histology description references (see data/reference/README.md).
  # ICD-O-3 term list (NAACCR V27 Histology3; columns Value, strHistologyBehaviour,
  # Preferred, label) and ICD-O-2 -> ICD-O-3 conversion table (CONV2TO3).
  icdo3_histology_terms_path = file.path(.reference_dir, "Histology3_v27_20260821.xlsx"),
  icdo2_to_icdo3_path        = file.path(.reference_dir, "icdo2_to_icdo3_conversion.csv"),

  # Directory holding the 51 per-state Neighborhood Atlas ZIP+4 CSV files.
  # UNCONFIRMED PATH — must be verified on HiPerGator before running R/122a:
  #   ls /blue/erin.mobley.precision/
  # CONFIRM column names via: head -2 "$ATLAS_ZIP4_DIR"/<smallest_state_file>.csv
  # Then update R/122a's ZIP4_COL and FIPS_COL string values.
  atlas_zip4_dir = if (IS_LOCAL) {
    NULL  # Not available locally; R/122a probes and stops with a message if NULL/missing
  } else {
    "/blue/erin.mobley.precision/ADI_zip4_files"
    # ^^^ UNCONFIRMED placeholder — update after running ls on HiPerGator
  },

  # Neighborhood Atlas ZIP9 ADI parquet — input for R/122a crosswalk builder.
  # Built Aug 2026; 68.6M rows; columns include zip9, bg_geoid, state.
  # Path matches the %||% fallback in R/122a (line 27).
  adi_zip9_parquet = if (IS_LOCAL) {
    NULL  # Not available locally; R/122a probes and stops with a message if NULL/missing
  } else {
    "/blue/erin.mobley-hl.bcu/ADI/out/adi_2024_zip9_all_dedup.parquet"
  },

  # TIGER/Line 2020 block-group zip directory — input for R/122a crosswalk builder.
  # Contains tl_2020_<FIPS2>_bg.zip files (one per state + DC + PR).
  # Path matches the %||% fallback in R/122a (line 28).
  # Run slurm/122a_fetch_tiger_bg.sh on a HiPerGator login node to populate.
  tiger_bg_dir = if (IS_LOCAL) {
    NULL  # Not available locally; R/122a probes and stops with a message if NULL/missing
  } else {
    "/blue/erin.mobley-hl.bcu/ADI/tiger_bg"
  }
)

# ==============================================================================
# Phase 165: Distance >100 mi indicator and CBC association
# Single source of truth for the far-from-care cutoff and method selection.
# R/163 (prototype) and R/165 (production) read these; no other script may
# hardcode the numeric value 100 as a cutoff.
# ==============================================================================

# Cutoff for far_from_care_100mi. Single source of truth for R/163 and R/165.
CONFIG$far_from_care_cutoff_mi <- 100

# Phase 192.3: SOURCE codes triggering claims reassignment in assign_analytic_source().
# Values confirmed by step-0 probe (192.3-01-SUMMARY.md, D-192.3-05).
# FLM = Florida Medicaid administrative claims feed — only claims/payer-based partner in this extract.
CONFIG$claims_source_codes   <- c("FLM")
# no Medicare SOURCE code exists in this extract; retained for documentation
CONFIG$medicare_source_codes <- character(0)

# Method selected by the team (D-165-01). NA until decided; R/165 refuses to
# run while NA. Set to one of: "gee", "rao_scott", "patient_fisher".
CONFIG$distance_assoc_method   <- "rao_scott"  # D-165-01: 2026-10-08

# P5.1 baseline-reset flag for R/165 regression check.
# Default FALSE: compare against PRIOR_WB_PATH cell-by-cell.
# Set TRUE only when intentionally accepting a new baseline (e.g., after a confirmed
# breaking change). When TRUE: regression check is skipped; a KEY row records the reason.
CONFIG$r165_accept_new_baseline <- FALSE

# D-195-01: exclude telehealth (ENC_TYPE == "TH") from primary and sensitivity analyses.
# TH encounters carry provider ZIP, not patient travel burden; default TRUE.
# Set FALSE only to reproduce the 20261110 baseline (SENS_with_TH comparison row).
CONFIG$exclude_telehealth <- TRUE

# GEE working correlation structure. "exchangeable" is the default; R/163 falls
# back to "independence" if exchangeable is infeasible at this cluster size and
# logs why. The chosen value is reported in 165-METHODS.md.
CONFIG$distance_gee_corstr     <- "exchangeable"

# ==============================================================================
# Phase 168: NHL-Only and HL+NHL Gantt Episode Subsets
# Paths to the chemo-combos workbook and the pinned 2026-08-14 gantt snapshot.
# Both exist only on HiPerGator; IS_LOCAL paths are NULL so the probe gate
# in R/170 skips the body cleanly.
# UNCONFIRMED — verify exact paths on HiPerGator before running.
# ==============================================================================

CONFIG$chemo_combos_path        <- if (IS_LOCAL) NULL else "/blue/erin.mobley-hl.bcu/chemo_combos_6mo_amc090826-smc.xlsx"
CONFIG$chemo_combos_tab         <- "Chemo and Cancer Dx"

# Phase 217: staged tumor-registry review files (HiPerGator only; pinned per script via R217_* env vars)
CONFIG$tr_histology_categories_path <- .tr_histology_ref_path
CONFIG$tr_review_dir <- if (IS_LOCAL) NULL else "/blue/erin.mobley-hl.bcu/tumor_registry_review"
CONFIG$gantt_180_snapshot_path  <- if (IS_LOCAL) NULL else "/blue/erin.mobley-hl.bcu/insurance_investigation/output/gantt_episodes_180_20260814_PINNED.csv"
# WHY: R/142 writes gantt_episodes_180.csv; pointing snapshot at that file would let R/142 re-runs
# silently overwrite the pinned August 2026 snapshot that R/170 needs for its drug-name cross-check.
# Permanently re-pointed to the _PINNED copy during Phase 172 (2026-10-12).
CONFIG$gantt_180_snapshot_bytes <- 6549041L  # size of the 2026-08-14 Drive copy
CONFIG$gantt_180_snapshot_md5   <- "69dc62e86be8e0647f6a4623dda901b6"  # pinned 2026-08-14 Drive copy (confirmed 2026-10-08 HiPerGator run)
CONFIG$gantt_chemo_treatment_type <- "Chemotherapy"  # literal assigned by R/20 (treatment_type = "Chemotherapy")

# ==============================================================================
# Phase 182: Facility ZIP fill toggle
# When TRUE (default), R/122 fills NA zip5_facility via build_facility_zip_lookup()
# and apply_facility_zip_fill() using the Tier 1 rule (one distinct ZIP, >= 3 enc).
# Set FALSE to reproduce pre-182 R/122 output (no fill applied).
# ==============================================================================
CONFIG$facility_zip_fill <- TRUE  # Phase 182: FALSE reproduces pre-182 R/122 output (no fill)

# ==============================================================================
# SECTION 1b: AUTOMATIC DIRECTORY CREATION ----
# ==============================================================================
# Create output and cache directories at startup if they don't exist.
# WHY automatic: Avoids "cannot open file" errors on first run, especially
# in local mode where tempdir() paths don't pre-exist as subdirectories.
# WHY showWarnings = FALSE: Suppresses "directory already exists" noise.

required_dirs <- c(
  CONFIG$output_dir,
  file.path(CONFIG$output_dir, "figures"),
  file.path(CONFIG$output_dir, "tables"),
  file.path(CONFIG$output_dir, "cohort"),
  file.path(CONFIG$output_dir, "diagnostics"),
  file.path(CONFIG$output_dir, "logs"),
  CONFIG$cache$cache_dir,
  CONFIG$cache$raw_dir,
  CONFIG$cache$cohort_dir,
  CONFIG$cache$outputs_dir,
  CONFIG$cache$duckdb_dir
)

for (dir_path in required_dirs) {
  if (!dir.exists(dir_path)) {
    dir.create(dir_path, recursive = TRUE, showWarnings = FALSE)
  }
}

# ==============================================================================
# SECTION 2: BACKEND SELECTION ----
# ==============================================================================
# Phase 30 introduced DuckDB mode; default flipped to DuckDB in Phase 32
# Toggle between RDS in-memory tibbles and DuckDB lazy SQL queries.
# FALSE = RDS mode: tables loaded via pcornet$TABLE_NAME list
# TRUE  = DuckDB mode (default): tables accessed via get_pcornet_table() returning tbl_dbi
#
# When TRUE, open_pcornet_con() is called automatically in 01_load_pcornet.R.
# All downstream scripts use get_pcornet_table() for backend-transparent access.
#
# DEPRECATION NOTICE (Phase 32, 2026-04-23):
#   RDS mode (USE_DUCKDB = FALSE) is retained for backward compatibility and
#   bisecting against historical behavior. It will be removed in a future milestone.
#   New scripts should use DuckDB mode exclusively.
#   See docs/DUCKDB_MIGRATION_GUIDE.md for the migration pattern.
USE_DUCKDB <- TRUE

# ==============================================================================
# SECTION 3: PCORNET CDM TABLE PATHS ----
# ==============================================================================

# Primary load set: 16 tables
# - 7 standard CDM tables: ENROLLMENT, DIAGNOSIS, CONDITION, PROCEDURES,
#   PRESCRIBING, ENCOUNTER, DEMOGRAPHIC
# - 3 TUMOR_REGISTRY tables: contain HL-specific diagnosis dates (DATE_OF_DIAGNOSIS)
#   and treatment dates (DT_CHEMO, DT_RAD, etc.)
# - 2 medication tables (Phase 9): DISPENSING, MED_ADMIN for expanded treatment detection
# - DEATH (Phase 57): death dates; DEATH_CAUSE (Phase 119): cause-of-death codes
#
# File naming pattern: TABLE_Mailhot_V1.csv
# Example: ENROLLMENT_Mailhot_V1.csv

PCORNET_TABLES <- c(
  "ENROLLMENT",
  "DIAGNOSIS",
  "CONDITION", # PCORnet CDM: diagnosed/self-reported health conditions
  "PROCEDURES",
  "PRESCRIBING",
  "ENCOUNTER",
  "DEMOGRAPHIC",
  "TUMOR_REGISTRY1",
  "TUMOR_REGISTRY2",
  "TUMOR_REGISTRY3",
  "DISPENSING", # Phase 9: expanded treatment detection
  "MED_ADMIN", # Phase 9: expanded treatment detection
  "LAB_RESULT_CM", # Phase 10: surveillance lab values (LOINC-based matching)
  "PROVIDER", # Phase 10: oncology provider specialty matching
  "DEATH", # Phase 57: death dates for Gantt chart endpoint
  "DEATH_CAUSE" # Phase 119: PCORnet CDM cause-of-death codes (separate table; join to DEATH by ID)
)

# Build full paths as named character vector
# Usage: PCORNET_PATHS$ENROLLMENT, PCORNET_PATHS$DIAGNOSIS, etc.
PCORNET_PATHS <- setNames(
  file.path(CONFIG$data_dir, paste0(PCORNET_TABLES, "_Mailhot_V1.csv")),
  PCORNET_TABLES
)

# Filename overrides: actual CSV names that don't match the {TABLE}_Mailhot_V1.csv pattern
PCORNET_PATHS[["LAB_RESULT_CM"]] <- file.path(CONFIG$data_dir, "LAB_RESULT_Mailhot_V1.csv")
PCORNET_PATHS[["PROVIDER"]] <- file.path(CONFIG$data_dir, "PROVIDER_Mailhot_V1.csv")

# Phase 119 runtime unknown: DEATH_CAUSE expected at DEATH_CAUSE_Mailhot_V1.csv (default pattern).
# If R/103 diagnostic reports a different filename, add an override here like the LAB_RESULT_CM line above.

# NOTE: Patient ID column is "ID" (not "PATID") across all tables
# NOTE: SOURCE column = partner/site identifier (AMS, UMI, FLM, VRT)

# ==============================================================================
# SECTION 4: ICD CODE LISTS ----
# ==============================================================================
# 150 Hodgkin Lymphoma diagnosis codes: 77 ICD-10-CM + 73 ICD-9-CM
#
# WHY these specific codes:
# - C81.xx (ICD-10): Official Hodgkin lymphoma code range per ICD-10-CM 2025
# - 201.xx (ICD-9): Legacy HL codes from pre-2015 diagnoses in the cohort
# - C81.xA remission codes added in Phase 18 after 15 patients were missed
# - Bare "201" parent code added in Phase 18 for 1 LNK patient with unspecified coding
# - 4-digit 201.x parent codes added for 3 patients from FLM/TMA sites using short codes

ICD_CODES <- list(
  # ICD-10-CM: C81.xx (77 codes total)
  # 7 subtypes × 10 anatomic sites (0-9) + lymphocyte-rich (C81.4x, 10 codes)
  # No C81.5x or C81.6x in ICD-10-CM
  #
  # Anatomic site codes: 0=unspecified, 1=head/face/neck, 2=intrathoracic,
  # 3=intra-abdominal, 4=axilla/upper limb, 5=inguinal/lower limb,
  # 6=intrapelvic, 7=spleen, 8=other sites, 9=extranodal/solid organ
  hl_icd10 = c(
    # C81.0x: Nodular lymphocyte predominant Hodgkin lymphoma
    "C81.00", "C81.01", "C81.02", "C81.03", "C81.04", "C81.05", "C81.06", "C81.07", "C81.08", "C81.09",

    # C81.1x: Nodular sclerosis classical Hodgkin lymphoma
    "C81.10", "C81.11", "C81.12", "C81.13", "C81.14", "C81.15", "C81.16", "C81.17", "C81.18", "C81.19",

    # C81.2x: Mixed cellularity classical Hodgkin lymphoma
    "C81.20", "C81.21", "C81.22", "C81.23", "C81.24", "C81.25", "C81.26", "C81.27", "C81.28", "C81.29",

    # C81.3x: Lymphocyte depleted classical Hodgkin lymphoma
    "C81.30", "C81.31", "C81.32", "C81.33", "C81.34", "C81.35", "C81.36", "C81.37", "C81.38", "C81.39",

    # C81.4x: Lymphocyte-rich classical Hodgkin lymphoma
    "C81.40", "C81.41", "C81.42", "C81.43", "C81.44", "C81.45", "C81.46", "C81.47", "C81.48", "C81.49",

    # C81.7x: Other classical Hodgkin lymphoma
    "C81.70", "C81.71", "C81.72", "C81.73", "C81.74", "C81.75", "C81.76", "C81.77", "C81.78", "C81.79",

    # C81.9x: Hodgkin lymphoma, unspecified
    "C81.90", "C81.91", "C81.92", "C81.93", "C81.94", "C81.95", "C81.96", "C81.97", "C81.98", "C81.99",

    # C81.xA: Hodgkin lymphoma, in remission (FY2025 ICD-10-CM, effective Oct 2024)
    # Found in OneFlorida+ data — 15 "Neither" patients had C81.9A missed by original list
    "C81.0A", "C81.1A", "C81.2A", "C81.3A", "C81.4A", "C81.7A", "C81.9A"
  ),

  # ICD-9-CM: 201.xx (72 site-specific + 8 parent codes + 1 bare parent = 81 total)
  # 8 subtypes × 9 anatomic sites (0-8) + parent codes without site digit
  # No 201.3x in ICD-9-CM (gap in Hodgkin coding)
  #
  # Anatomic site codes: 0=unspecified, 1=head/neck, 2=intrathoracic,
  # 3=intra-abdominal, 4=axilla/upper limb, 5=inguinal/lower limb,
  # 6=intrapelvic, 7=spleen, 8=multiple sites
  hl_icd9 = c(
    # Phase 18: Added "201" (unspecified parent, no subtype digit) found in gap analysis
    # for 1 Neither patient at site LNK. Bare 3-digit code did not match 4-5 digit variants.
    "201",

    # 201.x: Parent codes without anatomic site digit
    # Some sites (FLM, TMA) code without the 5th digit — "201.2" not "201.20"
    # Found in OneFlorida+ data: 3 patients missed due to short codes
    "201.0", "201.1", "201.2", "201.4", "201.5", "201.6", "201.7", "201.9",

    # 201.0x: Hodgkin's paragranuloma
    "201.00", "201.01", "201.02", "201.03", "201.04", "201.05", "201.06", "201.07", "201.08",

    # 201.1x: Hodgkin's granuloma
    "201.10", "201.11", "201.12", "201.13", "201.14", "201.15", "201.16", "201.17", "201.18",

    # 201.2x: Hodgkin's sarcoma
    "201.20", "201.21", "201.22", "201.23", "201.24", "201.25", "201.26", "201.27", "201.28",

    # 201.4x: Lymphocytic-histiocytic predominance
    "201.40", "201.41", "201.42", "201.43", "201.44", "201.45", "201.46", "201.47", "201.48",

    # 201.5x: Nodular sclerosis
    "201.50", "201.51", "201.52", "201.53", "201.54", "201.55", "201.56", "201.57", "201.58",

    # 201.6x: Mixed cellularity
    "201.60", "201.61", "201.62", "201.63", "201.64", "201.65", "201.66", "201.67", "201.68",

    # 201.7x: Lymphocytic depletion
    "201.70", "201.71", "201.72", "201.73", "201.74", "201.75", "201.76", "201.77", "201.78",

    # 201.9x: Hodgkin's disease, unspecified
    "201.90", "201.91", "201.92", "201.93", "201.94", "201.95", "201.96", "201.97", "201.98"
  ),

  # ICD-O-3 Histology codes for Hodgkin Lymphoma (morphology codes 9650-9667)
  # Used for TUMOR_REGISTRY table matching (TR1: HISTOLOGICAL_TYPE, TR2/TR3: MORPH)
  # Reference: SEER ICD-O-3 Hematopoietic and Lymphoid code lists
  #
  # 9650: Hodgkin lymphoma, NOS
  # 9651: Hodgkin lymphoma, lymphocyte-rich
  # 9652: Hodgkin lymphoma, mixed cellularity, NOS
  # 9653: Hodgkin lymphoma, lymphocytic depletion, NOS
  # 9654: Hodgkin lymphoma, lymphocytic depletion, diffuse fibrosis
  # 9655: Hodgkin lymphoma, lymphocytic depletion, reticular
  # 9659: Nodular lymphocyte predominant Hodgkin lymphoma
  # 9661: Hodgkin granuloma (obsolete)
  # 9662: Hodgkin sarcoma (obsolete)
  # 9663: Hodgkin lymphoma, nodular sclerosis, NOS
  # 9664: Hodgkin lymphoma, nodular sclerosis, cellular phase
  # 9665: Hodgkin lymphoma, nodular sclerosis, grade 1
  # 9667: Hodgkin lymphoma, nodular sclerosis, grade 2
  # Phase 217 (TR-06): the HL/NHL histology lists live in reference/tr_histology_categories.csv
  # (CONFIG$tr_histology_categories_path), not inline.
  #   hl_histology / nhl_histology   = category_old: the lists used before Phase 217. Used by
  #       cohort building (R/10, R/14) -- unchanged, so cohort membership does not move.
  #   tr_hl_histology / tr_nhl_histology = category_new: used by build_tr_lymphoma_flags()
  #       (tr_hl_dx / tr_nhl_dx); includes 9657 (96573 -> HL, TR-01).
  hl_histology     = .tr_hist_codes("HL",  "category_old"),
  tr_hl_histology  = .tr_hist_codes("HL",  "category_new"),

  # ============================================================================
  # *** UNVERIFIED -- REQUIRES CLINICAL/REGISTRY REVIEW BEFORE AUTHORITATIVE USE ***
  # ============================================================================
  # ICD-O-3 Histology codes for Non-Hodgkin Lymphoma (NHL), added quick-260716.
  # Used for TUMOR_REGISTRY table matching (TR1: HISTOLOGICAL_TYPE, TR2/TR3: MORPH),
  # mirroring hl_histology's structure/format exactly (4-digit codes, no "/3"
  # behavior-suffix, matched via substr(x, 1, 4)).
  #
  # THIS LIST WAS ASSEMBLED FROM GENERAL SEER/WHO ICD-O-3 HEMATOPOIETIC AND
  # LYMPHOID NEOPLASM DATABASE KNOWLEDGE. IT HAS NOT BEEN CROSS-CHECKED AGAINST
  # THIS PROJECT'S ACTUAL TUMOR_REGISTRY EXTRACT, NOR REVIEWED BY A CLINICAL OR
  # TUMOR-REGISTRY SME. DO NOT USE COUNTS DERIVED FROM THIS LIST IN ANY
  # AUTHORITATIVE REPORT UNTIL A REGISTRY REVIEWER HAS VALIDATED IT.
  #
  # Reference: SEER ICD-O-3 Hematopoietic and Lymphoid Neoplasm code lists
  #
  # 9590-9597: Malignant lymphoma, NOS / composite / primary cutaneous follicle center
  # 9670-9699: Mature B-cell lymphomas (SLL, lymphoplasmacytic, mantle cell,
  #   primary effusion, mediastinal large B-cell, DLBCL, immunoblastic, Burkitt,
  #   T-cell/histiocyte-rich large B-cell, splenic marginal zone, follicular
  #   grades 1-3, marginal zone NOS/MALT)
  # 9700-9719: Cutaneous and mature T-cell/NK-cell lymphomas (mycosis fungoides,
  #   Sezary syndrome, T-cell NOS, angioimmunoblastic, subcutaneous
  #   panniculitis-like, cutaneous B-cell NOS, anaplastic large cell, cutaneous
  #   CD30+ lymphoproliferative disorder, hepatosplenic, intestinal
  #   (enteropathy-associated), NK/T-cell nasal type)
  # 9725: Blastic NK-cell lymphoma / plasmacytoid dendritic cell neoplasm
  # 9727-9729: Precursor lymphoblastic lymphoma (NOS, B-cell, T-cell)
  #
  # Deliberately EXCLUDED (not NHL per SEER classification):
  #   9650-9667 (Hodgkin lymphoma -- see hl_histology above)
  #   9724 (aggressive NK-cell LEUKEMIA, not lymphoma)
  #   9731-9734 (plasma cell neoplasms / myeloma / plasmacytoma)
  #   9760-9765 (immunoproliferative diseases, e.g. Waldenstrom-adjacent
  #     heavy-chain disease -- SEER classifies these separately from NHL)
  #   9800+ (leukemias)
  nhl_histology    = .tr_hist_codes("NHL", "category_old"),
  tr_nhl_histology = .tr_hist_codes("NHL", "category_new")
)

# ==============================================================================
# SECTION 4b: ICD-9 NLPHL CODE LIST ----
# ==============================================================================
# ICD-9 codes specific to Nodular Lymphocyte Predominant Hodgkin Lymphoma.
# Used by classify_codes() in R/utils/utils_cancer.R for exact-match ICD-9
# classification. WHY separate from ICD_CODES: These are a SUBSET of
# ICD_CODES$hl_icd9 used for NLPHL vs classical HL discrimination, not for
# cohort inclusion. ICD-10 NLPHL detection uses prefix matching (C810);
# ICD-9 requires exact matching because dotted format (201.40) doesn't
# support clean prefix extraction.
#
# Codes: 201.4 (parent) + 201.40-201.48 (site-specific) = 10 codes total
# Reference: ICD-9-CM Chapter 2, 201.4x Lymphocytic-histiocytic predominance

ICD9_NLPHL_CODES <- c(
  "201.4",                                              # Parent code (no site digit)
  "201.40", "201.41", "201.42", "201.43", "201.44",     # Site-specific codes
  "201.45", "201.46", "201.47", "201.48"                 # Site-specific codes
)

# ==============================================================================
# SECTION 4c: RITUXIMAB/METHOTREXATE NON-MALIGNANT DIAGNOSIS-OF-INTEREST MAP ----
# ==============================================================================
# Maps ICD-10-CM and ICD-9-CM code prefixes to non-malignant diagnosis-of-interest
# (DoI) categories for rituximab/methotrexate treatment co-occurrence analysis.
#
# WHY prefix-based: Mirrors CANCER_SITE_MAP / ICD9_CANCER_SITE_MAP exactly
#   (named character vector, undotted prefix keys). 3-char keys capture whole
#   ICD-10 families; 4-char keys disambiguate subcategories (D692 vs D693).
#   Consumed by is_doi_code() / classify_doi_codes() in R/utils/utils_doi.R.
#
# WHY non-overlapping with cancer maps: DoI keys occupy ICD-10 M/L/D-blood/G/H/K
#   chapter space and ICD-9 710/714/446/694/287/283/341/358/696/555/556 numeric
#   ranges. CANCER_SITE_MAP is C00-C96/D00-D49; ICD9_CANCER_SITE_MAP is 140-209.
#   D59 and D69x are in the blood chapter (D50-D89), OUTSIDE the D00-D49 neoplasm
#   range. Zero key overlap is guaranteed by chapter structure and enforced by
#   the R/88 smoke-test intersect() check (Phase 130).
#
# TIER: Each code group is tagged table-stakes or edge in the inline comment.
#   The queryable tier lookup (DOI_CODE_TIER) is defined below the map so
#   downstream outputs can filter edge-condition noise (DOI-CODE-04).
#
# EXCLUSIONS (DOI-CODE-02):
#   I77.82 EXCLUDED — seed RTF cited it as "ANCA-positive vasculitis" but
#     ICD-10-CM FY2026 codes I77.82 as "Dissection of artery" (non-inflammatory
#     vascular injury). Correct GPA/MPA codes are M31.30/M31.31/M31.39/M31.7.
#     NO "I77" key appears in DOI_CODE_MAP.
#   D47.Z2 EXCLUDED — multicentric Castleman disease is already owned by
#     CANCER_SITE_MAP under the D47 = "MDS/Myeloproliferative" key. Adding it
#     here would create double-classification (hard error).
#
# L10.81 (paraneoplastic pemphigus): CAPTURED by the "L10" 3-char key. In an HL
#   cohort it is usually a cancer complication, not an independent autoimmune
#   indication. Phase 128 attaches paraneoplastic_flag = TRUE to L10.81
#   encounters; it is NOT excluded here.
#
# Source: .planning/research/FEATURES.md (14-category verified set).
# Verified against ICD-10-CM FY2026 tabular. See RITDIS_CODE_VERSION below.
# ==============================================================================

DOI_CODE_MAP <- c(
  # --- RHEUMATOID ARTHRITIS (table-stakes; RTX+MTX) ---
  "M05"  = "Rheumatoid Arthritis",       # ICD-10 RA w/ rheumatoid factor (all sites)
  "M06"  = "Rheumatoid Arthritis",       # ICD-10 seronegative / other RA (all sites)
  "714"  = "Rheumatoid Arthritis",       # ICD-9 RA (714.0-714.9)

  # --- VASCULITIS (GPA/MPA table-stakes; PAN/skin/IgA edge) ---
  "M30"  = "Vasculitis",                 # ICD-10 polyarteritis nodosa (M30.0 edge; M30.1 EGPA edge)
  "M31"  = "Vasculitis",                 # ICD-10 GPA M31.30/31/39 (table-stakes) + MPA M31.7 + M31.0 hypersensitivity
  "L95"  = "Vasculitis",                 # ICD-10 skin-limited vasculitis L95.8/L95.9 (edge)
  "D692" = "Vasculitis",                 # ICD-10 IgA vasculitis (HSP) — 4-char key disambiguates from D693 ITP (edge)
  "446"  = "Vasculitis",                 # ICD-9 polyarteritis nodosa & allied (446.0/446.4 GPA/446.2x)
  # NOTE: I77.82 deliberately EXCLUDED (see header) — "Dissection of artery", not vasculitis.

  # --- PEMPHIGUS (table-stakes RTX; incl. L10.81 paraneoplastic — flagged in Phase 128) ---
  "L10"  = "Pemphigus",                  # ICD-10 pemphigus vulgaris L10.0 (FDA-approved) + variants + L10.81 paraneoplastic
  "694"  = "Pemphigus",                  # ICD-9 pemphigus 694.4 (694.5/694.6x pemphigoid also map here)

  # --- PEMPHIGOID (table-stakes RTX for MMP; MTX edge) ---
  "L12"  = "Pemphigoid",                 # ICD-10 bullous L12.0 + cicatricial/MMP L12.1 (FDA-approved) + variants

  # --- INFLAMMATORY MYOPATHY (MTX table-stakes; RTX edge) ---
  "M33"  = "Inflammatory Myopathy",      # ICD-10 dermatomyositis + polymyositis (all variants)
  "710"  = "Inflammatory Myopathy",      # ICD-9 diffuse connective tissue: 710.0 SLE / 710.2 Sjogren / 710.3 DM / 710.4 PM

  # --- NEUROLOGICAL AUTOIMMUNE (NMO table-stakes; MG/optic-neuritis edge) ---
  "G36"  = "Neurological Autoimmune",    # ICD-10 neuromyelitis optica G36.0 (Devic)
  "G37"  = "Neurological Autoimmune",    # ICD-10 acute transverse myelitis G37.3 (edge)
  "G70"  = "Neurological Autoimmune",    # ICD-10 myasthenia gravis G70.00/G70.01/G70.09 (edge)
  "H460" = "Neurological Autoimmune",    # ICD-10 optic papillitis — 4-char keys exclude H46.2 nutritional / H46.3 toxic
  "H461" = "Neurological Autoimmune",    # ICD-10 retrobulbar neuritis
  "H468" = "Neurological Autoimmune",    # ICD-10 other optic neuritis
  "H469" = "Neurological Autoimmune",    # ICD-10 unspecified optic neuritis
  "341"  = "Neurological Autoimmune",    # ICD-9 NMO / demyelinating (341.0)
  "358"  = "Neurological Autoimmune",    # ICD-9 myasthenia gravis (358.0x)

  # --- HEMATOLOGIC AUTOIMMUNE (ITP/warm-AIHA table-stakes) ---
  "D693" = "Hematologic Autoimmune",     # ICD-10 ITP + Evans D69.41 — 4-char key disambiguates from D692 vasculitis
  "D59"  = "Hematologic Autoimmune",     # ICD-10 AIHA D59.0/D59.1/D59.12 cold-agglutinin/D59.13/D59.19
  "287"  = "Hematologic Autoimmune",     # ICD-9 purpura/ITP (287.31 ITP, 287.32 Evans, 287.39)
  "283"  = "Hematologic Autoimmune",     # ICD-9 autoimmune hemolytic anemia (283.0)

  # --- SLE / CONNECTIVE TISSUE (SLE table-stakes; Sjogren edge) ---
  "M32"  = "SLE / Connective Tissue",    # ICD-10 systemic lupus erythematosus (all variants incl. lupus nephritis M32.14)
  "M35"  = "SLE / Connective Tissue",    # ICD-10 Sjogren M35.0x + overlap syndromes (edge)

  # --- PSORIASIS / PSORIATIC ARTHRITIS (MTX table-stakes) ---
  "L40"  = "Psoriasis",                  # ICD-10 psoriasis L40.0-L40.9 + psoriatic arthritis L40.5x
  "696"  = "Psoriasis",                  # ICD-9 psoriasis/psoriatic arthropathy (696.0 PsA, 696.1 psoriasis)

  # --- INFLAMMATORY BOWEL DISEASE (Crohn's MTX table-stakes; UC edge) ---
  "K50"  = "Inflammatory Bowel Disease", # ICD-10 Crohn's disease (all variants)
  "K51"  = "Inflammatory Bowel Disease", # ICD-10 ulcerative colitis (edge)
  "555"  = "Inflammatory Bowel Disease", # ICD-9 regional enteritis (Crohn's)
  "556"  = "Inflammatory Bowel Disease", # ICD-9 ulcerative colitis (edge)

  # --- CRYOGLOBULINEMIC VASCULITIS (edge; specific code, D89 prefix too broad) ---
  "D891" = "Vasculitis"                  # ICD-10 cryoglobulinemia D89.1 (RTX-preferred, edge)
)

# Tier lookup parallel to DOI_CODE_MAP: one entry per key, values "table-stakes" | "edge".
# Lets downstream outputs filter edge-condition noise without re-parsing comments.
DOI_CODE_TIER <- c(
  "M05" = "table-stakes", "M06" = "table-stakes", "714" = "table-stakes",
  "M30" = "edge",         "M31" = "table-stakes", "L95" = "edge",
  "D692" = "edge",        "446" = "table-stakes",
  "L10" = "table-stakes", "694" = "table-stakes",
  "L12" = "table-stakes",
  "M33" = "table-stakes", "710" = "table-stakes",
  "G36" = "table-stakes", "G37" = "edge", "G70" = "edge",
  "H460" = "edge", "H461" = "edge", "H468" = "edge", "H469" = "edge",
  "341" = "table-stakes", "358" = "edge",
  "D693" = "table-stakes", "D59" = "table-stakes", "287" = "table-stakes", "283" = "table-stakes",
  "M32" = "table-stakes", "M35" = "edge",
  "L40" = "table-stakes", "696" = "table-stakes",
  "K50" = "table-stakes", "K51" = "edge", "555" = "table-stakes", "556" = "edge",
  "D891" = "edge"
)

# ------------------------------------------------------------------------------
# 14 clinical conditions -> 10 distinct DOI_CODE_MAP category labels
# (Label collapse is intentional per D-01 — NOT a missing category.)
#   1. Rheumatoid Arthritis        -> "Rheumatoid Arthritis"
#   2. Vasculitis (GPA/MPA/PAN/    -> "Vasculitis"   (M30, M31, L95, D692, 446,
#      EGPA, skin-limited, IgA,          D891 cryoglobulinemic all collapse here)
#      cryoglobulinemic)
#   3. Pemphigus                   -> "Pemphigus"
#   4. Pemphigoid                  -> "Pemphigoid"
#   5. Inflammatory Myopathy       -> "Inflammatory Myopathy"  (DM + PM)
#   6. Neurological Autoimmune     -> "Neurological Autoimmune" (NMO, transverse
#      (NMO/MG/optic neuritis/           myelitis, MG, optic neuritis collapse here)
#      transverse myelitis)
#   7. Hematologic Autoimmune      -> "Hematologic Autoimmune"  (ITP + AIHA)
#   8. SLE                         -> "SLE / Connective Tissue"
#   9. Sjogren's / overlap         -> "SLE / Connective Tissue"  (folded into M35
#      syndromes                        under the same label — NOT a separate key)
#  10. Psoriasis / Psoriatic       -> "Psoriasis"
#      Arthritis
#  11. Inflammatory Bowel Disease  -> "Inflammatory Bowel Disease" (Crohn's + UC)
# => 14 clinical conditions, 10 distinct label strings (Sjogren shares SLE's
#    label; the several vasculitis variants share the Vasculitis label).
# ------------------------------------------------------------------------------

# FY2026 code-set version. Review each October when CMS releases new ICD-10-CM.
# Audit trail per code group is in the DOI_CODE_MAP inline comments above; all
# codes verified against .planning/research/FEATURES.md and ICD-10-CM FY2026.
RITDIS_CODE_VERSION <- "FY2026_v1"

# ==============================================================================
# SECTION 4d: DIAGNOSIS-OF-INTEREST DRUG CODES & ATTRIBUTION WINDOW ----
# ==============================================================================
# Rituximab and methotrexate code references + the DoI attribution window.
#
# WHY separate from TREATMENT_CODES$chemo_rxnorm and DRUG_GROUPINGS (DOI-CODE-03):
#   Adding rituximab CUIs to chemo_rxnorm would inflate chemo-detection counts
#   and corrupt ABVD / BV+AVD regimen identification. These vectors are read by
#   the Phase 129 attribution join ONLY; the chemo/regimen pipeline never sees
#   them. MTX_CODES REFERENCES existing chemo_rxnorm CUIs by value (they are the
#   same drug) but does not move or duplicate the chemo_rxnorm definition.
#
# NAMING: co-occurrence, not attribution. No "*_for_*" names anywhere.
#
# Rituximab CUIs curated once (offline) from rxnav.nlm.nih.gov including
#   biosimilars Rituxan, Truxima, Ruxience, Riabni. Ingredient CUI 121191.
#   Enumerate product-level CUIs at Phase 129 runtime if the ingredient CUI
#   under-captures; the J-codes below are the primary high-confidence path.
# ==============================================================================

# Rituximab — HCPCS J-codes (already in PROCEDURES; primary detection path) +
# RxNorm ingredient CUI. Biosimilar J-codes included. ADDITIVE — not in chemo_rxnorm.
RITUXIMAB_CODES <- list(
  hcpcs  = c("J9310",  # Rituximab injection (Rituxan)
             "J9311",  # Rituximab/hyaluronidase SC
             "J9312"), # Rituximab biosimilar (Truxima)
  rxnorm = c("121191") # Rituximab ingredient CUI (rxnav.nlm.nih.gov)
)

# Methotrexate — REFERENCES existing chemo_rxnorm CUIs by value (same drug) plus
# the MTX HCPCS J-code. Does NOT duplicate or modify TREATMENT_CODES$chemo_rxnorm.
MTX_CODES <- list(
  hcpcs  = c("J9250",  # Methotrexate sodium 5 mg
             "J9260",  # Methotrexate sodium 50 mg
             "J8610"), # Phase 200: methotrexate oral 2.5 mg — PROCEDURES/PX_TYPE=CH
  rxnorm = c("6851",    # methotrexate (ingredient)
             "105585", "105586", "105587",  # oral tablets
             "1655956", "1655959", "1655960", "1655968",  # injections
             "1946772", "311625", "311627",  # injectable solutions
             "1544388", "1544390", "1544398", "1441411",  # auto-injectors
             "283510", "283511", "287734", "1921592", "1541215")  # tablets/solution/sodium
)

# DoI attribution temporal window: one clinical quarter. Wider than the cancer
# cascade's +-30 days because RA/psoriasis/IBD indication-to-drug timelines span
# months (steroid trial -> DMARD failure -> biologic). Rituximab autoimmune
# maintenance is q6mo; quarterly reassessment is standard. Named constant, NOT a
# magic number — documented in the Phase 129 Metadata sheet with +-30/+-180
# sensitivity comparison. (DOI-ATTR-01 consumer.)
DOI_ATTRIBUTION_WINDOW_DAYS <- 90L

# ==============================================================================
# Phase 192.1: Autoimmune diagnosis flag constants (AUTOIMMUNE-FLAG-01)
# ==============================================================================
# SENTINEL_CUTOFF: dates on or before this value are treated as invalid (SAS/PCORnet
# epoch placeholders). Matches the local SENTINEL_CUTOFF used in R/47, R/48, R/49.
# Promoted to a config constant here so all autoimmune helpers and Gantt scripts
# share one value without redefining it locally.
SENTINEL_CUTOFF <- as.Date("1910-01-01")

# Phase 212: cohort rule A (>= 2 HL diagnoses on distinct encounters).
# TRUE  = the two encounters must also fall on different dates (default).
# FALSE = distinct ENCOUNTERIDs only.
# Override at run time with env DISTINCT_ENC_REQUIRE_DIFF_DATES=FALSE.
DISTINCT_ENC_REQUIRE_DIFF_DATES <- !identical(
  toupper(Sys.getenv("DISTINCT_ENC_REQUIRE_DIFF_DATES", "TRUE")), "FALSE"
)

# AUTOIMMUNE_DX_CODES: ICD-10 and ICD-9 prefix sets for autoimmune diagnosis detection.
# Keys = normalized code prefix (dots removed, uppercase); values = official condition title.
# ICD-9 keys were populated in Phase 192.2 from the Rituximab sheet of
# "Autoimmune Diagnosis codes based on Rituximab and MTX.xlsx" (repo root).
# The Methotrexate sheet has ICD-10 only and was not used for ICD-9 keys.
# NOTE: M31.3 — "M31.3C3" in the original request is not a valid ICD-10-CM code; read as
# M31.3 (codes M31.30 and M31.31). Assumption recorded for team confirmation.
# ICD-9 flags for team review:
#   - 71432: included; team workbook lists it as a decision override of the Phase 192.1 GEM exclusion
#   - 6960 (D-192.2-04): added beyond workbook to match ICD-10 L40.5x (psoriatic arthritis);
#     flagged for team confirmation — report count of patients flagged by 696.0 alone
#   - 4460, 6944: broader than their ICD-10 counterparts (M31.7, L10.0); flagged for team review
AUTOIMMUNE_DX_CODES <- list(
  icd10 = c(
    "M05"   = "Seropositive rheumatoid arthritis",
    "M06"   = "Other rheumatoid arthritis",
    "M313"  = "Granulomatosis with polyangiitis (GPA / Wegener)",   # M31.30, M31.31
    "M317"  = "Microscopic polyangiitis",
    "L100"  = "Pemphigus vulgaris",
    "M083"  = "Juvenile rheumatoid arthritis, pauciarticular",
    "M0809" = "Juvenile rheumatoid arthritis, unspecified site (M08.09)",
    "M0800" = "Juvenile rheumatoid arthritis, unspecified (M08.00)",
    "L40"   = "Psoriasis"
  ),
  icd9 = c(
    # Source: "Autoimmune Diagnosis codes based on Rituximab and MTX.xlsx" (repo root), Rituximab sheet.
    # Covers both Rituximab and MTX; MTX sheet is ICD-10 only. Phase 192.2, D-01.
    "7140"  = "Rheumatoid arthritis (714.0)",
    "7141"  = "Rheumatoid arthritis (714.1)",
    "7142"  = "Rheumatoid arthritis (714.2)",
    "7148"  = "Rheumatoid arthritis (714.8x)",          # prefix — 714.80/.81/.89 etc.
    "7149"  = "Rheumatoid arthritis (714.9)",
    "4464"  = "Granulomatosis with polyangiitis (446.4)",
    "4460"  = "Polyarteritis nodosa (446.0) — broader than M31.7",   # broader (D-02)
    "6944"  = "Pemphigus (694.4) — broader than L10.0",              # broader (D-02)
    "71430" = "Juvenile arthritis (714.30)",
    "71432" = "Juvenile arthritis (714.32) — team workbook override of 192.1 GEM exclusion",
    "6961"  = "Psoriasis (696.1)",
    "6960"  = "Psoriatic arthropathy (696.0) — D-192.2-04: added beyond workbook to match ICD-10 L40.5x; flag for team confirmation"
  )
)

# IMMUNE_FLAG_DX_CODES: Phase 199 — user-supplied list 2026-11-12; drives immune_flag only;
# intentionally narrower than AUTOIMMUNE_DX_CODES.
# Keys = normalized code prefix (dots removed, uppercase); values = plain-language labels
# written to immune_flag_dx. 13 keys total: 5 ICD-10, 8 ICD-9.
# D-199-04 (resolved 2026-11-12, team terms): labels are the team's plain-language terms
# (Rheumatoid Arthritis, GPA, MPA, Pemphigus Vulgaris). ICD-9 codes take the label of their
# ICD-10 counterpart, following the 192.2 crosswalk: all 714.x -> Rheumatoid Arthritis,
# 446.4 -> GPA, 446.0 -> MPA (446.0 is broader than M31.7), 694.4 -> Pemphigus Vulgaris
# (694.4 is broader than L10.0). The team terms pJIA and Psoriasis have no codes in this
# list (M08.x / L40 / 696.x are in AUTOIMMUNE_DX_CODES only) and are therefore not used here.
IMMUNE_FLAG_DX_CODES <- list(
  icd10 = c(
    "M05"   = "Rheumatoid Arthritis",
    "M06"   = "Rheumatoid Arthritis",
    "M313"  = "GPA",
    "M317"  = "MPA",
    "L100"  = "Pemphigus Vulgaris"
  ),
  icd9 = c(
    "7140"  = "Rheumatoid Arthritis",
    "7141"  = "Rheumatoid Arthritis",
    "7142"  = "Rheumatoid Arthritis",
    "7148"  = "Rheumatoid Arthritis",
    "7149"  = "Rheumatoid Arthritis",
    "4464"  = "GPA",
    "4460"  = "MPA",                # broader than M31.7 (polyarteritis nodosa); 192.2 counterpart mapping
    "6944"  = "Pemphigus Vulgaris"  # broader than L10.0 (pemphigus); 192.2 counterpart mapping
  )
)

# IMMUNE_FLAG_DRUGS: canonical drug labels (from canonicalize_drug_name) used by build_immune_flags().
# Phase 199: Rituximab and Methotrexate are the two qualifying drugs for immune_flag.
IMMUNE_FLAG_DRUGS <- c("Rituximab", "Methotrexate")

# BRENTUXIMAB_DRUG: canonical label for Brentuximab Vedotin (confirmed from DRUG_GROUPINGS /
# canonicalize_drug_name maps — J9042 and RxNorm 1147327/1147324/1147323 all resolve to this label).
BRENTUXIMAB_DRUG <- "Brentuximab Vedotin"

# Phase 219.5 — per-drug treatment-type labels switch
# When TRUE (default) each of the three drugs gets its own type string.
# Set env var R2195_OWN_LABELS=off to restore the pre-219.5 Immunotherapy label for all three.
DRUG_OWN_LABELS_SWITCH <- !identical(Sys.getenv("R2195_OWN_LABELS"), "off")

# Phase 219.6 stage 2 -- identify MED_ADMIN administrations by medication name first.
# Many administration records carry the diluent's code (for example RxNorm 313002, sodium chloride) or no code,
# so the drug is read from RAW_MEDADMIN_MED_NAME (R/utils/utils_treatment.R, medadmin_name_first_hits()).
# Default on. Set env var R2196_NAME_MATCH=off to restore the pre-219.6 behaviour; every pipeline output is then
# identical to the output before this change.
MEDADMIN_NAME_MATCH_SWITCH <- !identical(Sys.getenv("R2196_NAME_MATCH"), "off")

# Phase 219.8 -- base-name terms in the shared name vocabulary (ua_name_vocab() in R/utils/utils_uncoded_admin.R).
# A drug listed with a salt or suffix (for example "Vincristine Sulfate") is also recognised by its ingredient word
# ("vincristine"). Default on. Set env var R2198_BASE_TERMS=off to restore the pre-219.8 vocabulary exactly.
NAME_BASE_TERMS_SWITCH <- !identical(Sys.getenv("R2198_BASE_TERMS"), "off")

# Phase 219.9 -- diagnosis codes are not evidence of treatment.
# Default OFF: the visit diagnosis codes in TREATMENT_CODES (chemo_dx_*, immunotherapy_dx_*, radiation_dx_*; Z51.0,
# Z51.11, Z51.12, V58.0, V58.11, V58.12) are not a treatment source in the dated extractors (R/25, R/26).
# Set env var R2199_DX_TREATMENT=on to restore the pre-219.9 behaviour; every output is then identical to the
# output before this change. The code lists stay in TREATMENT_CODES (reports and the switch-on path use them).
DX_AS_TREATMENT_SWITCH <- identical(Sys.getenv("R2199_DX_TREATMENT"), "on")

BRENTUXIMAB_LABEL   <- "Brentuximab Vedotin"   # unchanged from BRENTUXIMAB_DRUG; kept for symmetry
NIVOLUMAB_LABEL     <- "Nivolumab"
PEMBROLIZUMAB_LABEL <- "Pembrolizumab"

# The three own labels, and the subset in force for the current switch setting.
OWN_DRUG_LABELS   <- c(BRENTUXIMAB_LABEL, NIVOLUMAB_LABEL, PEMBROLIZUMAB_LABEL)
OWN_LABELS_ACTIVE <- if (DRUG_OWN_LABELS_SWITCH) OWN_DRUG_LABELS else character(0)

# Phase 219.5 — per-drug code sets (RxNorm CUIs and HCPCS)
# J9042 (Brentuximab) and J9299 (Nivolumab) are absent from the DRUG_GROUPINGS code-to-type map
# (which drives drug_group in R/28, not treatment_type). Their treatment_type is set to
# "Immunotherapy" by R/26's detection loop, then relabeled by apply_own_drug_type() downstream.
# J9271 (Pembrolizumab) is in DRUG_GROUPINGS for drug_group classification only.
# J9042/J9271/J9299 stay in immunotherapy_hcpcs unconditionally for detection parity.
# J9268 is PENTOSTATIN (chemotherapy), not pembrolizumab. It was moved to immunotherapy by
# mistake in commit 896bf4b (2026-06-03) and restored to Chemotherapy in Phase 219.5 (GG 2026-12-18).
BV_RXNORM_CUIS    <- c("1147320", "1147323", "1147324", "1147327")
BV_HCPCS          <- c("J9042")

NIVO_RXNORM_CUIS  <- c("1597876",
                        "1657190", "1657191", "1657192", "1657193",
                        "1657194", "1657195", "1657196",
                        "1991412", "1991413")
NIVO_HCPCS        <- c("J9299")

PEMBRO_RXNORM_CUIS <- c("1657749", "1657750", "1657751")
PEMBRO_HCPCS       <- c("J9271")   # J9268 is pentostatin, not pembrolizumab (GG 2026-12-18)

# IMMUNE_DRUG_DEFS: Phase 199 full-history drug exposure (D-02b, 2026-11-12).
# immune_flag / ever_brentuximab use drug exposure from the patient's ENTIRE record:
# Gantt episode drug_names UNION a direct search of PROCEDURES, PRESCRIBING, MED_ADMIN
# and DISPENSING over all dates (get_drug_exposure_ids() in R/utils/utils_doi.R).
# check_199_full_history.R (2026-11-12) found the episodes alone missed 409 rituximab,
# 26 methotrexate and 365 brentuximab patients. Codes: HCPCS for PROCEDURES /
# MED_ADMIN, RxNorm for PRESCRIBING / MED_ADMIN, plus case-insensitive generic/brand
# NAME matching on the raw medication-name columns. List names MUST equal the labels in
# IMMUNE_FLAG_DRUGS and BRENTUXIMAB_DRUG.
# Rituximab biosimilar HCPCS: Q5115 Truxima, Q5119 Ruxience, Q5123 Riabni.
# J8610 = methotrexate oral, 2.5 mg.
IMMUNE_DRUG_DEFS <- list(
  "Rituximab" = list(
    hcpcs  = c("J9310", "J9311", "J9312", "Q5115", "Q5119", "Q5123"),
    rxnorm = RITUXIMAB_CODES$rxnorm,
    names  = c("rituximab", "rituxan", "truxima", "ruxience", "riabni")
  ),
  "Methotrexate" = list(
    hcpcs  = MTX_CODES$hcpcs,  # J8610 now in MTX_CODES$hcpcs (Phase 200)
    rxnorm = MTX_CODES$rxnorm,
    names  = c("methotrexate", "trexall", "otrexup", "rasuvo", "xatmep", "jylamvo", "rheumatrex")
  ),
  "Brentuximab Vedotin" = list(
    hcpcs  = BV_HCPCS,
    rxnorm = BV_RXNORM_CUIS,
    names  = c("brentuximab", "adcetris")
  ),
  "Nivolumab" = list(
    hcpcs  = NIVO_HCPCS,
    rxnorm = NIVO_RXNORM_CUIS,
    names  = c("nivolumab", "opdivo")
  ),
  "Pembrolizumab" = list(
    hcpcs  = PEMBRO_HCPCS,
    rxnorm = PEMBRO_RXNORM_CUIS,
    names  = c("pembrolizumab", "keytruda")
  )
)
stopifnot("IMMUNE_DRUG_DEFS names must match IMMUNE_FLAG_DRUGS + BV + Nivo + Pembro" =
            setequal(names(IMMUNE_DRUG_DEFS),
                     c(IMMUNE_FLAG_DRUGS, BRENTUXIMAB_DRUG, "Nivolumab", "Pembrolizumab")))

# Phase 219.2 (decisions D03, D14, D16; GG 2026-12-10/11): patients who received methotrexate or
# rituximab WITHOUT a diagnosis listed for that drug (Analytic Manual 2.1 exclusion). Since am_R (D03
# changed to option C, flag only, GG 2026-12-18) they are FLAGGED, NOT REMOVED, unless
# MTX_RTX_EXCLUSION_SWITCH is turned on. D14 (drug-matched list) defines who is flagged. D16 has no effect
# while the switch is off. Brentuximab does not exempt; a tumor-registry HL diagnosis does not exempt.
# Pairing of drug to diagnosis (D14), from "Autoimmune Diagnosis codes based on Rituximab and MTX.xlsx":
#   Rituximab:    rheumatoid arthritis, GPA, MPA, pemphigus vulgaris
#   Methotrexate: rheumatoid arthritis, polyarticular JIA, psoriasis
# Code keys are NOT re-keyed: every key below is an existing key of AUTOIMMUNE_DX_CODES.
# RA / GPA / MPA / Pemphigus Vulgaris keys are resolved by label from IMMUNE_FLAG_DX_CODES;
# polyarticular JIA (M08.x, 714.3x) and Psoriasis (L40, 696.x) keys exist only in AUTOIMMUNE_DX_CODES
# and are listed by key (assumption for GG: all M08 and 714.3 keys in the config are the pJIA keys;
# 696.0 psoriatic arthropathy and L40 incl. psoriatic arthritis count as Psoriasis).
.mtx_rtx_keys_by_label <- function(lbl) {
  unique(c(names(IMMUNE_FLAG_DX_CODES$icd10)[IMMUNE_FLAG_DX_CODES$icd10 == lbl],
           names(IMMUNE_FLAG_DX_CODES$icd9)[IMMUNE_FLAG_DX_CODES$icd9 == lbl]))
}
MTX_RTX_DX_LABEL_KEYS <- list(
  "Rheumatoid Arthritis"       = .mtx_rtx_keys_by_label("Rheumatoid Arthritis"),
  "GPA"                        = .mtx_rtx_keys_by_label("GPA"),
  "MPA"                        = .mtx_rtx_keys_by_label("MPA"),
  "Pemphigus Vulgaris"         = .mtx_rtx_keys_by_label("Pemphigus Vulgaris"),
  "Polyarticular JIA"          = c("M083", "M0809", "M0800", "71430", "71432"),
  "Psoriasis"                  = c("L40", "6961", "6960")
)
MTX_RTX_DRUG_DX_MAP <- list(
  "Rituximab"    = c("Rheumatoid Arthritis", "GPA", "MPA", "Pemphigus Vulgaris"),
  "Methotrexate" = c("Rheumatoid Arthritis", "Polyarticular JIA", "Psoriasis")
)
stopifnot(
  "MTX_RTX_DRUG_DX_MAP drug names must equal IMMUNE_FLAG_DRUGS" =
    setequal(names(MTX_RTX_DRUG_DX_MAP), IMMUNE_FLAG_DRUGS),
  "every MTX_RTX_DRUG_DX_MAP label must resolve to at least one code key" =
    all(unlist(MTX_RTX_DRUG_DX_MAP) %in% names(MTX_RTX_DX_LABEL_KEYS)) &&
    all(vapply(MTX_RTX_DX_LABEL_KEYS, length, integer(1)) > 0L),
  "every MTX_RTX_DX_LABEL_KEYS key must exist in AUTOIMMUNE_DX_CODES" =
    all(unlist(MTX_RTX_DX_LABEL_KEYS) %in% c(names(AUTOIMMUNE_DX_CODES$icd10), names(AUTOIMMUNE_DX_CODES$icd9)))
)

# MTX_RTX_EXCLUSION_SWITCH (env R2192_EXCLUSION, default OFF since am_R, GG 2026-12-18: D03 is flag only,
# remove none): FALSE leaves the cohort equal to the pre-219.2 cohort and the rule only identifies the
# patients it would flag. TRUE ("on"/"TRUE"/"1"/"yes") applies the Phase 219.2 exclusion in the cohort rule.
MTX_RTX_EXCLUSION_SWITCH <- toupper(Sys.getenv("R2192_EXCLUSION", "OFF")) %in% c("ON", "TRUE", "1", "YES")

# MTX_RTX_BOTH_DRUGS_RULE (env R2192_BOTH_RULE, default "each"; WORKING ASSUMPTION, GG to confirm):
# a patient who received both drugs is kept only if EVERY received drug has a listed diagnosis ("each");
# "any" keeps the patient if AT LEAST ONE received drug has a listed diagnosis.
MTX_RTX_BOTH_DRUGS_RULE <- tolower(Sys.getenv("R2192_BOTH_RULE", "each"))
stopifnot("MTX_RTX_BOTH_DRUGS_RULE must be 'each' or 'any' (env R2192_BOTH_RULE)" =
            MTX_RTX_BOTH_DRUGS_RULE %in% c("each", "any"))

# Phase 219.3 (decision D05, GG 2026-12-11): death-date rule, Analytic Manual Domain: Death.
# The death date is ignored (resolve_death_date() -> NA) when the BASIS date is 14 or more days
# after the death date. Working assumptions, GG to confirm.
#   DEATH_RULE_BASIS (env R2193_DEATH_BASIS): "last_treatment" (default; last treatment_date in the
#     treatment episode detail for DEATH_RULE_TREATMENT_TYPES) or "any_activity" (Phase 161 basis:
#     get_last_activity()$last_observed).
#   DEATH_RULE_GRACE_DAYS (env R2193_DEATH_GRACE, default 14).
#   DEATH_RULE_INCLUSIVE (env R2193_DEATH_INCLUSIVE, default TRUE): ignore when gap >= grace;
#     FALSE: gap > grace. Phase 161 behaviour = any_activity, 30, FALSE.
# DEATH_RULE_DETAIL_RDS (env R2193_DETAIL_RDS): pinned treatment detail input (the Gantt's 180-day detail).
# DEATH_RULE_TREATMENT_TYPES: type labels from .planning/schemas/187_schema_20261022.md; Death and
#   HL-diagnosis pseudo-rows are not in this list.
DEATH_RULE_BASIS <- tolower(Sys.getenv("R2193_DEATH_BASIS", "last_treatment"))
DEATH_RULE_GRACE_DAYS <- suppressWarnings(as.integer(Sys.getenv("R2193_DEATH_GRACE", "14")))
DEATH_RULE_INCLUSIVE <- !toupper(Sys.getenv("R2193_DEATH_INCLUSIVE", "TRUE")) %in% c("FALSE", "0", "NO", "OFF")
DEATH_RULE_DETAIL_RDS <- {
  v <- Sys.getenv("R2193_DETAIL_RDS", "")
  if (nzchar(v)) v else file.path(CONFIG$cache$outputs_dir, "treatment_episode_detail_180.rds")
}
DEATH_RULE_DETAIL_PINNED <- nzchar(Sys.getenv("R2193_DETAIL_RDS", ""))
DEATH_RULE_TREATMENT_TYPES <- c(
  "Chemotherapy", "Immunotherapy", "Radiation", "Proton Therapy", "SCT",
  if (DRUG_OWN_LABELS_SWITCH) c(BRENTUXIMAB_LABEL, NIVOLUMAB_LABEL, PEMBROLIZUMAB_LABEL)
)
stopifnot("DEATH_RULE_BASIS must be 'last_treatment' or 'any_activity' (env R2193_DEATH_BASIS)" =
            DEATH_RULE_BASIS %in% c("last_treatment", "any_activity"),
          "DEATH_RULE_GRACE_DAYS must be a non-negative integer (env R2193_DEATH_GRACE)" =
            !is.na(DEATH_RULE_GRACE_DAYS) && DEATH_RULE_GRACE_DAYS >= 0L)

# Phase 201: ABVD regimen components as canonical drug tokens (post canonicalize_drug_name).
# Canonical forms confirmed: canonicalize_drug_name maps "bleomycin sulfate" -> "Bleomycin"
# is NOT in DRUG_NAME_ALIASES (bleomycin enters as the bare generic "Bleomycin" only);
# "dacarbazine" -> "Dacarbazine" (also not aliased; bare generic only);
# "doxorubicin hydrochloride" -> "Doxorubicin" (alias present);
# "vinblastine sulfate" -> "Vinblastine" (alias present);
# "nivolumab" -> "Nivolumab" (alias present);
# "brentuximab vedotin" -> "Brentuximab Vedotin" (alias present).
ABVD_COMPONENTS      <- c("Doxorubicin", "Bleomycin", "Vinblastine", "Dacarbazine")
AVD_COMPONENTS       <- c("Doxorubicin", "Vinblastine", "Dacarbazine")   # D-11 bleomycin-dropped
ABVD_EXCLUDING_DRUGS <- c(BRENTUXIMAB_DRUG, "Nivolumab")                 # BV+AVD / Nivo+AVD are not ABVD (D-201-01)

# Phase 210 decision: TRUE = BV+AVD and Nivo+AVD episodes count as avd_episode;
# FALSE = episodes containing Brentuximab or Nivolumab are avd_episode FALSE.
# abvd_episode is unaffected. Env var allows toggling on HiPerGator without code edits.
AVD_INCLUDES_BV_NIVO <- as.logical(Sys.getenv("AVD_INCLUDES_BV_NIVO", "TRUE"))
stopifnot("AVD_INCLUDES_BV_NIVO must be TRUE or FALSE" =
            isTRUE(AVD_INCLUDES_BV_NIVO) || isFALSE(AVD_INCLUDES_BV_NIVO))

# Phase 201b: date-level concurrency window for detecting BV+AVD / Nivo+AVD.
# A brentuximab/nivolumab administration date within +/- this many days of a chemo
# episode's administration-date span counts as concurrent (same regimen, not sequential).
ABVD_CONCURRENT_WINDOW_DAYS <- 7L

# AUTOIMMUNE_DX_TYPE_ACCEPT: DX_TYPE values observed in the cohort (Task 1 preflight,
# 2026-10-29) that identify ICD-9 and ICD-10 records. "OT" and "SM" are excluded
# (not ICD coding systems). No trimming variants observed in the cohort DX_TYPE values.
AUTOIMMUNE_DX_TYPE_ACCEPT <- list(
  icd10 = c("10"),
  icd9  = c("09")
)

# ==============================================================================
# SECTION 5: PAYER MAPPING RULES ----
# ==============================================================================
# AMC 8-category system: Medicaid, Medicare, Private, Other govt, Other,
# Self-pay, Uninsured, Missing
#
# WHY this hierarchy (Medicaid > Medicare > Private > Other govt):
# - Dual-eligible patients (Medicare+Medicaid) mapped to Medicaid per Amy Crisp's
#   clinical prioritization: Medicaid coverage determines treatment access/barriers
# - "Other govt" tier (rank 4) separates VA/TRICARE from generic "Other" for analysis
# - Direct code-to-category lookup table eliminates runtime xlsx dependency (Phase 36)
#
# Category assignment uses a direct code-to-category lookup table derived from
# payer_primary_codes_frequency_AMC.xlsx (Amy Crisp framework).
# "New Category" column overrides "Category" column where non-blank.
#
# Effective payer (per encounter): primary if valid, else secondary if valid
# Sentinel values (trigger fallback to secondary): null, "", "NI", "UN", "OT"
#
# 8 categories: Medicaid, Medicare, Private, Other govt, Other, Self-pay,
#               Uninsured, Missing
#
# Key differences from prior 9-category system:
#   - "Dual eligible" removed — code 14 maps to Medicaid
#   - "Other government" renamed to "Other govt"
#   - "No payment / Self-pay" split: 81 → Self-pay, 8/821 → Uninsured
#   - "Unknown" and "Unavailable" merged into "Missing"
#   - NI, UN, 9999 → Missing (were Unknown/Unavailable)
#   - OT → Other (was Unknown)
#   - 311 (TRICARE) → Private (was Other govt)
#   - Prefix 7 → Private (was Other)
# ------------------------------------------------------------------------------

# Direct code-to-category lookup from AMC spreadsheet
# Source: payer_primary_codes_frequency_AMC.xlsx (New Category overrides Category)
AMC_PAYER_LOOKUP <- c(
  # Medicaid codes
  "219" = "Medicaid", # Medicaid Managed Care Other
  "29" = "Medicaid", # Medicaid Other
  "14" = "Medicaid", # Dual Eligibility Medicare/Medicaid Organization
  "141" = "Medicaid", # Dual Eligibility (subcode)
  "142" = "Medicaid", # Dual Eligibility (subcode)
  "211" = "Medicaid", # Medicaid HMO
  "213" = "Medicaid", # Medicaid PCCM
  "21" = "Medicaid", # Medicaid (Managed Care)
  "2" = "Medicaid", # Medicaid
  "23" = "Medicaid", # Medicaid/SCHIP
  "25" = "Medicaid", # Medicaid - Out of State

  # Medicare codes
  "1" = "Medicare", # Medicare
  "19" = "Medicare", # Medicare Other
  "11" = "Medicare", # Medicare (Managed Care)
  "111" = "Medicare", # Medicare HMO

  # Private codes
  "6" = "Private", # Blue Cross/Blue Shield
  "5" = "Private", # Private Health Insurance
  "511" = "Private", # Commercial Managed Care - HMO
  "51" = "Private", # Managed Care (Private)
  "52" = "Private", # Private Health Insurance - Indemnity
  "71" = "Private", # HMO
  "513" = "Private", # Commercial Managed Care - POS
  "7" = "Private", # Managed Care, Unspecified
  "521" = "Private", # Commercial Indemnity
  "623" = "Private", # BC Medicare Supplemental Plan
  "512" = "Private", # Commercial Managed Care - PPO
  "529" = "Private", # Private health insurance - other commercial Indemnity
  "311" = "Private", # TRICARE (CHAMPUS) — reclassified from Other govt per AMC

  # Missing codes
  "NI" = "Missing", # No information — reclassified from Uninsured per AMC
  "9999" = "Missing", # Unavailable / No Payer Specified — reclassified per AMC
  "UN" = "Missing", # Unknown — reclassified from Uninsured per AMC
  "99" = "Missing", # Unavailable (short code)
  "UNKNOWN" = "Missing", # Unknown (text form)

  # Other codes
  "OT" = "Other", # Other
  "95" = "Other", # Worker's Compensation
  "9" = "Other", # Miscellaneous/other
  "92" = "Other", # Other (Non-government)
  "96" = "Other", # Auto Insurance

  # Self-pay codes
  "81" = "Self-pay", # Self-pay — split from Uninsured per AMC

  # Uninsured codes
  "821" = "Uninsured", # Charity
  "8" = "Uninsured", # No payment from Organization/Agency/Program

  # Other govt codes
  "382" = "Other govt", # Federal, State, Local not specified - FFS
  "349" = "Other govt", # Other
  "3" = "Other govt", # Other Government (excl. Corrections)
  "32126" = "Other govt", # Other Federal Agency
  "32121" = "Other govt", # Fee Basis
  "32" = "Other govt", # Department of Veterans Affairs
  "44" = "Other govt" # Corrections Unknown Level
)

PAYER_MAPPING <- list(
  # Sentinel values (trigger fallback to secondary payer when appearing as primary)
  sentinel_values = c("NI", "UN", "OT"),

  # Dual-eligible codes (kept for informational DUAL_ELIGIBLE flag, not for category override)
  dual_eligible_codes = c("14", "141", "142"),

  # Prefix-based fallback (for codes not found in AMC_PAYER_LOOKUP)
  prefix_fallback = list(
    "1" = "Medicare",
    "2" = "Medicaid",
    "3" = "Other govt",
    "4" = "Other govt",
    "5" = "Private",
    "6" = "Private",
    "7" = "Private",
    "8" = "Uninsured",
    "9" = "Other"
  ),

  # 8 standard categories (AMC framework)
  categories = c(
    "Medicaid",
    "Medicare",
    "Private",
    "Other govt",
    "Other",
    "Self-pay",
    "Uninsured",
    "Missing"
  )
)

# ==============================================================================
# SECTION 5b: CANCER SITE CLASSIFICATION MAP ----
# ==============================================================================
# 324-entry ICD-10/ICD-O-3 prefix-to-category mapping for cancer site
# classification. Based on SEER/NCI site groupings. Each 3-character prefix
# maps to a cancer category.
# Used by classify_codes() in R/utils/utils_cancer.R across 10+ scripts.
#
# WHY centralized here: Previously duplicated in 11 scripts (~2,860 lines of
# copies). Single definition eliminates drift risk and simplifies future
# category additions.
#
# Sources: SEER Site Recode ICD-O-3/WHO 2008, ICD-10-CM Chapter 2 (C00-D49)
# ==============================================================================

CANCER_SITE_MAP <- c(
  # --- Solid tumors by anatomical site ---

  # 1. Lip, Oral Cavity and Pharynx (C00-C14)
  "C00" = "Lip, Oral Cavity and Pharynx",
  "C01" = "Lip, Oral Cavity and Pharynx",
  "C02" = "Lip, Oral Cavity and Pharynx",
  "C03" = "Lip, Oral Cavity and Pharynx",
  "C04" = "Lip, Oral Cavity and Pharynx",
  "C05" = "Lip, Oral Cavity and Pharynx",
  "C06" = "Lip, Oral Cavity and Pharynx",
  "C07" = "Lip, Oral Cavity and Pharynx",
  "C08" = "Lip, Oral Cavity and Pharynx",
  "C09" = "Lip, Oral Cavity and Pharynx",
  "C10" = "Lip, Oral Cavity and Pharynx",
  "C11" = "Lip, Oral Cavity and Pharynx",
  "C12" = "Lip, Oral Cavity and Pharynx",
  "C13" = "Lip, Oral Cavity and Pharynx",
  "C14" = "Lip, Oral Cavity and Pharynx",

  # 2. Esophagus (C15)
  "C15" = "Esophagus",

  # 3. Stomach (C16)
  "C16" = "Stomach",

  # 4. Small Intestine (C17)
  "C17" = "Small Intestine",

  # 5. Colon incl. rectosigmoid junction (C18-C19)
  "C18" = "Colon",
  "C19" = "Colon",

  # 6. Rectum (C20)
  "C20" = "Rectum",

  # 7. Anus (C21)
  "C21" = "Anus",

  # 8. Liver (C22)
  "C22" = "Liver",

  # 9. Pancreas (C25)
  "C25" = "Pancreas",

  # 10. Other Digestive (gallbladder, biliary, other) (C23-C24, C26)
  "C23" = "Other Digestive",
  "C24" = "Other Digestive",
  "C26" = "Other Digestive",

  # 11. Nasal Cavity, Middle Ear, Sinuses (C30-C31)
  "C30" = "Nasal Cavity, Middle Ear, Sinuses",
  "C31" = "Nasal Cavity, Middle Ear, Sinuses",

  # 12. Larynx (C32)
  "C32" = "Larynx",

  # 13. Lung and Bronchus (C33-C34)
  "C33" = "Lung and Bronchus",
  "C34" = "Lung and Bronchus",

  # 14. Other Respiratory/Intrathoracic (C37-C39)
  "C37" = "Other Respiratory/Intrathoracic",
  "C38" = "Other Respiratory/Intrathoracic",
  "C39" = "Other Respiratory/Intrathoracic",

  # 15. Bone (C40-C41)
  "C40" = "Bone",
  "C41" = "Bone",

  # 16. Melanoma of Skin (C43)
  "C43" = "Melanoma of Skin",

  # 17. Other Skin incl. Merkel cell (C44, C4A)
  "C44" = "Other Skin",
  "C4A" = "Other Skin",

  # 18. Mesothelioma (C45)
  "C45" = "Mesothelioma",

  # 19. Kaposi Sarcoma (C46)
  "C46" = "Kaposi Sarcoma",

  # 20. Soft Tissue / Peripheral Nerves (C47-C49)
  "C47" = "Soft Tissue",
  "C48" = "Soft Tissue",
  "C49" = "Soft Tissue",

  # 21. Breast (C50)
  "C50" = "Breast",

  # 22. Cervix Uteri (C53)
  "C53" = "Cervix Uteri",

  # 23. Corpus Uteri (C54-C55)
  "C54" = "Corpus Uteri",
  "C55" = "Corpus Uteri",

  # 24. Ovary (C56)
  "C56" = "Ovary",

  # 25. Other Female Genital (C51-C52, C57-C58)
  "C51" = "Other Female Genital",
  "C52" = "Other Female Genital",
  "C57" = "Other Female Genital",
  "C58" = "Other Female Genital",

  # 26. Prostate (C61)
  "C61" = "Prostate",

  # 27. Testis (C62)
  "C62" = "Testis",

  # 28. Other Male Genital (C60, C63)
  "C60" = "Other Male Genital",
  "C63" = "Other Male Genital",

  # 29. Kidney and Renal Pelvis (C64-C65)
  "C64" = "Kidney and Renal Pelvis",
  "C65" = "Kidney and Renal Pelvis",

  # 30. Bladder (C67)
  "C67" = "Bladder",

  # 31. Other Urinary (C66, C68)
  "C66" = "Other Urinary",
  "C68" = "Other Urinary",

  # 32. Eye and Orbit (C69)
  "C69" = "Eye and Orbit",

  # 33. Brain and CNS (C70-C72)
  "C70" = "Brain and CNS",
  "C71" = "Brain and CNS",
  "C72" = "Brain and CNS",

  # 34. Thyroid (C73)
  "C73" = "Thyroid",

  # 35. Other Endocrine (C74-C75)
  "C74" = "Other Endocrine",
  "C75" = "Other Endocrine",

  # 36. Ill-Defined Sites (C76)
  "C76" = "Ill-Defined Sites",

  # 37. Unknown Primary Site (C80)
  "C80" = "Unknown Primary Site",

  # --- Secondary/metastatic ---

  # 38. Lymph Nodes (secondary) (C77)
  "C77" = "Lymph Nodes (Secondary)",

  # 39. Secondary - Respiratory/Digestive (C78)
  "C78" = "Secondary - Respiratory/Digestive",

  # 40. Secondary - Other Sites (C79)
  "C79" = "Secondary - Other Sites",

  # --- Neuroendocrine ---

  # 41. Neuroendocrine Tumors (C7A, C7B)
  "C7A" = "Neuroendocrine Tumors",
  "C7B" = "Neuroendocrine Tumors",

  # --- Hematologic malignancies ---

  # 42. Hodgkin Lymphoma -- NLPHL breakout (C81.0 vs C81.1-C81.9)
  # NOTE: C810 (4-char) MUST be checked BEFORE C81 (3-char) in classify_codes()
  # per D-01/D-02. The function in R/utils/utils_cancer.R handles priority.
  "C810" = "NLPHL",                             # Nodular lymphocyte predominant HL (C81.0x)
  "C81" = "Hodgkin Lymphoma (non-NLPHL)",        # All other C81.xx (classical HL subtypes)

  # 43. Non-Hodgkin Lymphoma (C82-C86, C88)
  "C82" = "Non-Hodgkin Lymphoma",
  "C83" = "Non-Hodgkin Lymphoma",
  "C84" = "Non-Hodgkin Lymphoma",
  "C85" = "Non-Hodgkin Lymphoma",
  "C86" = "Non-Hodgkin Lymphoma",
  "C88" = "Non-Hodgkin Lymphoma",

  # 44. Multiple Myeloma / Plasma Cell (C90)
  "C90" = "Multiple Myeloma",

  # 45. Lymphoid Leukemia (C91)
  "C91" = "Lymphoid Leukemia",

  # 46. Myeloid and Monocytic Leukemia (C92-C93)
  "C92" = "Myeloid and Monocytic Leukemia",
  "C93" = "Myeloid and Monocytic Leukemia",

  # 47. Other Leukemia (C94-C95)
  "C94" = "Other Leukemia",
  "C95" = "Other Leukemia",

  # 48. Other Hematopoietic (C96)
  "C96" = "Other Hematopoietic",

  # --- D-codes: neoplasm-related ---

  # 49. In Situ Neoplasms (D00-D09)
  "D00" = "In Situ Neoplasms",
  "D01" = "In Situ Neoplasms",
  "D02" = "In Situ Neoplasms",
  "D03" = "In Situ Neoplasms",
  "D04" = "In Situ Neoplasms",
  "D05" = "In Situ Neoplasms",
  "D06" = "In Situ Neoplasms",
  "D07" = "In Situ Neoplasms",
  "D09" = "In Situ Neoplasms",

  # 50. Benign Neoplasms (D10-D36, D3A)
  "D10" = "Benign Neoplasms",
  "D11" = "Benign Neoplasms",
  "D12" = "Benign Neoplasms",
  "D13" = "Benign Neoplasms",
  "D14" = "Benign Neoplasms",
  "D15" = "Benign Neoplasms",
  "D16" = "Benign Neoplasms",
  "D17" = "Benign Neoplasms",
  "D18" = "Benign Neoplasms",
  "D19" = "Benign Neoplasms",
  "D20" = "Benign Neoplasms",
  "D21" = "Benign Neoplasms",
  "D22" = "Benign Neoplasms",
  "D23" = "Benign Neoplasms",
  "D24" = "Benign Neoplasms",
  "D25" = "Benign Neoplasms",
  "D26" = "Benign Neoplasms",
  "D27" = "Benign Neoplasms",
  "D28" = "Benign Neoplasms",
  "D29" = "Benign Neoplasms",
  "D30" = "Benign Neoplasms",
  "D31" = "Benign Neoplasms",
  "D32" = "Benign Neoplasms",
  "D33" = "Benign Neoplasms",
  "D34" = "Benign Neoplasms",
  "D35" = "Benign Neoplasms",
  "D36" = "Benign Neoplasms",
  "D3A" = "Benign Neoplasms",

  # 51. Uncertain Behavior Neoplasms (D37-D44, D48)
  "D37" = "Uncertain Behavior Neoplasms",
  "D38" = "Uncertain Behavior Neoplasms",
  "D39" = "Uncertain Behavior Neoplasms",
  "D40" = "Uncertain Behavior Neoplasms",
  "D41" = "Uncertain Behavior Neoplasms",
  "D42" = "Uncertain Behavior Neoplasms",
  "D43" = "Uncertain Behavior Neoplasms",
  "D44" = "Uncertain Behavior Neoplasms",
  "D48" = "Uncertain Behavior Neoplasms",

  # 52. MDS / Myeloproliferative (D45-D47) -- clinically important
  "D45" = "MDS / Myeloproliferative",
  "D46" = "MDS / Myeloproliferative",
  "D47" = "MDS / Myeloproliferative",

  # 53. Unspecified Behavior Neoplasms (D49)
  "D49" = "Unspecified Behavior Neoplasms",

  # --- ICD-O-3 only: hematopoietic site (not in ICD-10) ---
  "C42" = "Hematopoietic System (ICD-O-3)"
)

# HL category vector — both NLPHL breakout labels produced by classify_codes().
# Use %in% HL_CANCER_CATEGORIES for is_hodgkin and HL tie-break comparisons.
# Never compare against the bare string "Hodgkin Lymphoma" (pre-breakout label).
HL_CANCER_CATEGORIES <- c("Hodgkin Lymphoma (non-NLPHL)", "NLPHL")

# ==============================================================================
# SECTION 5b2: ICD-9 CANCER SITE CLASSIFICATION MAP ----
# ==============================================================================
# ICD-9 equivalent of CANCER_SITE_MAP for pre-Oct-2015 diagnosis codes.
# 78-entry mapping from ICD-9-CM malignant neoplasm codes (140-209) to the same
# cancer site categories used in CANCER_SITE_MAP for ICD-10 codes. Enables
# cross-system cancer summary merging and consistent category assignment.
#
# Scope: Malignant neoplasms ONLY (140-209). Benign/in-situ/uncertain behavior
# codes (210-239) are deliberately EXCLUDED per D-02 decision -- these ICD-9
# codes mirror the D-code exclusion logic applied to ICD-10 data.
#
# Pattern: 3-digit prefix keys (e.g., "140", "162") for broad categories, plus
# 4-digit prefix keys (e.g., "2014") for Hodgkin lymphoma subcategory
# discrimination (NLPHL vs classical HL). Mirrors the C810/C81 4-char-before-3-char
# pattern in CANCER_SITE_MAP.
#
# Categories: Category strings match CANCER_SITE_MAP exactly to enable merging
# ICD-9 and ICD-10 summaries at the category level. Example: "Breast" (not
# "breast"), "Hodgkin Lymphoma (non-NLPHL)" (not "Classical HL").
#
# Source: ICD-9-CM Chapter 2 (Neoplasms) official structure from CMS.
#
# Entry count: 70 3-char entries (140-209) + 8 4-char entries (201.x subcategories)
# = 78 total entries
#
# WHY separate from CANCER_SITE_MAP: ICD-9 and ICD-10 use different code
# structures and granularities. Separate maps keep classification logic clean.
# classify_codes() in R/utils/utils_cancer.R checks both maps with proper
# priority cascade.
# ==============================================================================

ICD9_CANCER_SITE_MAP <- c(
  # --- Lip, Oral Cavity and Pharynx (140-149) ---
  "140" = "Lip, Oral Cavity and Pharynx",
  "141" = "Lip, Oral Cavity and Pharynx",
  "142" = "Lip, Oral Cavity and Pharynx",
  "143" = "Lip, Oral Cavity and Pharynx",
  "144" = "Lip, Oral Cavity and Pharynx",
  "145" = "Lip, Oral Cavity and Pharynx",
  "146" = "Lip, Oral Cavity and Pharynx",
  "147" = "Lip, Oral Cavity and Pharynx",
  "148" = "Lip, Oral Cavity and Pharynx",
  "149" = "Lip, Oral Cavity and Pharynx",

  # --- Digestive Organs (150-159) ---
  "150" = "Esophagus",
  "151" = "Stomach",
  "152" = "Small Intestine",
  "153" = "Colon",           # Colon
  "154" = "Rectum",          # Rectum/rectosigmoid/anus
  "155" = "Liver",           # Liver and intrahepatic bile ducts
  "156" = "Other Digestive", # Gallbladder and extrahepatic bile ducts
  "157" = "Pancreas",
  "158" = "Other Digestive", # Retroperitoneum and peritoneum
  "159" = "Other Digestive", # Other digestive, ill-defined

  # --- Respiratory and Intrathoracic (160-165) ---
  "160" = "Nasal Cavity, Middle Ear, Sinuses",
  "161" = "Larynx",
  "162" = "Lung and Bronchus",
  "163" = "Other Respiratory/Intrathoracic",  # Pleura
  "164" = "Other Respiratory/Intrathoracic",  # Thymus, heart, mediastinum
  "165" = "Other Respiratory/Intrathoracic",  # Other respiratory/intrathoracic
  # NOTE: ICD-9-CM codes 166-169 were never assigned (reserved gaps)

  # --- Bone, Connective Tissue, Skin, Breast (170-176) ---
  "170" = "Bone",
  "171" = "Soft Tissue",                      # Connective and other soft tissue
  "172" = "Melanoma of Skin",
  "173" = "Other Skin",                       # Other malignant neoplasm of skin
  "174" = "Breast",                           # Female breast
  "175" = "Breast",                           # Male breast
  "176" = "Kaposi Sarcoma",

  # --- Genitourinary Organs (179-189) ---
  "179" = "Corpus Uteri",                     # Uterus, unspecified
  "180" = "Cervix Uteri",
  "181" = "Other Female Genital",             # Placenta
  "182" = "Corpus Uteri",                     # Body of uterus
  "183" = "Ovary",                            # Ovary and other uterine adnexa
  "184" = "Other Female Genital",             # Other female genital
  "185" = "Prostate",
  "186" = "Testis",
  "187" = "Other Male Genital",               # Penis and other male genital
  "188" = "Bladder",
  "189" = "Kidney and Renal Pelvis",          # Kidney and other urinary

  # --- Other and Unspecified Sites (190-199) ---
  "190" = "Eye and Orbit",
  "191" = "Brain and CNS",
  "192" = "Brain and CNS",                    # Other nervous system
  "193" = "Thyroid",
  "194" = "Other Endocrine",                  # Other endocrine glands
  "195" = "Ill-Defined Sites",                # Other ill-defined sites
  "196" = "Lymph Nodes (Secondary)",          # Secondary/unspecified lymph nodes
  "197" = "Secondary - Respiratory/Digestive", # Secondary respiratory/digestive
  "198" = "Secondary - Other Sites",          # Secondary other sites
  "199" = "Unknown Primary Site",             # Unknown primary / disseminated

  # --- Lymphatic and Hematopoietic (200-209) ---
  "200" = "Non-Hodgkin Lymphoma",             # Lymphosarcoma and reticulosarcoma
  "202" = "Non-Hodgkin Lymphoma",             # Other lymphoid neoplasms

  # Hodgkin Lymphoma (201.x) with 4-char subcategory discrimination:
  # NOTE: 4-char keys (e.g., "2014") MUST be checked BEFORE 3-char key ("201")
  # in classify_codes() to enable NLPHL breakout. The function in
  # R/utils/utils_cancer.R handles priority via 4-tier cascade.
  "2014" = "NLPHL",                           # 201.4x lymphocytic-histiocytic predominance
  "2010" = "Hodgkin Lymphoma (non-NLPHL)",    # 201.0x paragranuloma (obsolete)
  "2011" = "Hodgkin Lymphoma (non-NLPHL)",    # 201.1x granuloma (obsolete)
  "2012" = "Hodgkin Lymphoma (non-NLPHL)",    # 201.2x sarcoma (obsolete)
  "2015" = "Hodgkin Lymphoma (non-NLPHL)",    # 201.5x nodular sclerosis
  "2016" = "Hodgkin Lymphoma (non-NLPHL)",    # 201.6x mixed cellularity
  "2017" = "Hodgkin Lymphoma (non-NLPHL)",    # 201.7x lymphocytic depletion
  "2019" = "Hodgkin Lymphoma (non-NLPHL)",    # 201.9x unspecified
  "201" = "Hodgkin Lymphoma (non-NLPHL)",     # 3-char fallback for any missed subcategory

  "203" = "Multiple Myeloma",                 # Multiple myeloma and immunoproliferative
  "204" = "Lymphoid Leukemia",
  "205" = "Myeloid and Monocytic Leukemia",   # Myeloid leukemia
  "206" = "Myeloid and Monocytic Leukemia",   # Monocytic leukemia
  "207" = "Other Leukemia",                   # Other specified leukemia
  "208" = "Other Leukemia",                   # Leukemia, unspecified cell type
  "209" = "Neuroendocrine Tumors"             # Neuroendocrine tumors
)

# ==============================================================================
# SECTION 5c: TIER HIERARCHY CONFIGURATION ----
# ==============================================================================
# Payer tier resolution hierarchy (per Amy Crisp framework).
# Lower rank = higher priority. Used for same-day, encounter-level, and
# date-level payer resolution in R/60-R/62.
#
# WHY this hierarchy order:
#   Medicaid > Medicare > Private > Other govt > Other > Self-pay >
#   Uninsured > Missing
#   - Medicaid has the most restrictive eligibility (strongest signal of
#     coverage status)
#   - Medicare indicates age 65+ or disability eligibility
#   - When a patient has multiple encounters on the same date with different
#     payers, we select the tier with the lowest rank (highest priority) as
#     the "true" payer
#
# WHY centralized here: Previously duplicated in R/60, R/61, R/62 identically.
# ==============================================================================

TIER_MAPPING <- list(
  Medicaid     = 1L,
  Medicare     = 2L,
  Private      = 3L,
  "Other govt" = 4L,
  Other        = 5L,
  "Self-pay"   = 6L,
  Uninsured    = 7L,
  Missing      = 8L
)

# ==============================================================================
# SECTION 5d: DEATH CAUSE CLASSIFICATION MAP ----
# ==============================================================================
# Maps 3-character ICD-10 prefixes to standardized cause-of-death categories.
# Based on WHO Mortality Database and CDC NCHS 113 Selected Causes groupings.
# Used by Phase 78 death data profiling and Gantt output generation.
#
# WHY 3-char prefixes: Matches CANCER_SITE_MAP pattern (D-06); balances
# specificity (too granular = 50+ cancer subcategories) with utility
# (too broad = "all cancer"). ~100 entries covering 30-40 categories.
#
# WHY separate constant: Follows AMC_PAYER_LOOKUP / CANCER_SITE_MAP pattern
# of top-level named vectors in R/00_config.R (D-07).
#
# WHY "Unknown or Unspecified": Makes missingness visible in output tables
# rather than silent NA (D-05). Applied when code is empty, invalid, or
# has no mapping in this vector.
#
# Sources:
# - WHO Mortality Database: https://platform.who.int/mortality
# - CDC NCHS 113 Selected Causes: https://ibis.doh.nm.gov/resource/ICDCodes.html

DEATH_CAUSE_MAP <- c(
  # === INFECTIOUS AND PARASITIC DISEASES (A00-B99) ===
  "A00" = "Cholera",
  "A01" = "Typhoid and Paratyphoid Fevers",
  "A15" = "Tuberculosis (Respiratory)",
  "A16" = "Tuberculosis (Respiratory)",
  "A17" = "Tuberculosis (Nervous System)",
  "A18" = "Tuberculosis (Other Organs)",
  "A19" = "Miliary Tuberculosis",
  "A40" = "Septicemia",
  "A41" = "Septicemia",
  "B15" = "Viral Hepatitis",
  "B16" = "Viral Hepatitis",
  "B17" = "Viral Hepatitis",
  "B18" = "Viral Hepatitis",
  "B19" = "Viral Hepatitis",
  "B20" = "HIV Disease",
  "B21" = "HIV Disease",
  "B22" = "HIV Disease",
  "B23" = "HIV Disease",
  "B24" = "HIV Disease",

  # === NEOPLASMS (C00-D48) ===
  # Digestive organs
  "C15" = "Esophageal Cancer",
  "C16" = "Stomach Cancer",
  "C17" = "Small Intestine Cancer",
  "C18" = "Colon Cancer",
  "C19" = "Colon Cancer",
  "C20" = "Rectal Cancer",
  "C21" = "Anal Cancer",
  "C22" = "Liver Cancer",
  "C23" = "Gallbladder Cancer",
  "C24" = "Biliary Tract Cancer",
  "C25" = "Pancreatic Cancer",

  # Respiratory
  "C33" = "Tracheal Cancer",
  "C34" = "Lung Cancer",

  # Bone and soft tissue
  "C40" = "Bone Cancer",
  "C41" = "Bone Cancer",
  "C45" = "Mesothelioma",
  "C46" = "Kaposi Sarcoma",
  "C47" = "Peripheral Nerve and Autonomic Nervous System Cancer",
  "C48" = "Retroperitoneal Cancer",
  "C49" = "Soft Tissue Cancer",

  # Skin
  "C43" = "Melanoma",
  "C44" = "Non-Melanoma Skin Cancer",

  # Breast and reproductive
  "C50" = "Breast Cancer",
  "C53" = "Cervical Cancer",
  "C54" = "Uterine Cancer",
  "C55" = "Uterine Cancer",
  "C56" = "Ovarian Cancer",
  "C57" = "Other Female Genital Cancer",
  "C61" = "Prostate Cancer",
  "C62" = "Testicular Cancer",

  # Urinary
  "C64" = "Kidney Cancer",
  "C65" = "Renal Pelvis Cancer",
  "C66" = "Ureter Cancer",
  "C67" = "Bladder Cancer",

  # CNS
  "C70" = "Meningeal Cancer",
  "C71" = "Brain Cancer",
  "C72" = "Spinal Cord Cancer",

  # Endocrine
  "C73" = "Thyroid Cancer",
  "C74" = "Adrenal Cancer",

  # Hematologic (matching CANCER_SITE_MAP categories)
  "C81" = "Hodgkin Lymphoma",
  "C82" = "Non-Hodgkin Lymphoma",
  "C83" = "Non-Hodgkin Lymphoma",
  "C84" = "Non-Hodgkin Lymphoma",
  "C85" = "Non-Hodgkin Lymphoma",
  "C86" = "Non-Hodgkin Lymphoma",
  "C88" = "Non-Hodgkin Lymphoma",
  "C90" = "Multiple Myeloma",
  "C91" = "Leukemia",
  "C92" = "Leukemia",
  "C93" = "Leukemia",
  "C94" = "Leukemia",
  "C95" = "Leukemia",
  "C96" = "Other Hematopoietic Cancer",

  # Other/unspecified neoplasms
  "D00" = "In Situ Neoplasms",
  "D01" = "In Situ Neoplasms",
  "D02" = "In Situ Neoplasms",
  "D03" = "In Situ Neoplasms",
  "D04" = "In Situ Neoplasms",
  "D05" = "In Situ Neoplasms",
  "D06" = "In Situ Neoplasms",
  "D07" = "In Situ Neoplasms",
  "D09" = "In Situ Neoplasms",

  # === BLOOD AND IMMUNE DISORDERS (D50-D89) ===
  "D50" = "Anemias",
  "D51" = "Anemias",
  "D52" = "Anemias",
  "D53" = "Anemias",
  "D60" = "Anemias",
  "D61" = "Anemias",
  "D62" = "Anemias",
  "D63" = "Anemias",
  "D64" = "Anemias",

  # === ENDOCRINE, NUTRITIONAL AND METABOLIC (E00-E88) ===
  "E10" = "Type 1 Diabetes Mellitus",
  "E11" = "Type 2 Diabetes Mellitus",
  "E13" = "Other Diabetes Mellitus",
  "E14" = "Diabetes Mellitus (Unspecified)",
  "E40" = "Malnutrition",
  "E41" = "Malnutrition",
  "E42" = "Malnutrition",
  "E43" = "Malnutrition",
  "E44" = "Malnutrition",
  "E46" = "Malnutrition",
  "E66" = "Obesity",

  # === MENTAL AND BEHAVIORAL DISORDERS (F00-F99) ===
  "F01" = "Dementia",
  "F02" = "Dementia",
  "F03" = "Dementia",
  "F10" = "Alcohol-Related Disorders",
  "F11" = "Opioid-Related Disorders",
  "F12" = "Cannabis-Related Disorders",
  "F14" = "Cocaine-Related Disorders",
  "F15" = "Stimulant-Related Disorders",
  "F19" = "Drug-Related Disorders",

  # === NERVOUS SYSTEM (G00-G98) ===
  "G20" = "Parkinson Disease",
  "G30" = "Alzheimer Disease",
  "G35" = "Multiple Sclerosis",
  "G40" = "Epilepsy",
  "G70" = "Myasthenia Gravis",

  # === CIRCULATORY DISEASES (I00-I99) ===
  "I10" = "Essential Hypertension",
  "I11" = "Hypertensive Heart Disease",
  "I12" = "Hypertensive Kidney Disease",
  "I13" = "Hypertensive Heart and Kidney Disease",
  "I20" = "Angina Pectoris",
  "I21" = "Acute Myocardial Infarction",
  "I22" = "Acute Myocardial Infarction",
  "I23" = "Acute Myocardial Infarction Complications",
  "I24" = "Acute Ischemic Heart Disease",
  "I25" = "Chronic Ischemic Heart Disease",
  "I26" = "Pulmonary Embolism",
  "I27" = "Pulmonary Heart Disease",
  "I42" = "Cardiomyopathy",
  "I44" = "Atrioventricular Block",
  "I45" = "Conduction Disorders",
  "I46" = "Cardiac Arrest",
  "I47" = "Paroxysmal Tachycardia",
  "I48" = "Atrial Fibrillation and Flutter",
  "I49" = "Other Cardiac Arrhythmias",
  "I50" = "Heart Failure",
  "I60" = "Hemorrhagic Stroke",
  "I61" = "Hemorrhagic Stroke",
  "I62" = "Hemorrhagic Stroke",
  "I63" = "Ischemic Stroke",
  "I64" = "Stroke (Unspecified)",
  "I67" = "Cerebrovascular Disease",
  "I70" = "Atherosclerosis",
  "I71" = "Aortic Aneurysm and Dissection",

  # === RESPIRATORY DISEASES (J00-J98) ===
  "J09" = "Influenza (Identified Virus)",
  "J10" = "Influenza (Identified Virus)",
  "J11" = "Influenza (Unidentified Virus)",
  "J12" = "Viral Pneumonia",
  "J13" = "Pneumococcal Pneumonia",
  "J14" = "Pneumonia (H. Influenzae)",
  "J15" = "Bacterial Pneumonia",
  "J16" = "Pneumonia (Other Organisms)",
  "J17" = "Pneumonia (Other Diseases)",
  "J18" = "Pneumonia (Unspecified)",
  "J40" = "Chronic Bronchitis",
  "J41" = "Chronic Bronchitis",
  "J42" = "Chronic Bronchitis",
  "J43" = "Emphysema",
  "J44" = "Chronic Obstructive Pulmonary Disease",
  "J45" = "Asthma",
  "J84" = "Interstitial Lung Disease",
  "J96" = "Respiratory Failure",

  # === DIGESTIVE DISEASES (K00-K93) ===
  "K25" = "Gastric Ulcer",
  "K26" = "Duodenal Ulcer",
  "K27" = "Peptic Ulcer",
  "K35" = "Acute Appendicitis",
  "K40" = "Inguinal Hernia",
  "K56" = "Intestinal Obstruction",
  "K70" = "Alcoholic Liver Disease",
  "K72" = "Hepatic Failure",
  "K73" = "Chronic Hepatitis",
  "K74" = "Liver Fibrosis and Cirrhosis",
  "K80" = "Cholelithiasis",
  "K85" = "Acute Pancreatitis",
  "K86" = "Chronic Pancreatitis",

  # === MUSCULOSKELETAL (M00-M99) ===
  "M80" = "Osteoporosis with Fracture",
  "M81" = "Osteoporosis without Fracture",

  # === GENITOURINARY DISEASES (N00-N99) ===
  "N17" = "Acute Kidney Failure",
  "N18" = "Chronic Kidney Disease",
  "N19" = "Kidney Failure (Unspecified)",
  "N40" = "Benign Prostatic Hyperplasia",

  # === PREGNANCY COMPLICATIONS (O00-O99) ===
  "O00" = "Pregnancy Complications",
  "O95" = "Obstetric Death",
  "O96" = "Obstetric Death",
  "O97" = "Obstetric Death",

  # === PERINATAL CONDITIONS (P00-P96) ===
  "P00" = "Perinatal Conditions",
  "P01" = "Perinatal Conditions",
  "P02" = "Perinatal Conditions",
  "P07" = "Prematurity",
  "P20" = "Perinatal Respiratory Disorders",
  "P21" = "Perinatal Respiratory Disorders",
  "P22" = "Perinatal Respiratory Disorders",
  "P36" = "Neonatal Sepsis",

  # === CONGENITAL MALFORMATIONS (Q00-Q99) ===
  "Q20" = "Congenital Heart Malformations",
  "Q21" = "Congenital Heart Malformations",
  "Q22" = "Congenital Heart Malformations",
  "Q23" = "Congenital Heart Malformations",
  "Q24" = "Congenital Heart Malformations",
  "Q25" = "Congenital Heart Malformations",

  # === SYMPTOMS AND ILL-DEFINED (R00-R99) ===
  "R54" = "Senility",
  "R99" = "Ill-Defined and Unknown Cause of Mortality",

  # === EXTERNAL CAUSES OF MORBIDITY (V01-Y89) ===
  # Transport accidents
  "V01" = "Transport Accident",
  "V02" = "Transport Accident",
  "V03" = "Transport Accident",
  "V04" = "Transport Accident",
  "V09" = "Transport Accident",
  "V12" = "Transport Accident",
  "V13" = "Transport Accident",
  "V19" = "Transport Accident",
  "V40" = "Transport Accident",
  "V41" = "Transport Accident",
  "V42" = "Transport Accident",
  "V43" = "Transport Accident",
  "V44" = "Transport Accident",
  "V45" = "Transport Accident",
  "V46" = "Transport Accident",
  "V47" = "Transport Accident",
  "V48" = "Transport Accident",
  "V49" = "Transport Accident",
  "V80" = "Transport Accident",
  "V87" = "Transport Accident",
  "V89" = "Transport Accident",

  # Falls
  "W00" = "Falls",
  "W01" = "Falls",
  "W06" = "Falls",
  "W07" = "Falls",
  "W08" = "Falls",
  "W09" = "Falls",
  "W10" = "Falls",
  "W11" = "Falls",
  "W12" = "Falls",
  "W13" = "Falls",
  "W14" = "Falls",
  "W15" = "Falls",
  "W16" = "Falls",
  "W17" = "Falls",
  "W18" = "Falls",
  "W19" = "Falls",

  # Accidental poisoning
  "X40" = "Accidental Poisoning",
  "X41" = "Accidental Poisoning",
  "X42" = "Accidental Poisoning",
  "X43" = "Accidental Poisoning",
  "X44" = "Accidental Poisoning",
  "X45" = "Accidental Poisoning",
  "X49" = "Accidental Poisoning",

  # Intentional self-harm
  "X60" = "Intentional Self-Harm",
  "X61" = "Intentional Self-Harm",
  "X62" = "Intentional Self-Harm",
  "X63" = "Intentional Self-Harm",
  "X64" = "Intentional Self-Harm",
  "X65" = "Intentional Self-Harm",
  "X66" = "Intentional Self-Harm",
  "X67" = "Intentional Self-Harm",
  "X68" = "Intentional Self-Harm",
  "X69" = "Intentional Self-Harm",
  "X70" = "Intentional Self-Harm",
  "X71" = "Intentional Self-Harm",
  "X72" = "Intentional Self-Harm",
  "X73" = "Intentional Self-Harm",
  "X74" = "Intentional Self-Harm",
  "X75" = "Intentional Self-Harm",
  "X76" = "Intentional Self-Harm",
  "X77" = "Intentional Self-Harm",
  "X78" = "Intentional Self-Harm",
  "X79" = "Intentional Self-Harm",
  "X80" = "Intentional Self-Harm",
  "X81" = "Intentional Self-Harm",
  "X82" = "Intentional Self-Harm",
  "X83" = "Intentional Self-Harm",
  "X84" = "Intentional Self-Harm",

  # Assault
  "X85" = "Assault",
  "X86" = "Assault",
  "X87" = "Assault",
  "X88" = "Assault",
  "X89" = "Assault",
  "X90" = "Assault",
  "X91" = "Assault",
  "X92" = "Assault",
  "X93" = "Assault",
  "X94" = "Assault",
  "X95" = "Assault",
  "X96" = "Assault",
  "X97" = "Assault",
  "X98" = "Assault",
  "X99" = "Assault",
  "Y00" = "Assault",
  "Y01" = "Assault",
  "Y02" = "Assault",
  "Y03" = "Assault",
  "Y04" = "Assault",
  "Y05" = "Assault",
  "Y06" = "Assault",
  "Y07" = "Assault",
  "Y08" = "Assault",
  "Y09" = "Assault",
  "Y87" = "Assault",

  # Other external causes
  "Y10" = "Event of Undetermined Intent",
  "Y11" = "Event of Undetermined Intent",
  "Y12" = "Event of Undetermined Intent",
  "Y13" = "Event of Undetermined Intent",
  "Y14" = "Event of Undetermined Intent",
  "Y15" = "Event of Undetermined Intent",
  "Y16" = "Event of Undetermined Intent",
  "Y17" = "Event of Undetermined Intent",
  "Y18" = "Event of Undetermined Intent",
  "Y19" = "Event of Undetermined Intent",
  "Y20" = "Event of Undetermined Intent",
  "Y21" = "Event of Undetermined Intent",
  "Y33" = "Event of Undetermined Intent",
  "Y34" = "Event of Undetermined Intent",

  # Complications of medical/surgical care
  "Y40" = "Complications of Medical Care",
  "Y41" = "Complications of Medical Care",
  "Y42" = "Complications of Medical Care",
  "Y43" = "Complications of Medical Care",
  "Y44" = "Complications of Medical Care",
  "Y83" = "Complications of Medical Care",
  "Y84" = "Complications of Medical Care",

  # === DEFAULT for unmapped codes ===
  "UNK" = "Unknown or Unspecified"
)

# ==============================================================================
# SECTION 5e: DRUG GROUPINGS ----
# ==============================================================================
# Treatment code groupings extracted from all_codes_resolved_next_tables.xlsx.
# Maps treatment codes (CPT/HCPCS/NDC/RXNORM/ICD-10-PCS) to treatment categories.
#
# WHY centralized: Phase 78 episode classification and Phase 79 frequency tables
# need these mappings. Avoids runtime xlsx dependency in downstream scripts.
# Follows AMC_PAYER_LOOKUP / CANCER_SITE_MAP pattern (named vector).
#
# Source: data/reference/all_codes_resolved_next_tables_v2.1.xlsx
# Extracted: Phase 77 (2026-06-02)
# Category counts as of Phase 219.5 (counted in R, 465 mappings): Chemotherapy 187, Radiation 15, SCT 36,
# Proton Therapy 4, Supportive Care 171, Immunotherapy 34 plus 18 codes of brentuximab / nivolumab /
# pembrolizumab that carry their own labels when DRUG_OWN_LABELS_SWITCH is on (52 immunotherapy-family codes).
# (The 183/49 counts of commit 896bf4b are out of date.) J9268 pentostatin was moved to Immunotherapy by
# mistake in 896bf4b and is restored to Chemotherapy here (GG 2026-12-18): Chemotherapy 186 -> 187,
# immunotherapy family 53 -> 52.
# ==============================================================================

DRUG_GROUPINGS <- c(
  # Chemotherapy (187 codes)
  "J9268" = "Chemotherapy",   # Pentostatin (restored from Immunotherapy, Phase 219.5, GG 2026-12-18)
  "J9354" = "Chemotherapy",
  "2001102" = "Chemotherapy",
  "J9017" = "Chemotherapy",
  "J9019" = "Chemotherapy",
  "J9021" = "Chemotherapy",
  "J9025" = "Chemotherapy",
  "J9030" = "Chemotherapy",
  "134547" = "Chemotherapy",
  "J9033" = "Chemotherapy",
  "J9034" = "Chemotherapy",
  "J9036" = "Chemotherapy",
  "J9058" = "Chemotherapy",
  "1114693" = "Chemotherapy",
  "1726097" = "Chemotherapy",
  "1726102" = "Chemotherapy",
  "1805001" = "Chemotherapy",
  "J9035" = "Chemotherapy",
  "1622" = "Chemotherapy",
  "1726673" = "Chemotherapy",
  "1726676" = "Chemotherapy",
  "308770" = "Chemotherapy",
  "308771" = "Chemotherapy",
  "J9039" = "Chemotherapy",
  "J9041" = "Chemotherapy",
  "J9043" = "Chemotherapy",
  "J9118" = "Chemotherapy",
  "597195" = "Chemotherapy",
  "686161" = "Chemotherapy",
  "J9045" = "Chemotherapy",
  "J9047" = "Chemotherapy",
  "2105" = "Chemotherapy",
  "309012" = "Chemotherapy",
  "J9050" = "Chemotherapy",
  "J9055" = "Chemotherapy",
  "205821" = "Chemotherapy",
  "2555" = "Chemotherapy",
  "309311" = "Chemotherapy",
  "J9060" = "Chemotherapy",
  "J9065" = "Chemotherapy",
  "J9057" = "Chemotherapy",
  "1437969" = "Chemotherapy",
  "1734917" = "Chemotherapy",
  "1734919" = "Chemotherapy",
  "1734921" = "Chemotherapy",
  "197550" = "Chemotherapy",
  "2568661" = "Chemotherapy",
  "3002" = "Chemotherapy",
  "637543" = "Chemotherapy",
  "J9070" = "Chemotherapy",
  "J9071" = "Chemotherapy",
  "J9073" = "Chemotherapy",
  "J9075" = "Chemotherapy",
  "J9098" = "Chemotherapy",
  "J9100" = "Chemotherapy",
  "1731338" = "Chemotherapy",
  "1731340" = "Chemotherapy",
  "309638" = "Chemotherapy",
  "3098" = "Chemotherapy",
  "J9145" = "Chemotherapy",
  "J9150" = "Chemotherapy",
  "J9171" = "Chemotherapy",
  "1191138" = "Chemotherapy",
  "1790097" = "Chemotherapy",
  "1790098" = "Chemotherapy",
  "1790099" = "Chemotherapy",
  "1790100" = "Chemotherapy",
  "1790103" = "Chemotherapy",
  "1790115" = "Chemotherapy",
  "1790127" = "Chemotherapy",
  "1790129" = "Chemotherapy",
  "1799305" = "Chemotherapy",
  "1799307" = "Chemotherapy",
  "J9321" = "Chemotherapy",
  "J9178" = "Chemotherapy",
  "J9179" = "Chemotherapy",
  "1734340" = "Chemotherapy",
  "197687" = "Chemotherapy",
  "206831" = "Chemotherapy",
  "226719" = "Chemotherapy",
  "310248" = "Chemotherapy",
  "4179" = "Chemotherapy",
  "J9181" = "Chemotherapy",
  "J9358" = "Chemotherapy",
  "J9200" = "Chemotherapy",
  "J9185" = "Chemotherapy",
  "J9190" = "Chemotherapy",
  "J9395" = "Chemotherapy",
  "1719000" = "Chemotherapy",
  "1719003" = "Chemotherapy",
  "1719013" = "Chemotherapy",
  "1720975" = "Chemotherapy",
  "1998783" = "Chemotherapy",
  "J9196" = "Chemotherapy",
  "J9201" = "Chemotherapy",
  "J9286" = "Chemotherapy",
  "J9202" = "Chemotherapy",
  "1791588" = "Chemotherapy",
  "1791591" = "Chemotherapy",
  "1791593" = "Chemotherapy",
  "1791597" = "Chemotherapy",
  "1791598" = "Chemotherapy",
  "310973" = "Chemotherapy",
  "5657" = "Chemotherapy",
  "J9208" = "Chemotherapy",
  "J9206" = "Chemotherapy",
  "J9207" = "Chemotherapy",
  "J9217" = "Chemotherapy",
  "J9218" = "Chemotherapy",
  "J9359" = "Chemotherapy",
  "J9223" = "Chemotherapy",
  "1437713" = "Chemotherapy",
  "J9230" = "Chemotherapy",
  "J9245" = "Chemotherapy",
  "J9246" = "Chemotherapy",
  "J9209" = "Chemotherapy",
  "105585" = "Chemotherapy",
  "105586" = "Chemotherapy",
  "105587" = "Chemotherapy",
  "1441411" = "Chemotherapy",
  "1541215" = "Chemotherapy",
  "1544388" = "Chemotherapy",
  "1544390" = "Chemotherapy",
  "1544398" = "Chemotherapy",
  "1655956" = "Chemotherapy",
  "1655959" = "Chemotherapy",
  "1655960" = "Chemotherapy",
  "1655968" = "Chemotherapy",
  "1921592" = "Chemotherapy",
  "1946772" = "Chemotherapy",
  "283510" = "Chemotherapy",
  "283511" = "Chemotherapy",
  "287734" = "Chemotherapy",
  "311625" = "Chemotherapy",
  "311627" = "Chemotherapy",
  "6851" = "Chemotherapy",
  "J9250" = "Chemotherapy",
  "J9260" = "Chemotherapy",
  "J9280" = "Chemotherapy",
  "J9293" = "Chemotherapy",
  "J9261" = "Chemotherapy",
  "J9999" = "Chemotherapy",
  "J9301" = "Chemotherapy",
  "J9302" = "Chemotherapy",
  "J9263" = "Chemotherapy",
  "J9264" = "Chemotherapy",
  "J9265" = "Chemotherapy",
  "J9267" = "Chemotherapy",
  "J9266" = "Chemotherapy",
  "J9304" = "Chemotherapy",
  "J9305" = "Chemotherapy",
  "J9306" = "Chemotherapy",
  "J9309" = "Chemotherapy",
  "J9307" = "Chemotherapy",
  "105604" = "Chemotherapy",
  "207588" = "Chemotherapy",
  "314167" = "Chemotherapy",
  "8702" = "Chemotherapy",
  "J9308" = "Chemotherapy",
  "J9310" = "Chemotherapy",
  "J9311" = "Chemotherapy",
  "J9312" = "Chemotherapy",
  "Q5115" = "Chemotherapy",  # Phase 200: Rituximab-abbs biosimilar
  "Q5119" = "Chemotherapy",  # Phase 200: Rituximab-pvvr biosimilar
  "Q5123" = "Chemotherapy",  # Phase 200: Rituximab-arrx biosimilar
  "J9315" = "Chemotherapy",
  "J9318" = "Chemotherapy", # Replaces J9315 (romidepsin, non-lyophilized)
  "J9319" = "Chemotherapy",
  "J9317" = "Chemotherapy",
  "J9349" = "Chemotherapy",
  "J9330" = "Chemotherapy",
  "J9340" = "Chemotherapy",
  "J9341" = "Chemotherapy", # Replaces J9340 (thiotepa/Tepylute)
  "J9351" = "Chemotherapy",
  "J9355" = "Chemotherapy",
  "11198" = "Chemotherapy",
  "239178" = "Chemotherapy",
  "11202" = "Chemotherapy",
  "1863343" = "Chemotherapy",
  "1863347" = "Chemotherapy",
  "1863349" = "Chemotherapy",
  "1863354" = "Chemotherapy",
  "1863355" = "Chemotherapy",
  "894900" = "Chemotherapy",
  "J9370" = "Chemotherapy",
  "J9371" = "Chemotherapy",
  "J9390" = "Chemotherapy",

  # Radiation (11 codes)
  "77417" = "Radiation",
  "77470" = "Radiation",
  "77421" = "Radiation",
  "77413" = "Radiation",
  "77418" = "Radiation",
  "77414" = "Radiation",
  "77416" = "Radiation",
  "77435" = "Radiation",
  "77431" = "Radiation",
  "77432" = "Radiation",
  "77408" = "Radiation",
  "77404" = "Radiation",
  "77387" = "Radiation", # Replaces 77421
  "77385" = "Radiation", # Replaces 77418
  "77412" = "Radiation", # Replaces 77413, 77414, 77416

  # Proton Therapy (4 codes) -- Phase 94: split from Radiation (D-07)
  "77520" = "Proton Therapy",
  "77522" = "Proton Therapy",
  "77523" = "Proton Therapy",
  "77525" = "Proton Therapy",

  # NOTE: 5 false-positive codes removed (v2.3 Phase 90, CLEAN-01):
  #   Z94.84 (transplant status), T86.5/T86.09 (transplant complications),
  #   Z48.290 (aftercare), HEMATOLOGIC_TRANSPLANT_AND_ENDOC (tumor registry flag)
  #   These are status/complication/aftercare codes, not procedures.
  #   Still used for cohort inclusion in R/10 has_sct() -- just no longer trigger episodes.

  # SCT (36 codes)
  "38241" = "SCT",
  "016" = "SCT",
  "30243Y0" = "SCT",
  "38240" = "SCT",
  "41.04" = "SCT",
  "0362" = "SCT",
  "30233Y0" = "SCT",
  "014" = "SCT",
  "41.05" = "SCT",
  "30243Y2" = "SCT",
  "0815" = "SCT",
  "30243Y3" = "SCT",
  "017" = "SCT",
  "38242" = "SCT",
  "30233Y2" = "SCT",
  "41.01" = "SCT",
  "41.03" = "SCT",
  "30243Y1" = "SCT",
  "30243C0" = "SCT",
  "30243G0" = "SCT",
  "30233Y1" = "SCT",
  "38230" = "SCT",
  "38232" = "SCT",
  "30233C0" = "SCT",
  "30243G2" = "SCT",
  "30233G0" = "SCT",
  "30233Y3" = "SCT",
  "38243" = "SCT",
  "41.07" = "SCT",
  "41.08" = "SCT",
  "30233X0" = "SCT",
  "30243G1" = "SCT",
  "30243G3" = "SCT",
  "30243U3" = "SCT",
  "30243X0" = "SCT",
  "41.06" = "SCT",

  # Immunotherapy family (52 codes: 34 plus 18 with own labels; J9268 pentostatin removed, Phase 219.5)
  # Checkpoint inhibitors and ADCs (moved from Chemotherapy)
  "J9022" = "Immunotherapy",   # Atezolizumab (anti-PD-L1)
  "J9119" = "Immunotherapy",   # Cemiplimab (anti-PD-1)
  "J9173" = "Immunotherapy",   # Durvalumab (anti-PD-L1)
  "J9204" = "Immunotherapy",   # Mogamulizumab (anti-CCR4)
  "J9228" = "Immunotherapy",   # Ipilimumab (anti-CTLA-4)
  # Pembrolizumab HCPCS — Phase 219.5: reclassified when DRUG_OWN_LABELS_SWITCH is on
  setNames(rep(if (DRUG_OWN_LABELS_SWITCH) PEMBROLIZUMAB_LABEL else "Immunotherapy",
               length(PEMBRO_HCPCS)), PEMBRO_HCPCS),
  # Brentuximab Vedotin RxNorm — Phase 219.5
  setNames(rep(if (DRUG_OWN_LABELS_SWITCH) BRENTUXIMAB_LABEL else "Immunotherapy",
               length(BV_RXNORM_CUIS)), BV_RXNORM_CUIS),
  # Nivolumab RxNorm — Phase 219.5
  setNames(rep(if (DRUG_OWN_LABELS_SWITCH) NIVOLUMAB_LABEL else "Immunotherapy",
               length(NIVO_RXNORM_CUIS)), NIVO_RXNORM_CUIS),
  # Pembrolizumab RxNorm — Phase 219.5
  setNames(rep(if (DRUG_OWN_LABELS_SWITCH) PEMBROLIZUMAB_LABEL else "Immunotherapy",
               length(PEMBRO_RXNORM_CUIS)), PEMBRO_RXNORM_CUIS),
  # Original Immunotherapy codes
  "1090823" = "Immunotherapy",
  "XW033E5" = "Immunotherapy",
  "1248142" = "Immunotherapy",
  "XW043B3" = "Immunotherapy",
  "XW043E5" = "Immunotherapy",
  "XW043C3" = "Immunotherapy",
  "XW033B3" = "Immunotherapy",
  "1313925" = "Immunotherapy",
  "1090824" = "Immunotherapy",
  "XW033H5" = "Immunotherapy",
  "XW033C3" = "Immunotherapy",
  "XW043P9" = "Immunotherapy",
  "891815" = "Immunotherapy",
  "891716" = "Immunotherapy",
  "XW033H6" = "Immunotherapy",
  "XW043H5" = "Immunotherapy",
  "XW033A3" = "Immunotherapy",
  "XW033C6" = "Immunotherapy",
  "XW033D6" = "Immunotherapy",
  "XW043A7" = "Immunotherapy",
  "XW043C6" = "Immunotherapy",
  "1094836" = "Immunotherapy",
  "891790" = "Immunotherapy",
  "1919507" = "Immunotherapy",
  "2479140" = "Immunotherapy",
  "1792780" = "Immunotherapy",
  "891793" = "Immunotherapy",
  # Immunotherapy encounter diagnosis codes
  "Z51.12" = "Immunotherapy", # Encounter for antineoplastic immunotherapy (ICD-10)
  "V58.12" = "Immunotherapy", # Encounter for antineoplastic immunotherapy (ICD-9)

  # Supportive Care (171 codes)
  "283504" = "Supportive Care",
  "104894" = "Supportive Care",
  "312086" = "Supportive Care",
  "312087" = "Supportive Care",
  "1812194" = "Supportive Care",
  "1740467" = "Supportive Care",
  "197582" = "Supportive Care",
  "198052" = "Supportive Care",
  "104896" = "Supportive Care",
  "1116927" = "Supportive Care",
  "1314133" = "Supportive Care",
  "104897" = "Supportive Care",
  "104895" = "Supportive Care",
  "1812095" = "Supportive Care",
  "876690" = "Supportive Care",
  "68442" = "Supportive Care",
  "309698" = "Supportive Care",
  "26225" = "Supportive Care",
  "1649944" = "Supportive Care",
  "205712" = "Supportive Care",
  "1731077" = "Supportive Care",
  "309696" = "Supportive Care",
  "2549331" = "Supportive Care",
  "727539" = "Supportive Care",
  "197581" = "Supportive Care",
  "1649963" = "Supportive Care",
  "876693" = "Supportive Care",
  "3264" = "Supportive Care",
  "727542" = "Supportive Care",
  "338036" = "Supportive Care",
  "1728055" = "Supportive Care",
  "240449" = "Supportive Care",
  "754508" = "Supportive Care",
  "727535" = "Supportive Care",
  "309686" = "Supportive Care",
  "26237" = "Supportive Care",
  "1649946" = "Supportive Care",
  "403811" = "Supportive Care",
  "1605074" = "Supportive Care",
  "403908" = "Supportive Care",
  "727544" = "Supportive Care",
  "197577" = "Supportive Care",
  "312085" = "Supportive Care",
  "2057209" = "Supportive Care",
  "404630" = "Supportive Care",
  "403810" = "Supportive Care",
  "197579" = "Supportive Care",
  "226343" = "Supportive Care",
  "309683" = "Supportive Care",
  "197583" = "Supportive Care",
  "1605066" = "Supportive Care",
  "310599" = "Supportive Care",
  "309679" = "Supportive Care",
  "208601" = "Supportive Care",
  "309680" = "Supportive Care",
  "1812079" = "Supportive Care",
  "358255" = "Supportive Care",
  "754509" = "Supportive Care",
  "403886" = "Supportive Care",
  "309692" = "Supportive Care",
  "309684" = "Supportive Care",
  "2057200" = "Supportive Care",
  "1649964" = "Supportive Care",
  "208591" = "Supportive Care",
  "2261802" = "Supportive Care",
  "242706" = "Supportive Care",
  "283838" = "Supportive Care",
  "1734399" = "Supportive Care",
  "197580" = "Supportive Care",
  "309682" = "Supportive Care",
  "1721684" = "Supportive Care",
  "2047591" = "Supportive Care",
  "205717" = "Supportive Care",
  "2463731" = "Supportive Care",
  "644088" = "Supportive Care",
  "2057218" = "Supportive Care",
  "727545" = "Supportive Care",
  "727537" = "Supportive Care",
  "105694" = "Supportive Care",
  "2549333" = "Supportive Care",
  "212447" = "Supportive Care",
  "2047600" = "Supportive Care",
  "755976" = "Supportive Care",
  "2057215" = "Supportive Care",
  "2048020" = "Supportive Care",
  "343033" = "Supportive Care",
  "240377" = "Supportive Care",
  "1605071" = "Supportive Care",
  "2469340" = "Supportive Care",
  "1490065" = "Supportive Care",
  "2102703" = "Supportive Care",
  "239998" = "Supportive Care",
  "208813" = "Supportive Care",
  "241999" = "Supportive Care",
  "730044" = "Supportive Care",
  "2057216" = "Supportive Care",
  "2102705" = "Supportive Care",
  "2048025" = "Supportive Care",
  "240912" = "Supportive Care",
  "2057212" = "Supportive Care",
  "825005" = "Supportive Care",
  "2469335" = "Supportive Care",
  "240000" = "Supportive Care",
  "404466" = "Supportive Care",
  "731179" = "Supportive Care",
  "205669" = "Supportive Care",
  "731174" = "Supportive Care",
  "239999" = "Supportive Care",
  "998032" = "Supportive Care",
  "2047621" = "Supportive Care",
  "404465" = "Supportive Care",
  "2260704" = "Supportive Care",
  "1728052" = "Supportive Care",
  "313947" = "Supportive Care",
  "2260709" = "Supportive Care",
  "208602" = "Supportive Care",
  "1442683" = "Supportive Care",
  "2595961" = "Supportive Care",
  "792710" = "Supportive Care",
  "1605075" = "Supportive Care",
  "731184" = "Supportive Care",
  "1947301" = "Supportive Care",
  "998033" = "Supportive Care",
  "1433771" = "Supportive Care",
  "2057205" = "Supportive Care",
  "731167" = "Supportive Care",
  "825003" = "Supportive Care",
  "1433768" = "Supportive Care",
  "2048018" = "Supportive Care",
  "2047612" = "Supportive Care",
  "731176" = "Supportive Care",
  "2463735" = "Supportive Care",
  "998035" = "Supportive Care",
  "70561" = "Supportive Care",
  "1442681" = "Supportive Care",
  "1998482" = "Supportive Care",
  "6316" = "Supportive Care",
  "759696" = "Supportive Care",
  "2047606" = "Supportive Care",
  "1605064" = "Supportive Care",
  "759697" = "Supportive Care",
  "2047623" = "Supportive Care",
  "205913" = "Supportive Care",
  "1995150" = "Supportive Care",
  "349275" = "Supportive Care",
  "847225" = "Supportive Care",
  "64695" = "Supportive Care",
  "349273" = "Supportive Care",
  "1998481" = "Supportive Care",
  "2101459" = "Supportive Care",
  "2469333" = "Supportive Care",
  "849115" = "Supportive Care",
  "901649" = "Supportive Care",
  "2056929" = "Supportive Care",
  "349274" = "Supportive Care",
  "1995155" = "Supportive Care",
  "731181" = "Supportive Care",
  "29225" = "Supportive Care",
  "357280" = "Supportive Care",
  "343040" = "Supportive Care",
  "6314" = "Supportive Care",
  "731227" = "Supportive Care",
  "105392" = "Supportive Care",
  "208588" = "Supportive Care",
  "1721690" = "Supportive Care",
  "1731082" = "Supportive Care",
  "795716" = "Supportive Care",
  "1728050" = "Supportive Care",
  "644278" = "Supportive Care",
  "213475" = "Supportive Care",
  "2101456" = "Supportive Care"
)

# Quick sanity check
message(paste0("Defined ", length(DRUG_GROUPINGS), " treatment code mappings across ", length(unique(DRUG_GROUPINGS)), " categories"))

# ==============================================================================
# SECTION 5c: QUESTIONABLE IMMUNOTHERAPY CODES (Phase 93) ----
# ==============================================================================
# Phase 93: Questionable immunotherapy codes (IMMU-01, IMMU-02)
# Maps code to confidence flag reason. 8 vitamin combos + 3 CAR-T = 11 total (D-08)
# Used by aggregate_immuno_confidence() in R/28 for any-positive episode aggregation
QUESTIONABLE_IMMUNO_CODES <- c(
  # Multivitamin codes misclassified as immunotherapy (D-06)
  "891815" = "questionable-vitamin",
  "891790" = "questionable-vitamin",
  "1090823" = "questionable-vitamin",
  "1313925" = "questionable-vitamin",
  "1248142" = "questionable-vitamin",
  "891716" = "questionable-vitamin",
  "1090824" = "questionable-vitamin",
  "891793" = "questionable-vitamin",
  # CAR-T codes with classification ambiguity (D-07)
  "2479140" = "questionable-CAR-T vs immunotherapy",
  "XW033C3" = "questionable-CAR-T vs immunotherapy",
  "XW043C3" = "questionable-CAR-T vs immunotherapy"
)

# ==============================================================================
# SECTION 5d: TREATMENT CODE SUB-CATEGORY MAP ----
# ==============================================================================
# Maps treatment codes to readable sub-category names (medication/procedure).
# Used by R/56 as Tier 2 lookup after xlsx reference and before code-type fallbacks.
#
# WHY centralized: Per D-07, follows AMC_PAYER_LOOKUP/CANCER_SITE_MAP/DRUG_GROUPINGS
# pattern. Supplements xlsx reference mappings for codes not covered in the
# all_codes_resolved_next_tables_v2.1.xlsx sheets.
#
# Sources:
#   - HCPCS J-codes: CMS HCPCS code descriptions (drug injection codes)
#   - RxNorm CUIs: RxNorm concept preferred terms (extracted from TREATMENT_CODES comments)
#   - CPT codes: Procedure descriptions from TREATMENT_CODES comments
#   - ICD procedure/DRG/revenue codes: Group-level labels (too granular for specific names)
#
# Phase 81 (2026-06-03)
# ==============================================================================

CODE_SUBCATEGORY_MAP <- c(
  # Chemotherapy HCPCS J-codes (medication names from HCPCS code descriptions)
  "J9000" = "Doxorubicin",
  "J9017" = "Arsenic Trioxide",
  "J9019" = "Asparaginase",
  "J9021" = "Asparaginase (Erwinia)",
  "J9022" = "Atezolizumab",
  "J9025" = "Azacitidine",
  "J9030" = "BCG Live (Intravesical)",
  "J9033" = "Bendamustine (Treanda)",
  "J9034" = "Bendamustine (Bendeka)",
  "J9035" = "Bevacizumab",
  "J9036" = "Busulfan",
  "J9039" = "Blinatumomab",
  "J9040" = "Bleomycin",
  "J9041" = "Bortezomib",
  "J9042" = "Brentuximab Vedotin",
  "J9043" = "Cabazitaxel",
  "J9045" = "Carboplatin",
  "J9047" = "Carfilzomib",
  "J9050" = "Carmustine",
  "J9055" = "Cetuximab",
  "J9057" = "Copanlisib",
  "J9058" = "Crizotinib",
  "J9060" = "Cisplatin",
  "J9065" = "Cladribine",
  "J9070" = "Cyclophosphamide (100mg)",
  "J9071" = "Cyclophosphamide (200mg)",
  "J9073" = "Cyclophosphamide (500mg)",
  "J9075" = "Cyclophosphamide (1g)",
  "J9098" = "Cytarabine",
  "J9100" = "Cytarabine (500mg)",
  "J9118" = "Calaspargase Pegol",
  "J9119" = "Cemiplimab",
  "J9130" = "Dacarbazine",
  "J9145" = "Daratumumab",
  "J9150" = "Daunorubicin",
  "J9171" = "Docetaxel",
  "J9173" = "Durvalumab",
  "J9178" = "Epirubicin",
  "J9179" = "Eribulin",
  "J9181" = "Etoposide",
  "J9185" = "Fludarabine",
  "J9190" = "Fluorouracil",
  "J9196" = "Gemcitabine",
  "J9200" = "Floxuridine",
  "J9201" = "Gemcitabine (200mg)",
  "J9202" = "Goserelin",
  "J9204" = "Mogamulizumab",
  "J9206" = "Irinotecan",
  "J9207" = "Ixabepilone",
  "J9208" = "Ifosfamide",
  "J9209" = "Mesna",
  "J9217" = "Leuprolide",
  "J9218" = "Lurbinectedin",
  "J9001" = "Doxorubicin",
  "J9223" = "Doxorubicin",
  "J9228" = "Ipilimumab",
  "J9230" = "Mechlorethamine",
  "J9245" = "Melphalan (IV)",
  "J9246" = "Melphalan (Oral)",
  "J9250" = "Methotrexate (Sodium)",
  "J9260" = "Methotrexate (50mg)",
  "J9261" = "Nelarabine",
  "J9263" = "Oxaliplatin",
  "J9264" = "Paclitaxel",
  "J9265" = "Paclitaxel (Protein-Bound)",
  "J9266" = "Pegaspargase",
  "J9267" = "Paclitaxel (Abraxane)",
  "J9268" = "Pentostatin",   # was "Pembrolizumab" (error since 896bf4b); Phase 219.5, GG 2026-12-18
  "J9271" = "Pembrolizumab (IV)",
  "J9280" = "Mitomycin",
  "J9286" = "Peginterferon Alfa-2b",
  "J9293" = "Mitoxantrone",
  "J9299" = "Nivolumab",
  "J9301" = "Obinutuzumab",
  "J9302" = "Ofatumumab",
  "J9303" = "Paclitaxel",
  "J9304" = "Pemetrexed (NOS)",
  "J9305" = "Pemetrexed (Alimta)",
  "J9306" = "Pertuzumab",
  "J9307" = "Pralatrexate",
  "J9308" = "Ramucirumab",
  "J9309" = "Polatuzumab Vedotin",
  "J9310" = "Rituximab",
  "J9311" = "Rituximab/Hyaluronidase",
  "J9312" = "Rituximab (Truxima)",
  "J9315" = "Romidepsin",
  "J9317" = "Sacituzumab Govitecan",
  "J9318" = "Romidepsin (non-lyophilized)",
  "J9319" = "Tafasitamab",
  "J9321" = "Etoposide (Oral)",
  "J9330" = "Temsirolimus",
  "J9340" = "Thiotepa",
  "J9341" = "Thiotepa (Tepylute)",
  "J9349" = "Trastuzumab/Hyaluronidase",
  "J9351" = "Topotecan",
  "J9354" = "Ado-Trastuzumab Emtansine",
  "J9355" = "Trastuzumab",
  "J9358" = "Fam-Trastuzumab Deruxtecan",
  "J9359" = "Loncastuximab Tesirine",
  "J9360" = "Vinblastine",
  "J9370" = "Vincristine (1mg)",
  "J9371" = "Vincristine (2mg)",
  "J9390" = "Vinorelbine",
  "J9395" = "Fulvestrant",
  "J9999" = "Antineoplastic Drug (NOS)",

  # Chemotherapy RxNorm codes (base drug names from inline comments)
  "3639" = "Doxorubicin",
  "11213" = "Bleomycin",
  "67228" = "Vinblastine",
  "3946" = "Dacarbazine",
  "239178" = "Vinblastine",
  "1657195" = "Nivolumab",
  "1791591" = "Ifosfamide",
  "207588" = "Procarbazine",
  "1991412" = "Nivolumab",
  "134547" = "Bendamustine",
  "1799305" = "Doxorubicin",
  "1147327" = "Brentuximab Vedotin",
  "1657750" = "Pembrolizumab",
  "105585" = "Methotrexate",
  "1863354" = "Vincristine",
  "1790115" = "Doxorubicin (Liposomal)",
  "1655960" = "Methotrexate",
  "1791598" = "Ifosfamide",
  "1946772" = "Methotrexate",
  "3098" = "Dacarbazine",
  "1147324" = "Brentuximab Vedotin",
  "311627" = "Methotrexate",
  "1734921" = "Cyclophosphamide",
  "2105" = "Carmustine",
  "11198" = "Vinblastine",
  "1114693" = "Bendamustine",
  "105587" = "Methotrexate",
  "1544390" = "Methotrexate",
  "1657196" = "Nivolumab",
  "1657751" = "Pembrolizumab",
  "1726673" = "Bleomycin",
  "1790099" = "Doxorubicin",
  "1734919" = "Cyclophosphamide",
  "894900" = "Vincristine",
  "637543" = "Cyclophosphamide",
  "1597876" = "Nivolumab",
  "314167" = "Procarbazine",
  "1734340" = "Etoposide",
  "205821" = "Cisplatin",
  "1147323" = "Brentuximab Vedotin",
  "1790100" = "Doxorubicin",
  "686161" = "Carboplatin",
  "1863347" = "Vincristine",
  "1657749" = "Pembrolizumab",
  "1655959" = "Methotrexate",
  "1437969" = "Cyclophosphamide",
  "1622" = "Bleomycin",
  "105604" = "Procarbazine",
  "310248" = "Etoposide",
  "1863343" = "Vincristine",
  "226719" = "Etoposide",
  "1998783" = "Gemcitabine",
  "1657192" = "Nivolumab",
  "1790098" = "Doxorubicin",
  "2555" = "Cisplatin",
  "105586" = "Methotrexate",
  "1921592" = "Methotrexate",
  "2001102" = "Doxorubicin",
  "309012" = "Carmustine",
  "287734" = "Methotrexate",
  "308770" = "Bleomycin",
  "8702" = "Procarbazine",
  "3002" = "Cyclophosphamide",
  "311625" = "Methotrexate",
  "1657190" = "Nivolumab",
  "1790129" = "Doxorubicin (Liposomal)",
  "308771" = "Bleomycin",
  "1726676" = "Bleomycin",
  "197550" = "Cyclophosphamide",
  "1441411" = "Methotrexate",
  "283511" = "Methotrexate",
  "197687" = "Etoposide",
  "206831" = "Etoposide",
  "4179" = "Etoposide",
  "1719000" = "Fluorouracil",
  "1191138" = "Docetaxel",
  "1790097" = "Doxorubicin",
  "1731338" = "Cytarabine",
  "1731340" = "Dacarbazine",
  "309638" = "Dacarbazine",

  # Radiation CPT codes (procedure descriptions)
  "77261" = "Radiation Planning (Simple)",
  "77262" = "Radiation Planning (Intermediate)",
  "77263" = "Radiation Planning (Complex)",
  "77280" = "Radiation Simulation (Simple)",
  "77285" = "Radiation Simulation (Intermediate)",
  "77290" = "Radiation Simulation (Complex)",
  "77293" = "Respiratory Motion Management",
  "77295" = "3D Radiotherapy Plan",
  "77300" = "Radiation Dosimetry",
  "77301" = "IMRT Plan",
  "77306" = "Teletherapy Isodose (Simple)",
  "77307" = "Teletherapy Isodose (Complex)",
  "77310" = "Brachytherapy Isodose (Simple)",
  "77315" = "Brachytherapy Isodose (Complex)",
  "77316" = "Brachytherapy Plan (Simple)",
  "77318" = "Brachytherapy Plan (Complex)",
  "77321" = "Special Teletherapy Port",
  "77331" = "Special Dosimetry",
  "77332" = "Treatment Devices (Simple)",
  "77333" = "Treatment Devices (Intermediate)",
  "77334" = "Treatment Devices (Complex)",
  "77336" = "Medical Physics Consult",
  "77338" = "Multi-leaf Collimator Design",
  "77370" = "Medical Physics Consult (Special)",
  "77371" = "SRS (Gamma Knife)",
  "77372" = "SRS (Linac)",
  "77373" = "SBRT Delivery",
  "77385" = "IMRT Delivery (Simple)",
  "77386" = "IMRT Delivery (Complex)",
  "77387" = "Image Guidance (IGRT)",
  "77399" = "Radiation Delivery (Unlisted)",
  "77401" = "Surface Radiation Delivery",
  "77402" = "Radiation Delivery (Intermediate)",
  "77404" = "Radiation Delivery (6-10 MeV)",
  "77407" = "Radiation Delivery (Simple)",
  "77408" = "Radiation Delivery (2 Areas)",
  "77412" = "Radiation Delivery (Complex)",
  "77413" = "Radiation Delivery (3+ Areas, 6-10 MeV)",
  "77414" = "Radiation Delivery (3+ Areas, 11-19 MeV)",
  "77416" = "Radiation Delivery (3+ Areas, 20+ MeV)",
  "77417" = "Portal Imaging",
  "77418" = "IMRT Delivery (Legacy)",
  "77421" = "Stereoscopic X-ray Guidance",
  "77427" = "Radiation Treatment Management",
  "77431" = "Radiation Management (End-of-Course)",
  "77432" = "Stereotactic Cranial Management",
  "77435" = "SBRT Management",
  "77470" = "Special Radiation (TBI)",
  "77520" = "Proton Beam (Simple)",
  "77522" = "Proton Beam (Simple w/ Compensation)",
  "77523" = "Proton Beam (Intermediate)",
  "77525" = "Proton Beam (Complex)",
  "77605" = "Deep Hyperthermia",
  "77750" = "Brachytherapy (Radioelement)",
  "77763" = "Brachytherapy (Interstitial, Complex)",
  "77768" = "Brachytherapy (Intracavitary)",
  "77770" = "HDR Brachytherapy (1 Channel)",
  "77771" = "HDR Brachytherapy (2-12 Channels)",
  "77772" = "HDR Brachytherapy (12+ Channels)",
  "77785" = "Remote Afterloading Brachytherapy",
  "G6012" = "3D Conformal (Intermediate)",
  "G6013" = "3D Conformal (Complex)",
  "G6015" = "IMRT (Complex)",

  # SCT CPT/HCPCS codes
  "38230" = "Bone Marrow Harvesting",
  "38232" = "Bone Marrow Harvesting (Autologous)",
  "38240" = "Allogeneic HPC Transplantation",
  "38241" = "Autologous HPC Transplantation",
  "38242" = "Donor Lymphocyte Infusion (DLI)",
  "38243" = "Allogeneic HPC Boost",
  "S2140" = "Cord Blood Harvesting (Allogeneic)",
  "S2142" = "Cord Blood Transplantation",
  "S2150" = "Stem Cell Transplant (Allogeneic/Autologous)",

  # SCT RxNorm codes
  "1740865" = "Fludarabine",
  "253113" = "Busulfan",
  "1660004" = "Thiotepa",
  "284425" = "Busulfan (Busulfex)",
  "197919" = "Melphalan",
  "876399" = "Melphalan (Alkeran)",
  "1740864" = "Fludarabine",
  "311487" = "Melphalan",

  # Immunotherapy RxNorm codes
  "1094836" = "Ipilimumab",
  "891815" = "Multivitamin (Immunotherapy)",
  "891790" = "Multivitamin (Immunotherapy)",
  "1919507" = "Durvalumab",
  "1090823" = "Multivitamin (Immunotherapy)",
  "1313925" = "Multivitamin (Immunotherapy)",
  "1248142" = "Multivitamin (Immunotherapy)",
  "891716" = "Multivitamin (Immunotherapy)",
  "2479140" = "Lisocabtagene Maraleucel (CAR-T)",
  "1792780" = "Atezolizumab",
  "1090824" = "Multivitamin (Immunotherapy)",
  "891793" = "Multivitamin (Immunotherapy)",

  # DRG codes (group-level labels)
  "016" = "Autologous Bone Marrow Transplant (DRG)",
  "014" = "Allogeneic Bone Marrow Transplant (DRG)",
  "017" = "Bone Marrow Transplant w/ CC/MCC (DRG)",
  "018" = "Chimeric Antigen Receptor T-cell (DRG)",
  "837" = "Chemotherapy w/o Acute Leukemia (MCC)",
  "838" = "Chemotherapy w/o Acute Leukemia (CC)",
  "839" = "Chemotherapy w/o Acute Leukemia",
  "846" = "Chemotherapy w/ Hematologic Malignancy (MCC)",
  "847" = "Chemotherapy w/ Hematologic Malignancy (CC)",
  "848" = "Chemotherapy w/ Hematologic Malignancy",
  "849" = "Radiotherapy (DRG)",

  # Revenue codes (group-level labels)
  "0331" = "Chemotherapy (Injected)",
  "0332" = "Chemotherapy (Oral)",
  "0335" = "Chemotherapy (IV Push)",
  "0330" = "Therapeutic Radiology",
  "0333" = "Radiation Therapy",
  "0362" = "Organ Transplant (Includes SCT)",
  "0815" = "Allogeneic Stem Cell Acquisition",

  # ICD-9 procedure codes (group-level labels)
  "99.25" = "Chemo Injection/Infusion (ICD-9)",
  "99.28" = "Immunotherapy Infusion (ICD-9)",
  "41.00" = "Bone Marrow Transplant (NOS)",
  "41.01" = "Autologous BMT (No Purging)",
  "41.02" = "Allogeneic BMT (With Purging)",
  "41.03" = "Allogeneic BMT (No Purging)",
  "41.04" = "Autologous HPC (No Purging)",
  "41.05" = "Allogeneic HPC (No Purging)",
  "41.06" = "Cord Blood Transplant",
  "41.07" = "Autologous HPC (With Purging)",
  "41.08" = "Allogeneic HPC (With Purging)",
  "41.09" = "Autologous BMT (With Purging)",
  "92.20" = "Liquid Brachytherapy",
  "92.21" = "Superficial Radiation",
  "92.22" = "Orthovoltage Radiation",
  "92.23" = "Radioisotopic Teleradiotherapy",
  "92.24" = "Teleradiotherapy (Photons)",
  "92.25" = "Teleradiotherapy (Electrons)",
  "92.26" = "Teleradiotherapy (Particulate)",
  "92.27" = "Radioactive Element Implant",
  "92.29" = "Radiotherapy (Other)",
  "92.30" = "Stereotactic Radiosurgery (NOS)",
  "92.31" = "Single Source Photon Radiosurgery",
  "92.32" = "Multi-source Photon Radiosurgery (Gamma Knife)",
  "92.33" = "Particulate Radiosurgery",
  "92.41" = "Intra-operative Electron Radiation (IERT)",

  # ICD-10 encounter diagnosis codes
  "Z51.11" = "Chemotherapy Encounter",
  "Z51.12" = "Immunotherapy Encounter",
  "V58.11" = "Chemotherapy Encounter (ICD-9)",
  "V58.12" = "Immunotherapy Encounter (ICD-9)",
  "Z51.0" = "Radiation Encounter",
  "V58.0" = "Radiation Encounter (ICD-9)"
)

# Quick sanity check
message(paste0("Defined ", length(CODE_SUBCATEGORY_MAP), " code-to-subcategory mappings"))

# glue is used in MEDICATION_LOOKUP and downstream in utils/ — load before first use
library(glue)

# ==============================================================================
# Reference Excel Path (Phase 114)
# ==============================================================================
# Canonical path for the treatment reference Excel used by R/36, R/56, R/57, R/58.
# Centralizing here per D-09 so all scripts share the same path.
# ==============================================================================

REFERENCE_XLSX <- file.path("data", "reference", "all_codes_resolved_next_tables_v2.1.xlsx")

# ==============================================================================
# MEDICATION_LOOKUP -- Reference Excel Medication Names (Phase 114)
# ==============================================================================
# Maps treatment codes to canonical medication names from the Medication column
# (column 3) of all_codes_resolved_next_tables_v2.1.xlsx.
#
# Per D-02: Use Medication column only (not route, dosage, or full description).
# Per D-04: This is the authoritative source for drug names.
# Per D-06: Apply str_to_title + str_trim normalization for consistency.
#
# Used by:
#   R/26 (fill blank drug_names at detail grain)
#   R/42 (highest-priority code description source)
#   R/79 (standalone drug name consistency audit)
#
# Phase 114 (2026-06-24)
# ==============================================================================

MEDICATION_LOOKUP <- local({
  if (!file.exists(REFERENCE_XLSX)) {
    warning(glue("[R/00_config] Reference Excel not found: {REFERENCE_XLSX}. MEDICATION_LOOKUP will be empty."))
    return(setNames(character(0), character(0)))
  }

  ref_wb <- openxlsx2::wb_load(REFERENCE_XLSX)

  # Extract code -> medication from all 5 sheets (column 1 = code, column 3 = Medication)
  sheets <- c("Chemotherapy", "Radiation", "SCT", "Immunotherapy", "Supportive Care")
  all_meds <- character(0)

  # Phase 131 addendum: Supportive Care's col G ("Normalized Meaning") is written
  # by Phase 120's R/105 with real ingredient names (reusing that output here is
  # preferred over re-deriving Supportive Care names via the new Phase 131
  # fallback normalizer, per CONTEXT.md's post-research decision). Degrades
  # gracefully to column 3 when col G is absent (confirmed the current case in
  # this repo's copy of the reference Excel -- R/105 has not yet materialized it).
  for (sheet_name in sheets) {
    sheet_df <- openxlsx2::wb_to_df(ref_wb, sheet = sheet_name, start_row = 2)
    med_col <- if (sheet_name == "Supportive Care" && ncol(sheet_df) >= 7) 7L else 3L
    sheet_map <- setNames(as.character(sheet_df[[med_col]]), as.character(sheet_df[[1]]))
    sheet_map <- sheet_map[!is.na(names(sheet_map)) & !is.na(sheet_map)]
    all_meds <- c(all_meds, sheet_map)
  }

  # Deduplicate (first occurrence wins if same code in multiple sheets)
  all_meds <- all_meds[!duplicated(names(all_meds))]

  # Normalize per D-06: title case + trim, preserve common abbreviations
  normalize_med <- function(name) {
    name <- stringr::str_trim(name)
    name <- stringr::str_to_title(name)
    # Preserve common medical abbreviations
    name <- stringr::str_replace_all(name, "\\bHcl\\b", "HCl")
    name <- stringr::str_replace_all(name, "\\bIv\\b", "IV")
    name <- stringr::str_replace_all(name, "\\bImrt\\b", "IMRT")
    name <- stringr::str_replace_all(name, "\\bNos\\b", "NOS")
    name <- stringr::str_replace_all(name, "\\bHpc\\b", "HPC")
    name <- stringr::str_replace_all(name, "\\bDli\\b", "DLI")
    name <- stringr::str_replace_all(name, "\\bSbrt\\b", "SBRT")
    name <- stringr::str_replace_all(name, "\\bCar-t\\b", "CAR-T")
    name <- stringr::str_replace_all(name, "\\s+", " ")
    name
  }

  all_meds <- sapply(all_meds, normalize_med, USE.NAMES = TRUE)

  # Filter out entries where column 3 is a code-type label, not a drug name.
  # Some sheets (Radiation, SCT) store code_type in column 3 instead of medication.
  code_type_labels <- c("cpt", "cpt/hcpcs", "hcpcs", "drg", "icd-10-pcs",
                         "icd-10-cm", "icd-9-cm", "icd-9-cm vol3", "rxnorm", "revenue")
  is_code_type <- tolower(all_meds) %in% code_type_labels
  if (any(is_code_type)) {
    n_dropped <- sum(is_code_type)
    message(glue("  MEDICATION_LOOKUP: dropped {n_dropped} entries where column 3 is a code type, not a drug name"))
    all_meds <- all_meds[!is_code_type]
  }

  return(all_meds)
})

message(glue("  MEDICATION_LOOKUP: {length(MEDICATION_LOOKUP)} medication names from reference Excel"))

# Supplement: J-codes not in reference Excel but identifiable via HCPCS
# J9000 = Doxorubicin HCl (Adriamycin), J9001 = Doxorubicin HCl (liposomal/Doxil)
# Both collapse to "Doxorubicin" via DRUG_NAME_ALIASES (Phase 164, D-1/D-3).
MEDICATION_LOOKUP_JCODE_SUPPLEMENT <- c(
  "J9000" = "Doxorubicin",
  "J9001" = "Doxorubicin",
  "J9040" = "Bleomycin",
  "J9042" = "Brentuximab Vedotin",
  "J9130" = "Dacarbazine",
  "J9268" = "Pentostatin",   # Phase 219.5: HCPCS J9268 = pentostatin 10 mg (not pembrolizumab)
  "J9299" = "Nivolumab",
  "J9360" = "Vinblastine Sulfate",
  "Q5115" = "Rituximab",   # Phase 200: Truxima biosimilar
  "Q5119" = "Rituximab",   # Phase 200: Ruxience biosimilar
  "Q5123" = "Rituximab",   # Phase 200: Riabni biosimilar
  "J8610" = "Methotrexate", # Phase 200: methotrexate oral
  # Rituximab RxNorm CUIs (moved to chemo_rxnorm per D-200-R1; add if not in RxNorm name cache)
  "121191"  = "Rituximab",
  "1719312" = "Rituximab",
  "2049106" = "Rituximab",
  # Phase 200: immunotherapy RxNorm CUIs with no MEDICATION_LOOKUP / RxNorm-cache name
  # (check_immuno_fix_preview.R 2026-11-12 showed drug=NA for these four)
  "1094836" = "Ipilimumab",
  "1792780" = "Atezolizumab",
  "1919507" = "Durvalumab",
  "2479140" = "Lisocabtagene Maraleucel"
)

# Merge supplement (don't overwrite existing entries)
new_codes <- setdiff(names(MEDICATION_LOOKUP_JCODE_SUPPLEMENT), names(MEDICATION_LOOKUP))
MEDICATION_LOOKUP <- c(MEDICATION_LOOKUP, MEDICATION_LOOKUP_JCODE_SUPPLEMENT[new_codes])
# Phase 219.5 (GG 2026-12-18): J9268 is pentostatin. Forced (not "fill if missing") so a reference-Excel
# entry naming it pembrolizumab cannot reach drug_name. The Excel was not opened; if it already says
# Pentostatin this is a no-op.
MEDICATION_LOOKUP[["J9268"]] <- "Pentostatin"
message(glue("  MEDICATION_LOOKUP supplement: {length(new_codes)} J-codes added ({paste(new_codes, collapse = ', ')})"))

# ==============================================================================
# DRUG_NAME_ALIASES -- canonical drug-name collapsing (quick 260709-iyh)
# ==============================================================================
# WHY: the same drug can enter drug_names under different names from two sources
# (MEDICATION_LOOKUP from the reference Excel vs the R/27 RxNorm cache), producing
# duplicate tokens on one episode. This map collapses same-drug variants to ONE
# canonical display name so the drug_names union in R/26 dedups them.
# Keys are lowercased match forms.
#
# DOXORUBICIN NOTE (Phase 164, D-1/D-3): All brand names (Adriamycin, Adriamycin
# PFS, Adriamycin RDF), salt forms (Doxorubicin HCl, Doxorubicin Hydrochloride),
# and liposomal variants (Doxil, Caelyx, Liposomal Doxorubicin, Doxorubicin
# Liposomal, Doxorubicin HCl Liposome) collapse to the bare generic "Doxorubicin".
# D-3 resolved option (b): liposomal is NOT kept distinct in Gantt labels.
DRUG_NAME_ALIASES <- c(
  # ── Doxorubicin: brand, salt, and liposomal variants → bare generic ──────
  # (Phase 164, D-1 canonical form, D-3 liposomal collapse)
  "adriamycin"                    = "Doxorubicin",
  "adriamycin pfs"                = "Doxorubicin",
  "adriamycin rdf"                = "Doxorubicin",
  "doxorubicin"                   = "Doxorubicin",
  "doxorubicin hcl"               = "Doxorubicin",
  "doxorubicin hydrochloride"     = "Doxorubicin",
  "doxil"                         = "Doxorubicin",
  "caelyx"                        = "Doxorubicin",
  "liposomal doxorubicin"         = "Doxorubicin",
  "doxorubicin liposomal"         = "Doxorubicin",
  "doxorubicin hcl liposome"      = "Doxorubicin",
  "doxorubicin (liposomal)"       = "Doxorubicin",
  # ABVD-regimen salt/acid variants (Phase 142, EP-DEDUP-01).
  # RxNorm resolution (R/27) sometimes yields "Vinblastine Sulfate" while
  # MEDICATION_LOOKUP (via J9360/67228/11198) yields "Vinblastine".
  # Collapse salt -> base (canonical is the base form in MEDICATION_LOOKUP).
  # Audit (2026-08-14, §0a from treatment_episode_detail.rds): only vinblastine has
  # a duplicate pair in the output. Vincristine Sulfate, Vinorelbine Tartrate,
  # Fludarabine Phosphate, Bleomycin, and Dacarbazine all appear as single tokens —
  # no aliases needed for those (one form only reaches the output).
  "vinblastine sulfate"           = "Vinblastine",
  # Supportive-care single-agent brand -> generic aliases (Phase 120, SUPCARE-04).
  # These feed the R/105 rule-based fallback when RxNav cannot resolve a code.
  # Only SINGLE-INGREDIENT brands live here; combination brands (Ciprodex,
  # Tobradex, Maxitrol, Maxidex, AK-Trol, Poly-Dex) are intentionally omitted —
  # the RxNav IN combo path in R/105 emits their sorted "/"-joined label instead.
  "zofran"     = "ondansetron",
  "zuplenz"    = "ondansetron",
  "decadron"   = "dexamethasone",
  "dexpak"     = "dexamethasone",
  "taperdex"   = "dexamethasone",
  "taperpak"   = "dexamethasone",
  "baycadron"  = "dexamethasone",
  "emend"      = "aprepitant",
  "cinvanti"   = "aprepitant",
  "neulasta"   = "pegfilgrastim",
  "fulphila"   = "pegfilgrastim",
  "udenyca"    = "pegfilgrastim",
  "ziextenzo"  = "pegfilgrastim",
  "nyvepria"   = "pegfilgrastim",
  "neupogen"   = "filgrastim",
  "zarxio"     = "filgrastim",
  "nivestym"   = "filgrastim",
  "granix"     = "filgrastim",
  "procrit"    = "epoetin alfa",
  "retacrit"   = "epoetin alfa",
  "aranesp"    = "darbepoetin alfa",
  # Phase 200: immunotherapy / rituximab / methotrexate brand and case variants -> one
  # canonical token, so Gantt drug_names and regimen labels count each drug once
  # (check_immuno_fix_preview.R 2026-11-12: code 1147324 resolved to "Adcetris").
  # Canonical forms match the existing drug_names tokens.
  "adcetris"                     = "Brentuximab Vedotin",
  "brentuximab"                  = "Brentuximab Vedotin",
  "brentuximab vedotin"          = "Brentuximab Vedotin",
  "opdivo"                       = "Nivolumab",
  "nivolumab"                    = "Nivolumab",
  "keytruda"                     = "Pembrolizumab",
  "pembrolizumab"                = "Pembrolizumab",
  "yervoy"                       = "Ipilimumab",
  "ipilimumab"                   = "Ipilimumab",
  "imfinzi"                      = "Durvalumab",
  "durvalumab"                   = "Durvalumab",
  "tecentriq"                    = "Atezolizumab",
  "atezolizumab"                 = "Atezolizumab",
  "breyanzi"                     = "Lisocabtagene Maraleucel",
  "lisocabtagene maraleucel"     = "Lisocabtagene Maraleucel",
  # Rituximab: all products collapse to one token (D-200-R1: all rituximab = Chemotherapy)
  "rituximab"                    = "Rituximab",
  "rituxan"                      = "Rituximab",
  "rituxan hycela"               = "Rituximab",
  "rituximab/hyaluronidase"      = "Rituximab",
  "rituximab and hyaluronidase"  = "Rituximab",
  "truxima"                      = "Rituximab",
  "rituximab-abbs"               = "Rituximab",
  "ruxience"                     = "Rituximab",
  "rituximab-pvvr"               = "Rituximab",
  "riabni"                       = "Rituximab",
  "rituximab-arrx"               = "Rituximab",
  "rituximab (truxima)"          = "Rituximab",
  # Methotrexate: salt and brand forms
  "methotrexate"                 = "Methotrexate",
  "methotrexate sodium"          = "Methotrexate",
  "trexall"                      = "Methotrexate",
  "otrexup"                      = "Methotrexate",
  "rasuvo"                       = "Methotrexate",
  "xatmep"                       = "Methotrexate",
  "jylamvo"                      = "Methotrexate",
  "rheumatrex"                   = "Methotrexate"
)

# canonicalize_drug_name(): vectorized, NA-safe, case-insensitive alias lookup.
# Returns the canonical name when the trimmed/lowercased input matches an alias
# key; otherwise returns the input unchanged.
canonicalize_drug_name <- function(x) {
  key <- tolower(stringr::str_trim(x))
  hit <- DRUG_NAME_ALIASES[key]
  out <- unname(ifelse(!is.na(hit), unname(hit), x))
  out[is.na(x)] <- NA_character_
  out
}

# Apply to MEDICATION_LOOKUP (preserve code-key names) so the reference-Excel side
# emits the same canonical form as the R/27 side.
MEDICATION_LOOKUP <- setNames(canonicalize_drug_name(unname(MEDICATION_LOOKUP)), names(MEDICATION_LOOKUP))
message(glue("  DRUG_NAME_ALIASES: {length(DRUG_NAME_ALIASES)} canonical aliases applied to MEDICATION_LOOKUP"))

# SUPPORTIVE_CARE_NAMES (Phase 204 fix): lowercased canonical names of supportive-care
# drugs (G-CSF, antiemetics, ESAs, steroids). Excluded from MED_ADMIN name-based
# treatment capture. Union of (a) MEDICATION_LOOKUP names for codes grouped as
# "Supportive Care" in DRUG_GROUPINGS and (b) the supportive-care alias targets above.
SUPPORTIVE_CARE_NAMES <- local({
  sc_codes <- names(DRUG_GROUPINGS)[unname(DRUG_GROUPINGS) == "Supportive Care"]
  from_lookup <- unname(MEDICATION_LOOKUP[names(MEDICATION_LOOKUP) %in% sc_codes])
  from_alias <- c("ondansetron", "dexamethasone", "aprepitant", "pegfilgrastim",
                  "filgrastim", "epoetin alfa", "darbepoetin alfa")
  nm <- tolower(trimws(c(from_lookup, from_alias)))
  sort(unique(nm[!is.na(nm) & nzchar(nm)]))
})

# ==============================================================================
# fallback_normalize_medication() -- Phase 131 heuristic drug-name normalizer
# ==============================================================================
# WHY: MEDICATION_LOOKUP (above) is the primary source of drug names, but new
# MED_ADMIN NDC-resolved codes, plus any SCT/Immunotherapy/Supportive Care code
# without a curated entry, have no lookup hit. This function derives a
# normalized drug name heuristically. It operates on R/50's already-coalesced
# `description` field (NOT raw R/00_config.R inline comments, which can be
# mid-word truncated). This is the Phase 131 fallback, consulted only AFTER
# a MEDICATION_LOOKUP lookup fails.
#
# Three-tier priority (fully vectorized over `description`/`code_type` --
# loops only over small fixed formulation/salt word lists, never over rows):
#   1. Multi-ingredient " / "-delimited compound -> passthrough unchanged
#   2. HCPCS "Injection, X, dose" -> extract X
#   3. RxNorm-STR-style description -> strip salts/doses/formulations down to
#      the bare generic ingredient name (adapted from R/105's
#      rule_based_ingredient(), which performs the same strip against the
#      Supportive Care reference Excel's Meaning column)
#
# Never-blank guarantee: falls back to the lowercased first word of the
# original description if branch 3 strips everything away (mirrors R/105's
# never-blank rule). Returns NA_character_ only when the input description
# itself is NA/blank.
# ==============================================================================
fallback_normalize_medication <- function(description, code_type) {
  stopifnot(length(description) == length(code_type))

  out <- rep(NA_character_, length(description))
  is_blank <- is.na(description) | !nzchar(stringr::str_trim(description))

  # ---- Branch 1: multi-ingredient " / "-delimited compound passthrough ----
  is_multi <- !is_blank & stringr::str_detect(description, stringr::fixed(" / "))
  out[is_multi] <- stringr::str_squish(description[is_multi])

  # ---- Branch 2: HCPCS "Injection, X, dose" pattern ----
  is_hcpcs <- !is_blank & !is_multi &
    !is.na(code_type) & code_type == "CPT/HCPCS" &
    stringr::str_detect(description, "^Injection,\\s*([^,]+),")
  if (any(is_hcpcs)) {
    extracted <- stringr::str_match(description[is_hcpcs], "^Injection,\\s*([^,]+),")[, 2]
    extracted <- stringr::str_trim(extracted)
    extracted <- canonicalize_drug_name(extracted)
    out[is_hcpcs] <- tolower(stringr::str_trim(extracted))
  }

  # ---- Branch 3: RxNorm-STR-style strip (default; adapted from R/105's
  # rule_based_ingredient()) ----
  is_default <- !is_blank & !is_multi & !is_hcpcs
  if (any(is_default)) {
    s <- description[is_default]

    # (a) strip pack wrappers: leading {...} and inner "N (...)"
    s <- stringr::str_remove(s, "^\\{.*\\}\\s*")
    s <- stringr::str_remove_all(s, "\\d+\\s*\\([^)]*\\)")

    # (b) strip leading quantity prefixes ("1 ML", "168 HR", "0.6 ML")
    s <- stringr::str_remove(s, "^\\d+(\\.\\d+)?\\s+(ML|HR)\\s+")

    # (c) strip brand brackets [Decadron], [Neulasta], ...
    s <- stringr::str_remove_all(s, "\\s*\\[[^\\]]*\\]")

    # (d) strip dose tokens: (Base Equivalent), units, numbers, percent
    s <- stringr::str_remove_all(s, "\\(Base Equivalent\\)")
    s <- stringr::str_remove_all(
      s,
      stringr::regex("\\b(MG/ML|MCG/ML|UNT/ML|UNT/MG|MG/MG|MG/HR|MG|MCG|ML)\\b", ignore_case = TRUE)
    )
    s <- stringr::str_remove_all(s, "\\d+(\\.\\d+)?")
    s <- stringr::str_remove_all(s, "%")

    # (e) strip formulation words (same list as R/105's rule_based_ingredient())
    formulations <- c(
      "Oral Tablet", "Disintegrating", "Oral Capsule", "Oral Solution",
      "Oral Film", "Injectable Solution", "Injection Solution", "Injection",
      "Inj", "Prefilled Syringe", "Ophthalmic Solution", "Ophthalmic Suspension",
      "Ophthalmic Ointment", "Ophth Oint", "Otic Suspension", "Transdermal System",
      "Pack", "Soln", "IV"
    )
    for (f in formulations) {
      s <- stringr::str_remove_all(s, stringr::regex(paste0("\\b", f, "\\b"), ignore_case = TRUE))
    }

    # (f) strip salt words (same list as R/105's rule_based_ingredient())
    salts <- c("sodium phosphate", "phosphate", "hydrochloride", "HCl")
    for (sw in salts) {
      s <- stringr::str_remove_all(s, stringr::regex(paste0("\\b", sw, "\\b"), ignore_case = TRUE))
    }

    # collapse whitespace + tidy stray separators
    s <- stringr::str_squish(s)
    s <- stringr::str_remove(s, "^[/,\\-\\s]+")
    s <- stringr::str_remove(s, "[/,\\-\\s]+$")
    s <- stringr::str_trim(s)

    # canonicalize brand->generic, then lowercase to match RxNorm IN generic style
    s <- canonicalize_drug_name(s)
    s <- tolower(stringr::str_trim(s))

    # never blank: fall back to the lowercased first word of the original description
    blank_after_strip <- !nzchar(s)
    if (any(blank_after_strip)) {
      s[blank_after_strip] <- tolower(stringr::str_trim(
        stringr::word(description[is_default][blank_after_strip], 1)
      ))
    }

    out[is_default] <- s
  }

  out
}

# ==============================================================================
# SECTION 6: ANALYSIS PARAMETERS ----
# ==============================================================================

CONFIG$analysis <- list(
  # Minimum enrollment days for cohort inclusion
  min_enrollment_days = 30,

  # Diagnosis date window (±days around first HL diagnosis for payer assignment)
  dx_window_days = 30,

  # Treatment window (±days around treatment start/end for payer assignment)
  treatment_window_days = 30,

  # Date range validation bounds (used in 01_load_pcornet.R date validation)
  # Catches SAS epoch (1899-12-30) and Excel epoch (1900-01-01) sentinels as lower bound
  # Upper bound catches future-year sentinel dates only; does not filter records
  # (validation flag is informational). Data-source cutoff enforced by the extract.
  date_range_min = as.Date("1901-01-01"),
  date_range_max = as.Date("2025-03-31")
)

# ==============================================================================
# SECTION 7: TREATMENT CODE LISTS ----
# ==============================================================================
# For treatment flag detection: chemotherapy, radiation, SCT, immunotherapy, supportive care
#
# WHY these specific code sets:
# - Chemotherapy: ABVD is first-line HL standard-of-care; J9000-J9999 range covers
#   all injectable chemo drugs including BV+AVD and Nivo+AVD regimens
# - Radiation: Narrow CPT range (77385-77427) based on Phase 45 audit of 70010-79999
#   full radiology range; excludes diagnostic imaging (77065-77084), nuclear medicine
#   (78012-79999), and irrelevant modalities
# - SCT: 38240-38243 per ASBMT coding guidelines; covers both autologous and
#   allogeneic (single HAD_SCT flag per D-07)
# - ICD-9/ICD-10 procedure codes added Phase 8 to catch procedural coding from
#   pre-2015 records (ICD-9) and recent records (ICD-10-PCS)
#
# Used by 10_cohort_predicates.R to identify treatment evidence in 7 tables:
# PROCEDURES (CPT/HCPCS, ICD-9-CM, ICD-10-PCS, revenue codes), PRESCRIBING (RXNORM),
# DISPENSING (RXNORM), MED_ADMIN (RXNORM), DIAGNOSIS (Z/V codes), ENCOUNTER (DRG codes)
#
# Primary treatment evidence comes from TUMOR_REGISTRY date columns:
#   - TR1: CHEMO_START_DATE_SUMMARY (chemo), no DT_RAD column
#   - TR2/TR3: DT_CHEMO, DT_RAD, DT_HTE (hematologic transplant/endocrine)
# Supplemental evidence comes from PROCEDURES and PRESCRIBING codes below.
#
# Sources:
#   - Radiation CPT: CMS 2026 complexity-based codes (77385/77386 deleted 2026-01-01)
#   - SCT CPT: ASBMT coding guidelines (38240-38243)
#   - Chemo RXNORM: ABVD regimen components (standard first-line HL treatment)
#   - Chemo HCPCS: J-code range for injectable chemotherapy drugs
#   - ICD-9-CM Vol 3: chemo (99.25), radiation (92.2x, 92.3x, 92.41), SCT (41.0x)
#   - ICD-10-PCS: chemo (3E0 series antineoplastic), radiation (D7 series), SCT (302 series HPC)

TREATMENT_CODES <- list(
  # Chemotherapy HCPCS J-codes (injectable chemo drugs commonly used in HL)
  # ABVD regimen: Doxorubicin (J9000), Bleomycin (J9040), Vinblastine (J9360), Dacarbazine (J9130)
  # Additional HL agents: Brentuximab vedotin (J9042), Nivolumab (J9299)
  chemo_hcpcs = c(
    "J9000", # Doxorubicin HCl (Adriamycin)
    "J9040", # Bleomycin sulfate
    "J9360", # Vinblastine sulfate
    "J9130", # Dacarbazine (DTIC)
    "J9017", # Phase 39: J9017
    "J9019", # Phase 39: J9019
    "J9021", # Phase 39: J9021
    "J9025", # Phase 39: J9025
    "J9030", # Phase 39: J9030
    "J9033", # Phase 39: J9033
    "J9034", # Phase 39: J9034
    "J9035", # Phase 39: J9035
    "J9036", # Phase 39: J9036
    "J9039", # Phase 39: J9039
    "J9041", # Phase 39: J9041
    "J9043", # Phase 39: J9043
    "J9045", # Phase 39: J9045
    "J9047", # Phase 39: J9047
    "J9050", # Phase 39: J9050
    "J9055", # Phase 39: J9055
    "J9057", # Phase 39: J9057
    "J9058", # Phase 39: J9058
    "J9060", # Phase 39: J9060
    "J9065", # Phase 39: J9065
    "J9070", # Phase 39: J9070
    "J9071", # Phase 39: J9071
    "J9073", # Phase 39: J9073
    "J9075", # Phase 39: J9075
    "J9098", # Phase 39: J9098
    "J9100", # Phase 39: J9100
    "J9118", # Phase 39: J9118
    "J9145", # Phase 39: J9145
    "J9150", # Phase 39: J9150
    "J9171", # Phase 39: J9171
    "J9178", # Phase 39: J9178
    "J9179", # Phase 39: J9179
    "J9181", # Phase 39: J9181
    "J9185", # Phase 39: J9185
    "J9190", # Phase 39: J9190
    "J9196", # Phase 39: J9196
    "J9200", # Phase 39: J9200
    "J9201", # Phase 39: J9201
    "J9202", # Phase 39: J9202
    "J9206", # Phase 39: J9206
    "J9207", # Phase 39: J9207
    "J9208", # Phase 39: J9208
    "J9209", # Phase 39: J9209
    "J9217", # Phase 39: J9217
    "J9218", # Phase 39: J9218
    "J9223", # Phase 39: J9223
    "J9230", # Phase 39: J9230
    "J9245", # Phase 39: J9245
    "J9246", # Phase 39: J9246
    "J9250", # Phase 39: J9250
    "J9260", # Phase 39: J9260
    "J8610", # Phase 200: methotrexate oral 2.5 mg (PROCEDURES PX_TYPE=CH only — not MED_ADMIN/DISPENSING)
    "J9261", # Phase 39: J9261
    "J9263", # Phase 39: J9263
    "J9264", # Phase 39: J9264
    "J9265", # Phase 39: J9265
    "J9266", # Phase 39: J9266
    "J9267", # Phase 39: J9267
    "J9268", # Pentostatin (restored to chemo_hcpcs, Phase 219.5, GG 2026-12-18; moved out by mistake in 896bf4b)
    "J9280", # Phase 39: J9280
    "J9286", # Phase 39: J9286
    "J9293", # Phase 39: J9293
    "J9301", # Phase 39: J9301
    "J9302", # Phase 39: J9302
    "J9304", # Phase 39: J9304
    "J9305", # Phase 39: J9305
    "J9306", # Phase 39: J9306
    "J9307", # Phase 39: J9307
    "J9308", # Phase 39: J9308
    "J9309", # Phase 39: J9309
    "J9310", # Phase 39: J9310
    "J9311", # Phase 39: J9311
    "J9312", # Phase 39: J9312
    "Q5115", # Phase 200: Rituximab-abbs (Truxima) biosimilar — Chemotherapy (D-200-R1)
    "Q5119", # Phase 200: Rituximab-pvvr (Ruxience) biosimilar — Chemotherapy (D-200-R1)
    "Q5123", # Phase 200: Rituximab-arrx (Riabni) biosimilar — Chemotherapy (D-200-R1)
    "J9315", # Phase 39: J9315
    "J9317", # Phase 39: J9317
    "J9319", # Phase 39: J9319
    "J9321", # Phase 39: J9321
    "J9330", # Phase 39: J9330
    "J9340", # Phase 39: J9340
    "J9349", # Phase 39: J9349
    "J9351", # Phase 39: J9351
    "J9354", # Phase 39: J9354
    "J9355", # Phase 39: J9355
    "J9358", # Phase 39: J9358
    "J9359", # Phase 39: J9359
    "J9370", # Phase 39: J9370
    "J9371", # Phase 39: J9371
    "J9390", # Phase 39: J9390
    "J9395", # Phase 39: J9395
    "J9999" # Phase 39: J9999
  ),

  # Chemotherapy RXNORM CUIs for PRESCRIBING table matching
  # ABVD regimen base ingredients (RxNorm concept IDs)
  chemo_rxnorm = c(
    "3639", # Doxorubicin
    "11213", # Bleomycin
    "67228", # Vinblastine
    "3946", # Dacarbazine
    "239178", # Phase 40: vinblastine sulfate 1 MG/ML Injectable S
    "1791591", # Phase 40: ifosfamide 3000 MG Injection [Ifex]
    "207588", # Phase 40: procarbazine 50 MG Oral Capsule [Matulan
    "134547", # Phase 40: bendamustine
    "1799305", # Phase 40: DOXOrubicin  IV infusion,
    "105585", # Phase 40: methotrexate 2.5 MG Oral Tablet
    "1863354", # Phase 40: 2 ML vincristine sulfate 1 MG/ML Injecti
    "1790115", # Phase 40: 10 ML doxorubicin hydrochloride liposome
    "1655960", # Phase 40: 2 ML methotrexate 25 MG/ML Injection
    "1791598", # Phase 40: ifosfamide IV infusion
    "1946772", # Phase 40: methotrexate 25 MG/ML Injectable Solutio
    "3098", # Phase 40: dacarbazine
    "311627", # Phase 40: METHOTREXATE SODIUM (PF) 25 MG/ML  CUSTO
    "1734921", # Phase 40: cyclophosphamide 2000 MG Injection
    "2105", # Phase 40: carmustine
    "11198", # Phase 40: vinblastine
    "1114693", # Phase 40: bendamustine hydrochloride
    "105587", # Phase 40: methotrexate 2.5 MG Oral Tablet [Maxtrex
    "1544390", # Phase 40: 0.35 ML methotrexate 50 MG/ML Auto-Injec
    "1726673", # Phase 40: bleomycin 15 UNT Injection
    "1790099", # Phase 40: 10 ML doxorubicin hydrochloride 2 MG/ML
    "1734919", # Phase 40: cyclophosphamide 1000 MG Injection
    "894900", # Phase 40: VINCRISTINE SULFATE 1 MG/ML IV CUSTOM CO
    "637543", # Phase 40: CYCLOPHOSPHAMIDE  CUSTOM COMPONENT IJ SO
    "314167", # Phase 40: procarbazine 50 MG Oral Capsule
    "1734340", # Phase 40: etoposide 100 MG Injection
    "1863349", # Phase 40: vinCRIStine
    "1791593", # Phase 40: ifosfamide 1000 MG Injection
    "2568661", # Phase 40: 5 ML cyclophosphamide 200 MG/ML Injectio
    "1541215", # Phase 40: Methotrexate Sodium 2.5 MG Oral Tablet
    "5657", # Phase 40: ifosfamide
    "1791588", # Phase 40: ifosfamide 3000 MG Injection
    "1790097", # Phase 40: 5 ML doxorubicin hydrochloride 2 MG/ML I
    "1805001", # Phase 40: bendamustine hydrochloride 100 MG Inject
    "1790127", # Phase 40: 25 ML doxorubicin hydrochloride liposome
    "1191138", # Phase 40: doxorubicin hydrochloride 2 MG/ML Inject
    "1731338", # Phase 40: dacarbazine 200 MG Injection
    "1791597", # Phase 40: 60 ML ifosfamide 50 MG/ML Injection
    "1719000", # Phase 40: gemcitabine 200 MG Injection
    "1799307", # Phase 40: DOXOrubicin  IV infusion,
    "1726097", # Phase 40: bendamustine hydrochloride 25 MG/ML Inje
    "1790103", # Phase 40: doxorubicin hydrochloride 10 MG Injectio
    "1655956", # Phase 40: 40 ML methotrexate 25 MG/ML Injection
    "1437713", # Phase 40: mechlorethamine 0.00016 MG/MG Topical Ge
    "11202", # Phase 40: vincristine
    "6851", # Phase 40: methotrexate
    "1655968", # Phase 40: 8 ML methotrexate 25 MG/ML Injection
    "1544398", # Phase 40: 0.5 ML methotrexate 50 MG/ML Auto-Inject
    "309311", # Phase 40: cisplatin 1 MG/ML Injectable Solution
    "1734917", # Phase 40: cyclophosphamide 500 MG Injection
    "310973", # Phase 40: IFOSFAMIDE 3 G IV SOLR CUSTOM COMPONENT
    "283510", # Phase 40: methotrexate 15 MG Oral Tablet
    "1544388", # Phase 40: 0.3 ML methotrexate 50 MG/ML Auto-Inject
    "1863355", # Phase 40: 2 ML vincristine sulfate 1 MG/ML Injecti
    "1719003", # Phase 40: gemcitabine 1000 MG Injection
    "1726102", # Phase 40: bendamustine hydrochloride 25 MG/ML Inje
    "597195", # Phase 40: carboplatin 10 MG/ML Injectable Solution
    "206831", # Phase 40: etoposide 20 MG/ML Injectable Solution [
    "197687", # Phase 40: etoposide 50 MG Oral Capsule
    "4179", # Phase 40: etoposide
    "309638", # Phase 40: DACARBAZINE 200 MG IV CUSTOM COMPONENT
    "1720975", # Phase 40: 52.6 ML gemcitabine 38 MG/ML Injection
    "1719013", # Phase 40: gemcitabine IV infusion
    "205821", # Phase 40: CISplatin IV infusion
    "1790100", # Phase 40: 25 ML doxorubicin hydrochloride 2 MG/ML
    "686161", # Phase 40: carboplatin 10 MG/ML Injectable Solution
    "1863347", # Phase 40: 1 ML vincristine sulfate 1 MG/ML Injecti
    "1731340", # Phase 40: dacarbazine 100 MG Injection
    "1655959", # Phase 40: 10 ML methotrexate 25 MG/ML Injection
    "1437969", # Phase 40: cyclophosphamide 50 MG Oral Capsule
    "1622", # Phase 40: bleomycin
    "105604", # Phase 40: procarbazine 50 MG Oral Capsule [Natulan
    "310248", # Phase 40: etoposide 20 MG/ML Injectable Solution
    "1863343", # Phase 40: 1 ML vincristine sulfate 1 MG/ML Injecti
    "226719", # Phase 40: etoposide 100 MG Injection [Etopophos]
    "1998783", # Phase 40: gemcitabine 100 MG/ML Injectable Solutio
    "1790098", # Phase 40: DOXOrubicin  IV infusion,
    "2555", # Phase 40: cisplatin
    "105586", # Phase 40: methotrexate 10 MG Oral Tablet
    "1921592", # Phase 40: methotrexate 2.5 MG/ML Oral Solution
    "2001102", # Phase 40: ADRIAMYCIN IV
    "309012", # Phase 40: carmustine 100 MG Injection
    "287734", # Phase 40: methotrexate sodium
    "308770", # Phase 40: Bleomycin Sulfate For Inj 30 Unit
    "8702", # Phase 40: procarbazine
    "3002", # Phase 40: cyclophosphamide
    "311625", # Phase 40: methotrexate 1000 MG Injection
    "1790129", # Phase 40: doxorubicin hydrochloride liposome 2 MG/
    "308771", # Phase 40: Bleomycin Sulfate For Inj 30 Unit
    "1726676", # Phase 40: bleomycin 30 UNT Injection
    "197550", # Phase 40: cyclophosphamide 50 MG Oral Tablet
    "1441411", # Phase 40: 0.4 ML methotrexate 37.5 MG/ML Auto-Inje
    "283511", # Phase 40: methotrexate 5 MG Oral Tablet
    # Phase 200: Rituximab RxNorm CUIs moved from immunotherapy_rxnorm (D-200-R1)
    # Confirm via RxNav in 200-02 preflight before running chain.
    "121191",  # Rituximab ingredient CUI (Rituxan/Truxima/Ruxience/Riabni)
    "1719312", # Rituximab 10 MG/ML Injectable Solution
    "2049106"  # Rituximab-abbs (Truxima) branded CUI
  ),

  # AMA CPT Radiation Oncology Chapter Structure (Codes 77261-77799)
  # ---------------------------------------------------------------
  # TreatmentVariables.docx specifies the full radiology range 70010-79999.
  # The AMA CPT Manual divides this range as follows:
  #   70010-76499  Diagnostic Radiology (X-ray, CT, MRI, angiography)
  #   76506-76999  Diagnostic Ultrasound
  #   77001-77067  Radiological Guidance + Mammography (imaging, not treatment)
  #   77261-77299  Radiation Treatment Planning (clinical simulation)
  #   77295-77370  Medical Radiation Physics, Dosimetry, Treatment Devices
  #   77371-77499  Radiation Treatment Delivery (EBRT, IMRT, SRS, SBRT, proton)
  #   77520-77525  Proton Beam Treatment Delivery (subset of above range)
  #   77600-77620  Hyperthermia (thermal adjunct to radiation)
  #   77750-77799  Clinical Brachytherapy
  #   78000-78999  Nuclear Medicine (mostly diagnostic; 78800-78816 are therapeutic)
  #
  # RECOMMENDATION: Use 77261-77799 (radiation oncology chapter only), not 70010-79999.
  # The pipeline uses 77261-77799 codes exclusively — imaging codes are excluded by design.
  radiation_cpt = c(
    # --- Treatment Planning (77261-77299) ---
    "77261", # Therapeutic radiology treatment planning; simple
    "77262", # Therapeutic radiology treatment planning; intermediate
    "77263", # Therapeutic radiology treatment planning; complex
    "77280", # Therapeutic radiology simulation-aided field setting; simple
    "77285", # Therapeutic radiology simulation-aided field setting; intermediate
    "77290", # Therapeutic radiology simulation-aided field setting; complex
    "77293", # Respiratory motion management simulation

    # --- Physics, Dosimetry & Treatment Devices (77295-77370) ---
    "77295", # 3-dimensional radiotherapy plan, including dose-volume histograms
    "77300", # Basic radiation dosimetry calculation
    "77301", # Intensity modulated radiotherapy plan (IMRT)
    "77306", # Teletherapy isodose plan; simple
    "77307", # Teletherapy isodose plan; complex
    "77310", # Teletherapy isodose plan; brachytherapy isodose calc, simple (DELETED)
    "77315", # Teletherapy isodose plan; brachytherapy isodose calc, complex (DELETED)
    "77316", # Brachytherapy isodose plan; simple
    "77318", # Brachytherapy isodose plan; complex
    "77321", # Special teletherapy port plan
    "77331", # Special dosimetry (TLD, calorimetry, etc.)
    "77332", # Treatment devices, simple
    "77333", # Treatment devices, intermediate
    "77334", # Treatment devices, complex
    "77336", # Continuing medical physics consultation
    "77338", # Multi-leaf collimator (MLC) device design and fabrication
    "77370", # Special medical radiation physics consultation

    # --- Treatment Delivery (77371-77499) ---
    "77371", # SRS, multi-source Gamma Knife (DELETED 2026)
    "77372", # SRS, linear accelerator based (DELETED 2026)
    "77373", # Stereotactic body radiation therapy (SBRT), treatment delivery
    "77385", # IMRT delivery, simple
    "77386", # IMRT delivery, complex
    "77387", # Guidance for radiation treatment delivery (IGRT)
    "77399", # Unlisted procedure, radiation treatment delivery
    "77401", # External beam radiation delivery, surface/orthovoltage (DELETED 2026; historical claims only)
    "77402", # Radiation treatment delivery, intermediate (2026 new code)
    "77404", # Radiation treatment delivery; single area, 6-10 MeV (DELETED 2015)
    "77407", # Radiation treatment delivery, simple (2026 new code)
    "77408", # Radiation treatment delivery; 2 separate areas, 3+ ports, 6-10 MeV (DELETED 2015)
    "77412", # Radiation treatment delivery, complex (2026 new code)
    "77413", # Radiation treatment delivery; 3+ areas, custom blocking, 6-10 MeV (DELETED 2015)
    "77414", # Radiation treatment delivery; 3+ areas, custom blocking, 11-19 MeV (DELETED 2015)
    "77416", # Radiation treatment delivery; 3+ areas, complex, 20+ MeV (DELETED 2015)
    "77417", # Port film(s) per treatment session (portal imaging) (DELETED 2026)
    "77418", # Radiation treatment delivery, IMRT (intensity modulated) (DELETED 2015)
    "77421", # Stereoscopic x-ray guidance for target localization (DELETED 2015)
    "77427", # Radiation treatment management (weekly, per 5 fractions) - most common
    "77431", # Radiation treatment management, 1-4 treatments (end-of-course)
    "77432", # Stereotactic radiation treatment management of cranial lesion
    "77435", # Stereotactic body radiation therapy (SBRT) management
    "77470", # Special treatment procedure (total body irradiation, hemibody irradiation)

    # Proton codes moved to proton_cpt (Phase 94, D-03)

    # --- Hyperthermia (77600-77620) ---
    "77605", # Hyperthermia, externally generated; deep (DELETED)

    # --- Brachytherapy (77750-77799) ---
    "77750", # Infusion or instillation of radioelement solution
    "77763", # Interstitial radiation source application; complex
    "77768", # Intracavitary radiation source application; complex
    "77770", # Remote afterloading high dose rate brachytherapy; 1 channel
    "77771", # Remote afterloading high dose rate brachytherapy; 2-12 channels
    "77772", # Remote afterloading high dose rate brachytherapy; over 12 channels
    "77785", # Remote afterloading brachytherapy; 1-4 sources/ribbons, complex (DELETED)

    # --- CMS G-codes: Radiation Delivery (DELETED 2026) ---
    "G6012", # Radiation treatment delivery, 3D conformal, intermediate (DELETED 2026)
    "G6013", # Radiation treatment delivery, 3D conformal, complex (DELETED 2026)
    "G6015" # Radiation treatment delivery, IMRT, complex (DELETED 2026)
  ),

  # Proton therapy CPT codes (split from radiation_cpt, Phase 94, D-03)
  proton_cpt = c(
    "77520",  # Proton treatment delivery; simple, without compensation
    "77522",  # Proton treatment delivery; simple, with compensation
    "77523",  # Proton treatment delivery; intermediate
    "77525"   # Proton treatment delivery; complex
  ),

  # Stem cell transplant CPT codes (autologous + allogeneic per D-07)
  sct_cpt = c(
    "38230", # Bone marrow harvesting (Python pipeline)
    "38232", # Bone marrow harvesting (Python pipeline)
    "38240", # Allogeneic HPC transplantation
    "38241", # Autologous HPC transplantation
    "38242", # Allogeneic donor lymphocyte infusion (DLI)
    "38243" # Allogeneic HPC boost
  ),

  # Stem cell transplant HCPCS codes (Phase 10: added from VariableDetails.xlsx)
  sct_hcpcs = c(
    "S2140", # Cord blood harvesting for transplantation, allogeneic
    "S2142", # Cord blood-derived stem-cell transplantation, allogeneic
    "S2150" # Bone marrow or blood-derived stem cells; allogeneic or autologous
  ),

  # --- ICD Procedure Codes (D-02, D-04: all PX_TYPE values) ---

  # Chemotherapy ICD-9-CM Volume 3 (PX_TYPE = "09")
  chemo_icd9 = c(
    "99.25", # Injection or infusion of cancer chemotherapeutic substance
    "99.28" # Injection or infusion of immunotherapy (D-07)
  ),

  # Chemotherapy ICD-10-PCS (PX_TYPE = "10")
  # Section 3 Administration, Root Operation Introduction, Qualifier 5 = Antineoplastic
  # Prefix-matched in 10_treatment_payer.R via str_starts() -- store prefixes only
  chemo_icd10pcs_prefixes = c(
    "3E00X05", # Antineoplastic into skin/mucous membranes, external approach
    "3E01305", # Antineoplastic into subcutaneous tissue, percutaneous
    "3E0130M", # Monoclonal antibody antineoplastic into subcutaneous tissue, percutaneous
    "3E02305", # Antineoplastic into muscle, percutaneous
    "3E03005", # Antineoplastic into peripheral vein, open
    "3E03305", # Antineoplastic into peripheral vein, percutaneous
    "3E0330M", # Monoclonal antibody antineoplastic into peripheral vein, percutaneous
    "3E04005", # Antineoplastic into central vein, open
    "3E04305", # Antineoplastic into central vein, percutaneous
    "3E0430M", # Monoclonal antibody antineoplastic into central vein, percutaneous
    "3E05305", # Antineoplastic into peripheral artery, percutaneous
    "3E0530M", # Monoclonal antibody antineoplastic into peripheral artery, percutaneous
    "3E06305", # Antineoplastic into central artery, percutaneous
    "3E0630M", # Monoclonal antibody antineoplastic into central artery, percutaneous
    "3E0D705", # Antineoplastic into mouth/pharynx, via natural opening
    "3E0G305", # Antineoplastic into upper GI, percutaneous
    "3E0L305", # Antineoplastic into pleural cavity, percutaneous
    "3E0Q305", # Antineoplastic into cranial/peripheral nerves, percutaneous
    "3E0R305", # Antineoplastic into spinal canal, percutaneous (intrathecal chemo)
    "3E0R30M", # Monoclonal antibody antineoplastic into spinal canal, percutaneous
    "3E0S305", # Antineoplastic into epidural space, percutaneous
    "3E0W305", # Antineoplastic into lymphatics, percutaneous
    "3E0W30M" # Monoclonal antibody antineoplastic into lymphatics, percutaneous
  ),

  # Radiation therapy ICD-9-CM Volume 3 (PX_TYPE = "09")
  radiation_icd9 = c(
    "92.20", # Infusion of liquid brachytherapy radioisotope
    "92.21", # Superficial radiation
    "92.22", # Orthovoltage radiation
    "92.23", # Radioisotopic teleradiotherapy
    "92.24", # Teleradiotherapy using photons
    "92.25", # Teleradiotherapy using electrons
    "92.26", # Teleradiotherapy of other particulate radiation
    "92.27", # Implantation or insertion of radioactive elements
    "92.29", # Other radiotherapeutic procedure
    "92.30", # Stereotactic radiosurgery, NOS
    "92.31", # Single source photon radiosurgery
    "92.32", # Multi-source photon radiosurgery (Gamma Knife)
    "92.33", # Particulate radiosurgery
    "92.41" # Intra-operative electron radiation therapy (IERT)
  ),

  # Radiation therapy ICD-10-PCS prefixes (PX_TYPE = "10")
  # Section D Radiation Therapy, Body System 7 Lymphatic and Hematologic
  # Prefix-matched in 10_treatment_payer.R via str_starts()
  radiation_icd10pcs_prefixes = c(
    "D70", # Beam Radiation, lymphatic/hematologic
    "D71", # Brachytherapy, lymphatic/hematologic
    "D72", # Stereotactic Radiosurgery, lymphatic/hematologic
    "D7Y" # Other Radiation, lymphatic/hematologic
  ),

  # Stem cell transplant ICD-9-CM Volume 3 (PX_TYPE = "09")
  sct_icd9 = c(
    "41.00", # Bone marrow transplant, NOS
    "41.01", # Autologous bone marrow transplant without purging
    "41.02", # Allogeneic bone marrow transplant with purging
    "41.03", # Allogeneic bone marrow transplant without purging
    "41.04", # Autologous hematopoietic stem cell transplant without purging
    "41.05", # Allogeneic hematopoietic stem cell transplant without purging
    "41.06", # Cord blood stem cell transplant
    "41.07", # Autologous hematopoietic stem cell transplant with purging
    "41.08", # Allogeneic hematopoietic stem cell transplant with purging
    "41.09" # Autologous bone marrow transplant with purging
  ),

  # Stem cell transplant ICD-10-PCS (PX_TYPE = "10")
  # Section 3 Administration, Root Operation Transfusion, Substance = Hematopoietic Stem Cells
  # Phase 10: Expanded from VariableDetails.xlsx to include open approach (3023x/3024x),
  # allogeneic related/unrelated (G2/G3, U2/U3, X2/X3, Y2/Y3), and new technology (XW1xx) codes.
  # Nonautologous variants (G1, X1, Y1) retained from Phase 9 original list.
  sct_icd10pcs = c(
    # Open approach (0) -- added from VariableDetails.xlsx
    "30230C0", # Autologous HPC (genetically modified), peripheral vein, open
    "30230G0", # Autologous bone marrow, peripheral vein, open
    "30230X0", # Autologous cord blood stem cells, peripheral vein, open
    "30230Y0", # Autologous HPC, peripheral vein, open
    "30240C0", # Autologous HPC (genetically modified), central vein, open
    "30240G0", # Autologous bone marrow, central vein, open
    "30240X0", # Autologous cord blood stem cells, central vein, open
    "30240Y0", # Autologous HPC, central vein, open
    # Percutaneous approach (3) -- autologous
    "30233C0", # Autologous HPC (genetically modified), peripheral vein, percutaneous
    "30233G0", # Autologous HPC, peripheral vein, percutaneous
    "30233X0", # Autologous cord blood stem cells, peripheral vein, percutaneous
    "30233Y0", # Autologous HPC (other), peripheral vein, percutaneous
    "30243C0", # Autologous HPC (genetically modified), central vein, percutaneous
    "30243G0", # Autologous HPC, central vein, percutaneous
    "30243X0", # Autologous cord blood stem cells, central vein, percutaneous
    "30243Y0", # Autologous HPC (other), central vein, percutaneous
    # Percutaneous approach (3) -- nonautologous (from Phase 9 original list)
    "30233G1", # Nonautologous HPC, peripheral vein, percutaneous
    "30233X1", # Nonautologous cord blood stem cells, peripheral vein, percutaneous
    "30233Y1", # Nonautologous HPC (other), peripheral vein, percutaneous
    "30243G1", # Nonautologous HPC, central vein, percutaneous
    "30243X1", # Nonautologous cord blood stem cells, central vein, percutaneous
    "30243Y1", # Nonautologous HPC (other), central vein, percutaneous
    # Allogeneic related (2) and unrelated (3) -- added from VariableDetails.xlsx
    "30233G2", # Allogeneic related bone marrow, peripheral vein, percutaneous
    "30233G3", # Allogeneic unrelated bone marrow, peripheral vein, percutaneous
    "30233U2", # Allogeneic related T-cell depleted bone marrow, peripheral vein, percutaneous
    "30233U3", # Allogeneic unrelated T-cell depleted bone marrow, peripheral vein, percutaneous
    "30233X2", # Allogeneic related cord blood stem cells, peripheral vein, percutaneous
    "30233X3", # Allogeneic unrelated cord blood stem cells, peripheral vein, percutaneous
    "30233Y2", # Allogeneic related HPC, peripheral vein, percutaneous
    "30233Y3", # Allogeneic unrelated HPC, peripheral vein, percutaneous
    "30243G2", # Allogeneic related bone marrow, central vein, percutaneous
    "30243G3", # Allogeneic unrelated bone marrow, central vein, percutaneous
    "30243U2", # Allogeneic related T-cell depleted bone marrow, central vein, percutaneous
    "30243U3", # Allogeneic unrelated T-cell depleted bone marrow, central vein, percutaneous
    "30243X2", # Allogeneic related cord blood stem cells, central vein, percutaneous
    "30243X3", # Allogeneic unrelated cord blood stem cells, central vein, percutaneous
    "30243Y2", # Allogeneic related HPC, central vein, percutaneous
    "30243Y3", # Allogeneic unrelated HPC, central vein, percutaneous
    # Embryonic stem cells (added from VariableDetails.xlsx)
    "30230AZ", # Embryonic stem cells, peripheral vein, open
    "30233AZ", # Embryonic stem cells, peripheral vein, percutaneous
    "30240AZ", # Embryonic stem cells, central vein, open
    "30243AZ", # Embryonic stem cells, central vein, percutaneous
    # New technology (XW1xx) -- Omidubicel (added from VariableDetails.xlsx)
    "XW133C8", # Transfusion of Omidubicel into Peripheral Vein, Percutaneous Approach
    "XW143C8" # Transfusion of Omidubicel into Central Vein, Percutaneous Approach
  ),

  # CAR T-cell and other immunotherapies ICD-10-PCS (DRG 018)
  # Phase 10: Added from VariableDetails.xlsx (codes with * denote prefix patterns)
  # Prefix-matched in treatment scripts via str_starts()
  cart_icd10pcs_prefixes = c(
    "XW033C7", # Autologous engineered chimeric antigen receptor T-cell immunotherapy, peripheral vein
    "XW033G7", # Allogeneic engineered chimeric antigen receptor T-cell, peripheral vein
    "XW033H7", # Axicabtagene ciloleucel, peripheral vein
    "XW033J7", # Tisagenlecleucel immunotherapy, peripheral vein
    "XW033K7", # Idecabtagene vicleucel immunotherapy, peripheral vein
    "XW033L7", # Lifileucel immunotherapy, peripheral vein
    "XW033M7", # Brexucabtagene autoleucel, peripheral vein
    "XW033N7", # Lisocabtagene maraleucel, peripheral vein
    "XW043C7", # Autologous engineered chimeric antigen receptor T-cell, central vein
    "XW043G7", # Allogeneic engineered chimeric antigen receptor T-cell, central vein
    "XW043H7", # Axicabtagene ciloleucel, central vein
    "XW043J7", # Tisagenlecleucel immunotherapy, central vein
    "XW043K7", # Idecabtagene vicleucel immunotherapy, central vein
    "XW043L7", # Lifileucel immunotherapy, central vein
    "XW043M7", # Brexucabtagene autoleucel, central vein
    "XW043N7", # Lisocabtagene maraleucel, central vein
    "XW033A3", # Phase 39: no description
    "XW033B3", # Phase 39: no description
    "XW033C3", # Phase 39: no description
    "XW033C6", # Phase 39: no description
    "XW033D6", # Phase 39: no description
    "XW033E5", # Phase 39: no description
    "XW033H5", # Phase 39: no description
    "XW033H6", # Phase 39: no description
    "XW043A7", # Phase 39: no description
    "XW043B3", # Phase 39: no description
    "XW043C3", # Phase 39: no description
    "XW043C6", # Phase 39: no description
    "XW043E5", # Phase 39: no description
    "XW043H5", # Phase 39: no description
    "XW043P9" # Phase 39: no description
  ),

  # --- Phase 9: Expanded detection codes (D-09, D-10, D-11) ---

  # Diagnosis-based treatment evidence (ICD-10-CM Z/T codes, ICD-9-CM V codes)
  chemo_dx_icd10 = c(
    "Z51.11" # Encounter for antineoplastic chemotherapy
  ),
  chemo_dx_icd9 = c(
    "V58.11" # Encounter for antineoplastic chemotherapy
  ),
  immunotherapy_dx_icd10 = c(
    "Z51.12" # Encounter for antineoplastic immunotherapy
  ),
  immunotherapy_dx_icd9 = c(
    "V58.12" # Encounter for antineoplastic immunotherapy
  ),
  radiation_dx_icd10 = c(
    "Z51.0" # Encounter for antineoplastic radiation therapy
  ),
  radiation_dx_icd9 = c(
    "V58.0" # Encounter for radiotherapy
  ),

  # MS-DRG treatment evidence (ENCOUNTER table DRG column)
  chemo_drg = c(
    "837", # Chemo w/o acute leukemia as SDx w MCC
    "838", # Chemo w/o acute leukemia as SDx w CC
    "839", # Chemo w/o acute leukemia as SDx w/o CC/MCC
    "846", # Chemo w hematologic malignancy as SDx w MCC
    "847", # Chemo w hematologic malignancy as SDx w CC
    "848" # Chemo w hematologic malignancy as SDx w/o CC/MCC
  ),
  radiation_drg = c(
    "849" # Radiotherapy
  ),
  sct_drg = c(
    "014", # Allogeneic bone marrow transplant
    "016", # Autologous BMT w CC/MCC or T-cell immunotherapy
    "017" # Autologous BMT w/o CC/MCC
    # NOTE: DRG 015 deleted FY2012, omitted per research pitfall 4
  ),
  immunotherapy_drg = c(
    "018" # Chimeric Antigen Receptor (CAR) T-cell Immunotherapy
  ),

  # Revenue codes (PROCEDURES table PX_TYPE = "RE")

  # Supportive Care RXNORM codes (Phase 40: drug investigation)
  supportive_care_rxnorm = c(
    "1812194", # Phase 40: 1 ML dexamethasone phosphate 4 MG/ML Inj
    "2057212", # Phase 40: 1 ML filgrastim-aafi 0.3 MG/ML Injection
    "197582", # Phase 40: dexamethasone 4 MG Oral Tablet
    "731181", # Phase 40: 0.4 ML darbepoetin alfa 0.1 MG/ML Prefil
    "338036", # Phase 40: pegfilgrastim
    "403886", # Phase 40: Palonosetron HCl IV Soln 0.25 MG/5ML (Ba
    "240912", # Phase 40: granisetron 1 MG/ML Injectable Solution
    "404465", # Phase 40: aprepitant 80 MG Oral Capsule [Emend]
    "29225", # Phase 40: Ondansetron HCl - 8 MG Oral Tablet
    "1728055", # Phase 40: 5 ML palonosetron 0.05 MG/ML Injection
    "2048025", # Phase 40: 0.6 ML pegfilgrastim-jmdb 10 MG/ML Prefi
    "197577", # Phase 40: dexamethasone 0.5 MG Oral Tablet
    "343033", # Phase 40: dexamethasone 0.75 MG Oral Tablet
    "727544", # Phase 40: 0.8 ML filgrastim 0.6 MG/ML Prefilled Sy
    "2057218", # Phase 40: 1.6 ML filgrastim-aafi 0.3 MG/ML Injecti
    "283838", # Phase 40: darbepoetin alfa
    "2047621", # Phase 40: 1 ML epoetin alfa-epbx 40000 UNT/ML Inje
    "357280", # Phase 40: Emend
    "727537", # Phase 40: 0.5 ML filgrastim 0.6 MG/ML Prefilled Sy
    "1442681", # Phase 40: 0.5 ML tbo-filgrastim 0.6 MG/ML Prefille
    "1947301", # Phase 40: 2 ML palonosetron 0.125 MG/ML Injection
    "343040", # Phase 40: dexamethasone 0.75 MG Oral Tablet [Decad
    "312086", # Phase 40: ondansetron 8 MG Oral Tablet
    "2549331", # Phase 40: 0.6 ML pegfilgrastim 10 MG/ML Injection
    "1649963", # Phase 40: 1.6 ML filgrastim 0.3 MG/ML Injection
    "731184", # Phase 40: 1 ML darbepoetin alfa 0.5 MG/ML Prefille
    "998032", # Phase 40: ondansetron 8 MG Oral Film [Zuplenz]
    "6314", # Phase 40: dexAMETHasone Sodium Phosphate 10 MG/ML
    "731227", # Phase 40: 0.4 ML darbepoetin alfa 0.1 MG/ML Prefil
    "68442", # Phase 40: filgrastim
    "876690", # Phase 40: ondansetron 4 mg oral tablet, disintegra
    "105694", # Phase 40: epoetin alfa
    "309682", # Phase 40: dexamethasone 0.001 MG/MG / tobramycin 0
    "312085", # Phase 40: ondansetron 0.8 MG/ML Oral Solution
    "2057216", # Phase 40: 0.8 ML filgrastim-aafi 0.6 MG/ML Prefill
    "1995155", # Phase 40: 18 ML aprepitant 7.2 MG/ML Injection [Ci
    "240377", # Phase 40: 1 ML epoetin alfa 3000 UNT/ML Injection
    "1605075", # Phase 40: 0.8 ML filgrastim-sndz 0.6 MG/ML Prefill
    "105392", # Phase 40: dexamethasone 0.5 MG Oral Tablet [Decadr
    "70561", # Phase 40: palonosetron
    "1721690", # Phase 40: 1 ML epoetin alfa 10000 UNT/ML Injection
    "403810", # Phase 40: aprepitant 80 MG Oral Capsule
    "1731077", # Phase 40: fosaprepitant 150 MG Injection
    "1812095", # Phase 40: 1 ML dexamethasone phosphate 4 MG/ML Pre
    "239999", # Phase 40: 1 ML epoetin alfa 4000 UNT/ML Injection
    "727542", # Phase 40: 0.6 ML pegfilgrastim 10 MG/ML Prefilled
    "2057209", # Phase 40: 1 ML filgrastim-aafi 0.3 MG/ML Injection
    "26237", # Phase 40: granisetron
    "208591", # Phase 40: dexamethasone 1 MG/ML / neomycin 3.5 MG/
    "1731082", # Phase 40: fosaprepitant 150 MG Injection [Emend In
    "795716", # Phase 40: {12 (dexamethasone 0.75 MG Oral Tablet [
    "998035", # Phase 40: ondansetron 4 MG Oral Film [Zuplenz]
    "1728050", # Phase 40: 1.5 ML palonosetron 0.05 MG/ML Injection
    "283504", # Phase 40: ondansetron 2 MG/ML Injectable Solution
    "240449", # Phase 40: Filgrastim Inj 300 MCG/ML
    "727545", # Phase 40: 0.8 ML filgrastim 0.6 MG/ML Prefilled Sy
    "1734399", # Phase 40: 1 ML granisetron 1 MG/ML Injection
    "197583", # Phase 40: dexamethasone 6 MG Oral Tablet
    "310599", # Phase 40: granisetron 1 MG Oral Tablet
    "792710", # Phase 40: Epoetin Alfa Inj 10000 Unit/ML
    "2549333", # Phase 40: 0.6 ML pegfilgrastim 10 MG/ML Injection
    "2463735", # Phase 40: epoetin alfa-epbx 20000 UNT/ML Injectabl
    "644278", # Phase 40: aprepitant 40 MG Oral Capsule [Emend]
    "213475", # Phase 40: 1 ML epoetin alfa 40000 UNT/ML Injection
    "2056929", # Phase 40: 5 ML palonosetron 0.05 MG/ML Prefilled S
    "208588", # Phase 40: dexamethasone 1 MG/ML / neomycin 3.5 MG/
    "104897", # Phase 40: ondansetron injection
    "731174", # Phase 40: 0.4 ML darbepoetin alfa 0.5 MG/ML Prefil
    "1605071", # Phase 40: 0.5 ML filgrastim-sndz 0.6 MG/ML Prefill
    "1649946", # Phase 40: 1 ML filgrastim 0.3 MG/ML Injection [Neu
    "1998482", # Phase 40: {21 (dexamethasone 1.5 MG Oral Tablet) }
    "309679", # Phase 40: dexamethasone 0.001 MG/MG / neomycin 0.0
    "2048020", # Phase 40: 0.6 ML pegfilgrastim-jmdb 10 MG/ML Prefi
    "197579", # Phase 40: dexamethasone 1 MG Oral Tablet
    "2102705", # Phase 40: 0.6 ML pegfilgrastim-cbqv 10 MG/ML Prefi
    "1442683", # Phase 40: 0.8 ML tbo-filgrastim 0.6 MG/ML Prefille
    "2595961", # Phase 40: 0.8 ML filgrastim-ayow 0.6 MG/ML Prefill
    "239998", # Phase 40: 1 ML epoetin alfa 2000 UNT/ML Injection
    "825005", # Phase 40: 168 HR granisetron 0.129 MG/HR Transderm
    "2260704", # Phase 40: 0.6 ML pegfilgrastim-bmez 10 MG/ML Prefi
    "208601", # Phase 40: dexamethasone 0.001 MG/MG / neomycin 0.0
    "197580", # Phase 40: dexamethasone 1.5 MG Oral Tablet
    "208602", # Phase 40: dexamethasone 0.001 MG/MG / neomycin 0.0
    "349274", # Phase 40: 1 ML darbepoetin alfa 0.04 MG/ML Injecti
    "2260709", # Phase 40: 0.6 ML pegfilgrastim-bmez 10 MG/ML Prefi
    "64695", # Phase 40: Ondansetron 4 MG Oral Tablet Disintegrat
    "754508", # Phase 40: {1 (aprepitant 125 MG Oral Capsule) / 2
    "1649944", # Phase 40: 1 ML filgrastim 0.3 MG/ML Injection
    "2047600", # Phase 40: 1 ML epoetin alfa-epbx 2000 UNT/ML Injec
    "26225", # Phase 40: ondansetron
    "2469340", # Phase 40: 0.6 ML pegfilgrastim-apgf 10 MG/ML Prefi
    "2047612", # Phase 40: 1 ML epoetin alfa-epbx 4000 UNT/ML Injec
    "731176", # Phase 40: 0.42 ML darbepoetin alfa 0.06 MG/ML Pref
    "901649", # Phase 40: dexamethasone 0.1 MG/ML Oral Solution [B
    "1740467", # Phase 40: 2 ML ondansetron 2 MG/ML Injection
    "104896", # Phase 40: ondansetron
    "104894", # Phase 40: ondansetron 4 MG Disintegrating Oral Tab
    "309683", # Phase 40: dexamethasone 1 MG/ML / tobramycin 3 MG/
    "759696", # Phase 40: {12 (dexamethasone 0.75 MG Oral Tablet)
    "205717", # Phase 40: dexamethasone 6 MG Oral Tablet [Decadron
    "2057205", # Phase 40: 0.5 ML filgrastim-aafi 0.6 MG/ML Prefill
    "403811", # Phase 40: aprepitant 125 MG Oral Capsule
    "205712", # Phase 40: dexamethasone 4 MG Oral Tablet [Decadron
    "1605066", # Phase 40: 0.5 ML filgrastim-sndz 0.6 MG/ML Prefill
    "876693", # Phase 40: ondansetron
    "1721684", # Phase 40: 1 ML epoetin alfa 10000 UNT/ML Injection
    "2048018", # Phase 40: pegfilgrastim-jmdb
    "1433771", # Phase 40: 0.8 ML tbo-filgrastim 0.6 MG/ML Prefille
    "1812079", # Phase 40: 1 ML dexamethasone phosphate 10 MG/ML In
    "730044", # Phase 40: 0.5 ML darbepoetin alfa 0.2 MG/ML Prefil
    "2463731", # Phase 40: epoetin alfa-epbx 10000 UNT/ML Injectabl
    "212447", # Phase 40: ondansetron
    "205669", # Phase 40: dexamethasone 1 MG/ML Ophthalmic Suspens
    "241999", # Phase 40: epoetin alfa 20000 UNT/ML Injectable Sol
    "2047606", # Phase 40: 1 ML epoetin alfa-epbx 3000 UNT/ML Injec
    "1605064", # Phase 40: filgrastim-sndz
    "759697", # Phase 40: {35 (dexamethasone 1.5 MG Oral Tablet) }
    "1314133", # Phase 40: 2 ML ondansetron 2 MG/ML Prefilled Syrin
    "731179", # Phase 40: 0.6 ML darbepoetin alfa 0.5 MG/ML Prefil
    "358255", # Phase 40: aprepitant
    "1605074", # Phase 40: 0.8 ML filgrastim-sndz 0.6 MG/ML Prefill
    "403908", # Phase 40: ciprofloxacin 3 MG/ML / dexamethasone 1
    "242706", # Phase 40: 1 ML epoetin alfa 40000 UNT/ML Injection
    "2261802", # Phase 40: dexamethasone 20 MG Oral Tablet
    "644088", # Phase 40: aprepitant 40 MG Oral Capsule
    "313947", # Phase 40: Neomycin-Polymyxin-Dexamethasone Ophth O
    "2057200", # Phase 40: 0.5 ML filgrastim-aafi 0.6 MG/ML Prefill
    "404466", # Phase 40: aprepitant 125 MG Oral Capsule [Emend]
    "755976", # Phase 40: dexamethasone 0.1 MG/ML Oral Solution [D
    "2047623", # Phase 40: 1 ML epoetin alfa-epbx 40000 UNT/ML Inje
    "205913", # Phase 40: epoetin alfa 10000 UNT/ML Injectable Sol
    "6316", # Phase 40: dexAMETHasone Sodium Phosphate 4 MG/ML I
    "998033", # Phase 40: ondansetron 4 MG Oral Film
    "312087", # Phase 40: ondansetron 8 MG Disintegrating Oral Tab
    "727535", # Phase 40: 0.5 ML filgrastim 0.6 MG/ML Prefilled Sy
    "404630", # Phase 40: ciprofloxacin 3 MG/ML / dexamethasone 1
    "1490065", # Phase 40: raloxifene hydrochloride 60 MG Oral Tabl
    "1649964", # Phase 40: 1.6 ML filgrastim 0.3 MG/ML Injection [N
    "309696", # Phase 40: dexamethasone phosphate 10 MG/ML Injecta
    "3264", # Phase 40: dexamethasone
    "198052", # Phase 40: ondansetron 4 MG Oral Tablet
    "309680", # Phase 40: dexamethasone 1 MG/ML / neomycin 3.5 MG/
    "1728052", # Phase 40: palonosetron injection
    "731167", # Phase 40: 0.3 ML darbepoetin alfa 0.2 MG/ML Prefil
    "825003", # Phase 40: 168 HR granisetron 0.129 MG/HR Transderm
    "349275", # Phase 40: 1 ML darbepoetin alfa 0.06 MG/ML Injecti
    "2047591", # Phase 40: 1 ML epoetin alfa-epbx 10000 UNT/ML Inje
    "1116927", # Phase 40: dexamethasone phosphate 4 MG/ML Injectab
    "309686", # Phase 40: dexamethasone 0.1 MG/ML Oral Solution
    "309692", # Phase 40: dexamethasone 1 MG/ML Ophthalmic Suspens
    "240000", # Phase 40: epoetin alfa 10000 UNT/ML Injectable Sol
    "847225", # Phase 40: {21 (dexamethasone 1.5 MG Oral Tablet) }
    "2469335", # Phase 40: 0.6 ML pegfilgrastim-apgf 10 MG/ML Prefi
    "208813", # Phase 40: dexamethasone 1 MG/ML / tobramycin 3 MG/
    "1995150", # Phase 40: 18 ML aprepitant 7.2 MG/ML Injection
    "349273", # Phase 40: 1 ML darbepoetin alfa 0.025 MG/ML Inject
    "1998481", # Phase 40: {49 (dexamethasone 1.5 MG Oral Tablet) }
    "226343", # Phase 40: dexamethasone phosphate 1 MG/ML Ophthalm
    "309698", # Phase 40: Dexamethasone Sodium Phosphate Inj 4 MG/
    "197581", # Phase 40: dexamethasone 2 MG Oral Tablet
    "104895", # Phase 40: Zofran 4 mg oral tablet
    "309684", # Phase 40: dexamethasone 1 MG/ML Oral Solution
    "2102703", # Phase 40: 0.6 ML pegfilgrastim-cbqv 10 MG/ML Prefi
    "727539", # Phase 40: 0.6 ML pegfilgrastim 10 MG/ML Prefilled
    "2101459", # Phase 40: 1 ML tbo-filgrastim 0.3 MG/ML Injection
    "2469333", # Phase 40: pegfilgrastim-apgf
    "2057215", # Phase 40: 0.8 ML filgrastim-aafi 0.6 MG/ML Prefill
    "754509", # Phase 40: {1 (aprepitant 125 MG Oral Capsule [Emen
    "1433768", # Phase 40: 0.5 ML tbo-filgrastim 0.6 MG/ML Prefille
    "849115", # Phase 40: dexamethasone 0.5 MG/ML / tobramycin 3 M
    "2101456" # Phase 40: 1 ML tbo-filgrastim 0.3 MG/ML Injection
  ),


  # Immunotherapy HCPCS J-codes (moved from chemo_hcpcs)
  # Phase 219.5-04 fix: all 8 codes are always present (J9268 pentostatin is back in chemo_hcpcs) for detection parity.
  # J9042/J9271/J9299 were previously removed when DRUG_OWN_LABELS_SWITCH was on,
  # which silently dropped PROCEDURES rows for those drugs. Detection must be switch-invariant;
  # treatment_type relabeling is applied downstream by apply_own_drug_type().
  immunotherapy_hcpcs = c(
    "J9022", # Atezolizumab (anti-PD-L1)
    "J9042", # Brentuximab vedotin (anti-CD30 ADC) — type relabeled by apply_own_drug_type()
    "J9119", # Cemiplimab (anti-PD-1)
    "J9173", # Durvalumab (anti-PD-L1)
    "J9204", # Mogamulizumab (anti-CCR4)
    "J9228", # Ipilimumab (anti-CTLA-4)
    "J9271", # Pembrolizumab IV (anti-PD-1) — type relabeled by apply_own_drug_type()
    "J9299"  # Nivolumab (anti-PD-1) — type relabeled by apply_own_drug_type()
  ),

  # Immunotherapy RXNORM codes (Phase 40: drug investigation + moved from chemo_rxnorm)
  immunotherapy_rxnorm = c(
    "1094836", # Phase 40: ipilimumab 5 MG/ML Injectable Solution
    "891815", # Phase 40: ascorbic acid 113 MG / beta carotene 716
    "891790", # Phase 40: ascorbic acid 226 MG / beta carotene 143
    "1919507", # Phase 40: 2.4 ML durvalumab 50 MG/ML Injection
    "1090823", # Phase 40: ascorbic acid / beta carotene / copper s
    "1313925", # Phase 40: alpha-tocopherol acetate 30 UNT / ascorb
    "1248142", # Phase 40: ascorbic acid 120 MG / beta carotene 270
    "891716", # Phase 40: ascorbic acid 200 MG / beta carotene 100
    "2479140", # Phase 40: 4.6 ML lisocabtagene maraleucel 70000000
    "1792780", # Phase 40: 20 ML atezolizumab 60 MG/ML Injection
    "1090824", # Phase 40: ascorbic acid 60 MG / beta carotene 5000
    "891793", # Phase 40: ascorbic acid 226 MG / beta carotene 143
    # Moved from chemo_rxnorm (checkpoint inhibitors + ADCs)
    "1147320", # Brentuximab vedotin (anti-CD30 ADC)
    "1147323", # Brentuximab vedotin 50 MG Injection
    "1147324", # Brentuximab vedotin (Adcetris)
    "1147327", # Brentuximab vedotin 50 MG Injection [Adcetris]
    "1597876", # Nivolumab (anti-PD-1)
    "1657190", # Nivolumab 10 MG/ML Injection
    "1657192", # Nivolumab 10 MG/ML Injection [Opdivo]
    "1657193", # Nivolumab
    "1657195", # Nivolumab 10 MG/ML Injection
    "1657196", # Nivolumab 10 MG/ML Injection [Opdivo]
    "1657749", # Pembrolizumab 50 MG Injection [Keytruda]
    "1657750", # Pembrolizumab 25 MG/ML Injection
    "1657751", # Pembrolizumab 25 MG/ML Injection [Keytruda]
    "1991412", # Nivolumab 10 MG/ML Injection
    "1991413"  # Nivolumab 10 MG/ML Injection [Opdivo]
  ),


  # SCT-related RXNORM codes (Phase 40: drug investigation)
  sct_rxnorm = c(
    "1740865", # Phase 40: 2 ML fludarabine phosphate 25 MG/ML Inje
    "253113", # Phase 40: 10 ML busulfan 6 MG/ML Injection
    "1660004", # Phase 40: thiotepa 100 MG Injection
    "284425", # Phase 40: 10 ML busulfan 6 MG/ML Injection [Busulf
    "197919", # Phase 40: melphalan 2 MG Oral Tablet
    "876399", # Phase 40: melphalan 50 MG Injection [Alkeran]
    "1740864", # Phase 40: fludarabine phosphate 50 MG Injection
    "311487" # Phase 40: melphalan 50 MG Injection
  ),
  chemo_revenue = c(
    "0331", # Chemo - injected
    "0332", # Chemo - oral
    "0335" # Chemo - IV push
  ),
  radiation_revenue = c(
    "0330", # General classification (therapeutic radiology)
    "0333" # Radiation therapy
  ),
  sct_revenue = c(
    "0362", # Organ transplant - other than kidney (includes SCT)
    "0815" # Allogeneic stem cell acquisition/donor services
  )
)

# ------------------------------------------------------------------------------
# 5.6 SURVEILLANCE CODES (Phase 10) -- transcribed from VariableDetails.xlsx "Surveillance Strategy"
# ------------------------------------------------------------------------------
#
# 9 modalities: Mammogram, Breast MRI, Echocardiogram, Stress test,
# Electrocardiogram, MUGA, Pulmonary function test, TSH, CBC
#
# Code systems present per modality:
#   Mammogram:         CPT, ICD-10-PCS
#   Breast MRI:        CPT, HCPCS, ICD-10-PCS
#   Echocardiogram:    CPT, ICD-10-PCS, ICD-10 (screening Z code)
#   Stress test:       CPT (nuclear cardiology)
#   Electrocardiogram: CPT, ICD-10 (screening Z code)
#   MUGA:              CPT, ICD-10-PCS
#   PFT:               CPT, ICD-10 (screening Z code)
#   TSH:               CPT, HCPCS, LOINC
#   CBC:               CPT, HCPCS, LOINC
#
# Source: VariableDetails.xlsx "Surveillance Strategy" sheet (2025 extract)
SURVEILLANCE_CODES <- list(
  # Mammogram
  mammogram_cpt = c(
    "77063", # Bilateral screening mammogram with tomosynthesis (screening)
    "77067", # Bilateral screening mammogram with tomosynthesis (variant)
    "77062", # Bilateral diagnostic mammogram with tomosynthesis
    "77066", # Bilateral diagnostic mammogram with tomosynthesis (variant)
    "77061", # Unilateral diagnostic mammogram with tomosynthesis
    "77065", # Unilateral diagnostic mammogram with tomosynthesis (variant)
    "G0279" # HCPCS: Diagnostic tomosynthesis mammogram (Medicare benefit)
  ),
  mammogram_icd10pcs = c(
    "BH00ZZZ", # Plain Radiography of Right Breast
    "BH01ZZZ", # Plain Radiography of Left Breast
    "BH02ZZZ" # Plain Radiography of Bilateral Breasts
  ),

  # Breast MRI
  breast_mri_cpt = c(
    "77046", # MRI breast without contrast, unilateral
    "77048", # MRI breast without and with contrast, unilateral
    "77047", # MRI breast without contrast, bilateral
    "77049" # MRI breast without and with contrast, bilateral
  ),
  breast_mri_hcpcs = c(
    "C8903", # MRI breast without contrast, unilateral
    "C8905", # MRI breast without and with contrast, unilateral
    "C8906", # MRI breast without contrast, bilateral
    "C8908" # MRI breast without and with contrast, bilateral
  ),
  breast_mri_icd10pcs = c(
    "BH30ZZZ", # MRI of Right Breast without contrast
    "BH31ZZZ", # MRI of Left Breast without contrast
    "BH32ZZZ", # MRI of Bilateral Breasts without contrast
    "BH30Y0Z", # MRI of Right Breast with other contrast
    "BH31Y0Z", # MRI of Left Breast with other contrast
    "BH32Y0Z" # MRI of Bilateral Breasts with other contrast
  ),

  # Echocardiogram
  echo_cpt = c(
    "93306", # Echocardiography, complete with doppler and color flow
    "93307", # Echocardiography, complete without doppler
    "93308", # Echocardiography, limited or follow-up
    "93350", # Stress echocardiography (exercise or pharmacological)
    "93351", # Stress echocardiography with contrast
    "93352" # Stress echocardiography, additional contrast (add-on)
  ),
  echo_icd10pcs = c(
    "X2JAX47" # Measurement of Cardiac Output using Echocardiography, New Technology
  ),
  echo_icd10_dx = c(
    "Z13.6" # Encounter for screening for cardiovascular disorders
  ),

  # Stress test (nuclear cardiology)
  stress_test_cpt = c(
    "78451", # Myocardial perfusion imaging, SPECT, single study at rest or stress
    "78452" # Myocardial perfusion imaging, SPECT, multiple studies at rest and stress
  ),

  # Electrocardiogram
  ecg_cpt = c(
    "93000", # Electrocardiogram, routine ECG with 12 leads; with interpretation and report
    "93005", # Electrocardiogram, routine ECG, tracing only
    "93010", # Electrocardiogram, routine ECG, interpretation and report only
    "93015", # Cardiovascular stress test with ECG monitoring and supervision
    "93016", # Cardiovascular stress test, physician supervision only
    "93017", # Cardiovascular stress test, tracing only
    "93018", # Cardiovascular stress test, interpretation and report only
    "93040", # Rhythm ECG, 1-3 leads; with interpretation and report
    "93041", # Rhythm ECG, 1-3 leads; tracing only
    "93042" # Rhythm ECG, 1-3 leads; interpretation and report only
  ),
  ecg_icd10_dx = c(
    "Z13.6" # Encounter for screening for cardiovascular disorders
  ),

  # MUGA (Multiple Gated Acquisition scan)
  muga_cpt = c(
    "78472", # Cardiac blood pool imaging, gated equilibrium, planar; single study at rest
    "78473", # Cardiac blood pool imaging, gated equilibrium, planar; multiple studies
    "78481", # Cardiac blood pool imaging, first pass technique; single study at rest
    "78483", # Cardiac blood pool imaging, first pass technique; multiple studies
    "78494", # Cardiac blood pool imaging, gated equilibrium, SPECT; single study
    "78496" # Cardiac blood pool imaging, gated equilibrium with wall motion study
  ),
  muga_icd10pcs = c(
    "C21G1ZZ", # Planar Nuclear Medicine Imaging of Heart using Technetium 99m
    "C22G1ZZ" # Tomographic Nuclear Medicine Imaging of Heart using Technetium 99m
  ),

  # Pulmonary function test
  pft_cpt = c(
    "94010", # Spirometry (FVC, FEV1, FEF)
    "94011", # Spirometry measurement, pediatric patients
    "94012", # Spirometry measurement, pediatric patients, minimum 2 curves
    "94060", # Spirometry with bronchodilator response
    "94070", # Bronchospasm provocation evaluation with multiple spirometric determinations
    "94150", # Vital capacity, total
    "94200", # Maximum breathing capacity (MVV or MBC)
    "94375", # Respiratory flow volume loop
    "94726", # Plethysmography for determination of lung volumes and airway resistance
    "94727", # Gas dilution techniques for determination of lung volumes
    "94729" # Diffusing capacity (DLCO)
  ),
  pft_icd10_dx = c(
    "Z13.83" # Encounter for screening for respiratory disorder NEC
  ),

  # Thyroid stimulating hormone (TSH)
  tsh_cpt = c(
    "84443" # Thyroid stimulating hormone (TSH) assay
  ),
  tsh_hcpcs = c(
    "224576" # TSH lab test (Medicare clinical lab code)
  ),
  tsh_loinc = c(
    "11580-8", # Thyrotropin [Units/volume] in Serum or Plasma
    "3024-7" # Thyrotropin [Units/volume] in Serum or Plasma (variant)
  ),

  # Complete blood count (CBC)
  cbc_cpt = c(
    "85025", # Blood count; complete (CBC), automated (Hgb, Hct, RBC, WBC and platelet count)
    "85027" # Blood count; complete (CBC), automated (RBC, WBC, Hgb, Hct, MCV, MCH, MCHC)
  ),
  cbc_hcpcs = c(
    "G0306", # CBC without differential (Medicare preventive service)
    "G0307" # CBC with differential (Medicare preventive service)
  ),
  cbc_loinc = c(
    "58410-2", # CBC panel - Blood by Automated count
    "57021-8", # CBC W Auto Differential panel - Blood
    "57782-5", # CBC W Ordered Manual Differential panel - Blood
    "57022-6", # CBC W Differential panel - Blood (unspecified method)
    "24364-2" # CBC panel - Blood (alternate)
  )
)

# ------------------------------------------------------------------------------
# 5.7 LAB CODES (Phase 10) -- transcribed from VariableDetails.xlsx "Labs" sheet
# ------------------------------------------------------------------------------
#
# Lab types: CRP, ALT, AST, ALP, GGT, Bilirubin, Platelets, FOBT
# TSH and CBC LOINC codes are included here (duplicated from SURVEILLANCE_CODES
# for convenience in lab-specific queries)
#
# Note: platelets LOINC 777-3 is broad (covers all platelet count methods).
# APRI Index (86465-2) and PDF (80563-0) are derived/calculated values included
# for completeness as they appear in the Labs sheet.
#
# Source: VariableDetails.xlsx "Labs" sheet (2025 extract)
LAB_CODES <- list(
  # C-reactive protein
  crp_cpt = c("86141"), # CRP, high sensitivity (cardiac)
  crp_loinc = c("30522-7"), # C-Reactive Protein, Cardiac (high sensitivity)

  # Liver function tests -- ALT
  alt_cpt = c("84460"), # Alanine amino transferase (ALT/SGPT)
  alt_loinc = c("1742-6"), # ALT [Enzymatic activity/volume] in Serum or Plasma

  # Liver function tests -- AST
  ast_cpt = c("84450"), # Aspartate amino transferase (AST/SGOT)
  ast_loinc = c("1920-8"), # AST [Enzymatic activity/volume] in Serum or Plasma

  # Alkaline phosphatase
  alp_cpt = c("84075"), # Alkaline phosphatase
  alp_loinc = c("6768-6"), # ALP [Enzymatic activity/volume] in Serum or Plasma

  # GGT (gamma-glutamyl transferase)
  ggt_cpt = c("82977"), # Glutamyltransferase, gamma (GGT)
  ggt_loinc = c("2324-2"), # GGT [Enzymatic activity/volume] in Serum or Plasma

  # Bilirubin
  bilirubin_cpt = c("82247"), # Bilirubin, total
  bilirubin_loinc = c(
    "1975-2", # Bilirubin, Total [Mass/volume] in Serum or Plasma
    "1968-7", # Bilirubin Fraction, Neonatal
    "1971-1" # Bili, Indirect, Neonatal
  ),

  # Platelets (from Labs sheet -- no CPT listed)
  platelets_loinc = c(
    "777-3", # Platelets [#/volume] in Blood by Automated count
    "86465-2", # APRI Index (APRI = AST/Platelet Ratio Index, derived value)
    "80563-0" # PDF (platelet distribution function, derived value)
  ),

  # Fecal occult blood test (FOBT)
  fobt_cpt = c("82274"), # Blood, occult, by immunoassay (FOBT, iFOBT)
  fobt_loinc = c("29771-3"), # Hemoglobin.gastrointestinal [Presence] in Stool by Immunoassay

  # TSH (duplicated from SURVEILLANCE_CODES for lab query convenience)
  tsh_loinc = c(
    "11580-8", # Thyrotropin [Units/volume] in Serum or Plasma
    "3024-7" # Thyrotropin [Units/volume] in Serum or Plasma (variant)
  ),

  # CBC (duplicated from SURVEILLANCE_CODES for lab query convenience)
  cbc_loinc = c(
    "58410-2", # CBC panel - Blood by Automated count
    "57021-8", # CBC W Auto Differential panel - Blood
    "57782-5", # CBC W Ordered Manual Differential panel - Blood
    "57022-6", # CBC W Differential panel - Blood (unspecified method)
    "24364-2" # CBC panel - Blood (alternate)
  )
)

# ------------------------------------------------------------------------------
# 5.8 SURVIVORSHIP CODES (Phase 10) -- personal history codes per D-09
# ------------------------------------------------------------------------------
#
# Used by 14_survivorship_encounters.R to identify patients with personal history
# of chemotherapy/radiation (cancer survivor status).
#
# ICD-9-CM V codes and ICD-10-CM Z codes for personal history of chemotherapy,
# radiation, and antineoplastic therapy.
#
# Source: RESEARCH.md D-09 verified NUCC/ICD codes
SURVIVORSHIP_CODES <- list(
  personal_history_icd9 = c(
    "V87.41", # Personal history of antineoplastic chemotherapy
    "V87.42", # Personal history of monoclonal drug therapy
    "V87.43", # Personal history of estrogen therapy
    "V87.46", # Personal history of immunosuppression therapy
    "V15.3" # Personal history of irradiation
  ),
  personal_history_icd10 = c(
    "Z92.21", # Personal history of antineoplastic chemotherapy
    "Z92.22", # Personal history of monoclonal drug therapy
    "Z92.23", # Personal history of estrogen therapy
    "Z92.25", # Personal history of immunosuppression therapy
    "Z92.3" # Personal history of irradiation
  )
)

# ------------------------------------------------------------------------------
# 5.5b TREATMENT TYPE DEFINITIONS (Phase quick: centralized from duplicate script definitions)
# ------------------------------------------------------------------------------

# Standard treatment types for analysis (used across treatment inventory, duration, episode scripts).
# Phase 219.5-04 fix: new drug types (Brentuximab Vedotin, Nivolumab, Pembrolizumab) are NOT
# added here — doing so breaks R/26, R/25, R/20 which loop over this list expecting extractors
# for each type. New types appear only in DEATH_RULE_TREATMENT_TYPES (for death-rule filtering)
# and TREATMENT_TYPE_COLORS (for Gantt styling). apply_own_drug_type() sets them at output time.
TREATMENT_TYPES <- c("Chemotherapy", "Radiation", "Proton Therapy", "SCT", "Immunotherapy")

# Treatment type colors for xlsx styling (8-char hex with FF alpha prefix)
# Canonical palette covering all treatment analysis and Gantt visualization needs
TREATMENT_TYPE_COLORS <- c(
  list(
    Chemotherapy      = list(fill = "FFDCEEFB", font = "FF0B5394"), # light blue / dark blue
    Radiation         = list(fill = "FFDDF4E1", font = "FF274E13"), # light green / dark green
    `Proton Therapy`  = list(fill = "FFFDE7CC", font = "FF8B4513"), # light orange / saddle brown
    SCT               = list(fill = "FFFFF4D6", font = "FF7F6000"), # light yellow / dark olive
    Immunotherapy     = list(fill = "FFE8DCF4", font = "FF4C1D7A"), # light purple / dark purple
    `HL Diagnosis`    = list(fill = "FFFFF0D6", font = "FF8B6914"), # light gold / dark gold
    Death             = list(fill = "FFFDE8E8", font = "FF991B1B"), # light red / dark red
    `Supportive Care` = list(fill = "FFD5F5F0", font = "FF0E6655"), # light teal / dark teal
    Unrelated         = list(fill = "FFF3F4F6", font = "FF6B7280") # light gray / medium gray
  ),
  if (DRUG_OWN_LABELS_SWITCH) list(
    `Brentuximab Vedotin` = list(fill = "FFD5F5D5", font = "FF1A6B1A"), # light green / dark green (#2CA02C)
    Nivolumab             = list(fill = "FFF5D5D5", font = "FF8B1A1A"), # light red / dark red (#D62728)
    Pembrolizumab         = list(fill = "FFE8D5F5", font = "FF5B2D7A")  # light purple / dark purple (#9467BD)
  )
)

# Disjoint-code guard: code sets must not overlap (checked at source() time). Phase 219.5-02.
stopifnot(
  "BV and Nivo RxNorm sets must be disjoint"    = length(intersect(BV_RXNORM_CUIS,   NIVO_RXNORM_CUIS))   == 0,
  "BV and Pembro RxNorm sets must be disjoint"  = length(intersect(BV_RXNORM_CUIS,   PEMBRO_RXNORM_CUIS)) == 0,
  "Nivo and Pembro RxNorm sets must be disjoint"= length(intersect(NIVO_RXNORM_CUIS, PEMBRO_RXNORM_CUIS)) == 0,
  "BV HCPCS and Nivo HCPCS must be disjoint"   = length(intersect(BV_HCPCS,         NIVO_HCPCS))         == 0,
  "Pembro HCPCS and BV HCPCS must be disjoint" = length(intersect(PEMBRO_HCPCS,     BV_HCPCS))           == 0,
  "Pembro HCPCS and Nivo HCPCS must be disjoint"= length(intersect(PEMBRO_HCPCS,    NIVO_HCPCS))          == 0
)

# Phase 219.5-04 / am_N: own treatment-type labels for brentuximab, nivolumab, pembrolizumab.
#
# apply_own_drug_type() relabels ROW-LEVEL data (one triggering_code and one drug_name per row).
# It acts only on rows whose incoming treatment_type is "Immunotherapy": a Chemotherapy row
# (including one whose aggregated drug_names mention one of the three drugs) is never relabelled.
# Code tier first (exact code match against the per-drug code sets); the name tier only applies
# to rows whose code did not match any of the three sets.
# Do NOT call it on episode rows with aggregated triggering_codes / drug_names: an episode with
# more than one of the three drugs would take a single label. R/26 instead builds each drug's
# episodes as its own stream with split_dates_by_own_label() before episodes are formed.
#
# Returns treatment_type unchanged when DRUG_OWN_LABELS_SWITCH is off.
apply_own_drug_type <- function(treatment_type,
                                 triggering_code = NULL,
                                 drug_name       = NULL) {
  if (!DRUG_OWN_LABELS_SWITCH) return(treatment_type)
  n <- length(treatment_type)
  if (is.null(triggering_code)) triggering_code <- rep(NA_character_, n)
  if (is.null(drug_name))       drug_name       <- rep(NA_character_, n)

  code <- trimws(ifelse(is.na(triggering_code), "", triggering_code))
  bv_code     <- nchar(code) > 0 & code %in% c(BV_HCPCS,     BV_RXNORM_CUIS)
  nivo_code   <- nchar(code) > 0 & code %in% c(NIVO_HCPCS,   NIVO_RXNORM_CUIS)
  pembro_code <- nchar(code) > 0 & code %in% c(PEMBRO_HCPCS, PEMBRO_RXNORM_CUIS)
  any_code    <- bv_code | nivo_code | pembro_code

  # Phase 219.6: a name-identified MED_ADMIN row carries triggering_code "NAME:<drug>". Read the drug from it
  # when no drug_name is available (the R/26 streams and R/142 use the code tier only). Switch-gated.
  if (MEDADMIN_NAME_MATCH_SWITCH) {
    from_code <- ifelse(startsWith(code, "NAME:"), substring(code, 6L), "")
    drug_name <- ifelse(nchar(trimws(ifelse(is.na(drug_name), "", drug_name))) > 0, drug_name, from_code)
  }
  dn <- tolower(trimws(ifelse(is.na(drug_name), "", drug_name)))
  bv_name     <- !any_code & nchar(dn) > 0 & grepl("\\bbrentuximab", dn)
  nivo_name   <- !any_code & nchar(dn) > 0 & grepl("\\b(nivolumab|opdivo)\\b", dn)
  pembro_name <- !any_code & nchar(dn) > 0 & grepl("\\b(pembrolizumab|keytruda)\\b", dn)

  is_immuno <- !is.na(treatment_type) & treatment_type == "Immunotherapy"
  result <- treatment_type
  result[is_immuno & (bv_code     | bv_name)]     <- BRENTUXIMAB_LABEL
  result[is_immuno & (nivo_code   | nivo_name)]   <- NIVOLUMAB_LABEL
  result[is_immuno & (pembro_code | pembro_name)] <- PEMBROLIZUMAB_LABEL
  result
}

# Map the three own labels back to "Immunotherapy" (identity when none are present).
# Used by consumers whose logic is defined on the five extraction types (R/26 180-day loop).
revert_own_labels <- function(treatment_type) {
  ifelse(treatment_type %in% OWN_DRUG_LABELS, "Immunotherapy", treatment_type)
}

# Split the rows of one extractor's date frame into streams, one per own label, so episodes
# are formed per drug (am_N, plan 02 Task 3). Only the "Immunotherapy" extractor is split, and
# only when the switch is on; every other type, and the switch-off case, returns the frame
# unchanged as a single stream. Returns a named list: stream label -> data frame.
# The "Immunotherapy" stream is always present (possibly with zero rows); a drug stream is
# present only when it has at least one row. Code tier only, so it works on frames that have no
# drug_name yet (the 90-day loop); pass drug_name_col = "drug_name" when the frame has it.
split_dates_by_own_label <- function(dates_df, type, drug_name_col = NULL) {
  if (!DRUG_OWN_LABELS_SWITCH || !identical(type, "Immunotherapy") || is.null(dates_df)) {
    out <- list(dates_df); names(out) <- type
    return(out)
  }
  dn <- if (!is.null(drug_name_col) && drug_name_col %in% names(dates_df)) dates_df[[drug_name_col]] else NULL
  lab <- apply_own_drug_type(rep("Immunotherapy", nrow(dates_df)), dates_df$triggering_code, dn)
  out <- list(Immunotherapy = dates_df[lab == "Immunotherapy", , drop = FALSE])
  for (l in OWN_DRUG_LABELS) {
    if (any(lab == l)) out[[l]] <- dates_df[lab == l, , drop = FALSE]
  }
  out
}

# Phase 219.6 follow-up (am_Q, Task 3.5): rows the Chemotherapy extractor captured by free-text name for one of the three
# own-label drugs (Phase 204 name tier, triggering_code "NAME:<drug>") were typed Chemotherapy because that extractor is
# the one that captured them; apply_own_drug_type() relabels only rows that arrive as Immunotherapy. Design rule 1 of
# Phase 219.6 stage 2 says a name-identified row takes the drug's own type, so these rows move to the Immunotherapy
# extractor's frame, where split_dates_by_own_label() gives them their own label like every other row of the drug.
# Acts only with both switches on (R2195_OWN_LABELS and R2196_NAME_MATCH); otherwise returns the frame unchanged.
# Returns list(keep = frame without the moved rows, moved = the moved rows).
split_own_label_name_rows <- function(dates_df) {
  none <- list(keep = dates_df, moved = dates_df[0, , drop = FALSE])
  if (is.null(dates_df) || !DRUG_OWN_LABELS_SWITCH || !MEDADMIN_NAME_MATCH_SWITCH || nrow(dates_df) == 0L) return(none)
  code <- ifelse(is.na(dates_df$triggering_code), "", dates_df$triggering_code)
  lab <- apply_own_drug_type(rep("Immunotherapy", nrow(dates_df)), code)
  mv <- startsWith(code, "NAME:") & lab != "Immunotherapy"
  list(keep = dates_df[!mv, , drop = FALSE], moved = dates_df[mv, , drop = FALSE])
}

# Treatment types recognized as part of the Gantt treatment category
# Includes standard treatments + HL Diagnosis (Gantt timeline marker treated as treatment)
GANTT_TREATMENT_TYPES <- c(TREATMENT_TYPES, "HL Diagnosis")

# Treatment episode window threshold (max days from episode start to define cycle boundary)
# Used by duration/episode analysis (Phase 43, 44)
GAP_THRESHOLD <- 90

# ------------------------------------------------------------------------------
# 5.9 PROVIDER SPECIALTIES (Phase 10) -- NUCC taxonomy codes per D-10
# ------------------------------------------------------------------------------
#
# Used by 14_survivorship_encounters.R and 13_surveillance.R to identify
# oncology provider encounters (surveillance visits with oncology providers).
#
# NUCC taxonomy codes sourced from RESEARCH.md verified NUCC Health Care Provider
# Taxonomy Code Set (effective 2025).
PROVIDER_SPECIALTIES <- list(
  cancer_oncology = c(
    "207RH0000X", # Internal Medicine: Hematology
    "207RH0003X", # Internal Medicine: Hematology & Oncology
    "207RX0202X", # Internal Medicine: Medical Oncology
    "2085R0001X", # Radiology: Radiation Oncology
    "2086X0206X", # Surgery: Surgical Oncology
    "2080P0207X" # Pediatrics: Pediatric Hematology-Oncology
  )
)

# ==============================================================================
# SECTION 7b: DEFENSIVE CODING LIBRARY ----
# ==============================================================================
# WHY load checkmate here: Per D-04, checkmate is loaded once in 00_config.R.
# Since every production script sources 00_config.R (directly or via chain),
# checkmate assertions are available everywhere without per-script library() calls.
# The 5 assertion helpers in R/utils/utils_assertions.R use checkmate functions.
library(checkmate)

# ==============================================================================
# SECTION 7c: DATA.TABLE LIBRARY (Phase 95, v3.0) ----
# ==============================================================================
# WHY load globally: Per D-01, data.table is loaded once in R/00_config.R so it's
# available to all scripts. Phase 96+ functions use data.table for keyed joins
# and fast aggregation. Coexists with dplyr -- conflict-prone functions (between,
# first, last, transpose) use explicit package::function() per D-02.
library(data.table)

# ==============================================================================
# SECTION 7d: KEYED DATA.TABLE LOOKUP TABLES (Phase 95, v3.0) ----
# ==============================================================================
# Converts existing named vectors/lists to keyed data.tables for fast binary-search
# joins in Phases 96-98. Original named vectors are preserved (no behavior change).
# Each data.table is setkey()-ed on its lookup column for O(log n) joins.
#
# Column naming follows D-03: semantic, table-specific names that self-document
# in join syntax. Example: LOOKUP_TABLES_DT$AMC_PAYER_LOOKUP[.("219"), payer_category]
#
# WHY a list: Single access point for all keyed lookups; get_lookup_dt() retrieves
# by name. Downstream code: LOOKUP_TABLES_DT$AMC_PAYER_LOOKUP[.(code), payer_category]

LOOKUP_TABLES_DT <- list(

  # --- AMC_PAYER_LOOKUP: code -> payer_category (per D-03) ---
  AMC_PAYER_LOOKUP = {
    dt <- data.table(
      code = names(AMC_PAYER_LOOKUP),
      payer_category = unname(AMC_PAYER_LOOKUP)
    )
    setkey(dt, code)
    dt
  },

  # --- DRUG_GROUPINGS: code -> drug_group (per D-03) ---
  DRUG_GROUPINGS = {
    dt <- data.table(
      code = names(DRUG_GROUPINGS),
      drug_group = unname(DRUG_GROUPINGS)
    )
    setkey(dt, code)
    dt
  },

  # --- CODE_SUBCATEGORY_MAP: code -> subcategory (per D-03) ---
  CODE_SUBCATEGORY_MAP = {
    dt <- data.table(
      code = names(CODE_SUBCATEGORY_MAP),
      subcategory = unname(CODE_SUBCATEGORY_MAP)
    )
    setkey(dt, code)
    dt
  },

  # --- CANCER_SITE_MAP: prefix -> cancer_site (per D-03) ---
  CANCER_SITE_MAP = {
    dt <- data.table(
      prefix = names(CANCER_SITE_MAP),
      cancer_site = unname(CANCER_SITE_MAP)
    )
    setkey(dt, prefix)
    dt
  },

  # --- TIER_MAPPING: payer_category -> tier (per D-03) ---
  # Source is a list (not named vector), so conversion differs slightly
  TIER_MAPPING = {
    dt <- data.table(
      payer_category = names(TIER_MAPPING),
      tier = as.integer(unlist(TIER_MAPPING))
    )
    setkey(dt, payer_category)
    dt
  },

  # --- TREATMENT_CODES: code / code_system / treatment_type (per D-04) ---
  # Flattened from nested list. Each element name is "treatmenttype_codesystem"
  # (e.g., "chemo_hcpcs", "radiation_cpt", "sct_icd10pcs").
  # Parse name to extract treatment_type and code_system.
  TREATMENT_CODES = {
    rows <- vector("list", length(TREATMENT_CODES))
    for (i in seq_along(TREATMENT_CODES)) {
      element_name <- names(TREATMENT_CODES)[i]
      codes <- TREATMENT_CODES[[i]]

      # Split name on first underscore to get treatment_type and code_system
      # e.g., "chemo_hcpcs" -> treatment_type="chemo", code_system="hcpcs"
      # e.g., "chemo_icd10pcs_prefixes" -> treatment_type="chemo", code_system="icd10pcs_prefixes"
      # e.g., "immunotherapy_dx_icd10" -> treatment_type="immunotherapy", code_system="dx_icd10"
      first_underscore <- regexpr("_", element_name)
      treatment_type <- substr(element_name, 1, first_underscore - 1)
      code_system <- substr(element_name, first_underscore + 1, nchar(element_name))

      rows[[i]] <- data.table(
        code = codes,
        code_system = code_system,
        treatment_type = treatment_type
      )
    }
    dt <- rbindlist(rows)
    setkey(dt, code)
    dt
  }
)

# Sanity check: verify all 6 lookup tables are present and keyed
stopifnot(
  length(LOOKUP_TABLES_DT) == 6,
  all(c("AMC_PAYER_LOOKUP", "DRUG_GROUPINGS", "CODE_SUBCATEGORY_MAP",
        "CANCER_SITE_MAP", "TIER_MAPPING", "TREATMENT_CODES") %in% names(LOOKUP_TABLES_DT))
)

message(sprintf(
  "Built %d keyed data.table lookups: %s",
  length(LOOKUP_TABLES_DT),
  paste(names(LOOKUP_TABLES_DT), collapse = ", ")
))

# ==============================================================================
# SECTION 8: AUTO-SOURCE UTILITY FUNCTIONS ----
# ==============================================================================
# Load all utility modules from R/utils/ subfolder.
# New utils files added in future phases are auto-discovered (D-04).
#
# WHY auto-sourcing: Every downstream script sources R/00_config.R to get access
# to config constants. Auto-sourcing utils here ensures that shared functions
# (date parsing, attrition logging, DuckDB access, ICD normalization, payer helpers,
# PPTX styling, snapshots, treatment helpers) are available in every script
# without requiring 8 individual source() calls.

utils_files <- list.files(
  path = here::here("R/utils"),
  pattern = "\\.R$",
  full.names = TRUE
)

if (length(utils_files) == 0) {
  warning("No utility files found in R/utils/ -- expected at least 8 modules")
} else {
  invisible(lapply(utils_files, source))
  message(sprintf("Loaded %d utility modules from R/utils/", length(utils_files)))
}

# ==============================================================================
# End of configuration

# ---- PHASE 205: REGIMEN + LINE-OF-THERAPY CONFIG ----

# Concurrency window: drugs within +/- CONCURRENCY_WINDOW_DAYS of episode start
# count toward the same regimen. REGL-02.
CONCURRENCY_WINDOW_DAYS <- 7L

# LOT gap: treatment-free gap of >= LOT_GAP_DAYS between non-maintenance drug
# administrations triggers a new line. REGL-03. Open decision REGL-06.
LOT_GAP_DAYS <- 90L

# Round 5: a same-family restart (e.g. BV mono -> BV mono) stays on the same line
# unless the gap is >= LOT_SAME_FAMILY_RESTART_DAYS. A change of regimen family
# always starts a new line. Open decision REGL-06 (D-205-LOT-RESTART).
LOT_SAME_FAMILY_RESTART_DAYS <- 365L

# Drug families classified as maintenance (do not start a new LOT). REGL-03.
MAINTENANCE_DRUG_CLASSES <- c("BV_consolidation", "Rituximab_mono")

# Regimen dictionary. Each entry:
#   drugs: canonical drug names (from DRUG_NAME_ALIASES values) that together
#          define the regimen. All listed drugs must be present in the episode
#          within CONCURRENCY_WINDOW_DAYS. REGL-01.
#   exclusive: if TRUE, presence of any unlisted chemo agent disqualifies.
#   maintenance: if TRUE, episodes matching this family do not start a new LOT.
REGIMEN_DICT <- list(
  # --- Strict ABVD family (exclusive: no other agent) ---
  ABVD = list(
    drugs       = c("Doxorubicin", "Bleomycin", "Vinblastine", "Dacarbazine"),
    exclusive   = TRUE,
    maintenance = FALSE
  ),
  AVD = list(
    drugs       = c("Doxorubicin", "Vinblastine", "Dacarbazine"),
    exclusive   = TRUE,
    maintenance = FALSE
  ),
  `BV+AVD` = list(
    drugs       = c("Brentuximab Vedotin", "Doxorubicin", "Vinblastine", "Dacarbazine"),
    exclusive   = TRUE,
    maintenance = FALSE
  ),
  `Nivo+AVD` = list(
    drugs       = c("Nivolumab", "Doxorubicin", "Vinblastine", "Dacarbazine"),
    exclusive   = TRUE,
    maintenance = FALSE
  ),
  # ABVD_PLUS (Phase 201 concept, kept until D-201-01 is decided): AVD drugs plus
  # any agent other than BV / nivolumab. Reached only after the strict entries
  # above fail, so it never shadows ABVD / AVD / BV+AVD / Nivo+AVD.
  ABVD_PLUS = list(
    drugs       = c("Doxorubicin", "Vinblastine", "Dacarbazine"),
    exclusive   = FALSE,
    maintenance = FALSE,
    loose       = TRUE
  ),
  # Two or more ABVD drugs, nothing else (e.g. Bleomycin+Dacarbazine+Doxorubicin).
  # subset_min = minimum number of distinct ABVD drugs present. REGL-06 partial-AVD.
  `ABVD/AVD partial` = list(
    drugs       = c("Doxorubicin", "Bleomycin", "Vinblastine", "Dacarbazine"),
    subset_min  = 2L,
    exclusive   = TRUE,
    maintenance = FALSE,
    loose       = TRUE
  ),
  # --- BEACOPP: bleo + etop + dox + cyclo + vincr, +/- procarbazine / prednisone ---
  BEACOPP = list(
    drugs       = c("Bleomycin", "Etoposide", "Doxorubicin", "Cyclophosphamide",
                    "Vincristine"),
    optional    = c("Procarbazine", "Prednisone"),
    exclusive   = TRUE,
    maintenance = FALSE
  ),
  escBEACOPP = list(
    drugs       = c("Bleomycin", "Etoposide", "Doxorubicin", "Cyclophosphamide",
                    "Vincristine", "Procarbazine", "Prednisone"),
    exclusive   = FALSE,
    maintenance = FALSE,
    detectable  = FALSE,
    note        = "Distinguish from BEACOPP by dose; not auto-matched. Needs SME confirmation (REGL-06)"
  ),
  # --- CHOP family. Order: R-CHOP, R-CVP, CHOEP, CHOP (first match wins) ---
  `R-CHOP` = list(
    drugs       = c("Rituximab", "Cyclophosphamide", "Doxorubicin", "Vincristine"),
    optional    = "Prednisone",
    exclusive   = FALSE,
    maintenance = FALSE
  ),
  `R-CVP` = list(
    drugs       = c("Rituximab", "Cyclophosphamide", "Vincristine", "Prednisone"),
    exclusive   = TRUE,
    maintenance = FALSE
  ),
  CHOEP = list(
    drugs       = c("Cyclophosphamide", "Doxorubicin", "Vincristine", "Etoposide"),
    optional    = "Prednisone",
    exclusive   = TRUE,
    maintenance = FALSE
  ),
  CHOP = list(
    drugs       = c("Cyclophosphamide", "Doxorubicin", "Vincristine"),
    optional    = "Prednisone",
    exclusive   = TRUE,
    maintenance = FALSE
  ),
  Pediatric = list(
    drugs       = c("Doxorubicin", "Vincristine", "Etoposide", "Prednisone",
                    "Cyclophosphamide"),
    exclusive   = FALSE,
    maintenance = FALSE,
    note        = "ABVE-PC/OEPA-COPDAC/BV-AVEPC; SME confirmation needed (REGL-06)"
  ),
  # --- Bendamustine ---
  BR = list(
    drugs       = c("Bendamustine", "Rituximab"),
    exclusive   = TRUE,
    maintenance = FALSE
  ),
  `Bendamustine mono` = list(
    drugs       = "Bendamustine",
    exclusive   = TRUE,
    maintenance = FALSE
  ),
  # --- BEAM: conditioning only near an SCT episode, otherwise Salvage ---
  BEAM_conditioning = list(
    drugs            = c("Carmustine", "Etoposide"),
    optional         = c("Cytarabine", "Melphalan"),
    exclusive        = TRUE,
    maintenance      = FALSE,
    requires_near_sct = TRUE,
    label            = "Conditioning (BEAM)"
  ),
  BEAM_salvage = list(
    drugs       = c("Carmustine", "Etoposide"),
    optional    = c("Cytarabine", "Melphalan"),
    exclusive   = TRUE,
    maintenance = FALSE,
    label       = "Salvage",
    detail      = "BEAM (no SCT nearby)"
  ),
  # --- Salvage families: one label, family kept in regimen_detail ---
  Salvage_ICE = list(
    drugs = c("Ifosfamide", "Carboplatin", "Etoposide"),
    exclusive = FALSE, maintenance = FALSE, label = "Salvage", detail = "ICE"
  ),
  Salvage_ESHAP = list(
    drugs = c("Etoposide", "Cisplatin", "Cytarabine"),
    exclusive = FALSE, maintenance = FALSE, label = "Salvage", detail = "ESHAP"
  ),
  Salvage_DHAP = list(
    drugs = c("Cisplatin", "Cytarabine"),
    exclusive = FALSE, maintenance = FALSE, label = "Salvage", detail = "DHAP"
  ),
  Salvage_GVD = list(
    drugs = c("Gemcitabine", "Vinorelbine", "Doxorubicin"),
    exclusive = FALSE, maintenance = FALSE, label = "Salvage", detail = "GVD"
  ),
  Salvage_GDP = list(
    drugs = c("Gemcitabine", "Cisplatin"),
    exclusive = FALSE, maintenance = FALSE, label = "Salvage", detail = "GDP"
  ),
  Salvage_gemcitabine = list(
    drugs = "Gemcitabine",
    exclusive = FALSE, maintenance = FALSE, label = "Salvage",
    detail = "gemcitabine-based"
  ),
  Salvage_platinum = list(
    drugs = character(0),
    any_of = c("Cisplatin", "Carboplatin", "Oxaliplatin"),
    exclusive = FALSE, maintenance = FALSE, label = "Salvage",
    detail = "platinum-based"
  ),
  # --- Not lymphoma-directed: excluded from LOT and first-line ---
  Leuprolide = list(
    drugs = "Leuprolide", exclusive = TRUE, maintenance = FALSE,
    label = "Non-lymphoma / supportive", detail = "leuprolide"
  ),
  Methotrexate_autoimmune = list(
    drugs = "Methotrexate", exclusive = TRUE, maintenance = FALSE,
    requires_immune = TRUE,
    label = "Non-lymphoma / supportive", detail = "methotrexate alone, autoimmune dx"
  ),
  # --- Maintenance families ---
  Rituximab_mono = list(
    drugs       = c("Rituximab"),
    exclusive   = TRUE,
    maintenance = TRUE
  ),
  BV_consolidation = list(
    drugs            = c("Brentuximab Vedotin"),
    exclusive        = TRUE,
    maintenance      = TRUE,
    requires_prior_sct = TRUE,
    note             = "BV mono only when an SCT episode precedes it within BV_CONSOLIDATION_SCT_WINDOW_DAYS (REGL-06-C)"
  ),
  # --- Immunotherapy agents given alone / combined (quick 261114 round 4) ---
  # BV_consolidation (above) wins when an SCT episode precedes; otherwise BV mono
  # is a salvage line. Evaluated after the *+AVD entries, so those still win.
  `BV mono` = list(
    drugs = "Brentuximab Vedotin", exclusive = TRUE, maintenance = FALSE
  ),
  `BV+Nivo` = list(
    drugs = c("Brentuximab Vedotin", "Nivolumab"), exclusive = TRUE, maintenance = FALSE
  ),
  `BV+PD-1` = list(
    drugs = c("Brentuximab Vedotin", "Pembrolizumab"), exclusive = TRUE, maintenance = FALSE
  ),
  # PD-1 mono: nivolumab and/or pembrolizumab alone. detail = agent(s);
  # both agents = switch.
  `PD-1 mono` = list(
    drugs = character(0), any_of = c("Nivolumab", "Pembrolizumab"),
    exclusive = TRUE, maintenance = FALSE, detail_agents = TRUE
  ),
  # Checkpoint inhibitors not used in HL (incl. ipilimumab / atezolizumab + nivolumab).
  `Other checkpoint (non-HL)` = list(
    drugs = character(0),
    any_of = c("Durvalumab", "Atezolizumab", "Ipilimumab", "Cemiplimab"),
    optional = c("Nivolumab", "Pembrolizumab"),
    exclusive = TRUE, maintenance = FALSE, detail_agents = TRUE
  ),
  `Non-HL agent` = list(
    drugs = character(0), any_of = c("Pentostatin", "Mogamulizumab"),
    exclusive = TRUE, maintenance = FALSE, detail_agents = TRUE
  )
)

# Supportive agents never make an ABVD episode "ABVD_PLUS" (D-201-01, proposed: yes).
# GnRH agonists used for fertility preservation. Exact canonical names.
SUPPORTIVE_AGENTS <- c("Leuprolide", "Goserelin", "Triptorelin", "Histrelin",
                       "Nafarelin", "Buserelin")

# BEAM conditioning counts as "near SCT" when the episode starts within this many
# days before sct_start or after sct_stop.
BEAM_SCT_WINDOW_DAYS <- 30L

# BV consolidation must start on/after an SCT episode start and no later than
# SCT episode stop + this many days. Assumed default = LOT_GAP_DAYS (REGL-06-C).
BV_CONSOLIDATION_SCT_WINDOW_DAYS <- 90L

# ------------------------------------------------------------------------------
# Phase 218 (AGE-01..06): age rule, D-AGE-1 CLOSED 2026-12-10 (analyst decision). Age comes from
#   DEMOGRAPHIC.BIRTH_DATE only; a masked birth date is stored as the number 90 (90 or older); any derived
#   or registry age from 90 to 120 is capped at 90; registry 200 = 90, 999 = missing. The former
#   age mask option switch (a/b) was removed. Helper: age_from_dob() in R/utils/utils_age_masking.R.
# ------------------------------------------------------------------------------

# ------------------------------------------------------------------------------
# Phase 219 (DX-01, DX-02): confirmed HL diagnosis date and the EMM NHL decision
# ------------------------------------------------------------------------------
# HL_DX_DATE_RULE (env R219_HL_DX_DATE_RULE):
#   "new" (default) = Analytic Manual: TR diagnosis date of the HL-histology record when the patient
#         has one, else the first HL diagnosis-code date. EMM Final.Decision "Include, but don't use
#         TR diagnosis date" -> first HL diagnosis-code date.
#   "old" = pre-Phase 219 R/47: earlier of the DIAGNOSIS HL date and the earliest TR
#         DATE_OF_DIAGNOSIS of any TR record.
# EMM Final.Decision "NHL": CLOSED 2026-12-10 (analyst decision). The patient is counted as NHL: tumor
#   registry NHL only (tr_hl_dx FALSE, tr_nhl_dx TRUE), so the existing rule that excludes registry NHL
#   without registry HL removes the patient from the HL cohort. There is no switch (the former
#   TR_NHL_DECISION / R219_NHL_DECISION was removed); R/219 reports the cohort before and after the
#   decision, and its "before" figure reproduces the earlier 9,179 cohort for comparison.
#   Applied in build_tr_lymphoma_flags() via apply_nhl_decision_to_flags().
# TR_BOTH_EMM_PATH (env R219_TR_BOTH_EMM): the EMM workbook; never hard-code patient IDs.
# Helpers: R/utils/utils_hl_dx_date.R.
# ------------------------------------------------------------------------------
HL_DX_DATE_RULE <- tolower(Sys.getenv("R219_HL_DX_DATE_RULE", "new"))
stopifnot(HL_DX_DATE_RULE %in% c("new", "old"))
# HL_DX_DOB_CONFLICT_SWITCH (env R219_DOB_CONFLICT, "off" default / "on"): D02 decided option B
#   (GG, 2026-12-18): OFF by default. A patient flagged tr_demo_dob_conflict (a TR1 / TR2 birth year more
#   than one year from the unmasked DEMOGRAPHIC birth year; TR3 and masked years skipped) is reported,
#   no rule applied: stays in the cohort and takes the registry HL date like any other registry patient.
#   Age comes from the DEMOGRAPHIC birth date. "on" (kept, not default): the flagged patient does not
#   take a registry diagnosis date; the first HL diagnosis-code date is used (path
#   dob_conflict_first_code), exactly as Phase 219 produced. See resolve_hl_dx_date(), utils_age_masking.R.
HL_DX_DOB_CONFLICT_SWITCH <- {
  v <- tolower(Sys.getenv("R219_DOB_CONFLICT", "off"))
  stopifnot(v %in% c("on", "off"))
  v == "on"
}
# HL_DX_PRE_WINDOW (env R219_PRE_WINDOW): "separate" (default) keeps the manual's date rule unchanged and
# reports, in R/219, the patients whose confirmed HL date is before HL_DX_STUDY_START (bands in years) and
# before their first encounter in the data, old rule and new rule side by side. "off" skips that sheet.
# Neither value changes any date or cohort membership; what to do with those dates is a team decision.
HL_DX_STUDY_START <- as.Date(Sys.getenv("R219_STUDY_START", "2012-01-01"))
stopifnot(!is.na(HL_DX_STUDY_START))
HL_DX_PRE_WINDOW <- tolower(Sys.getenv("R219_PRE_WINDOW", "separate"))
stopifnot(HL_DX_PRE_WINDOW %in% c("separate", "off"))
# First-encounter sentinel floor (203 schema: ENCOUNTER ADMIT_DATE sentinels such as 1901 excluded)
HL_DX_ENC_SENTINEL_CUTOFF <- as.Date("1990-01-01")
TR_BOTH_EMM_PATH <- {
  v <- Sys.getenv("R219_TR_BOTH_EMM", "")
  if (nzchar(v)) v else if (is.null(CONFIG$tr_review_dir)) NULL else
    file.path(CONFIG$tr_review_dir, "tr_both_hl_nhl_dx_EMM.xlsx")
}
# ==============================================================================
