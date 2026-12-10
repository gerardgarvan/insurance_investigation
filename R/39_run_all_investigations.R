# ==============================================================================
# R/39_run_all_investigations.R
# ==============================================================================
# [161-07 audit] Exempt: does not use DEATH_DATE for an endpoint. Orchestration script only.
#
# Purpose:
#   Run the full pipeline end-to-end: data loading, cohort building, episode
#   classification, DuckDB ingest, all investigation scripts, cancer site
#   analysis, code resolution, exports, visualizations, then render the gap
#   resolution report and generate the delivery manifest.
#
# Inputs:
#   - Raw PCORnet CDM CSVs (CONFIG / PCORNET_PATHS) and the DuckDB build
#   - All downstream inputs are produced by the scripts this file sources
#
# Outputs:
#   Upstream:
#     - cache/outputs/treatment_episodes.rds
#     - cache/outputs/treatment_episode_detail.rds
#     - output/confirmed_hl_cohort.rds
#     - cache/outputs/validated_death_dates.rds
#     - cache/outputs/code_descriptions.rds
#   Investigation:
#     - output/condition_linkage_investigation.xlsx (G1)
#     - output/drug_grouping_instances.xlsx (G2)
#     - output/co_administration_analysis.xlsx (G3)
#     - output/death_date_summary.xlsx (G15)
#     - output/pre_diagnosis_treatments.xlsx (G5)
#     - output/secondary_malignancy_table.xlsx
#     - output/code_verification.xlsx (G8/G10/G11)
#     - output/hl_nhl_overlap_validation.xlsx (G4)
#     - output/death_cause_quality.xlsx
#     - output/tableau_table1_encounter_cancer_codes.xlsx (TABLE-1)
#     - output/tableau_table2_chemo_drugs_by_class.xlsx (TABLE-2)
#     - output/episode_level_drug_grouping_tables.xlsx
#   Cancer Site:
#     - output/tables/cancer_site_frequency.xlsx
#     - output/tables/all_codes_inventory.xlsx
#     - output/tables/cancer_site_confirmation.xlsx
#     - output/tables/cancer_site_confirmation_7day.xlsx
#     - output/tables/cancer_summary.xlsx
#     - output/tables/cancer_summary_table.xlsx (R/46: 54 categories / 1810 codes)
#     - output/tables/cancer_summary_refined_table.xlsx (R/47: 49 categories / 1396 codes)
#     - output/tables/cancer_summary_post_hl.xlsx
#     - output/tables/cancer_summary_table_pre_post.xlsx
#   Code Analysis & Exports:
#     - output/all_codes_resolved.xlsx
#     - output/source_coverage_analysis.xlsx
#     - output/venn_lymphoma_3way_summary.csv
#     - output/tables/code_reference.xlsx
#     - output/gantt_episodes.csv
#     - output/gantt_detail.csv
#   Visualization:
#     - output/figures/waterfall_attrition.png
#     - output/figures/sankey_patient_flow.png
#     - output/figures/venn_hl_nlphl.png
#     - output/<date>_insurance_tables.pptx
#   Report & Manifest:
#     - output/gap_resolution_report.html (compiled report)
#     - output/delivery_manifest.xlsx (file inventory)
#
# Dependencies:
#   Raw PCORnet CDM CSV files on filesystem (paths in R/00_config.R)
#   For R/42: cache/outputs/unmatched_codes_classified.rds and
#             cache/outputs/unmatched_ndc_classified.rds from prior R/21+R/22 runs
#
# Requirements: REPORT-01, REPORT-02
# ==============================================================================

rm(list = ls())

# ==============================================================================
# SECTION 1: CONFIGURATION ----
# ==============================================================================

# Ensure no stale p143 options from a prior interactive session carry into this orchestrated run.
options(p143_episodes_rds = NULL, p143_detail_rds = NULL, p143_out_suffix = NULL)

# Guard: Must run from project root (all relative paths assume it)
if (!file.exists("R/00_config.R")) {
  # Try to find project root and set it
  if (file.exists(here::here("R/00_config.R"))) {
    setwd(here::here())
    message("  Working directory set to project root: ", getwd())
  } else {
    stop("R/39 must be run from the project root directory (where R/00_config.R lives).\n",
         "  Current directory: ", getwd(), "\n",
         "  Fix: setwd() to project root, then source this script.")
  }
}

message("\n", paste(rep("=", 70), collapse = ""))
message("  R/39: Full Pipeline + Investigation Scripts + Report")
message(paste(rep("=", 70), collapse = ""), "\n")

start_time <- Sys.time()

# Helper to run a script with error handling and handler cleanup
run_script <- function(script, results_df) {
  message(paste(rep("-", 70), collapse = ""))
  message(paste0("  Running: ", script))
  message(paste(rep("-", 70), collapse = ""))

  globalCallingHandlers(NULL)

  status <- tryCatch({
    source(script, local = new.env(parent = globalenv()))
    "OK"
  }, error = function(e) {
    conditionMessage(e)
  })

  globalCallingHandlers(NULL)

  if (status == "OK") {
    message(paste0("\n  ** ", script, " -- OK **\n"))
  } else {
    message(paste0("\n  ** ", script, " -- FAILED: ", status, " **\n"))
  }

  rbind(results_df, data.frame(
    script = script,
    status = if (status == "OK") "OK" else "FAILED",
    error_msg = if (status == "OK") "" else status,
    stringsAsFactors = FALSE
  ))
}

results <- data.frame(
  script = character(),
  status = character(),
  error_msg = character(),
  stringsAsFactors = FALSE
)

# ==============================================================================
# SECTION 2: UPSTREAM PIPELINE -- Data Loading & Cohort Building ----
# ==============================================================================

message(paste(rep("=", 70), collapse = ""))
message("  STAGE 1: Upstream Pipeline (data loading -> episode classification)")
message(paste(rep("=", 70), collapse = ""), "\n")

# R/03 must precede R/14: promotes a fresh pcornet.duckdb so all Stage 1+ scripts
# read from the same database. Running R/14 first would cause a split-run where
# Stage 1 queries hit the old DB while Stage 2-6 queries hit the new one (D-13).
results <- run_script("R/03_duckdb_ingest.R", results)

# R/14 auto-sources: R/02 -> R/01 -> R/00 -> utils, plus R/10, R/11, R/12, R/13
results <- run_script("R/14_build_cohort.R", results)

# R/47 produces output/confirmed_hl_cohort.rds (needs R/01 data in memory)
# R/47 auto-sources: R/00, R/01
results <- run_script("R/47_cancer_summary_refined.R", results)

# R/26 produces treatment_episodes.rds and treatment_episode_detail.rds
# R/26 auto-sources: R/00, R/01, R/25
results <- run_script("R/26_treatment_episodes.R", results)

# D-197 staged chain: R/26 → stage1 → R/28 → stage2 → R/53 → R/29 → canonical
# R/28 reads treatment_episodes_stage1.rds → writes treatment_episodes_stage2.rds
# R/28 auto-sources: R/00, utils
results <- run_script("R/28_episode_classification.R", results)

# Phase 143: run R/28 a second time for the 180-day episodes file.
# withr::with_options scopes the p143 options so they cannot leak on error.
# Produces treatment_episodes_180_enriched.rds; does NOT touch stage2 or canonical.
if (file.exists(file.path(CONFIG$cache$outputs_dir, "treatment_episodes_180.rds"))) {
  withr::with_options(
    list(p143_episodes_rds = file.path(CONFIG$cache$outputs_dir, "treatment_episodes_180.rds"),
         p143_detail_rds   = file.path(CONFIG$cache$outputs_dir, "treatment_episode_detail_180.rds"),
         p143_out_rds      = file.path(CONFIG$cache$outputs_dir, "treatment_episodes_180_enriched.rds"),
         p143_out_suffix   = "_180_enriched"),
    source("R/28_episode_classification.R", local = new.env(parent = globalenv()))
  )
} else {
  message("  [143] treatment_episodes_180.rds not found — skipping 180-day enrichment pass.")
}

# R/53 reads treatment_episodes_stage2.rds (from R/28) → writes validated_death_dates.rds
# R/53 must run before R/29; also needed by R/59, R/52
# R/53 auto-sources: R/00, utils
results <- run_script("R/53_death_date_validation.R", results)

# R/29 reads treatment_episodes_stage2.rds + validated_death_dates.rds → canonical treatment_episodes.rds
# Sole final writer of treatment_episodes.rds (D-197-01)
# R/29 auto-sources: R/00, utils
results <- run_script("R/29_first_line_and_death_analysis.R", results)

# R/42 builds code_descriptions.rds lookup (needed by R/52, R/58_code_reference)
# Depends on cached outputs from R/21+R/22 (API scripts run separately)
# R/42 auto-sources: R/00
results <- run_script("R/42_build_code_descriptions.R", results)

upstream_count <- 8

# ==============================================================================
# SECTION 3: INVESTIGATION SCRIPTS ----
# ==============================================================================

message(paste(rep("=", 70), collapse = ""))
message("  STAGE 2: Investigation Scripts (gap analyses)")
message(paste(rep("=", 70), collapse = ""), "\n")

investigation_scripts <- c(
  "R/30_condition_linkage_investigation.R",    # G1:  CONDITION table linkage
  "R/57_drug_grouping_instances.R",            # G2:  Broadened drug grouping
  "R/58_co_administration_analysis.R",         # G3:  Co-administration patterns
  "R/59_death_date_summary.R",                 # G15: Death date cross-tab
  "R/51_post_death_encounter_investigation.R", # Post-death encounter drill-down (Phase 113)
  "R/79_drug_name_consistency_audit.R",        # Drug name consistency audit (Phase 114)
  "R/31_pre_diagnosis_treatments.R",           # G5:  Pre-diagnosis treatments
  "R/32_secondary_malignancy_table.R",         # Secondary malignancy table
  "R/33_code_verification.R",                  # G8/G10/G11: Code verification
  "R/34_hl_nhl_overlap_validation.R",          # G4:  HL+NHL overlap
  "R/35_death_cause_quality.R",                # Death cause quality analysis
  "R/36_tableau_ready_tables.R",               # TABLE-1 and TABLE-2
  "R/56_new_tables_from_groupings.R",          # Episode-level drug grouping tables
  "R/100_ruca_rurality_summary.R",             # RUCA rurality summary (Phase 116)
  # R/101 moved to Stage 4 (after R/52): consumes gantt_episodes.csv (produced by R/52)
  "R/103_death_cause_diagnostic.R",           # Cause-of-death signal inventory diagnostic (Phase 119; read-only)
  "R/102_death_cause_nhl_flag.R",             # Cause-of-death NHL three-state flag CSV (Phase 118; fixed Phase 119 to read DEATH_CAUSE table)
  # R/104 moved to Stage 4 (after R/101): consumes gantt_lifespan.csv (R/101) + gantt_episodes.csv (R/52)
  "R/105_normalize_supportive_care_meaning.R",  # Supportive Care Normalized Meaning column (Phase 120); mutates data/reference/all_codes_resolved_next_tables_v2.1.xlsx in place
  "R/106_zip_change_frequency.R",               # ZIP change frequency investigation (Phase 121); probes LDS_ADDRESS_HISTORY, read-only
  "R/111_doi_classification.R",                 # DoI classification (Phase 128); DuckDB prefix-pull of DIAGNOSIS -> doi_encounters.rds + doi_patients.rds. MUST run before R/112 (emits its .rds inputs).
  "R/112_doi_attribution_report.R",             # DoI attribution (Phase 129); joins rituximab/MTX to DoI dx (co-occurrence) -> doi_attribution_report.xlsx (4 sheets). Consumes R/111's .rds.
  "R/113_confirmed_hl_nhl_tumor_registry_counts.R", # HL/NHL TUMOR_REGISTRY histology count diagnostic (quick-260716); console-only, no file output.
  "R/114_zip9_temporal_lookup.R",                # ZIP9 temporal lookup validation (Phase 137); validates get_zip9_at_date(), appends Address Timeline Diagnostics sheet to zip_change_frequency.xlsx.
  "R/115_zip_stability_counts.R",               # ZIP stability + imputation-scenario occurrence counts (Phase 139, amended by 139-05-PATCH.md); probes LDS_ADDRESS_HISTORY + ENCOUNTER, read-only
  "R/116_encounter_ses_index.R",                 # Encounter-level SES index linkage (Phase 144); resolves ZIP9/ZIP5 per encounter via get_zip9_at_date()|>approximate_zip9(), joins SDI/ADI/SVI/RUCA, outputs encounter_ses_index_YYYYMMDD.rds + summary xlsx
  "R/120_zip5_backfill_concordance.R",            # ZIP5-missing patients: ZIP9 availability and first-5 concordance (Phase 150); read-only console diagnostic
  "R/121_zip_problem_inventory.R",              # Per-patient ZIP problem flags, triage categories, and Phase 150 reconciliation (Phase 151); writes zip_problem_inventory_YYYYMMDD.xlsx + .rds
  "R/122_encounter_distance.R",                 # Encounter-ZIP to residence haversine distance (Phase 152); facility ZIP fill + diagnosis workbook (Phase 182); outputs encounter_distance_YYYYMMDD.xlsx + .rds + 182_facility_zip_diagnosis_YYYYMMDD.xlsx
  "R/147_surveillance_modality_frequency.R",   # Surveillance modality frequency (Phase 158); outputs surveillance_modality_frequency_INTERNAL_<date>.xlsx, surveillance_modality_frequency_<date>.xlsx, surveillance_modality_patient_<date>.rds
  "R/162_export_patient_modality_dates.R",      # Patient modality date export (Phase 162); INTERNAL CSV, no _any columns
  "R/165_distance_cbc_association.R",   # Distance >100 mi x CBC association (Phase 165); method per CONFIG$distance_assoc_method; both windows
  "R/166_survivorship_modality_rates.R",        # Survivorship modality rates (Phase 166); long/wide per-patient rates + Plan 02 parts RDS
  "R/167_anthracycline_echo.R",                 # Anthracycline-to-echo timing (Phase 166); CIF/KM/echo-rate + Plan 03 parts RDS
  "R/168_survivorship_workbook.R",              # Survivorship workbook assembler (Phase 166); survivorship_modality_rates_<date>.xlsx + per-patient exports
  # Phase 167: Single-health-system care flag
  # Outputs: output/single_source_care_<date>.xlsx (aggregate, suppressed)
  #          output/internal/single_source_care_<date>.csv (patient-level, INTERNAL)
  #          output/internal/single_source_care_<date>.rds (patient-level, INTERNAL)
  "R/169_single_source_care.R",                # Single-source care flag (Phase 167); DuckDB ENCOUNTER.SOURCE aggregation; whole + post-anchor flags; xlsx + internal CSV/RDS
  # Phase 168: NHL-Only and HL+NHL Gantt Episode Subsets
  # HiPerGator-only inputs (chemo-combos workbook + gantt_episodes_180 snapshot);
  # skips cleanly when absent (probe gate in R/170).
  # Outputs: output/internal/nhl_gantt_subsets_<date>.xlsx
  #          output/internal/nhl_only_episodes_<date>.csv
  #          output/internal/hl_nhl_episodes_<date>.csv
  "R/170_nhl_gantt_subsets.R",                # NHL-only/HL+NHL gantt subsets with chemo-combos E-J join (Phase 168); internal patient-level outputs
  "R/177_temporal_match_sizing.R",           # Temporal ZIP-match sizing memo (Phase 177); sizes patient_zip_missing encounters, projects >100 mi, applies locked decision rule; writes temporal_match_sizing_YYYYMMDD.xlsx + internal RDS
  "R/179_cbc_patient_year.R",                # CBC within each follow-up year, patient-year re-spec of Phase 165 (Phase 179); GEE logistic, years 2+ primary; writes cbc_patient_year_YYYYMMDD.xlsx + internal RDS
  "R/180_cbc_missing_capture.R",             # Missing-exposure bounding (MISS-01..03) and CBC capture check (MISS-04) for Phase 179; reads pinned cbc_patient_year_20261013.rds; writes cbc_missing_capture_YYYYMMDD.xlsx + internal RDS (Phase 180)
  "R/181_cbc_prior_year.R",                  # Prior-year CBC x far-from-care 2x2 (Phase 181); reads pinned cbc_patient_year_20261013.rds and cbc_missing_capture_20261013.xlsx; writes cbc_prior_year_YYYYMMDD.xlsx + memo (CBCP-01, CBCP-02)
  "R/183_mice_sensitivity_distance.R",        # MICE sensitivity for distance exposure (Phase 183); two runs (D-01 log_dist pmm, D-02 far logreg); Rubin pooling; comparison workbook + memo; MICE-01, MICE-02
  "R/184_modality_rate_model.R",             # Modality rate model (Phase 184); per-modality Poisson GEE rates + far x modality interaction; MODR-01, MODR-02
  "R/186_survivorship_rate_granularity.R",   # Survivorship rate granularity (Phase 186); section-header block reader + complementary suppression stacker; annual + biannual rates per patient-year; RATE-02, RATE-03
  "R/187_anthracycline_exposure.R",          # Anthracycline exposure variables (Phase 187); patient-grain flags (any_anthracycline, last_anthracycline_date, years_since); internal RDS + aggregate workbook; ANTH-01, ANTH-02, ANTH-03
  "R/188_echo_rate_since_anthracycline.R",   # Echo rate since last anthracycline dose (Phase 188); encounter-grain dedup + window labeling; Anchor Comparison vs Phase 166; ECHO-01, ECHO-02
  "R/207_radiation_gap_probe.R",             # W-RAD (quick 261114-uzz): radiation-like evidence for registry-radiation patients without a pipeline Radiation/Proton episode; findings only
  "R/208_site_treatment_data_completeness.R", # W-NOTX (quick 261114-uzz): per-site treatment-table completeness vs R/203 no-treatment %; analysis only
  "R/214_combo_change_audit.R",              # Phase 214: chemo combination change audit (old vs new Gantt); analysis only; COMBO-01..07
  "R/216_am_conformance_audit.R",            # Phase 216: AM rule audit + count reproduction; read-only; stops if pinned inputs are missing (AUDIT-01..04)
  "R/217_tr_histology_classification.R",     # Phase 217: TR histology classification, HL x NHL crosstab before/after; analysis only (TR-01..06)
  "R/218_dob_age_masking_audit.R",           # Phase 218: DOB source and >89 masking audit; analysis only (AGE-01..06)
  "R/219_cohort_rules_report.R"              # Phase 219: confirmed HL dx date old vs new, DX-03/DX-04 guards; analysis only (DX-01..05)
)

for (script in investigation_scripts) {
  results <- run_script(script, results)
}

# ==============================================================================
# SECTION 4: CANCER SITE ANALYSIS ----
# ==============================================================================

message(paste(rep("=", 70), collapse = ""))
message("  STAGE 3: Cancer Site Analysis")
message(paste(rep("=", 70), collapse = ""), "\n")

cancer_site_scripts <- c(
  "R/40_cancer_site_frequency.R",              # Cancer site frequency inventory
  "R/41_extract_all_codes.R",                  # All ICD-10 + ICD-O-3 code inventory
  "R/43_cancer_site_confirmation.R",           # Cancer site confirmation (exact)
  "R/44_cancer_site_confirmation_7day.R",      # Cancer site confirmation (7-day gap)
  "R/45_cancer_summary.R",                     # Patient-level cancer summary
  "R/46_cancer_summary_table.R",               # Aggregated cancer summary (needs R/45)
  "R/48_cancer_summary_post_hl.R",             # Post-HL cancer summary (needs R/47, R/46)
  "R/49_cancer_summary_pre_post.R"             # Pre/post cancer summary (needs R/47, R/45)
)

for (script in cancer_site_scripts) {
  results <- run_script(script, results)
}

# ==============================================================================
# SECTION 5: CODE ANALYSIS & EXPORTS ----
# ==============================================================================

message(paste(rep("=", 70), collapse = ""))
message("  STAGE 4: Code Analysis & Exports")
message(paste(rep("=", 70), collapse = ""), "\n")

export_scripts <- c(
  "R/50_all_codes_resolved.R",                 # All resolved treatment codes (6-sheet xlsx)
  "R/76_treatment_source_coverage.R",          # Tumor registry treatment coverage
  "R/78_venn_lymphoma_3way.R",                 # 3-way lymphoma Venn data
  "R/77_venn_hl_nlphl.R",                      # HL vs NLPHL Venn diagram
  "R/58_code_reference_tables.R",              # Code reference tables (needs R/49, R/56)
  "R/52_gantt_v2_export.R",                    # Gantt CSVs for Tableau (needs R/28, R/42, R/53)
  "R/101_gantt_lifespan_collapse.R",           # Lifespan Gantt collapse (Phase 117); consumes gantt_episodes.csv (produced by R/52 above)
  "R/104_gantt_entire_history.R"               # Gantt entire-history 6-col projection (quick-260710-i1e); consumes gantt_lifespan.csv (R/101) + gantt_episodes.csv (R/52)
)

for (script in export_scripts) {
  results <- run_script(script, results)
}

# ==============================================================================
# SECTION 6: VISUALIZATION ----
# ==============================================================================

message(paste(rep("=", 70), collapse = ""))
message("  STAGE 5: Visualization")
message(paste(rep("=", 70), collapse = ""), "\n")

viz_scripts <- c(
  "R/70_visualize_waterfall.R",                # Cohort attrition waterfall
  "R/71_visualize_sankey.R",                   # Payer-stratified Sankey diagram
  "R/72_generate_pptx.R"                       # 52-slide PPTX (auto-chains R/75)
)

for (script in viz_scripts) {
  results <- run_script(script, results)
}

# ==============================================================================
# SECTION 7: RENDER GAP RESOLUTION REPORT ----
# ==============================================================================

message(paste(rep("=", 70), collapse = ""))
message("  STAGE 6: Report & Manifest")
message(paste(rep("=", 70), collapse = ""), "\n")

globalCallingHandlers(NULL)

# Pre-render check: verify investigation outputs exist
expected_xlsx <- c(
  "condition_linkage_investigation.xlsx",
  "drug_grouping_instances.xlsx",
  "co_administration_analysis.xlsx",
  "hl_nhl_overlap_validation.xlsx",
  "pre_diagnosis_treatments.xlsx",
  "secondary_malignancy_table.xlsx",
  "code_verification.xlsx",
  "death_date_summary.xlsx",
  "tableau_table1_encounter_cancer_codes.xlsx",
  "tableau_table2_chemo_drugs_by_class.xlsx",
  "doi_attribution_report.xlsx"
)
found <- file.exists(file.path("output", expected_xlsx))
message("  Report data files: ", sum(found), "/", length(expected_xlsx), " present")
if (any(!found)) {
  message("  Missing (will show 'File not available' in report):")
  for (f in expected_xlsx[!found]) message("    - ", f)
}

message("\n  Rendering R/37 gap resolution report...")
report_status <- tryCatch({
  rmarkdown::render(
    "R/37_gap_resolution_report.Rmd",
    output_file = "gap_resolution_report.html",
    output_dir = "output",
    quiet = TRUE
  )
  "OK"
}, error = function(e) {
  conditionMessage(e)
})

if (report_status == "OK") {
  message("\n  ** Report rendered: output/gap_resolution_report.html -- OK **\n")
} else {
  message(paste0("\n  ** Report render FAILED: ", report_status, " **\n"))
}

# ==============================================================================
# SECTION 8: RUN DELIVERY MANIFEST ----
# ==============================================================================

globalCallingHandlers(NULL)

message("  Running R/38 delivery manifest...")
manifest_status <- tryCatch({
  source("R/38_delivery_manifest.R", local = new.env(parent = globalenv()))
  "OK"
}, error = function(e) {
  conditionMessage(e)
})

if (manifest_status == "OK") {
  message("\n  ** Manifest generated: output/delivery_manifest.xlsx -- OK **\n")
} else {
  message(paste0("\n  ** Manifest FAILED: ", manifest_status, " **\n"))
}

# ==============================================================================
# SECTION 9: SUMMARY ----
# ==============================================================================

elapsed <- round(difftime(Sys.time(), start_time, units = "mins"), 1)

message(paste(rep("=", 70), collapse = ""))
message("  SUMMARY")
message(paste(rep("=", 70), collapse = ""), "\n")

n_ok <- sum(results$status == "OK")
n_fail <- sum(results$status == "FAILED")

# Print results by stage
stage_names <- c(
  "UPSTREAM PIPELINE",
  "INVESTIGATION SCRIPTS",
  "CANCER SITE ANALYSIS",
  "CODE ANALYSIS & EXPORTS",
  "VISUALIZATION"
)
stage_counts <- c(
  upstream_count,
  length(investigation_scripts),
  length(cancer_site_scripts),
  length(export_scripts),
  length(viz_scripts)
)

offset <- 0
for (s in seq_along(stage_names)) {
  message(paste0("\n  ", stage_names[s], ":"))
  for (i in seq(offset + 1, offset + stage_counts[s])) {
    if (i <= nrow(results)) {
      flag <- if (results$status[i] == "OK") "OK" else "FAIL"
      message(paste0("    [", flag, "] ", results$script[i]))
    }
  }
  offset <- offset + stage_counts[s]
}

message(paste0("\n  [", if (report_status == "OK") "OK" else "FAIL", "] R/37 gap resolution report"))
message(paste0("  [", if (manifest_status == "OK") "OK" else "FAIL", "] R/38 delivery manifest"))

message(paste0("\n  Scripts: ", n_ok, " passed, ", n_fail, " failed out of ", nrow(results)))
message(paste0("  Report: ", report_status))
message(paste0("  Manifest: ", manifest_status))
message(paste0("  Elapsed: ", elapsed, " minutes"))

if (n_fail > 0) {
  message("\n  Failed scripts:")
  for (i in which(results$status == "FAILED")) {
    message(paste0("    ", results$script[i], ": ", results$error_msg[i]))
  }
}

message(paste0("\n", paste(rep("=", 70), collapse = "")))
message("  Done.")
message(paste(rep("=", 70), collapse = ""), "\n")
