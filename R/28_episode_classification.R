# ==============================================================================
# 28_episode_classification.R -- Episode-Level Cancer Linkage and Regimen Detection
# ==============================================================================
# Purpose:     Episode-level cancer linkage (ENCOUNTERID + 30-day temporal fallback)
#              with regimen detection (ABVD, BV+AVD, Nivo+AVD) for chemotherapy episodes.
#              Phase 78: Added triggering_code_description and drug_group columns.
#              Phase 91: Added 5 xlsx metadata columns (medication_name, code_type,
#              source_table, treatment_line, sct_cross_use_flag) for Gantt v2 export.
#              Phase 112: Added episode_dx_codes and episode_dx_categories columns
#              (all cancer diagnoses within +/-30 days of episode span).
#
# Inputs:      treatment_episodes_stage1.rds (from R/26), treatment_episode_detail.rds,
#              PCORnet DIAGNOSIS, code_descriptions.rds (Phase 48b), DRUG_GROUPINGS (R/00_config.R),
#              all_codes_resolved2.xlsx (Phase 91: treatment metadata)
#
# Outputs:     cache/outputs/treatment_episodes_stage2.rds (enriched; canonical writer is R/29),
#              output/episode_classification_audit.xlsx, output/episode_classification_audit.csv,
#              output/unresolved_codes_for_review.xlsx (Phase 91: TBD codes for SME review)
#
# Dependencies: R/00_config.R, R/utils/utils_duckdb.R, CANCER_SITE_MAP (R/00_config.R),
#               classify_codes() (R/utils/utils_cancer.R), DRUG_GROUPINGS (R/00_config.R),
#               load_xlsx_lookups() (R/utils/utils_xlsx_lookups.R, Phase 91)
#
# Requirements: Phase 61 encounter-level cancer linkage + regimen detection,
#               CANCER-03 (Phase 78): per-episode code descriptions and drug groups,
#               GANTT-01 through GANTT-05 (Phase 91): xlsx metadata enrichment
#
# WHY ENCOUNTERID linkage first: Most reliable connection between treatment and
# cancer diagnosis. Encounter context (same admission, same visit) provides
# clinical certainty vs date-only proximity.
#
# WHY 30-day temporal fallback: When ENCOUNTERID missing/unreliable, clinical
# proximity (diagnosis within 30 days before treatment) provides reasonable linkage.
# Backward-only window prevents future diagnoses linking to past treatments.
#
# WHY specific drug combinations for regimens: ABVD/BV+AVD/Nivo+AVD have distinct
# drug fingerprints (4-drug combos). Dropped-agent tolerance (AVD without bleomycin)
# handles real-world practice variation (RATHL trial standard).
#
# DECISION TRACEABILITY:
#   D-01: Primary linkage via direct ENCOUNTERID match (treatment episode ENCOUNTERID → DIAGNOSIS.ENCOUNTERID)
#   D-02: Temporal fallback: 30-day backward window from episode_start
#   D-03: Temporal fallback is backward-only (DX_DATE <= episode_start)
#   D-04: Multiple diagnoses per encounter: prefer "Hodgkin Lymphoma" over others
#   D-05: Malignant C-codes only; D-codes excluded from linkage
#   D-06: is_hodgkin derived from cancer_category, not patient-level flag
#   D-07: Second cancer confirmation for audit (7-day separation, per LINK-04)
#   D-08: Unmatched episodes get cancer_category = NA, cancer_link_method = "none"
#   D-09: Regimen detection applies only to treatment_type == "Chemotherapy"
#   D-10: Drug detection via case-insensitive substring match on drug_names
#   D-11: AVD variant (dropped bleomycin) counts as ABVD (RATHL trial standard)
#   D-12: Added-agent disqualification (ABVD + extra chemo agent → NA)
#   D-13: BV+AVD requires episode_start >= 2019-01-01; Nivo+AVD >= 2024-01-01
#   D-14: Non-matching chemotherapy episodes get regimen_label = NA
#   D-19: J-code fallback: episodes without drug_names use J9xxx billing codes from
#         triggering_codes for regimen detection (J9000=dox, J9040=bleo, J9360=vin,
#         J9130=dac, J9042=brex, J9299=nivo). Drug_names detection takes priority.
#   D-20: Added-agent disqualification for J-codes uses count of distinct J9xxx codes
#   D-15: Staged write — R/28 reads stage1 → writes stage2; canonical treatment_episodes.rds written only by R/29 (D-197-01)
#   D-16: Final column order: patient_id through regimen_label (was 15 columns, now 22 per Phase 91)
#   D-17: Multi-sheet audit xlsx following R/59 pattern with openxlsx2
#   D-18: Flat CSV export for episode classification results
#   D-78-05: triggering_code_description via code_descriptions.rds lookup (Phase 48b)
#   D-78-06: drug_group via DRUG_GROUPINGS named vector lookup (Phase 77)
#   D-78-07: Comma-separated parallel mapping (triggering_codes at R/28 uses commas pre-Phase 64)
#   D-78-08: Unmapped codes get NA per-code position in both new columns
#
# INPUTS:
#   - cache/outputs/treatment_episodes_stage1.rds (from R/26; D-197 staged chain)
#   - cache/outputs/treatment_episode_detail.rds (from R/44a + R/60)
#   - DuckDB DIAGNOSIS table (via get_pcornet_table)
#   - cache/outputs/code_descriptions.rds (Phase 48b: code -> description lookup)
#
# OUTPUTS:
#   - cache/outputs/treatment_episodes_stage2.rds (enriched; 11 new columns: 4 Phase 61-62 + 2 Phase 78 + 5 Phase 91; canonical is R/29)
#   - output/episode_classification_audit.xlsx (5 sheets)
#   - output/episode_classification_audit.csv (flat export)
#   - output/unresolved_codes_for_review.xlsx (Phase 91: TBD codes for SME review)
#
# ==============================================================================

# SECTION 1: SETUP AND CONFIGURATION ----

suppressPackageStartupMessages({
  library(dplyr)
  library(stringr)
  library(glue)
  library(lubridate)
  library(openxlsx2)
})

source("R/00_config.R")
source("R/utils/utils_duckdb.R")
source("R/utils/utils_dates.R")
source("R/utils/utils_xlsx_lookups.R")  # Phase 91: xlsx metadata lookups
source(here::here("R", "utils", "utils_regimen.R"), local = TRUE)  # Phase 205: assign_regimen, assign_lot

# Output paths
OUTPUT_XLSX <- file.path(CONFIG$output_dir, "episode_classification_audit.xlsx")
OUTPUT_CSV <- file.path(CONFIG$output_dir, "episode_classification_audit.csv")

# Phase 143: parameterisable paths so this script can enrich the 180-day episodes
# file without duplication. D-197 staged chain: default input is stage1, output is stage2.
EPISODES_RDS_PATH <- getOption("p143_episodes_rds",
                                file.path(CONFIG$cache$outputs_dir, "treatment_episodes_stage1.rds"))
DETAIL_RDS_PATH   <- getOption("p143_detail_rds",
                                file.path(CONFIG$cache$outputs_dir, "treatment_episode_detail.rds"))
OUT_RDS_PATH      <- getOption("p143_out_rds",
                                file.path(CONFIG$cache$outputs_dir, "treatment_episodes_stage2.rds"))
OUT_SUFFIX        <- getOption("p143_out_suffix", "")

message("=== Phase 61: Episode Classification - Cancer Linkage and Regimen Detection ===")
message("\nInputs:")
message(glue("  - {EPISODES_RDS_PATH}"))
message(glue("  - {DETAIL_RDS_PATH}"))
message(glue("  - DuckDB DIAGNOSIS table"))
message("\nOutputs:")
message(glue("  - {OUT_RDS_PATH} (enriched with 4 columns)"))
message(glue("  - {OUTPUT_XLSX}"))
message(glue("  - {OUTPUT_CSV}"))

# --- Phase 91: Load reference lookups for metadata enrichment ---
xlsx_lookups <- load_xlsx_lookups()


# --- SECTION 2: CANCER SITE CLASSIFICATION ---

# CANCER_SITE_MAP and classify_codes() provided by R/00_config.R + R/utils/utils_cancer.R

# has_drug: helper for regimen detection via resolved drug names
has_drug <- function(drug_names, drug_substring) {
  str_detect(tolower(drug_names), fixed(tolower(drug_substring)))
}

# has_jcode: helper for regimen detection via J-code billing codes in triggering_codes
# J-codes are drug-specific HCPCS codes (e.g., J9000 = doxorubicin)
has_jcode <- function(triggering_codes, jcode) {
  str_detect(triggering_codes, fixed(jcode))
}

# Count distinct J9xxx codes in triggering_codes (for added-agent disqualification)
count_j9_codes <- function(triggering_codes) {
  codes <- str_split(triggering_codes, ",")
  sapply(codes, function(x) sum(str_detect(x, "^J9\\d")))
}


# --- SECTION 3: LOAD DATA ---

message("\n--- Loading treatment episodes and detail ---")

# SAFE-01: Validate input RDS artifacts
assert_rds_exists(EPISODES_RDS_PATH, script_name = "R/28")
assert_rds_exists(DETAIL_RDS_PATH, script_name = "R/28")

episodes <- readRDS(EPISODES_RDS_PATH)
message(glue("  Loaded {basename(EPISODES_RDS_PATH)}: {nrow(episodes)} episodes"))

episode_detail <- readRDS(DETAIL_RDS_PATH)
message(glue("  Loaded {basename(DETAIL_RDS_PATH)}: {nrow(episode_detail)} detail rows"))

# SAFE-02: Validate data frame structure
assert_df_valid(episodes, "treatment_episodes",
                required_cols = c("patient_id", "treatment_type", "episode_number",
                                  "episode_start", "episode_stop"),
                script_name = "R/28")
assert_df_valid(episode_detail, "treatment_episode_detail",
                required_cols = c("patient_id", "treatment_type", "treatment_date"),
                script_name = "R/28")

USE_DUCKDB <- TRUE
open_pcornet_con()


# --- SECTION 4: CANCER LINKAGE ---

message("\n--- Cancer Linkage: ENCOUNTERID + Temporal Fallback ---")

# Step 4a: Extract unique encounter IDs from episodes
episode_encounters <- episodes %>%
  filter(!is.na(encounter_ids) & encounter_ids != "") %>%
  mutate(encounter_ids_list = str_split(encounter_ids, ",")) %>%
  tidyr::unnest(cols = encounter_ids_list) %>%
  filter(!is.na(encounter_ids_list) & encounter_ids_list != "") %>%
  select(patient_id, treatment_type, episode_number, ENCOUNTERID = encounter_ids_list)

message(glue("  Episode encounters extracted: {nrow(episode_encounters)} encounter IDs from {n_distinct(paste(episode_encounters$patient_id, episode_encounters$treatment_type, episode_encounters$episode_number))} episodes"))

# Step 4b: Query DIAGNOSIS table via DuckDB
dx_data <- get_pcornet_table("DIAGNOSIS") %>%
  select(ID, ENCOUNTERID, DX, DX_DATE, DX_TYPE, PDX) %>%
  collect() %>%
  mutate(DX_DATE = parse_pcornet_date(DX_DATE)) %>%
  filter(str_sub(DX, 1, 1) == "C") %>%
  filter(!is.na(DX_DATE))

message(glue("  DIAGNOSIS query: {nrow(dx_data)} C-code rows with DX_DATE"))

# Step 4c: Direct ENCOUNTERID match (D-01)
dx_with_encounter <- dx_data %>%
  filter(!is.na(ENCOUNTERID) & ENCOUNTERID != "")

encounter_linked <- episode_encounters %>%
  inner_join(dx_with_encounter, by = "ENCOUNTERID", relationship = "many-to-many") %>%
  mutate(
    prefix = str_sub(DX, 1, 3),
    cancer_category = classify_codes(DX)
  ) %>%
  group_by(patient_id, treatment_type, episode_number) %>%
  arrange(desc(cancer_category %in% HL_CANCER_CATEGORIES), .by_group = TRUE) %>%
  slice(1) %>%
  ungroup() %>%
  mutate(cancer_link_method = "encounter_id") %>%
  select(patient_id, treatment_type, episode_number, cancer_category, cancer_link_method)

n_encounter_linked <- nrow(encounter_linked)
message(glue("  Direct ENCOUNTERID match: {n_encounter_linked} episodes linked"))

# Step 4d: Temporal fallback for unlinked episodes (D-02, D-03)
unlinked_episodes <- episodes %>%
  anti_join(encounter_linked, by = c("patient_id", "treatment_type", "episode_number"))

message(glue("  Unlinked episodes for temporal fallback: {nrow(unlinked_episodes)}"))

# Get all diagnosis rows for unlinked patients
unlinked_patients <- unique(unlinked_episodes$patient_id)
dx_for_unlinked <- dx_data %>%
  filter(ID %in% unlinked_patients)

# Temporal matching
temporal_linked <- unlinked_episodes %>%
  left_join(dx_for_unlinked, by = c("patient_id" = "ID"), relationship = "many-to-many") %>%
  filter(!is.na(DX_DATE)) %>%
  filter(DX_DATE <= episode_start) %>%
  mutate(days_before = as.numeric(episode_start - DX_DATE)) %>%
  filter(days_before <= 30) %>%
  mutate(
    prefix = str_sub(DX, 1, 3),
    cancer_category = classify_codes(DX)
  ) %>%
  group_by(patient_id, treatment_type, episode_number) %>%
  arrange(days_before, desc(cancer_category %in% HL_CANCER_CATEGORIES), .by_group = TRUE) %>%
  slice(1) %>%
  ungroup() %>%
  mutate(cancer_link_method = "closest_date") %>%
  select(patient_id, treatment_type, episode_number, cancer_category, cancer_link_method)

n_temporal_linked <- nrow(temporal_linked)
message(glue("  Temporal fallback (30-day backward): {n_temporal_linked} episodes linked"))

# Step 4e: Combine and merge back to episodes
cancer_linkage <- bind_rows(encounter_linked, temporal_linked)

# Drop columns from prior run to avoid .x/.y suffixes on re-run
cols_from_linkage <- intersect(names(cancer_linkage), names(episodes))
cols_from_linkage <- setdiff(cols_from_linkage, c("patient_id", "treatment_type", "episode_number"))
if (length(cols_from_linkage) > 0) {
  episodes <- episodes %>% select(-all_of(cols_from_linkage))
}

episodes <- episodes %>%
  left_join(cancer_linkage, by = c("patient_id", "treatment_type", "episode_number")) %>%
  mutate(
    cancer_link_method = if_else(is.na(cancer_link_method), "none", cancer_link_method),
    is_hodgkin = (!is.na(cancer_category) & cancer_category %in% HL_CANCER_CATEGORIES)
  )

n_none <- sum(episodes$cancer_link_method == "none")
message(glue("  Linkage summary: {n_encounter_linked} encounter_id, {n_temporal_linked} closest_date, {n_none} none"))
message(glue("  Hodgkin episodes: {sum(episodes$is_hodgkin)}"))

if (sum(episodes$is_hodgkin) == 0)
  stop("[R/28] is_hodgkin is all FALSE — HL_CANCER_CATEGORIES does not match classify_codes() output; check CANCER_SITE_MAP and HL_CANCER_CATEGORIES in 00_config.R")

# Step 4f: Second cancer confirmation (D-07, LINK-04) - for audit only
all_dx_by_patient <- dx_data %>%
  mutate(
    prefix = str_sub(DX, 1, 3),
    cancer_category = classify_codes(DX)
  ) %>%
  filter(!is.na(cancer_category) & !(cancer_category %in% HL_CANCER_CATEGORIES)) %>%
  group_by(ID, cancer_category) %>%
  summarise(
    n_diagnoses = n(),
    min_dx_date = min_or_na(DX_DATE),
    max_dx_date = max_or_na(DX_DATE),
    .groups = "drop"
  ) %>%
  mutate(days_span = as.numeric(max_dx_date - min_dx_date)) %>%
  filter(days_span >= 7)

n_confirmed_second <- nrow(all_dx_by_patient)
message(glue("  Second cancer confirmation: {n_confirmed_second} patient-cancer pairs with 2+ diagnoses 7+ days apart"))

confirmed_second_cancers <- all_dx_by_patient

close_pcornet_con()


# --- SECTION 5: REGIMEN DETECTION ---

message("\n--- Regimen Detection: ABVD, BV+AVD, Nivo+AVD ---")

# Filter to chemotherapy episodes only
chemo_episodes <- episodes %>%
  filter(treatment_type == "Chemotherapy") %>%
  filter(!is.na(drug_names) & drug_names != "")

message(glue("  Chemotherapy episodes with drug names: {nrow(chemo_episodes)} / {sum(episodes$treatment_type == 'Chemotherapy')} total chemo"))

# Step 5b: Drug detection flags (D-10)
chemo_regimens <- chemo_episodes %>%
  mutate(
    has_dox = has_drug(drug_names, "doxorubicin"),
    has_bleo = has_drug(drug_names, "bleomycin"),
    has_vin = has_drug(drug_names, "vinblastine"),
    has_dac = has_drug(drug_names, "dacarbazine"),
    has_brex = has_drug(drug_names, "brentuximab"),
    has_nivo = has_drug(drug_names, "nivolumab")
  )

# Step 5c: Count unique drugs for added-agent disqualification (D-12)
chemo_regimens <- chemo_regimens %>%
  mutate(
    n_unique_drugs = if_else(
      drug_names == "" | is.na(drug_names),
      0L,
      as.integer(str_count(drug_names, ",") + 1)
    )
  )

message("\n--- Regimen Detection (Phase 205: assign_regimen) ---")
# Build date-level input from episode_detail: one row per drug-date combination. REGL-04.
# Include Chemotherapy, Immunotherapy and the own-label types (REGIMEN_SYSTEMIC_TYPES: Brentuximab Vedotin, Nivolumab, Pembrolizumab; Phase 219.5) -- BV, nivolumab are immuno-chemo combos.
# episode_detail columns: patient_id, treatment_type, treatment_date, drug_name,
#                         episode_number, episode_start, episode_stop.
date_level_drugs <- episode_detail %>%
  dplyr::filter(!is.na(drug_name) & drug_name != "") %>%
  dplyr::select(
    ID             = patient_id,
    treatment_date = treatment_date,
    treatment_type = treatment_type,
    canonical_drug = drug_name,
    episode_number = episode_number,
    start_date     = episode_start
  )

message(glue("  date_level_drugs: {nrow(date_level_drugs)} rows, {dplyr::n_distinct(date_level_drugs$ID)} patients"))

# Assign regimen labels via dictionary matching. REGL-01, REGL-02, REGL-04.
# SCT episodes anchor the BV_consolidation rule (BV only after SCT within window).
sct_episodes <- episodes %>%
  dplyr::filter(treatment_type == "SCT") %>%
  dplyr::select(ID = patient_id, sct_start = episode_start, sct_stop = episode_stop)

regimen_assignments <- assign_regimen(
  date_level_df   = date_level_drugs,
  regimen_dict    = REGIMEN_DICT,
  window_days     = CONCURRENCY_WINDOW_DAYS,
  sct_df          = sct_episodes,
  sct_window_days = BV_CONSOLIDATION_SCT_WINDOW_DAYS,
  # Episode-level fallback (quick 261114-sir): episodes with drug_names but no
  # usable date-level rows (or a polluted date-level pool) are labeled from
  # their own drug_names. Separators "," and ";" are both handled.
  episode_df      = episodes %>%
    dplyr::select(ID = patient_id, treatment_type, episode_number,
                  start_date = episode_start, drug_names),
  beam_window_days = BEAM_SCT_WINDOW_DAYS
)
# Diagnostic: systemic episodes with drug_names that had NO date-level rows
# (the root cause of unlabeled ABVD / BV+AVD episodes in the first 205 run).
{
  sys_named <- episodes %>%
    dplyr::filter(treatment_type %in% REGIMEN_SYSTEMIC_TYPES,
                  !is.na(drug_names), nzchar(trimws(drug_names)))
  date_keys <- date_level_drugs %>%
    dplyr::distinct(patient_id = ID, treatment_type, episode_number)
  n_no_date <- nrow(dplyr::anti_join(
    sys_named, date_keys, by = c("patient_id", "treatment_type", "episode_number")))
  message(glue("  Systemic episodes with drug_names: {nrow(sys_named)}; without date-level rows: ",
               "{ifelse(n_no_date < 11L && n_no_date > 0L, '<11', as.character(n_no_date))}"))
  message("  regimen_basis: ",
          paste(names(table(regimen_assignments$regimen_basis)),
                ifelse(table(regimen_assignments$regimen_basis) < 11L, "<11",
                       as.character(table(regimen_assignments$regimen_basis))),
                sep = "=", collapse = "; "))
}
# regimen_assignments columns: ID, treatment_type, episode_number, regimen_label
# episode_number is unique only within (patient_id, treatment_type): join on all three.

# Drop prior regimen_label to prevent .x/.y suffixes on re-run.
episodes <- episodes %>%
  dplyr::select(-dplyr::any_of(c("regimen_label", "regimen_detail", "regimen_basis")))
episodes <- episodes %>%
  dplyr::left_join(
    regimen_assignments %>%
      dplyr::rename(patient_id = ID) %>%
      dplyr::select(patient_id, treatment_type, episode_number, regimen_label,
                    regimen_detail, regimen_basis),
    by = c("patient_id", "treatment_type", "episode_number")
  )

n_labeled <- sum(!is.na(episodes$regimen_label))
message(glue("  Phase 205 regimen_label: {n_labeled} episodes labeled (of {nrow(episodes)} total)"))
# Diagnostic (round 4): most common drug sets still "Unrecognized systemic"
# (drug sets only, no IDs; counts 1-10 shown as <11). Shows exactly what the
# dictionary misses without opening the RDS.
{
  un <- episodes %>%
    dplyr::filter(regimen_label %in% REGIMEN_UNRECOGNIZED_LABEL)
  if (nrow(un) > 0L) {
    un_sets <- vapply(un$drug_names, function(s) paste(sort(split_drug_names(s)), collapse = " + "),
                      character(1L), USE.NAMES = FALSE)
    top_un <- sort(table(un_sets), decreasing = TRUE)
    top_un <- utils::head(top_un, 15L)
    message("  Top 'Unrecognized systemic' drug sets (episodes; 1-10 shown as <11):")
    for (k in seq_along(top_un)) {
      message("    ", ifelse(top_un[k] < 11L, "<11", as.character(top_un[k])), "  ", names(top_un)[k])
    }
  }
}
n_bad_label <- sum(!is.na(episodes$regimen_label) &
                   !episodes$treatment_type %in% REGIMEN_SYSTEMIC_TYPES)
if (n_bad_label > 0L) {
  stop("[R/28] regimen_label set on ", n_bad_label, " non-systemic episodes")
}
n_na_label <- sum(is.na(episodes$regimen_label) &
                  episodes$treatment_type %in% REGIMEN_SYSTEMIC_TYPES &
                  !is.na(episodes$drug_names) & nzchar(trimws(episodes$drug_names)))
if (n_na_label > 0L) {
  stop("[R/28] ", n_na_label, " systemic episodes with drug_names have NA regimen_label")
}

# Assign line of therapy. REGL-03, REGL-04.
# SCT dates: TODO — load once schema probe for SCT table is available (REGL-06-B).
# assign_lot() requires columns: ID, episode_number, start_date, end_date, regimen_label.
# Rename episode_start -> start_date and episode_stop -> end_date for the call, then restore.
lot_episodes <- assign_lot(
  episode_df = episodes %>%
    dplyr::rename(ID = patient_id, start_date = episode_start, end_date = episode_stop),
  lot_gap_days        = LOT_GAP_DAYS,
  maintenance_classes = MAINTENANCE_DRUG_CLASSES,
  sct_dates_df        = NULL
)
# Restore original column names and absorb line_of_therapy.
episodes <- lot_episodes %>%
  dplyr::rename(patient_id = ID, episode_start = start_date, episode_stop = end_date)

message(glue("  LOT assigned: {nrow(episodes)} episodes, {dplyr::n_distinct(episodes$patient_id)} patients"))


# --- SECTION 5B: CODE DESCRIPTION AND DRUG GROUP MAPPING ----

message("\n--- Adding triggering code descriptions and drug groups ---")

# Step 5B-1: Load code_descriptions.rds
DESCRIPTIONS_RDS <- file.path(CONFIG$cache$outputs_dir, "code_descriptions.rds")
code_descriptions <- NULL
if (file.exists(DESCRIPTIONS_RDS)) {
  code_descriptions <- readRDS(DESCRIPTIONS_RDS)
  message(glue("  Loaded {length(code_descriptions)} code descriptions"))
} else {
  message("  WARNING: code_descriptions.rds not found. triggering_code_description will be NA.")
}

# Step 5B-2: Explode-join-collapse for triggering_code_description and drug_group (Phase 98, D-03)
episodes_dt <- copy(ensure_dt(episodes, name = "episodes", script_name = "R/28"))
episodes_dt[, episode_row := .I]  # Temporary ID for re-aggregation

# Explode: one row per code
codes_long <- episodes_dt[!is.na(triggering_codes) & triggering_codes != "",
                          .(code = unlist(strsplit(triggering_codes, ",", fixed = TRUE))),
                          by = episode_row]
codes_long <- codes_long[!is.na(code) & code != ""]

# Join: keyed lookup against DRUG_GROUPINGS for drug_group
drug_lookup <- get_lookup_dt("DRUG_GROUPINGS")
codes_long[drug_lookup, on = .(code), drug_group := i.drug_group]

# Join: code_descriptions named vector for triggering_code_description
# (code_descriptions stays as named vector per research decision -- RDS-loaded, not config)
if (!is.null(code_descriptions)) {
  codes_long[, description := code_descriptions[code]]
} else {
  codes_long[, description := NA_character_]
}

# Collapse: re-aggregate by episode_row (parallel comma lists per D-78-07)
desc_agg <- codes_long[, .(
  triggering_code_description = paste(ifelse(is.na(description), NA_character_, description), collapse = ","),
  drug_group = paste(ifelse(is.na(drug_group), NA_character_, drug_group), collapse = ",")
), by = episode_row]

# Merge back
episodes_dt[desc_agg, on = .(episode_row),
            `:=`(triggering_code_description = i.triggering_code_description,
                 drug_group = i.drug_group)]

# Handle episodes with NA/empty triggering_codes (no rows in codes_long)
episodes_dt[is.na(triggering_codes) | triggering_codes == "",
            `:=`(triggering_code_description = NA_character_,
                 drug_group = NA_character_)]

episodes_dt[, episode_row := NULL]
episodes <- to_tibble_safe(episodes_dt, name = "episodes", script_name = "R/28")

# Step 5B-4: Log mapping results
n_with_desc <- sum(!is.na(episodes$triggering_code_description) & episodes$triggering_code_description != "", na.rm = TRUE)
n_with_group <- sum(!is.na(episodes$drug_group) & episodes$drug_group != "", na.rm = TRUE)
message(glue("  triggering_code_description populated: {n_with_desc}/{nrow(episodes)} episodes"))
message(glue("  drug_group populated: {n_with_group}/{nrow(episodes)} episodes"))


# --- SECTION 5C: XLSX METADATA ENRICHMENT (Phase 91, GANTT-01 through GANTT-05) ---

message("\n--- Adding xlsx metadata (code types, source tables, treatment line, cross-use flags) ---")

# Step 5C-1: Convert xlsx_lookups named vectors to keyed data.tables (Phase 98)
xlsx_lookups_dt <- list(
  code_types = {
    dt <- data.table(code = names(xlsx_lookups$code_types),
                     code_type = unname(xlsx_lookups$code_types))
    setkey(dt, code); dt
  },
  source_tables = {
    dt <- data.table(code = names(xlsx_lookups$source_tables),
                     source_table = unname(xlsx_lookups$source_tables))
    setkey(dt, code); dt
  },
  line_labels = {
    dt <- data.table(code = names(xlsx_lookups$line_labels),
                     treatment_line = unname(xlsx_lookups$line_labels))
    setkey(dt, code); dt
  },
  cross_use_flags = {
    dt <- data.table(code = names(xlsx_lookups$cross_use_flags),
                     sct_cross_use_flag = unname(xlsx_lookups$cross_use_flags))
    setkey(dt, code); dt
  }
)

# Step 5C-2: Record pre-enrichment row count for validation
pre_enrichment_count <- nrow(episodes)

# Step 5C-3: Explode-join-collapse for xlsx metadata (Phase 98, D-03, D-04; Phase 124 D-05 override)
episodes_dt <- copy(ensure_dt(episodes, name = "episodes", script_name = "R/28"))
episodes_dt[, episode_row := .I]

# Explode triggering_codes + source_hints in parallel (Phase 124 Plan 02, D-05).
# source_hints is built by R/26 in the SAME ascending-alphabetical sort order as triggering_codes
# (one hint per distinct code), so splitting both together preserves positional alignment.
# Defensive: if lengths differ for an episode (should not happen under normal R/26 output),
# src_hint is set to NA for ALL codes in that episode rather than erroring or misaligning.
codes_long <- episodes_dt[!is.na(triggering_codes) & triggering_codes != "", {
  codes_vec <- unlist(strsplit(triggering_codes, ",", fixed = TRUE))
  hints_raw <- source_hints
  hints_vec <- if (is.na(hints_raw) || hints_raw == "") {
    rep(NA_character_, length(codes_vec))
  } else {
    h <- unlist(strsplit(hints_raw, ",", fixed = TRUE))
    if (length(h) != length(codes_vec)) rep(NA_character_, length(codes_vec)) else h
  }
  .(code = codes_vec, src_hint = hints_vec)
}, by = episode_row]
codes_long <- codes_long[!is.na(code) & code != ""]

# Join 4 xlsx_lookups (medication_name removed — drug_names from R/26 is canonical)
codes_long[xlsx_lookups_dt$code_types, on = .(code), code_type := i.code_type]
codes_long[xlsx_lookups_dt$source_tables, on = .(code), source_table := i.source_table]
codes_long[xlsx_lookups_dt$line_labels, on = .(code), treatment_line := i.treatment_line]
codes_long[xlsx_lookups_dt$cross_use_flags, on = .(code), sct_cross_use_flag := i.sct_cross_use_flag]

# D-05: physical source table wins over code-keyed lookup for DISPENSING and MED_ADMIN.
# The xlsx source_table map assigns chemo_rxnorm -> "PRESCRIBING" for ALL rxnorm codes,
# but the same RxCUI can originate from PRESCRIBING, DISPENSING, or MED_ADMIN. The R/26
# source_hint carries the physical table for each code; override the lookup result here.
codes_long[src_hint %in% c("DISPENSING", "MED_ADMIN"),
           source_table := src_hint]

# D-04: code_type by origin where cleanly distinguishable.
# DISPENSING codes are NDC-origin (crosswalked to RxCUI by get_chemo_hits() for the stored
# triggering_code value, but the origin was an NDC). Label code_type = "NDC" for DISPENSING.
# MED_ADMIN: the stored code IS a RxNorm CUI for both RX and ND paths; MEDADMIN_TYPE is not
# preserved per-code at the episode level (would require a 3rd parallel column — out of scope
# for this pass). Leave MED_ADMIN code_type as-is from the lookup ("RXNORM") — source_table
# = "MED_ADMIN" (D-05) is the critical distinguishing value and IS set by the override above.
codes_long[src_hint == "DISPENSING", code_type := "NDC"]

# Collapse with column-specific aggregation (per D-04, D-05):
# code_type, source_table: parallel comma lists
# treatment_line: priority F > S > E > N (single value per D-05)
# sct_cross_use_flag: first non-NA (any-positive per D-09)
metadata_agg <- codes_long[, .(
  # GANTT-02: parallel comma list
  code_type = paste(ifelse(is.na(code_type), NA_character_, code_type), collapse = ","),
  # GANTT-03: parallel comma list
  source_table = paste(ifelse(is.na(source_table), NA_character_, source_table), collapse = ","),
  # GANTT-04: priority selection F > S > E > N (single value)
  treatment_line = {
    labels <- treatment_line[!is.na(treatment_line)]
    if (length(labels) == 0L) NA_character_
    else if ("F" %in% labels) "F"
    else if ("S" %in% labels) "S"
    else if ("E" %in% labels) "E"
    else if ("N" %in% labels) "N"
    else NA_character_
  },
  # GANTT-05: first non-NA (any-positive)
  sct_cross_use_flag = {
    flags <- sct_cross_use_flag[!is.na(sct_cross_use_flag) & sct_cross_use_flag != ""]
    if (length(flags) > 0L) flags[1L] else NA_character_
  }
), by = episode_row]

# Merge back
episodes_dt[metadata_agg, on = .(episode_row),
            `:=`(code_type = i.code_type,
                 source_table = i.source_table,
                 treatment_line = i.treatment_line,
                 sct_cross_use_flag = i.sct_cross_use_flag)]

# Handle NA/empty triggering_codes episodes
episodes_dt[is.na(triggering_codes) | triggering_codes == "",
            `:=`(code_type = NA_character_,
                 source_table = NA_character_,
                 treatment_line = NA_character_,
                 sct_cross_use_flag = NA_character_)]

episodes_dt[, episode_row := NULL]
episodes <- to_tibble_safe(episodes_dt, name = "episodes", script_name = "R/28")

# Step 5C-4: Validate row count preserved (Pitfall 1 prevention)
assert_true(nrow(episodes) == pre_enrichment_count,
            .var.name = glue("[R/28 ERROR] Enrichment changed row count: {pre_enrichment_count} -> {nrow(episodes)}"))

# Step 5C-5: Log enrichment results
n_with_line <- sum(!is.na(episodes$treatment_line) & episodes$treatment_line != "", na.rm = TRUE)
n_with_cross <- sum(!is.na(episodes$sct_cross_use_flag) & episodes$sct_cross_use_flag != "", na.rm = TRUE)
message(glue("  code_type populated: {sum(!is.na(episodes$code_type))}/{nrow(episodes)} episodes"))
message(glue("  source_table populated: {sum(!is.na(episodes$source_table))}/{nrow(episodes)} episodes"))
message(glue("  treatment_line populated: {n_with_line}/{nrow(episodes)} episodes"))
message(glue("  sct_cross_use_flag populated: {n_with_cross}/{nrow(episodes)} episodes"))


# --- Step 5D: Phase 93 -- Temporal context + confidence flags (IMMU-01, IMMU-02) ---
# These are annotations only -- treatment_type stays unchanged (D-13)
# Aggregation rules: is_sct_conditioning_context = boolean annotation on Chemotherapy only
# immuno_confidence = any-positive categorical flag from QUESTIONABLE_IMMUNO_CODES

message("\n--- Phase 93: Temporal context and confidence flag enrichment ---")

# Step 5D-1: Compute SCT conditioning temporal context (D-01, D-02, D-03, D-04)
# For each patient, find SCT episode start dates
sct_dates <- episodes %>%
  filter(treatment_type == "SCT") %>%
  select(patient_id, sct_start = episode_start)

n_sct_patients <- n_distinct(sct_dates$patient_id)
message(glue("  Found {nrow(sct_dates)} SCT episodes across {n_sct_patients} patients"))

# For chemotherapy episodes, check if any start within 30 days before an SCT episode (D-01)
if (nrow(sct_dates) > 0) {
  chemo_context <- episodes %>%
    filter(treatment_type == "Chemotherapy") %>%
    select(patient_id, episode_number, episode_start) %>%
    left_join(sct_dates, by = "patient_id", relationship = "many-to-many") %>%
    mutate(
      days_to_sct = as.numeric(sct_start - episode_start),
      is_within_window = !is.na(days_to_sct) & days_to_sct >= 0 & days_to_sct <= 30
    ) %>%
    group_by(patient_id, episode_number) %>%
    summarise(
      is_sct_conditioning_context = any(is_within_window, na.rm = TRUE),
      days_to_nearest_sct = if_else(
        any(!is.na(days_to_sct) & days_to_sct >= 0),
        suppressWarnings(as.integer(min(days_to_sct[days_to_sct >= 0], na.rm = TRUE))),
        NA_integer_
      ),
      .groups = "drop"
    )
} else {
  # No SCT episodes in cohort -- all chemotherapy episodes get FALSE
  chemo_context <- episodes %>%
    filter(treatment_type == "Chemotherapy") %>%
    select(patient_id, episode_number) %>%
    mutate(
      is_sct_conditioning_context = FALSE,
      days_to_nearest_sct = NA_integer_
    )
}

# Step 5D-2: Join temporal context back to episodes
# Pre-join row count for validation
pre_phase93_count <- nrow(episodes)

# Drop columns from prior run to avoid .x/.y suffixes on re-run
# (treatment_episodes.rds already has these columns from previous R/28 execution)
cols_from_chemo <- intersect(names(chemo_context), names(episodes))
cols_from_chemo <- setdiff(cols_from_chemo, c("patient_id", "episode_number"))
if (length(cols_from_chemo) > 0) {
  episodes <- episodes %>% select(-all_of(cols_from_chemo))
}

episodes <- episodes %>%
  left_join(chemo_context, by = c("patient_id", "episode_number")) %>%
  mutate(
    # D-04: NA for non-chemotherapy episodes; FALSE if chemo but no nearby SCT
    is_sct_conditioning_context = case_when(
      treatment_type != "Chemotherapy" ~ NA,
      is.na(is_sct_conditioning_context) ~ FALSE,
      TRUE ~ is_sct_conditioning_context
    ),
    # D-03: days_to_nearest_sct is RDS-only (not exported to Gantt CSVs)
    days_to_nearest_sct = case_when(
      treatment_type != "Chemotherapy" ~ NA_integer_,
      TRUE ~ days_to_nearest_sct
    )
  )

# Validate row count preserved (Pitfall 2 prevention)
assert_true(nrow(episodes) == pre_phase93_count,
            .var.name = glue("[R/28 ERROR] Phase 93 temporal join changed row count: {pre_phase93_count} -> {nrow(episodes)}"))

# Step 5D-3: Compute immuno_confidence from QUESTIONABLE_IMMUNO_CODES (D-09, D-10, D-12)
# Convert QUESTIONABLE_IMMUNO_CODES named vector to temporary keyed data.table
immuno_codes_dt <- data.table(code = names(QUESTIONABLE_IMMUNO_CODES),
                              immuno_confidence = unname(QUESTIONABLE_IMMUNO_CODES))
setkey(immuno_codes_dt, code)

episodes_dt <- copy(ensure_dt(episodes, name = "episodes", script_name = "R/28"))
episodes_dt[, episode_row := .I]

codes_long <- episodes_dt[!is.na(triggering_codes) & triggering_codes != "",
                          .(code = unlist(strsplit(triggering_codes, ",", fixed = TRUE))),
                          by = episode_row]
codes_long <- codes_long[!is.na(code) & code != ""]
codes_long[immuno_codes_dt, on = .(code), immuno_confidence := i.immuno_confidence]

# Any-positive aggregation: first non-NA confidence flag
immuno_agg <- codes_long[, .(
  immuno_confidence = {
    flags <- immuno_confidence[!is.na(immuno_confidence) & immuno_confidence != ""]
    if (length(flags) > 0L) flags[1L] else NA_character_
  }
), by = episode_row]

episodes_dt[immuno_agg, on = .(episode_row), immuno_confidence := i.immuno_confidence]
episodes_dt[is.na(triggering_codes) | triggering_codes == "",
            immuno_confidence := NA_character_]
episodes_dt[, episode_row := NULL]
episodes <- to_tibble_safe(episodes_dt, name = "episodes", script_name = "R/28")

# Step 5D-4: Log Phase 93 enrichment results
n_conditioning <- sum(episodes$is_sct_conditioning_context == TRUE, na.rm = TRUE)
n_confidence <- sum(!is.na(episodes$immuno_confidence), na.rm = TRUE)
n_vitamin <- sum(episodes$immuno_confidence == "questionable-vitamin", na.rm = TRUE)
n_cart <- sum(episodes$immuno_confidence == "questionable-CAR-T vs immunotherapy", na.rm = TRUE)
message(glue("  Conditioning context: {n_conditioning} chemo episodes within 30d before SCT"))
message(glue("  Confidence flags: {n_confidence} episodes ({n_vitamin} vitamin, {n_cart} CAR-T)"))


# --- SECTION 5E: TEMPORAL DIAGNOSIS ENRICHMENT (Phase 112, GANTT-DX-01) ---

message("\n--- Section 5E: Temporal Diagnosis Enrichment (Phase 112) ---")

tryCatch({
  # Re-open DuckDB connection (Section 4 closed it at line 282)
  open_pcornet_con()

  # Query DIAGNOSIS table for ALL cancer codes (ICD-10 AND ICD-9) for episode patients
  # NOTE: Collect first, then filter locally — pushing thousands of IDs via !!
  #       into DuckDB's SQL IN clause caused silent query failure
  episode_patients <- unique(episodes$patient_id)

  temporal_dx_data <- get_pcornet_table("DIAGNOSIS") %>%
    select(ID, DX, DX_DATE) %>%
    collect() %>%
    filter(ID %in% episode_patients) %>%
    mutate(DX_DATE = parse_pcornet_date(DX_DATE)) %>%
    filter(!is.na(DX_DATE)) %>%
    filter(is_cancer_code(DX))

  message(glue("  Temporal DX query: {nrow(temporal_dx_data)} cancer diagnosis rows for {length(episode_patients)} episode patients"))

  # Temporal join with +/-30 day buffer from episode span (per D-01, D-02)
  temporal_dx_joined <- episodes %>%
    select(patient_id, treatment_type, episode_number, episode_start, episode_stop) %>%
    left_join(temporal_dx_data, by = c("patient_id" = "ID"), relationship = "many-to-many") %>%
    filter(!is.na(DX_DATE)) %>%
    filter(
      DX_DATE >= (episode_start - days(30)) &
      DX_DATE <= (episode_stop + days(30))
    )

  message(glue("  Temporal join: {nrow(temporal_dx_joined)} diagnosis-episode matches within +/-30 day buffer"))

  # Aggregate to episode level with sort+dedup (per D-03, D-04, D-08)
  temporal_dx_agg <- temporal_dx_joined %>%
    group_by(patient_id, treatment_type, episode_number) %>%
    summarise(
      episode_dx_codes = paste(sort(unique(DX)), collapse = ","),
      episode_dx_categories = {
        cats <- classify_codes(DX)
        cats <- cats[!is.na(cats)]
        if (length(cats) == 0) NA_character_
        else paste(sort(unique(cats)), collapse = ",")
      },
      .groups = "drop"
    )

  message(glue("  Aggregated: {nrow(temporal_dx_agg)} episodes with temporal diagnosis context"))

  # Drop existing Phase 112 columns before re-join (prevents .x/.y duplicates on re-run)
  episodes <- episodes %>% select(-any_of(c("episode_dx_codes", "episode_dx_categories")))

  # Join back to episodes, preserving row count (per D-05)
  pre_join_count <- nrow(episodes)
  episodes <- episodes %>%
    left_join(temporal_dx_agg, by = c("patient_id", "treatment_type", "episode_number"))
  stopifnot(nrow(episodes) == pre_join_count)

  n_with_dx <- sum(!is.na(episodes$episode_dx_codes))
  message(glue("  Episodes with temporal diagnosis: {n_with_dx}/{nrow(episodes)} ({round(100 * n_with_dx / nrow(episodes), 1)}%)"))

  # Close DuckDB connection
  close_pcornet_con()

}, error = function(e) {
  message(glue("  [5E-ERROR] Section 5E failed: {conditionMessage(e)}"))
  try(close_pcornet_con(), silent = TRUE)
})


# --- SECTION 6: SAVE ENRICHED RDS ---

message("\n--- Saving enriched treatment_episodes.rds ---")

# Guard: ensure Phase 112 columns exist (fallback if Section 5E DuckDB query failed)
if (!"episode_dx_codes" %in% names(episodes)) {
  warning("episode_dx_codes not found — Section 5E temporal enrichment may have failed. Defaulting to NA.")
  episodes <- episodes %>% mutate(episode_dx_codes = NA_character_)
}
if (!"episode_dx_categories" %in% names(episodes)) {
  warning("episode_dx_categories not found — Section 5E temporal enrichment may have failed. Defaulting to NA.")
  episodes <- episodes %>% mutate(episode_dx_categories = NA_character_)
}

# Final column order (26 columns: medication_name removed, drug_names from R/26 is canonical)
episodes <- episodes %>%
  select(
    patient_id, treatment_type, episode_number, episode_start, episode_stop,
    episode_length_days, distinct_dates_in_episode, historical_flag,
    triggering_codes, encounter_ids, drug_names,
    cancer_category, cancer_link_method, is_hodgkin, regimen_label,
    regimen_detail, regimen_basis,
    triggering_code_description, drug_group,
    code_type, source_table, treatment_line, sct_cross_use_flag,
    # --- Phase 93: Temporal context + confidence flags (IMMU-01, IMMU-02) ---
    is_sct_conditioning_context, days_to_nearest_sct, immuno_confidence,
    # --- Phase 112: Temporal diagnosis enrichment (GANTT-DX-01) ---
    episode_dx_codes, episode_dx_categories
  )

out_rds <- OUT_RDS_PATH

# Guard: output must not overwrite the input (protects stage1 on suffixed 180-day passes)
if (normalizePath(out_rds, mustWork = FALSE) ==
    normalizePath(EPISODES_RDS_PATH, mustWork = FALSE)) {
  stop("R/28: p143_out_rds would overwrite the input RDS: ", out_rds)
}

# Verify required columns BEFORE writing (validate-then-write; D-197)
req_cols_28 <- c("cancer_category", "cancer_link_method", "is_hodgkin", "regimen_label",
                 "regimen_detail", "regimen_basis",
                 "triggering_code_description", "drug_group",
                 "code_type", "source_table", "treatment_line",
                 "sct_cross_use_flag", "is_sct_conditioning_context", "days_to_nearest_sct",
                 "immuno_confidence", "episode_dx_codes", "episode_dx_categories")
missing_cols <- setdiff(req_cols_28, names(episodes))
if (length(missing_cols) > 0)
  stop("R/28: required columns missing before save: ", paste(missing_cols, collapse = ", "))

tmp_rds <- paste0(out_rds, ".tmp")
saveRDS(episodes, tmp_rds)
file.rename(tmp_rds, out_rds)
message(glue("  Saved enriched episodes to: {out_rds}"))
message(glue("  {nrow(episodes)} episodes, {ncol(episodes)} columns"))


# --- SECTION 6B: TBD CODE EXPORT FOR SME REVIEW (Phase 91, D-07) ---

message("\n--- Exporting unresolved TBD codes for SME review ---")

# Section 6B: TBD code export (Phase 98: replace named vector loop with vectorized join)
all_xlsx_codes_dt <- data.table(code = names(xlsx_lookups$medications))
drug_lookup <- get_lookup_dt("DRUG_GROUPINGS")
all_xlsx_codes_dt[drug_lookup, on = .(code), current_category := i.drug_group]
medications_dt <- data.table(code = names(xlsx_lookups$medications),
                             medication_name = unname(xlsx_lookups$medications))
setkey(medications_dt, code)
all_xlsx_codes_dt[medications_dt, on = .(code), med_name := i.medication_name]
all_xlsx_codes_dt[xlsx_lookups_dt$line_labels, on = .(code), line_val := i.treatment_line]
all_xlsx_codes_dt[xlsx_lookups_dt$cross_use_flags, on = .(code), cross_val := i.sct_cross_use_flag]

# Filter to TBD/questionable entries
unresolved_codes_dt <- all_xlsx_codes_dt[
  (!is.na(line_val) & grepl("TBD|\\?", line_val, ignore.case = TRUE)) |
  (!is.na(cross_val) & grepl("TBD|\\?", cross_val, ignore.case = TRUE))
]

# Build classification question
unresolved_codes_dt[, classification_question := ""]
unresolved_codes_dt[!is.na(line_val) & grepl("TBD|\\?", line_val, ignore.case = TRUE),
                 classification_question := paste0(classification_question,
                   "Treatment line unresolved (current: ", line_val, "). ")]
unresolved_codes_dt[!is.na(cross_val) & grepl("TBD|\\?", cross_val, ignore.case = TRUE),
                 classification_question := paste0(classification_question,
                   "Cross-use classification unresolved (current: ", cross_val, "). ")]
unresolved_codes_dt[, classification_question := trimws(classification_question)]

unresolved_codes <- to_tibble_safe(
  unresolved_codes_dt[, .(code, current_category, medication_name = med_name, classification_question)],
  name = "unresolved_codes", script_name = "R/28"
)

if (nrow(unresolved_codes) > 0) {
  tbd_wb <- wb_workbook()
  tbd_wb$add_worksheet("Unresolved Codes")
  tbd_wb$add_data(sheet = "Unresolved Codes", x = unresolved_codes, start_row = 1)
  tbd_wb$set_col_widths(sheet = "Unresolved Codes", cols = 1:4, widths = "auto")

  tbd_output <- file.path(CONFIG$output_dir, "unresolved_codes_for_review.xlsx")
  tbd_wb$save(tbd_output)
  message(glue("  Exported {nrow(unresolved_codes)} unresolved codes to {tbd_output}"))
} else {
  message("  No unresolved TBD codes found in xlsx lookups")
}


# --- SECTION 7: AUDIT OUTPUT ---

message("\n--- Creating audit workbook ---")

wb <- wb_workbook()

# ---------- SHEET 1: Linkage Summary ----------

wb$add_worksheet("Linkage Summary")

# Title row (A1)
wb$add_data(
  sheet = "Linkage Summary", x = "Episode Classification Audit",
  start_row = 1, start_col = 1
)
wb$add_font(
  sheet = "Linkage Summary", dims = "A1",
  name = "Calibri", size = 16, bold = TRUE, color = wb_color("FF1F2937")
)
wb$merge_cells(sheet = "Linkage Summary", dims = "A1:C1")

# Subtitle row (A2)
subtitle <- glue("Generated: {Sys.Date()} | Total episodes: {nrow(episodes)}")
wb$add_data(sheet = "Linkage Summary", x = subtitle, start_row = 2, start_col = 1)
wb$add_font(
  sheet = "Linkage Summary", dims = "A2",
  name = "Calibri", size = 10, color = wb_color("FF6B7280")
)
wb$merge_cells(sheet = "Linkage Summary", dims = "A2:C2")

# Summary table starting row 4
linkage_summary <- tibble(
  Metric = c(
    "Total episodes",
    "Linked via ENCOUNTERID",
    "Linked via temporal fallback",
    "Unlinked"
  ),
  Count = c(
    nrow(episodes),
    n_encounter_linked,
    n_temporal_linked,
    n_none
  ),
  Percent = c(
    100.0,
    round(100 * n_encounter_linked / nrow(episodes), 1),
    round(100 * n_temporal_linked / nrow(episodes), 1),
    round(100 * n_none / nrow(episodes), 1)
  )
)

wb$add_data(sheet = "Linkage Summary", x = linkage_summary, start_row = 4, start_col = 1)

# Header styling
wb$add_font(
  sheet = "Linkage Summary", dims = "A4:C4",
  name = "Calibri", size = 11, bold = TRUE, color = wb_color("FFFFFFFF")
)
wb$add_fill(
  sheet = "Linkage Summary", dims = "A4:C4",
  color = wb_color("FF1F2937")
)

# Freeze and autofit
wb$freeze_pane(sheet = "Linkage Summary", first_active_row = 5)
wb$set_col_widths(sheet = "Linkage Summary", cols = 1:3, widths = "auto")


# ---------- SHEET 2: Cancer Categories ----------

wb$add_worksheet("Cancer Categories")

cancer_category_freq <- episodes %>%
  group_by(cancer_category) %>%
  summarise(
    n_episodes = n(),
    n_patients = n_distinct(patient_id),
    .groups = "drop"
  ) %>%
  mutate(
    pct_episodes = round(100 * n_episodes / nrow(episodes), 1),
    pct_patients = round(100 * n_patients / n_distinct(episodes$patient_id), 1)
  ) %>%
  arrange(desc(n_episodes))

# Title
wb$add_data(
  sheet = "Cancer Categories", x = "Cancer Category Distribution",
  start_row = 1, start_col = 1
)
wb$add_font(
  sheet = "Cancer Categories", dims = "A1",
  name = "Calibri", size = 16, bold = TRUE, color = wb_color("FF1F2937")
)
wb$merge_cells(sheet = "Cancer Categories", dims = "A1:E1")

# Data
wb$add_data(sheet = "Cancer Categories", x = cancer_category_freq, start_row = 3, start_col = 1)

# Header styling
wb$add_font(
  sheet = "Cancer Categories", dims = "A3:E3",
  name = "Calibri", size = 11, bold = TRUE, color = wb_color("FFFFFFFF")
)
wb$add_fill(
  sheet = "Cancer Categories", dims = "A3:E3",
  color = wb_color("FF1F2937")
)

wb$freeze_pane(sheet = "Cancer Categories", first_active_row = 4)
wb$set_col_widths(sheet = "Cancer Categories", cols = 1:5, widths = "auto")


# ---------- SHEET 3: Regimen Distribution ----------

wb$add_worksheet("Regimen Distribution")

regimen_freq <- episodes %>%
  filter(treatment_type == "Chemotherapy") %>%
  group_by(regimen_label) %>%
  summarise(
    n_episodes = n(),
    n_patients = n_distinct(patient_id),
    .groups = "drop"
  ) %>%
  mutate(
    pct_chemo_episodes = round(100 * n_episodes / sum(episodes$treatment_type == "Chemotherapy"), 1)
  ) %>%
  arrange(desc(n_episodes))

# Title
wb$add_data(
  sheet = "Regimen Distribution", x = "Chemotherapy Regimen Distribution",
  start_row = 1, start_col = 1
)
wb$add_font(
  sheet = "Regimen Distribution", dims = "A1",
  name = "Calibri", size = 16, bold = TRUE, color = wb_color("FF1F2937")
)
wb$merge_cells(sheet = "Regimen Distribution", dims = "A1:D1")

# Data
wb$add_data(sheet = "Regimen Distribution", x = regimen_freq, start_row = 3, start_col = 1)

# Header styling
wb$add_font(
  sheet = "Regimen Distribution", dims = "A3:D3",
  name = "Calibri", size = 11, bold = TRUE, color = wb_color("FFFFFFFF")
)
wb$add_fill(
  sheet = "Regimen Distribution", dims = "A3:D3",
  color = wb_color("FF1F2937")
)

wb$freeze_pane(sheet = "Regimen Distribution", first_active_row = 4)
wb$set_col_widths(sheet = "Regimen Distribution", cols = 1:4, widths = "auto")


# ---------- SHEET 4: Second Cancer Confirmation ----------

wb$add_worksheet("Second Cancer Confirmation")

# Title
wb$add_data(
  sheet = "Second Cancer Confirmation", x = "Second Cancer Confirmation (7-day separation)",
  start_row = 1, start_col = 1
)
wb$add_font(
  sheet = "Second Cancer Confirmation", dims = "A1",
  name = "Calibri", size = 16, bold = TRUE, color = wb_color("FF1F2937")
)
wb$merge_cells(sheet = "Second Cancer Confirmation", dims = "A1:F1")

# Data
second_cancer_export <- confirmed_second_cancers %>%
  rename(patient_id = ID) %>%
  select(patient_id, cancer_category, n_diagnoses, min_dx_date, max_dx_date, days_span)

wb$add_data(sheet = "Second Cancer Confirmation", x = second_cancer_export, start_row = 3, start_col = 1)

# Header styling
wb$add_font(
  sheet = "Second Cancer Confirmation", dims = "A3:F3",
  name = "Calibri", size = 11, bold = TRUE, color = wb_color("FFFFFFFF")
)
wb$add_fill(
  sheet = "Second Cancer Confirmation", dims = "A3:F3",
  color = wb_color("FF1F2937")
)

wb$freeze_pane(sheet = "Second Cancer Confirmation", first_active_row = 4)
wb$set_col_widths(sheet = "Second Cancer Confirmation", cols = 1:6, widths = "auto")


# ---------- SHEET 5: Unlinked Episodes ----------

wb$add_worksheet("Unlinked Episodes")

unlinked_export <- episodes %>%
  filter(cancer_link_method == "none") %>%
  select(patient_id, treatment_type, episode_number, episode_start, encounter_ids, drug_names)

# Title
wb$add_data(
  sheet = "Unlinked Episodes", x = "Episodes Without Cancer Diagnosis Linkage",
  start_row = 1, start_col = 1
)
wb$add_font(
  sheet = "Unlinked Episodes", dims = "A1",
  name = "Calibri", size = 16, bold = TRUE, color = wb_color("FF1F2937")
)
wb$merge_cells(sheet = "Unlinked Episodes", dims = "A1:F1")

# Data
wb$add_data(sheet = "Unlinked Episodes", x = unlinked_export, start_row = 3, start_col = 1)

# Header styling
wb$add_font(
  sheet = "Unlinked Episodes", dims = "A3:F3",
  name = "Calibri", size = 11, bold = TRUE, color = wb_color("FFFFFFFF")
)
wb$add_fill(
  sheet = "Unlinked Episodes", dims = "A3:F3",
  color = wb_color("FF1F2937")
)

wb$freeze_pane(sheet = "Unlinked Episodes", first_active_row = 4)
wb$set_col_widths(sheet = "Unlinked Episodes", cols = 1:6, widths = "auto")


# Save workbook
wb_save(wb, OUTPUT_XLSX, overwrite = TRUE)
message(glue("  Saved audit workbook: {OUTPUT_XLSX}"))


# ---------- CSV Export ----------

message("\n--- Creating flat CSV export ---")

write.csv(episodes, OUTPUT_CSV, row.names = FALSE)
# ==============================================================================
# SECTION 2: OUTPUT ----
# ==============================================================================

message(glue("  Saved CSV: {OUTPUT_CSV}"))


# --- FINAL SUMMARY ---

message("\n=== Phase 61 Complete ===")
message(glue("  Episodes enriched: {nrow(episodes)}"))
message(glue("  Cancer linkage: {n_encounter_linked} encounter_id, {n_temporal_linked} closest_date, {n_none} none"))
message(glue("  Hodgkin episodes: {sum(episodes$is_hodgkin)}"))
reg_counts <- table(dplyr::coalesce(episodes$regimen_label, "(none)"))
message("  Regimens (regimen_label): ",
        paste0(names(reg_counts), "=", ifelse(reg_counts < 11L, "<11", as.character(reg_counts)),
               collapse = "; "))
message(glue("  Outputs: {basename(out_rds)} (enriched), {basename(OUTPUT_XLSX)}, {basename(OUTPUT_CSV)}"))
