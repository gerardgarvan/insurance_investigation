# ==============================================================================
# 47_cancer_summary_refined.R
# ==============================================================================
# Purpose: Refined cancer summary: removes D-codes (in-situ/benign), enforces HL
#          cohort confirmation status, computes first HL diagnosis date per patient.
#          Consolidates R/45+R/46 output generation into single source of truth.
#
# Inputs:  output/tables/cancer_summary.csv (Phase 45 output from R/45)
#          DIAGNOSIS DuckDB table (C81 cohort confirmation, record counts)
#          TUMOR_REGISTRY_ALL DuckDB table (first HL diagnosis date)
#
# Outputs: output/tables/cancer_summary.csv (overwritten: D-codes removed, HL cohort only)
#          output/tables/cancer_summary.xlsx (overwritten: single flat sheet)
#          output/tables/cancer_summary_refined_table.xlsx (two-sheet styled workbook)
#          output/confirmed_hl_cohort.rds (for Phase 56, 57 consumption)
#
# Dependencies: R/00_config.R, R/01_load_pcornet.R, CANCER_SITE_MAP (R/00_config.R),
#               classify_codes() (R/utils/utils_cancer.R)
#
# Requirements: CREF-01: Remove D-codes (in-situ/benign neoplasms) and ICD-9 210-239
#               CREF-02: v3.15 rule (Phase 212): 2+ HL dx on distinct encounters, plus TR-HL, minus TR-NHL-only
#               Phase 219.2 (D03/D14/D16): with switch R2192_EXCLUSION=on only (default off since am_R, D03 flag only): minus patients with methotrexate/rituximab exposure and no diagnosis listed for that drug
#               CREF-03: Compute first HL diagnosis date (DIAGNOSIS + TUMOR_REGISTRY)
# ==============================================================================

# ==============================================================================
# SECTION 1: SETUP ----
# ==============================================================================
# WHY D-codes are removed: D-codes (D00-D48) represent in-situ, benign, and
#   uncertain-behavior neoplasms -- clinically distinct from invasive cancer (C-codes).
#   Removing D-codes focuses the summary on malignant neoplasms only.
#
# WHY HL cohort confirmation is enforced: Ensures only patients meeting cohort
#   criteria (2+ C81 codes 7+ days apart) are included in refined summary, eliminating
#   incidental or rule-out HL diagnoses.
#
# WHY first HL diagnosis date is computed: Anchor point for temporal analysis in
#   downstream scripts (R/48 post-HL, R/49 pre/post partitioning).
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(stringr)
  library(glue)
  library(openxlsx2)
  library(lubridate)
})

source("R/00_config.R")
source("R/01_load_pcornet.R")
source("R/utils/utils_cancer.R")

# SECTION 0: INPUT VALIDATION ----
# SAFE-02: Validate DIAGNOSIS table is available
assert_df_valid(
  pcornet$DIAGNOSIS, "DIAGNOSIS",
  required_cols = c("ID", "DX", "DX_TYPE", "DX_DATE"),
  script_name = "R/47"
)

# Define output paths
INPUT_CSV <- file.path(CONFIG$output_dir, "tables", "cancer_summary.csv")
# Phase 195 A4: write to cancer_summary_refined.csv/xlsx to avoid overwriting
# cancer_summary.csv (R/45's unfiltered output that R/46 and other scripts expect).
OUTPUT_CSV  <- build_output_path("tables", "cancer_summary_refined.csv")
OUTPUT_XLSX <- build_output_path("tables", "cancer_summary_refined.xlsx")
OUTPUT_TABLE_XLSX <- build_output_path("tables", "cancer_summary_refined_table.xlsx")
OUTPUT_RDS <- file.path(CONFIG$output_dir, "confirmed_hl_cohort.rds")

# Sentinel date cutoff -- any DX_DATE before this is considered invalid/sentinel
SENTINEL_CUTOFF <- as.Date("1910-01-01")

message("=== Phase 8: Cancer Summary Refined (D-code removal + HL cohort confirmation) ===")
message(glue("Input CSV:  {INPUT_CSV}"))
message(glue("Output CSV: {OUTPUT_CSV}"))
message(glue("Output XLSX: {OUTPUT_XLSX}"))
message(glue("Output Table XLSX: {OUTPUT_TABLE_XLSX}"))
message(glue("Output RDS: {OUTPUT_RDS}"))

# CANCER_SITE_MAP and classify_codes() provided by R/00_config.R + R/utils/utils_cancer.R
# All 309 entries including D-codes are needed because classify_codes() is called
# on the input data before D-code filtering.

message(glue("Defined {length(unique(CANCER_SITE_MAP))} cancer site categories covering {length(CANCER_SITE_MAP)} prefixes"))

# ==============================================================================
# SECTION 3: LOAD AND FILTER INPUT DATA (CREF-01)
# ==============================================================================

# SAFE-01: Validate input CSV exists
checkmate::assert_file_exists(INPUT_CSV, access = "r",
  .var.name = glue("[R/47 ERROR] Cancer summary CSV -- run R/45 first"))

message(glue("\nLoading {INPUT_CSV}..."))

cancer_summary <- read.csv(INPUT_CSV, stringsAsFactors = FALSE)
n_loaded <- nrow(cancer_summary)
message(glue("  Loaded {format(n_loaded, big.mark=',')} patient-code rows"))

# Remove ICD-10 D-codes (per CREF-01) and ICD-9 benign/uncertain/in-situ (210-239, per D-02)
# is_cancer_code() upstream already excludes these, but defense-in-depth prevents data leaks
n_before_dcode_removal <- nrow(cancer_summary)
cancer_summary <- cancer_summary %>%
  filter(!str_detect(cancer_code, "^D")) %>%
  filter(!substr(cancer_code, 1, 3) %in% as.character(210:239))
n_removed_dcodes <- n_before_dcode_removal - nrow(cancer_summary)

message(glue("Removed {format(n_removed_dcodes, big.mark=',')} D-code rows ({format(nrow(cancer_summary), big.mark=',')} remaining)"))
message(glue("  Unique patients after D-code removal: {format(n_distinct(cancer_summary$ID), big.mark=',')}"))
message(glue("  Unique codes after D-code removal: {format(n_distinct(cancer_summary$cancer_code), big.mark=',')}"))

# ==============================================================================
# SECTION 4: COHORT CONFIRMATION -- v3.15 rule (Phase 212, CREF-02)
# ==============================================================================

message("\nQuerying DIAGNOSIS for HL cohort confirmation (C81 + 201.x)...")

# v3.15 rule (R/utils/utils_cohort_rule.R; .planning/phases/212-*/212-CONTEXT.md):
#   A  >= 2 HL dx (C81 / 201.x) on distinct encounters (and, with
#      DISTINCT_ENC_REQUIRE_DIFF_DATES = TRUE, on different dates). Missing ENCOUNTERID
#      counts as its own encounter keyed by DX_DATE, else ADMIT_DATE.
#   B  plus every TR-HL patient (any TUMOR_REGISTRY_ALL SOURCE) present in DEMOGRAPHIC
#   C  minus TR-NHL patients who are not also TR-HL
# Replaces the former 7-day gap rule. Cohort membership change approved 2026-11-17.
# Column names ENCOUNTERID / ADMIT_DATE: .planning/schemas/212_schema_*.md (probe).

# Query all HL diagnosis codes: ICD-10 C81 + ICD-9 201.x (per D-09)
dx_tbl_212 <- get_pcornet_table("DIAGNOSIS")
has_admit_212 <- "ADMIT_DATE" %in% colnames(dx_tbl_212)
dx_hl <- dx_tbl_212 %>%
  select(any_of(c('ID', 'ENCOUNTERID', 'DX', 'DX_TYPE', 'DX_DATE', if (has_admit_212) 'ADMIT_DATE'))) %>%
  collect() %>%
  mutate(DX_norm = toupper(str_remove_all(DX, "\\."))) %>%
  filter(str_detect(DX_norm, "^C81") | str_detect(DX_norm, "^201"))

message(glue("  Found {format(nrow(dx_hl), big.mark=',')} HL diagnosis rows (C81 + 201.x)"))

dx2 <- hl_confirmed_two_encounters(
  dx_hl, id_col = "ID", enc_col = "ENCOUNTERID", date_col = "DX_DATE",
  require_diff_dates = DISTINCT_ENC_REQUIRE_DIFF_DATES,
  fallback_date_col = if (has_admit_212) "ADMIT_DATE" else NULL
)
message(glue("  Rule A (2 HL encounters; DISTINCT_ENC_REQUIRE_DIFF_DATES = {DISTINCT_ENC_REQUIRE_DIFF_DATES}): {format(nrow(dx2), big.mark=',')} patients"))

ids_demog_212 <- get_pcornet_table("DEMOGRAPHIC") %>% distinct(ID) %>% collect() %>% pull(ID) %>% as.character()
ids_old_212 <- if (file.exists(OUTPUT_RDS)) unique(as.character(readRDS(OUTPUT_RDS)$ID)) else character(0)

# build_tr_lymphoma_flags() opens and closes its own DuckDB connection, which drops the
# shared pcornet_con. All DIAGNOSIS/DEMOGRAPHIC pulls above are done; reopen afterwards.
trf_212 <- build_tr_lymphoma_flags(ids_demog_212)
if (exists("USE_DUCKDB") && isTRUE(USE_DUCKDB) && !exists("pcornet_con", envir = .GlobalEnv)) {
  open_pcornet_con(db_path = CONFIG$cache$duckdb_path, read_only = TRUE)
}
ids_tr_hl_212  <- trf_212$patient_id[trf_212$tr_hl_dx  %in% TRUE]
ids_tr_nhl_212 <- trf_212$patient_id[trf_212$tr_nhl_dx %in% TRUE]

sets_212 <- apply_cohort_rule_v315(dx2$ID, ids_tr_hl_212, ids_tr_nhl_212, ids_old_212, ids_demog_212)
for (s_nm in names(COHORT_WATERFALL_STEPS)) {
  message(glue("  {s_nm}: {format(length(sets_212[[s_nm]]), big.mark=',')}"))
}

# Phase 219 (DX-01): EMM Final.Decision for the patients with both HL and NHL in the TR.
# Read from CONFIG path (TR_BOTH_EMM_PATH); never hard-coded IDs. Decision 2026-12-10: Final.Decision
# "NHL" = counted as NHL. build_tr_lymphoma_flags() already returned those patients as tr_hl_dx FALSE /
# tr_nhl_dx TRUE, so apply_cohort_rule_v315() above excluded them (lost_trnhl). No switch.
emm_decisions_219 <- hl_dx_load_decisions()
nhl_ids_219 <- hl_dx_nhl_decision_ids(emm_decisions_219)
message(glue("  EMM decisions ({basename(TR_BOTH_EMM_PATH)}): both={sum(emm_decisions_219$decision_class == 'both')}; ",
             "first_code={sum(emm_decisions_219$decision_class == 'first_code')}; ",
             "nhl={sum(emm_decisions_219$decision_class == 'nhl')}; none={sum(emm_decisions_219$decision_class == 'none')}"))
# DX-03: no TR-HL patient in DEMOGRAPHIC is excluded, other than a patient with Final.Decision NHL.
# TR-HL IDs before the decision = flags after the decision plus the patients the decision moved.
ids_tr_hl_pre_219 <- union(ids_tr_hl_212, attr(trf_212, "nhl_decision_moved_ids"))
# Phase 219.2 (D03, D14, D16), last cohort step, behind MTX_RTX_EXCLUSION_SWITCH (env R2192_EXCLUSION).
# Default OFF since am_R (D03 = flag only): the step leaves the cohort unchanged and removes nobody. With the
# switch ON, patients with methotrexate or rituximab exposure (any date) and no diagnosis listed for that drug
# leave the cohort; brentuximab and a TR-HL diagnosis do not exempt. immune_flag and the other flag definitions are unchanged.
mtx_219_2 <- mtx_rtx_cohort_step(sets_212$new, label = "R/47")
dx03_219 <- assert_tr_hl_not_excluded(mtx_219_2$cohort, ids_tr_hl_pre_219, ids_demog_212, nhl_ids_219,
                                      mtx_rtx_excluded_ids = mtx_219_2$removed)
message(glue("  DX-03 OK ({if (MTX_RTX_EXCLUSION_SWITCH) 'MTX/RTX exclusion switch ON: two permitted reasons' else 'MTX/RTX exclusion switch OFF: Final.Decision NHL is the only permitted reason'}): TR-HL in DEMOGRAPHIC {fmt_sup(dx03_219$n_tr_hl_in_demog)}; in cohort {fmt_sup(dx03_219$n_in_cohort)}; excluded as Final.Decision NHL {fmt_sup(dx03_219$n_excluded_by_decision)}; excluded by MTX/RTX exclusion {fmt_sup(dx03_219$n_excluded_by_mtx_rtx)}"))
confirmed_patients <- tibble(ID = mtx_219_2$cohort)

message(glue("Confirmed HL cohort: {format(nrow(confirmed_patients), big.mark=',')} patients (v3.15 rule: 2 HL encounters, TR-HL added, TR-NHL-only removed; Phase 219.2 MTX/RTX exclusion switch = {MTX_RTX_EXCLUSION_SWITCH})"))

# ==============================================================================
# SECTION 5: COMPUTE FIRST HL DIAGNOSIS DATE (CREF-03)
# ==============================================================================

message("\nComputing first HL diagnosis date from DIAGNOSIS and TUMOR_REGISTRY...")

# DIAGNOSIS earliest HL date per patient (C81 + 201.x, reuse dx_hl from Section 4)
# Exclude sentinel dates only from the anchor-date derivation, so cohort
# membership (code-based confirmation) is unaffected.
# Same date key as Rule A (hl_confirmed_two_encounters): COALESCE(DX_DATE, ADMIT_DATE).
# Before the v3.15 fix this section used DX_DATE only, so patients qualifying via the
# ADMIT_DATE fallback got NA first_hl_dx_date.
dx_dates <- dx_hl %>%
  mutate(
    ID = as.character(ID),
    dx_key_date = if (has_admit_212) coalesce(as.Date(DX_DATE), as.Date(ADMIT_DATE)) else as.Date(DX_DATE)
  ) %>%
  filter(!is.na(ID), !is.na(dx_key_date), dx_key_date >= SENTINEL_CUTOFF) %>%
  group_by(ID) %>%
  summarise(first_dx_date_diagnosis = min(dx_key_date), .groups = "drop")

n_dx_hl_ids_212 <- n_distinct(as.character(dx_hl$ID))
message(glue("  DIAGNOSIS: {format(nrow(dx_dates), big.mark=',')} of {format(n_dx_hl_ids_212, big.mark=',')} patients with HL rows have a usable date (COALESCE(DX_DATE, ADMIT_DATE), same key as Rule A)"))

# Phase 219 (DX-02, AM-R06): the TR date comes from the HL-histology record (HL_DX_DATE_RULE = "new");
# "old" reproduces the earlier rule (earliest TR DATE_OF_DIAGNOSIS of any record, TR1 column only).
# Columns: ID, HISTOLOGICAL_TYPE (TR1), MORPH (TR2/3), DATE_OF_DIAGNOSIS (TR1), DXDATE (TR2/3)
# (.planning/schemas/217_tr_histology_schema_20261209.md). Helpers: R/utils/utils_hl_dx_date.R.
tr_tbl <- tryCatch(get_pcornet_table("TUMOR_REGISTRY_ALL"), error = function(e) NULL)
if (!is.null(tr_tbl)) {
  tr_raw <- tr_tbl %>%
    select(any_of(c("ID", "HISTOLOGICAL_TYPE", "MORPH", "DATE_OF_DIAGNOSIS", "DXDATE"))) %>%
    collect()
  tr_rec <- hl_dx_tr_records(tr_raw, sentinel_cutoff = SENTINEL_CUTOFF)
  message(glue("  TUMOR_REGISTRY: {format(n_distinct(tr_rec$ID), big.mark=',')} patients, {format(nrow(tr_rec), big.mark=',')} record-code rows"))
} else {
  tr_rec <- tibble(ID = character(), hist4 = character(), date_legacy = as.Date(character()), date_tr = as.Date(character()))
  message("  TUMOR_REGISTRY: table not found")
}
# IDs with a usable TR date under the active rule (used by the expected-NA guard in Section 6).
ids_fc_219 <- if (is.null(emm_decisions_219)) character(0) else
  emm_decisions_219$ID[emm_decisions_219$decision_class == "first_code"]
tr_dates <- if (HL_DX_DATE_RULE == "new") {
  tr_rec %>% filter(hist4 %in% ICD_CODES$tr_hl_histology, !is.na(date_tr), !ID %in% ids_fc_219) %>% distinct(ID)
} else {
  tr_rec %>% filter(!is.na(date_legacy)) %>% distinct(ID)
}

# D02 (decided 2026-12-18, option B): birth-year conflict between registry and DEMOGRAPHIC is reported, no
# rule applied (HL_DX_DOB_CONFLICT_SWITCH off by default); flagged patients take the registry HL date.
# With the switch "on" they use the first HL diagnosis-code date (Phase 219 behaviour).
dob_rec_219 <- hl_dx_dob_conflict_records()
dob_conf_ids_219 <- age_tr_demo_dob_conflict_ids(dob_rec_219)
message(glue("  tr_demo_dob_conflict patients: {fmt_sup(length(dob_conf_ids_219))}; HL_DX_DOB_CONFLICT_SWITCH = {HL_DX_DOB_CONFLICT_SWITCH}"))
first_dx_res_219 <- resolve_hl_dx_date(dx_dates, tr_rec, ICD_CODES$tr_hl_histology,
                                       decisions = emm_decisions_219, rule = HL_DX_DATE_RULE,
                                       dob_conflict_ids = dob_conf_ids_219,
                                       dob_conflict_switch = HL_DX_DOB_CONFLICT_SWITCH)
first_dx <- first_dx_res_219 %>% select(ID, first_hl_dx_date, first_hl_dx_source, hl_dx_date_path)
n_chg_219 <- hl_dx_date_change_class(first_dx_res_219) %>%
  filter(ID %in% as.character(confirmed_patients$ID), !direction %in% c("unchanged", "no_date")) %>% nrow()
message(glue("  HL_DX_DATE_RULE = {HL_DX_DATE_RULE}; cohort patients whose date differs old vs new rule: {fmt_sup(n_chg_219)}"))

message(glue("  Sentinel DX_DATE rows excluded upstream (before {SENTINEL_CUTOFF}) -- no post-hoc nullify needed"))

# first_dx covers every patient with an HL date in either source (not only the cohort).
# The source distribution is reported once, for the cohort, in Section 6.
message(glue("  first_dx (all patients with any HL date, pre cohort restriction): {format(nrow(first_dx), big.mark=',')}"))

# ==============================================================================
# SECTION 6: SAVE CONFIRMED HL COHORT RDS (D-10)
# ==============================================================================

# Left join from confirmed_patients: TR-HL-only patients (no DIAGNOSIS rows) stay in the
# cohort with first_hl_dx_date from TUMOR_REGISTRY, or NA if none (D-212-08).
confirmed_hl_cohort_full_219 <- confirmed_patients %>%
  left_join(first_dx, by = "ID")
# The rds keeps its 3-column contract (ID, first_hl_dx_date, first_hl_dx_source; Phase 213 check).
# hl_dx_date_path (Phase 219) is written to a separate patient-level file in output/internal/.
confirmed_hl_cohort <- confirmed_hl_cohort_full_219 %>%
  select(ID, first_hl_dx_date, first_hl_dx_source)
path_file_219 <- file.path(CONFIG$output_dir, "internal", "hl_dx_date_path.rds")
dir.create(dirname(path_file_219), recursive = TRUE, showWarnings = FALSE)
saveRDS(confirmed_hl_cohort_full_219 %>% select(ID, hl_dx_date_path), path_file_219)
message(glue("  hl_dx_date_path written to {path_file_219} (separate from the cohort rds)"))
src_tab_212 <- table(confirmed_hl_cohort$first_hl_dx_source, useNA = "ifany")
message(glue("  first_hl_dx_source: {paste(names(src_tab_212), src_tab_212, sep = '=', collapse = '; ')}"))
n_na_first_212 <- sum(is.na(confirmed_hl_cohort$first_hl_dx_date))
message(glue("  Cohort patients with NA first_hl_dx_date: {n_na_first_212}"))

# Guard: NA first_hl_dx_date is only legitimate for cohort patients with no usable date in
# either source: TR-HL-only patients with no EHR HL row (and no TR date), or patients whose
# only HL dates are sentinel (< SENTINEL_CUTOFF). Expected 0 here.
ids_cohort_212 <- as.character(confirmed_hl_cohort$ID)
ids_no_ehr_row_212 <- setdiff(ids_cohort_212, as.character(dx_hl$ID))
ids_no_ehr_date_212 <- setdiff(as.character(dx_hl$ID), dx_dates$ID)  # EHR HL rows, none usable (sentinel/NA)
n_expected_na_212 <- length(intersect(
  ids_cohort_212,
  setdiff(union(ids_no_ehr_row_212, ids_no_ehr_date_212), tr_dates$ID)
))
message(glue("  Expected NA (no usable date in either source): {n_expected_na_212}; of which no EHR HL row at all: {length(intersect(ids_no_ehr_row_212, setdiff(ids_cohort_212, tr_dates$ID)))}"))
stopifnot(
  "NA first_hl_dx_date count != cohort patients with no usable HL date in either source" =
    n_na_first_212 == n_expected_na_212
)

# Backup the existing rds before overwrite (Phase 212 plan 04); stop if the copy fails.
if (file.exists(OUTPUT_RDS)) {
  bk_dir <- file.path(CONFIG$output_dir, "internal", "pre_v315_backup")
  dir.create(bk_dir, recursive = TRUE, showWarnings = FALSE)
  bk_path <- file.path(bk_dir, glue("confirmed_hl_cohort_pre212_{format(Sys.time(), '%Y%m%d_%H%M%S')}.rds"))
  if (!isTRUE(file.copy(OUTPUT_RDS, bk_path)) || !file.exists(bk_path) ||
      file.size(bk_path) != file.size(OUTPUT_RDS)) {
    stop("[R/47] backup of confirmed_hl_cohort.rds failed; rds not overwritten: ", bk_path)
  }
  message(glue("  Backup written: {bk_path}"))
}

saveRDS(
confirmed_hl_cohort, OUTPUT_RDS)
message(glue("\nSaved confirmed HL cohort to {OUTPUT_RDS} ({nrow(confirmed_hl_cohort)} patients)"))

# ==============================================================================
# SECTION 7: FILTER CANCER SUMMARY TO CONFIRMED COHORT
# ==============================================================================

n_patients_before_cohort_filter <- n_distinct(cancer_summary$ID)
n_rows_before_cohort_filter <- nrow(cancer_summary)

# Inner join to keep only confirmed HL cohort patients
cancer_summary <- cancer_summary %>%
  inner_join(confirmed_patients, by = "ID")

n_patients_after_cohort_filter <- n_distinct(cancer_summary$ID)
n_rows_after_cohort_filter <- nrow(cancer_summary)

message(glue("\nFiltered to confirmed HL cohort:"))
message(glue("  Patients: {format(n_patients_before_cohort_filter, big.mark=',')} -> {format(n_patients_after_cohort_filter, big.mark=',')}"))
message(glue("  Rows: {format(n_rows_before_cohort_filter, big.mark=',')} -> {format(n_rows_after_cohort_filter, big.mark=',')}"))

# Add category column via classify_codes()
cancer_summary$category <- classify_codes(cancer_summary$cancer_code)

# Handle unclassified codes
n_unclassified <- sum(is.na(cancer_summary$category))
if (n_unclassified > 0) {
  unclass_codes <- unique(cancer_summary$cancer_code[is.na(cancer_summary$category)])
  message(glue("  WARNING: {n_unclassified} rows ({length(unclass_codes)} unique codes) unclassified"))
  message(glue("    Codes: {paste(head(unclass_codes, 20), collapse=', ')}"))
  cancer_summary$category[is.na(cancer_summary$category)] <- "Unclassified"
}

# ==============================================================================
# SECTION 8: QUERY RECORD COUNTS FROM DIAGNOSIS (DuckDB)
# ==============================================================================

message("\nQuerying DIAGNOSIS for record counts...")

# Record counts query: all cancer codes (ICD-9 + ICD-10)
dx_record_counts <- get_pcornet_table("DIAGNOSIS") %>%
  select(ID, DX, DX_TYPE) %>%
  collect() %>%
  mutate(DX_norm = toupper(str_remove_all(DX, "\\."))) %>%
  filter(is_cancer_code(DX)) %>%
  filter(!str_detect(DX_norm, "^D")) %>%
  filter(!substr(DX_norm, 1, 3) %in% as.character(210:239)) %>%
  group_by(DX_norm) %>%
  summarise(record_count = n(), .groups = "drop")

message(glue("  Found record counts for {nrow(dx_record_counts)} unique codes"))

# Left join record counts to cancer_summary
cancer_summary <- cancer_summary %>%
  left_join(dx_record_counts, by = c("cancer_code" = "DX_norm")) %>%
  mutate(record_count = ifelse(is.na(record_count), 0L, as.integer(record_count)))

message(glue("  Total records across all codes: {format(sum(cancer_summary$record_count), big.mark=',')}"))

# ==============================================================================
# SECTION 9: CATEGORY-LEVEL AGGREGATION
# ==============================================================================

message("\nAggregating to category level...")

category_summary <- cancer_summary %>%
  group_by(category) %>%
  summarise(
    total_patients = n_distinct(ID),
    confirmed_2date = n_distinct(ID[two_or_more_unique_dates == 1]),
    pct_confirmed_2date = n_distinct(ID[two_or_more_unique_dates == 1]) / n_distinct(ID),
    confirmed_7day = n_distinct(ID[two_or_more_unique_dates_gt_7 == 1]),
    pct_confirmed_7day = n_distinct(ID[two_or_more_unique_dates_gt_7 == 1]) / n_distinct(ID),
    mean_unique_dates = mean(unique_dates_total, na.rm = TRUE),
    median_unique_dates = median(unique_dates_total, na.rm = TRUE),
    mean_dates_7day_sep = mean(unique_dates_with_sep_gt_7, na.rm = TRUE),
    median_dates_7day_sep = median(unique_dates_with_sep_gt_7, na.rm = TRUE),
    total_records = sum(record_count, na.rm = TRUE),
    .groups = "drop"
  ) %>%
  arrange(desc(total_patients))

message(glue("  Category summary: {nrow(category_summary)} rows"))

# ==============================================================================
# SECTION 10: CODE-LEVEL AGGREGATION
# ==============================================================================

message("Aggregating to code level...")

code_summary <- cancer_summary %>%
  group_by(cancer_code, category) %>%
  summarise(
    total_patients = n_distinct(ID),
    confirmed_2date = n_distinct(ID[two_or_more_unique_dates == 1]),
    pct_confirmed_2date = n_distinct(ID[two_or_more_unique_dates == 1]) / n_distinct(ID),
    confirmed_7day = n_distinct(ID[two_or_more_unique_dates_gt_7 == 1]),
    pct_confirmed_7day = n_distinct(ID[two_or_more_unique_dates_gt_7 == 1]) / n_distinct(ID),
    mean_unique_dates = mean(unique_dates_total, na.rm = TRUE),
    median_unique_dates = median(unique_dates_total, na.rm = TRUE),
    mean_dates_7day_sep = mean(unique_dates_with_sep_gt_7, na.rm = TRUE),
    median_dates_7day_sep = median(unique_dates_with_sep_gt_7, na.rm = TRUE),
    total_records = sum(record_count, na.rm = TRUE),
    .groups = "drop"
  ) %>%
  arrange(desc(total_patients))

message(glue("  Code summary: {nrow(code_summary)} rows"))

# Build totals rows
totals_category <- tibble(
  category              = "TOTAL",
  total_patients        = sum(category_summary$total_patients),
  confirmed_2date       = sum(category_summary$confirmed_2date),
  pct_confirmed_2date   = NA_real_,
  confirmed_7day        = sum(category_summary$confirmed_7day),
  pct_confirmed_7day    = NA_real_,
  mean_unique_dates     = NA_real_,
  median_unique_dates   = NA_real_,
  mean_dates_7day_sep   = NA_real_,
  median_dates_7day_sep = NA_real_,
  total_records         = sum(category_summary$total_records)
)

totals_code <- tibble(
  cancer_code           = "TOTAL",
  category              = "",
  total_patients        = sum(code_summary$total_patients),
  confirmed_2date       = sum(code_summary$confirmed_2date),
  pct_confirmed_2date   = NA_real_,
  confirmed_7day        = sum(code_summary$confirmed_7day),
  pct_confirmed_7day    = NA_real_,
  mean_unique_dates     = NA_real_,
  median_unique_dates   = NA_real_,
  mean_dates_7day_sep   = NA_real_,
  median_dates_7day_sep = NA_real_,
  total_records         = sum(code_summary$total_records)
)

# ==============================================================================
# SECTION 11: WRITE OUTPUTS
# ==============================================================================

message(glue("\nWriting outputs..."))

# -----------------------------------------------
# 11a. Write cancer_summary.csv (7-column format)
# -----------------------------------------------
cancer_summary_output <- cancer_summary %>%
  select(
    ID,
    cancer_code,
    description,
    two_or_more_unique_dates,
    two_or_more_unique_dates_gt_7,
    unique_dates_total,
    unique_dates_with_sep_gt_7
  )

write.csv(cancer_summary_output, OUTPUT_CSV, row.names = FALSE)
message(glue("  Wrote {OUTPUT_CSV} ({nrow(cancer_summary_output)} rows)"))

# -----------------------------------------------
# 11b. Write cancer_summary.xlsx (single flat sheet)
# -----------------------------------------------
wb_flat <- wb_workbook()
wb_flat$add_worksheet("Cancer Summary")

# Write data with headers
wb_flat$add_data(
  sheet = "Cancer Summary", x = as.data.frame(cancer_summary_output),
  start_row = 1, col_names = TRUE
)

# Integer number format for columns 4-7
if (nrow(cancer_summary_output) > 0) {
  last_row <- 1 + nrow(cancer_summary_output)
  wb_flat$add_numfmt(
    sheet = "Cancer Summary",
    dims = glue("D2:G{last_row}"), numfmt = "0"
  )
}

# Auto column widths
wb_flat$set_col_widths(sheet = "Cancer Summary", cols = 1:7, widths = "auto")

# Freeze top row
wb_flat$freeze_pane(sheet = "Cancer Summary", first_row = TRUE)

wb_flat$save(OUTPUT_XLSX)
message(glue("  Wrote {OUTPUT_XLSX}"))

# -----------------------------------------------
# 11c. Write cancer_summary_refined_table.xlsx (two-sheet styled workbook)
# -----------------------------------------------

# Styling constants (same as R/54)
DARK_HEADER_FILL <- "FF374151"
WHITE_FONT <- "FFFFFFFF"
TITLE_FONT_COLOR <- "FF1F2937"
TOTALS_FILL <- "FFE5E7EB"

wb <- wb_workbook()

# ---------------------------------------------------------------------------
# Sheet 1: "Category Summary"
# ---------------------------------------------------------------------------
SHEET1 <- "Category Summary"
wb$add_worksheet(SHEET1)

# Row 1: Title
wb$add_data(
  sheet = SHEET1, x = "Cancer Summary Table - By Category",
  start_row = 1, start_col = 1
)
wb$add_font(
  sheet = SHEET1, dims = "A1",
  name = "Calibri", size = 16, bold = TRUE,
  color = wb_color(TITLE_FONT_COLOR)
)
wb$merge_cells(sheet = SHEET1, dims = "A1:K1")

# Row 2: Headers
headers1 <- c(
  "Cancer Site Category",
  "Total Patients",
  "Confirmed (2+ Dates)",
  "Rate (2+ Dates)",
  "Confirmed (7-Day Gap)",
  "Rate (7-Day Gap)",
  "Mean Unique Dates",
  "Median Unique Dates",
  "Mean Dates (7-Day Sep)",
  "Median Dates (7-Day Sep)",
  "Total Records"
)
for (i in seq_along(headers1)) {
  wb$add_data(sheet = SHEET1, x = headers1[i], start_row = 2, start_col = i)
}
wb$add_fill(sheet = SHEET1, dims = "A2:K2", color = wb_color(DARK_HEADER_FILL))
wb$add_font(
  sheet = SHEET1, dims = "A2:K2",
  name = "Calibri", size = 11, bold = TRUE,
  color = wb_color(WHITE_FONT)
)

# Freeze pane
wb$freeze_pane(sheet = SHEET1, first_active_row = 3, first_active_col = 1)

# Data rows starting at row 3
data_start1 <- 3
n_data1 <- nrow(category_summary)
data_end1 <- data_start1 + n_data1 - 1

wb$add_data(
  sheet = SHEET1, x = as.data.frame(category_summary),
  start_row = data_start1, col_names = FALSE
)

# Number formatting
# Columns B, C, E (integer counts): "#,##0"
wb$add_numfmt(sheet = SHEET1, dims = glue("B{data_start1}:B{data_end1}"), numfmt = "#,##0")
wb$add_numfmt(sheet = SHEET1, dims = glue("C{data_start1}:C{data_end1}"), numfmt = "#,##0")
wb$add_numfmt(sheet = SHEET1, dims = glue("E{data_start1}:E{data_end1}"), numfmt = "#,##0")
# Columns D, F (percentage rates): "0.0%"
wb$add_numfmt(sheet = SHEET1, dims = glue("D{data_start1}:D{data_end1}"), numfmt = "0.0%")
wb$add_numfmt(sheet = SHEET1, dims = glue("F{data_start1}:F{data_end1}"), numfmt = "0.0%")
# Columns G, H, I, J (mean/median decimals): "0.0"
wb$add_numfmt(sheet = SHEET1, dims = glue("G{data_start1}:G{data_end1}"), numfmt = "0.0")
wb$add_numfmt(sheet = SHEET1, dims = glue("H{data_start1}:H{data_end1}"), numfmt = "0.0")
wb$add_numfmt(sheet = SHEET1, dims = glue("I{data_start1}:I{data_end1}"), numfmt = "0.0")
wb$add_numfmt(sheet = SHEET1, dims = glue("J{data_start1}:J{data_end1}"), numfmt = "0.0")
# Column K (total records): "#,##0"
wb$add_numfmt(sheet = SHEET1, dims = glue("K{data_start1}:K{data_end1}"), numfmt = "#,##0")

# Totals row
totals_row1 <- data_end1 + 1
wb$add_data(
  sheet = SHEET1, x = as.data.frame(totals_category),
  start_row = totals_row1, col_names = FALSE
)
wb$add_fill(
  sheet = SHEET1,
  dims = glue("A{totals_row1}:K{totals_row1}"),
  color = wb_color(TOTALS_FILL)
)
wb$add_font(
  sheet = SHEET1,
  dims = glue("A{totals_row1}:K{totals_row1}"),
  name = "Calibri", size = 11, bold = TRUE,
  color = wb_color(TITLE_FONT_COLOR)
)
wb$add_numfmt(
  sheet = SHEET1,
  dims = glue("B{totals_row1}:B{totals_row1}"),
  numfmt = "#,##0"
)
wb$add_numfmt(
  sheet = SHEET1,
  dims = glue("C{totals_row1}:C{totals_row1}"),
  numfmt = "#,##0"
)
wb$add_numfmt(
  sheet = SHEET1,
  dims = glue("E{totals_row1}:E{totals_row1}"),
  numfmt = "#,##0"
)
wb$add_numfmt(
  sheet = SHEET1,
  dims = glue("K{totals_row1}:K{totals_row1}"),
  numfmt = "#,##0"
)

# Column widths
wb$set_col_widths(
  sheet = SHEET1, cols = 1:11,
  widths = c(40, 14, 18, 14, 18, 14, 16, 16, 18, 18, 14)
)

# ---------------------------------------------------------------------------
# Sheet 2: "Code Summary"
# ---------------------------------------------------------------------------
SHEET2 <- "Code Summary"
wb$add_worksheet(SHEET2)

# Row 1: Title
wb$add_data(
  sheet = SHEET2, x = "Cancer Summary Table - By ICD-10 Code",
  start_row = 1, start_col = 1
)
wb$add_font(
  sheet = SHEET2, dims = "A1",
  name = "Calibri", size = 16, bold = TRUE,
  color = wb_color(TITLE_FONT_COLOR)
)
wb$merge_cells(sheet = SHEET2, dims = "A1:L1")

# Row 2: Headers
headers2 <- c(
  "ICD-10 Code",
  "Cancer Site Category",
  "Total Patients",
  "Confirmed (2+ Dates)",
  "Rate (2+ Dates)",
  "Confirmed (7-Day Gap)",
  "Rate (7-Day Gap)",
  "Mean Unique Dates",
  "Median Unique Dates",
  "Mean Dates (7-Day Sep)",
  "Median Dates (7-Day Sep)",
  "Total Records"
)
for (i in seq_along(headers2)) {
  wb$add_data(sheet = SHEET2, x = headers2[i], start_row = 2, start_col = i)
}
wb$add_fill(sheet = SHEET2, dims = "A2:L2", color = wb_color(DARK_HEADER_FILL))
wb$add_font(
  sheet = SHEET2, dims = "A2:L2",
  name = "Calibri", size = 11, bold = TRUE,
  color = wb_color(WHITE_FONT)
)

# Freeze pane
wb$freeze_pane(sheet = SHEET2, first_active_row = 3, first_active_col = 1)

# Data rows starting at row 3
data_start2 <- 3
n_data2 <- nrow(code_summary)
data_end2 <- data_start2 + n_data2 - 1

wb$add_data(
  sheet = SHEET2, x = as.data.frame(code_summary),
  start_row = data_start2, col_names = FALSE
)

# Number formatting
# Columns C, D, F (integer counts): "#,##0"
wb$add_numfmt(sheet = SHEET2, dims = glue("C{data_start2}:C{data_end2}"), numfmt = "#,##0")
wb$add_numfmt(sheet = SHEET2, dims = glue("D{data_start2}:D{data_end2}"), numfmt = "#,##0")
wb$add_numfmt(sheet = SHEET2, dims = glue("F{data_start2}:F{data_end2}"), numfmt = "#,##0")
# Columns E, G (percentage rates): "0.0%"
wb$add_numfmt(sheet = SHEET2, dims = glue("E{data_start2}:E{data_end2}"), numfmt = "0.0%")
wb$add_numfmt(sheet = SHEET2, dims = glue("G{data_start2}:G{data_end2}"), numfmt = "0.0%")
# Columns H, I, J, K (mean/median decimals): "0.0"
wb$add_numfmt(sheet = SHEET2, dims = glue("H{data_start2}:H{data_end2}"), numfmt = "0.0")
wb$add_numfmt(sheet = SHEET2, dims = glue("I{data_start2}:I{data_end2}"), numfmt = "0.0")
wb$add_numfmt(sheet = SHEET2, dims = glue("J{data_start2}:J{data_end2}"), numfmt = "0.0")
wb$add_numfmt(sheet = SHEET2, dims = glue("K{data_start2}:K{data_end2}"), numfmt = "0.0")
# Column L (total records): "#,##0"
wb$add_numfmt(sheet = SHEET2, dims = glue("L{data_start2}:L{data_end2}"), numfmt = "#,##0")

# Totals row
totals_row2 <- data_end2 + 1
wb$add_data(
  sheet = SHEET2, x = as.data.frame(totals_code),
  start_row = totals_row2, col_names = FALSE
)
wb$add_fill(
  sheet = SHEET2,
  dims = glue("A{totals_row2}:L{totals_row2}"),
  color = wb_color(TOTALS_FILL)
)
wb$add_font(
  sheet = SHEET2,
  dims = glue("A{totals_row2}:L{totals_row2}"),
  name = "Calibri", size = 11, bold = TRUE,
  color = wb_color(TITLE_FONT_COLOR)
)
wb$add_numfmt(
  sheet = SHEET2,
  dims = glue("C{totals_row2}:C{totals_row2}"),
  numfmt = "#,##0"
)
wb$add_numfmt(
  sheet = SHEET2,
  dims = glue("D{totals_row2}:D{totals_row2}"),
  numfmt = "#,##0"
)
wb$add_numfmt(
  sheet = SHEET2,
  dims = glue("F{totals_row2}:F{totals_row2}"),
  numfmt = "#,##0"
)
wb$add_numfmt(
  sheet = SHEET2,
  dims = glue("L{totals_row2}:L{totals_row2}"),
  numfmt = "#,##0"
)

# Column widths
wb$set_col_widths(
  sheet = SHEET2, cols = 1:12,
  widths = c(14, 40, 14, 18, 14, 18, 14, 16, 16, 18, 18, 14)
)

# ---------------------------------------------------------------------------
# Save workbook
# ---------------------------------------------------------------------------
wb$save(OUTPUT_TABLE_XLSX)

message(glue("  Wrote {OUTPUT_TABLE_XLSX}"))
message(glue("    Sheet '{SHEET1}': {n_data1} data rows + 1 totals row"))
message(glue("    Sheet '{SHEET2}': {n_data2} data rows + 1 totals row"))

# ==============================================================================
# SECTION 12: CLEANUP
# ==============================================================================

close_pcornet_con()

# ==============================================================================
# SECTION 2: OUTPUT ----
# ==============================================================================

message("\n=== Phase 8 complete ===")
