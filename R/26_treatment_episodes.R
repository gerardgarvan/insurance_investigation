# ==============================================================================
# 26_treatment_episodes.R -- Treatment Episode Start/Stop Dates
# ==============================================================================
# Purpose:     Per-episode start/stop dates with episode length, historical date
#              flagging, and triggering codes for each treatment episode.
#
# Inputs:      PCORnet treatment tables + treatment_durations.rds from R/25
#
# Outputs:     cache/outputs/treatment_episodes_stage1.rds (intermediate; R/29 writes canonical treatment_episodes.rds),
#              output/treatment_episodes.xlsx, per-type CSVs (chemotherapy_episodes.csv, etc.)
#
# Dependencies: R/00_config.R, R/01_load_pcornet.R, R/25_treatment_durations.R
#
# Requirements: Phase 46 episode-level detail with triggering codes
#
# Decision traceability:
#   D-01: historical episodes included with historical_flag boolean column
#   D-02: historical cutoff = before 2012-01-01
#   D-03: episode flagged historical when ALL dates < 2012-01-01 (using episode_stop)
#   D-04: single-date historical episodes get start=stop, length=0
#   D-05: new script alongside Phase 43 (Phase 43 unchanged)
#   D-06: new file R/26_treatment_episodes.R
#   D-07: outputs RDS + styled xlsx + per-type CSVs
#   D-08: columns: patient_id, treatment_type, episode_number, episode_start,
#          episode_stop, episode_length_days, distinct_dates_in_episode, historical_flag
#   D-09: one row per patient per treatment type per episode
#   D-10: 90-day window from episode start (not gap between consecutive dates)
#   D-11: all chemo codes pooled (from Phase 43)
#   D-12: four treatment types (from Phase 43)
#   D-13: pre-2000 dates are real tumor registry data
#
# Phase 46 additions:
#   D-46-06: triggering_codes column (comma-separated bare codes) added as column 8
#   D-46-07: all codes matching TREATMENT_CODES within episode window included
#   D-46-08: bare codes only — no PX_TYPE prefix
#   D-46-09: triggering_codes appears in both CSV and xlsx output
#
# Phase 76 additions:
#   D-76-01: Tumor registry (TR) source removed from chemo, radiation, SCT extraction
#   D-76-02: TR data accuracy 8-32% vs 95-100% claims (SEER literature)
#   D-76-03: Episode count assertion with >20% drop threshold
#   D-76-04: EPISODE_COUNT_BASELINE = NULL until first post-removal run
#   D-76-05: Pre-removal coverage analysis in output/source_coverage_analysis.xlsx
#
# Outputs:
#   - RDS artifact: one row per patient per treatment type per episode
#   - Styled xlsx: Summary sheet + per-type detail sheets + Historical Summary
#   - Per-type CSVs: chemotherapy_episodes.csv, radiation_episodes.csv,
#                    sct_episodes.csv, immunotherapy_episodes.csv
# =============================================================================


# SECTION 1: SETUP AND CONFIGURATION ----

# WHY historical date flagging: Dates before 2012-01-01 may indicate data quality
# issues (backloaded tumor registry data, retrospective coding errors). Historical
# flag enables filtering for contemporary treatment pattern analysis without
# discarding old data entirely.

suppressPackageStartupMessages({
  library(dplyr)
  library(stringr)
  library(glue)
  library(purrr)
  library(openxlsx2)
})

source("R/00_config.R")
source("R/01_load_pcornet.R")

# Reuse Phase 25's assign_episode_ids() and stack_and_dedup() functions
source("R/25_treatment_durations.R")

# Output paths
# Intermediate; R/28 enriches to stage2, R/29 writes the canonical treatment_episodes.rds
OUTPUT_RDS <- file.path(CONFIG$cache$outputs_dir, "treatment_episodes_stage1.rds")
OUTPUT_DETAIL_RDS <- file.path(CONFIG$cache$outputs_dir, "treatment_episode_detail.rds")
OUTPUT_XLSX <- file.path(CONFIG$output_dir, "treatment_episodes.xlsx")

# Per D-02: historical cutoff date (matches OneFlorida+ data extraction period start)
HISTORICAL_CUTOFF <- as.Date("2012-01-01")


# SECTION 2: EXTRACTION FUNCTIONS WITH TRIGGERING CODES ---

# These functions mirror the logic in R/43a_treatment_durations.R but return
# a 3-column tibble: ID, treatment_date, triggering_code.
# Per D-46-08: bare codes only (PX column for PROCEDURES, DX for DIAGNOSIS, etc.)
# Phase 76: Tumor registry (TR) sources removed from chemo, radiation, SCT extraction.
# Claims-based sources provide 95-100% accuracy vs TR's 8-32% (SEER literature).
# Pre-removal coverage analysis documented in output/source_coverage_analysis.xlsx.
# R/43a_treatment_durations.R is NOT modified; these are new functions in R/44.

#' Stack sources with triggering_code and ENCOUNTERID, dedup on (ID, treatment_date, triggering_code, ENCOUNTERID)
#'
#' Phase 60: Updated to handle 4-column input (ID, treatment_date, triggering_code, ENCOUNTERID).
#' Per D-46-07: distinct(ID, treatment_date, triggering_code, ENCOUNTERID) — 4-column dedup —
#' preserves multiple codes on the same date and different encounter IDs while removing exact duplicates.
#'
#' Phase 124: Each source row is tagged with its physical table name (source_hint) using the
#' named-list key -> label mapping below. When the same (ID, treatment_date, triggering_code,
#' ENCOUNTERID) tuple appears in multiple sources, priority (MED_ADMIN > DISPENSING >
#' PROCEDURES > PRESCRIBING > DIAGNOSIS) selects one hint, ensuring DISPENSING/MED_ADMIN
#' records are not masked by PRESCRIBING in downstream outputs.
#'
#' @param sources Named list of tibbles with columns ID, treatment_date, triggering_code, ENCOUNTERID
#' @param type_name Character. Treatment type name for logging
#' @return 5-column tibble: ID, treatment_date, triggering_code, ENCOUNTERID, source_hint
stack_and_dedup_with_codes <- function(sources, type_name) {
  non_null <- compact(sources)

  if (length(non_null) == 0) {
    return(tibble(
      ID = character(0),
      treatment_date = as.Date(character(0)),
      triggering_code = character(0),
      ENCOUNTERID = character(0),
      source_hint = character(0)
    ))
  }

  # Map named-list keys to physical PCORnet table labels (Phase 124)
  SOURCE_LABEL_MAP <- c(
    PX   = "PROCEDURES",
    RX   = "PRESCRIBING",
    DX   = "DIAGNOSIS",
    DRG  = "PROCEDURES",
    DISP = "DISPENSING",
    MA   = "MED_ADMIN"
  )

  # Priority for resolving the same (ID, date, code, ENCOUNTERID) appearing in multiple sources.
  # Higher rank = higher priority (MED_ADMIN wins over PRESCRIBING when same code seen in both).
  SOURCE_PRIORITY <- c(
    DIAGNOSIS    = 1L,
    PRESCRIBING  = 2L,
    PROCEDURES   = 3L,
    DISPENSING   = 4L,
    MED_ADMIN    = 5L
  )

  # Tag each source with its physical table label before binding
  tagged <- purrr::imap(non_null, function(df, key) {
    label <- if (key %in% names(SOURCE_LABEL_MAP)) SOURCE_LABEL_MAP[[key]] else key
    dplyr::mutate(df, source_hint = label)
  })

  stacked <- bind_rows(tagged) %>%
    mutate(treatment_date = as.Date(treatment_date)) %>%
    filter(!is.na(treatment_date))

  # Resolve priority: for each (ID, treatment_date, triggering_code, ENCOUNTERID) 4-key
  # that appears in multiple sources, keep the highest-priority source_hint
  result <- stacked %>%
    mutate(
      .priority = SOURCE_PRIORITY[source_hint],
      .priority = ifelse(is.na(.priority), 0L, .priority)
    ) %>%
    arrange(ID, treatment_date, dplyr::desc(.priority)) %>%
    distinct(ID, treatment_date, triggering_code, ENCOUNTERID, .keep_all = TRUE) %>%
    select(ID, treatment_date, triggering_code, ENCOUNTERID, source_hint) %>%
    arrange(ID, treatment_date)

  message(glue("  {type_name} with codes: {n_distinct(result$ID)} patients, {nrow(result)} distinct (ID, date, code, ENCOUNTERID) rows"))
  result
}

#' Extract all chemotherapy dates with triggering codes
#' Mirrors extract_chemo_dates() from R/43a_treatment_durations.R but adds triggering_code
extract_chemo_dates_with_codes <- function() {
  chemo_icd10pcs_rx <- paste0("^(", paste(TREATMENT_CODES$chemo_icd10pcs_prefixes, collapse = "|"), ")")

  # 1. PROCEDURES: CPT/HCPCS, ICD-9-CM, ICD-10-PCS, revenue — bare code = PX
  px_dates <- NULL
  if (!is.null(get_pcornet_table("PROCEDURES"))) {
    px_dates <- get_pcornet_table("PROCEDURES") %>%
      filter(
        (PX_TYPE == "CH" & PX %in% TREATMENT_CODES$chemo_hcpcs) |
          (PX_TYPE == "09" & PX %in% TREATMENT_CODES$chemo_icd9) |
          (PX_TYPE == "10" & str_detect(PX, chemo_icd10pcs_rx)) |
          (PX_TYPE == "RE" & PX %in% TREATMENT_CODES$chemo_revenue)
      ) %>%
      filter(!is.na(PX_DATE)) %>%
      select(ID, treatment_date = PX_DATE, triggering_code = PX, ENCOUNTERID) %>%
      collect()
  }

  # 2. PRESCRIBING: RXNORM_CUI — bare RxNorm CUI is a valid code per D-46-08
  rx_dates <- NULL
  if (!is.null(get_pcornet_table("PRESCRIBING")) &&
    "RXNORM_CUI" %in% colnames(get_pcornet_table("PRESCRIBING"))) {
    rx_dates <- get_pcornet_table("PRESCRIBING") %>%
      filter(RXNORM_CUI %in% TREATMENT_CODES$chemo_rxnorm) %>%
      mutate(treatment_date = coalesce(RX_ORDER_DATE, RX_START_DATE)) %>%
      filter(!is.na(treatment_date)) %>%
      select(ID, treatment_date, triggering_code = RXNORM_CUI, ENCOUNTERID) %>%
      collect()
  }

  # 3. DIAGNOSIS: Z51.11 (ICD-10), V58.11 (ICD-9) — bare DX code
  dx_dates <- NULL
  if (isTRUE(DX_AS_TREATMENT_SWITCH) && !is.null(get_pcornet_table("DIAGNOSIS"))) {
    dx_dates <- get_pcornet_table("DIAGNOSIS") %>%
      filter(
        (DX_TYPE == "10" & DX %in% TREATMENT_CODES$chemo_dx_icd10) |
          (DX_TYPE == "09" & DX %in% TREATMENT_CODES$chemo_dx_icd9)
      ) %>%
      filter(!is.na(DX_DATE)) %>%
      select(ID, treatment_date = DX_DATE, triggering_code = DX, ENCOUNTERID) %>%
      collect()
  }

  # 4. ENCOUNTER: chemo DRGs — bare DRG numeric code
  drg_dates <- NULL
  if (!is.null(get_pcornet_table("ENCOUNTER"))) {
    drg_dates <- get_pcornet_table("ENCOUNTER") %>%
      filter(DRG %in% TREATMENT_CODES$chemo_drg) %>%
      filter(!is.na(ADMIT_DATE)) %>%
      select(ID, treatment_date = ADMIT_DATE, triggering_code = DRG, ENCOUNTERID) %>%
      collect()
  }

  # 5. DISPENSING: NDC->RxNorm crosswalk (D-12 revised Phase 122: NDC->RxNorm crosswalk used)
  # Phase 124 Task 3: return_raw_name = TRUE so disp_dates carries raw_med_name for fallback tier
  ndc_crosswalk <- load_ndc_crosswalk()
  disp_dates <- get_chemo_hits("DISPENSING", TREATMENT_CODES$chemo_rxnorm, ndc_crosswalk,
                               return_raw_name = TRUE)
  if (!is.null(disp_dates)) {
    disp_dates <- disp_dates %>% mutate(ENCOUNTERID = NA_character_)
  }

  # --- Phase 204: pre-name-capture snapshot ---
  # Save the current stage1 RDS (produced by a pre-204 run) before name-capture
  # changes affect the output. Used for regression comparison in Plan 02.
  p204_pre_rds <- file.path(CONFIG$output_dir, "internal",
                             "treatment_episodes_pre_p204.rds")
  if (file.exists(OUTPUT_RDS) && !file.exists(p204_pre_rds)) {
    pre_snap <- readRDS(OUTPUT_RDS)
    dir.create(dirname(p204_pre_rds), showWarnings = FALSE, recursive = TRUE)
    saveRDS(pre_snap, p204_pre_rds)  # pre_p204 snapshot written here
    message(glue("[R/26] Phase 204: pre-capture snapshot saved -> {p204_pre_rds} ({nrow(pre_snap)} rows)"))
    rm(pre_snap)
  } else if (file.exists(p204_pre_rds)) {
    message(glue("[R/26] Phase 204: pre-capture snapshot already exists — not overwriting ({p204_pre_rds})"))
  } else {
    message("[R/26] Phase 204: no prior stage1 RDS to snapshot — name-capture is new from this run")
  }

  # 6. MED_ADMIN: MEDADMIN_CODE+MEDADMIN_TYPE (D-12 revised Phase 122: RX-typed=RxNorm CUI, ND-typed=NDC via crosswalk)
  # Phase 124 Task 3: return_raw_name = TRUE so ma_dates carries RAW_MEDADMIN_MED_NAME for fallback tier
  # Phase 204 (MCAP-01): return_name_capture = TRUE adds name-based tier from RAW_MEDADMIN_MED_NAME.
  # return_source = TRUE so source_hints captures "MED_ADMIN_NAME" alongside "MED_ADMIN (RX)".
  # Phase 219.6 stage 2: with MEDADMIN_NAME_MATCH_SWITCH on, administrations are also identified by medication name
  # first (name_first_types); with it off the call is exactly as before.
  ma_dates <- get_chemo_hits("MED_ADMIN", TREATMENT_CODES$chemo_rxnorm, ndc_crosswalk,
                             return_raw_name = TRUE,
                             return_source   = TRUE,
                             return_name_capture = TRUE,
                             name_first_types = if (MEDADMIN_NAME_MATCH_SWITCH) "Chemotherapy" else NULL)
  if (!is.null(ma_dates)) {
    nf_cnt <- attr(ma_dates, "name_first_counts")
    if (MEDADMIN_NAME_MATCH_SWITCH) {
      ma_dates <- drop_name_rows_on_file(ma_dates, list(px_dates, rx_dates, drg_dates, disp_dates))
      message(glue("[R/26 219.6] Chemotherapy name-first rows dropped (same patient, drug, date already on file from another source): ",
                   "{supp_cell(as.numeric(attr(ma_dates, 'name_first_dropped_other_sources') %||% 0L))}"))
    }
    ma_dates <- ma_dates %>% mutate(ENCOUNTERID = NA_character_)
  }
  # Phase 204 fix: ma_dates is local to this function. Propagate it to script scope
  # (<<-, same pattern as raw_name_lookup) so the post-snapshot QC block can read it.
  p204_ma_dates <<- ma_dates

  # Phase 124 Task 3: Build per-triggering_code raw-name lookup from DISPENSING + MED_ADMIN.
  # raw_med_name is NA for DISPENSING (no free-text in extract) and populated from
  # RAW_MEDADMIN_MED_NAME for MED_ADMIN rows. Reduces to one non-blank raw name per code.
  # Kept SEPARATE from the episode/detail RDS core columns — only used in Section 5B.
  # <<- propagates raw_name_lookup to script scope so Section 5B can consume it.
  raw_name_parts <- list()
  if (!is.null(disp_dates) && "raw_med_name" %in% colnames(disp_dates)) {
    raw_name_parts[["disp"]] <- dplyr::select(disp_dates, triggering_code, raw_med_name)
  }
  if (!is.null(ma_dates) && "raw_med_name" %in% colnames(ma_dates)) {
    raw_name_parts[["ma"]] <- dplyr::select(ma_dates, triggering_code, raw_med_name)
  }
  if (length(raw_name_parts) > 0) {
    raw_name_lookup <<- dplyr::bind_rows(raw_name_parts) %>%
      dplyr::filter(!is.na(raw_med_name), nchar(trimws(raw_med_name)) > 0) %>%
      dplyr::distinct(triggering_code, raw_med_name) %>%
      dplyr::group_by(triggering_code) %>%
      dplyr::summarise(raw_med_name = dplyr::first(raw_med_name), .groups = "drop")
  } else {
    raw_name_lookup <<- dplyr::tibble(triggering_code = character(0), raw_med_name = character(0))
  }

  # --- Phase 204: Before/after name-capture count report (MCAP-02) ---
  # Drugs of interest per ROADMAP: Rituximab, Brentuximab Vedotin, Methotrexate.
  # "Before" = rows with source "MED_ADMIN (RX)" or "MED_ADMIN (NDC)".
  # "After" = additionally rows with source "MED_ADMIN_NAME".
  p204_drugs_of_interest <- c("Rituximab", "Brentuximab Vedotin", "Methotrexate")
  if (!is.null(ma_dates) && "source" %in% colnames(ma_dates)) {
    p204_name_rows <- dplyr::filter(ma_dates, source == "MED_ADMIN_NAME")
    if (nrow(p204_name_rows) > 0) {
      p204_counts <- p204_name_rows %>%
        dplyr::mutate(
          canonical = sub("^NAME:", "", triggering_code)
        ) %>%
        dplyr::group_by(canonical) %>%
        dplyr::summarise(
          new_records   = dplyr::n(),
          new_patients  = dplyr::n_distinct(ID),
          .groups = "drop"
        ) %>%
        dplyr::arrange(dplyr::desc(new_records))
      message("[R/26] Phase 204 — NEW administrations gained by name-based capture:")
      for (i in seq_len(nrow(p204_counts))) {
        pts <- p204_counts$new_patients[i]
        recs <- p204_counts$new_records[i]
        pts_disp  <- if (pts  < 11) "<11" else as.character(pts)
        recs_disp <- if (recs < 11) "<11" else as.character(recs)
        message(glue("  {p204_counts$canonical[i]}: {recs_disp} records, {pts_disp} patients"))
      }
      # Explicitly flag drugs of interest if zero gain
      for (d in p204_drugs_of_interest) {
        if (!d %in% p204_counts$canonical) {
          message(glue("  {d}: 0 new records (no unmatched name strings resolved to this drug)"))
        }
      }
    } else {
      message("[R/26] Phase 204 — name-based capture returned 0 new rows (all administrations already code-matched or no matching name strings)")
      for (d in p204_drugs_of_interest) {
        message(glue("  {d}: 0 new records"))
      }
    }
  } else {
    message("[R/26] Phase 204 — ma_dates has no source column; name-capture count report skipped")
  }

  # Phase 76: Tumor registry source removed — claims-based sources only
  # TR data accuracy 8-32% per SEER literature vs 95-100% for EHR claims
  # Coverage analysis documented in output/source_coverage_analysis.xlsx

  stack_and_dedup_with_codes(
    sources = list(
      PX = px_dates, RX = rx_dates, DX = dx_dates,
      DRG = drg_dates, DISP = disp_dates, MA = ma_dates
    ),
    type_name = "Chemotherapy"
  )
}

#' Extract all radiation dates with triggering codes
#' Mirrors extract_radiation_dates() from R/43a_treatment_durations.R but adds triggering_code
extract_radiation_dates_with_codes <- function() {
  rad_icd10pcs_rx <- paste0("^(", paste(TREATMENT_CODES$radiation_icd10pcs_prefixes, collapse = "|"), ")")

  # 1. PROCEDURES: CPT, ICD-9-CM, ICD-10-PCS, revenue — bare code = PX
  px_dates <- NULL
  if (!is.null(get_pcornet_table("PROCEDURES"))) {
    px_dates <- get_pcornet_table("PROCEDURES") %>%
      filter(
        (PX_TYPE == "CH" & PX %in% TREATMENT_CODES$radiation_cpt) |
          (PX_TYPE == "09" & PX %in% TREATMENT_CODES$radiation_icd9) |
          (PX_TYPE == "10" & str_detect(PX, rad_icd10pcs_rx)) |
          (PX_TYPE == "RE" & PX %in% TREATMENT_CODES$radiation_revenue)
      ) %>%
      filter(!is.na(PX_DATE)) %>%
      select(ID, treatment_date = PX_DATE, triggering_code = PX, ENCOUNTERID) %>%
      collect()
  }

  # 2. DIAGNOSIS: Z51.0 (ICD-10), V58.0 (ICD-9) — bare DX code
  dx_dates <- NULL
  if (isTRUE(DX_AS_TREATMENT_SWITCH) && !is.null(get_pcornet_table("DIAGNOSIS"))) {
    dx_dates <- get_pcornet_table("DIAGNOSIS") %>%
      filter(
        (DX_TYPE == "10" & DX %in% TREATMENT_CODES$radiation_dx_icd10) |
          (DX_TYPE == "09" & DX %in% TREATMENT_CODES$radiation_dx_icd9)
      ) %>%
      filter(!is.na(DX_DATE)) %>%
      select(ID, treatment_date = DX_DATE, triggering_code = DX, ENCOUNTERID) %>%
      collect()
  }

  # 3. ENCOUNTER: DRG 849 — bare DRG code
  drg_dates <- NULL
  if (!is.null(get_pcornet_table("ENCOUNTER"))) {
    drg_dates <- get_pcornet_table("ENCOUNTER") %>%
      filter(DRG %in% TREATMENT_CODES$radiation_drg) %>%
      filter(!is.na(ADMIT_DATE)) %>%
      select(ID, treatment_date = ADMIT_DATE, triggering_code = DRG, ENCOUNTERID) %>%
      collect()
  }

  # Phase 76: Tumor registry source removed — claims-based sources only
  # TR data accuracy 8-32% per SEER literature vs 95-100% for EHR claims
  # Coverage analysis documented in output/source_coverage_analysis.xlsx

  stack_and_dedup_with_codes(
    sources = list(PX = px_dates, DX = dx_dates, DRG = drg_dates),
    type_name = "Radiation"
  )
}

#' Extract proton therapy dates with triggering codes from 1 source (PX)
#' Simpler than radiation -- only PROCEDURES CPT codes (no DX, DRG, TR, Revenue)
#' @return Tibble with columns: ID, treatment_date, triggering_code, ENCOUNTERID
extract_proton_dates_with_codes <- function() {
  # PROCEDURES: CPT codes only
  px_dates <- NULL
  if (!is.null(get_pcornet_table("PROCEDURES"))) {
    px_dates <- get_pcornet_table("PROCEDURES") %>%
      filter(PX_TYPE == "CH" & PX %in% TREATMENT_CODES$proton_cpt) %>%
      filter(!is.na(PX_DATE)) %>%
      select(ID, treatment_date = PX_DATE, triggering_code = PX, ENCOUNTERID) %>%
      collect()
  }

  stack_and_dedup_with_codes(
    sources = list(PX = px_dates),
    type_name = "Proton Therapy"
  )
}

#' Extract all SCT dates with triggering codes from 2 sources (PX, DRG)
#' Mirrors extract_sct_dates() from R/43a_treatment_durations.R but adds triggering_code
extract_sct_dates_with_codes <- function() {
  # 1. PROCEDURES: CPT/HCPCS, ICD-9-CM, ICD-10-PCS (exact match), revenue — bare code = PX
  px_dates <- NULL
  if (!is.null(get_pcornet_table("PROCEDURES"))) {
    px_dates <- get_pcornet_table("PROCEDURES") %>%
      filter(
        (PX_TYPE == "CH" & PX %in% c(TREATMENT_CODES$sct_cpt, TREATMENT_CODES$sct_hcpcs)) |
          (PX_TYPE == "09" & PX %in% TREATMENT_CODES$sct_icd9) |
          (PX_TYPE == "10" & PX %in% TREATMENT_CODES$sct_icd10pcs) |
          (PX_TYPE == "RE" & PX %in% TREATMENT_CODES$sct_revenue)
      ) %>%
      filter(!is.na(PX_DATE)) %>%
      select(ID, treatment_date = PX_DATE, triggering_code = PX, ENCOUNTERID) %>%
      collect()
  }

  # 2. ENCOUNTER: DRGs 014, 016, 017 — bare DRG code
  drg_dates <- NULL
  if (!is.null(get_pcornet_table("ENCOUNTER"))) {
    drg_dates <- get_pcornet_table("ENCOUNTER") %>%
      filter(DRG %in% TREATMENT_CODES$sct_drg) %>%
      filter(!is.na(ADMIT_DATE)) %>%
      select(ID, treatment_date = ADMIT_DATE, triggering_code = DRG, ENCOUNTERID) %>%
      collect()
  }

  # Phase 76: Tumor registry source removed — claims-based sources only
  # TR data accuracy 8-32% per SEER literature vs 95-100% for EHR claims
  # Coverage analysis documented in output/source_coverage_analysis.xlsx

  stack_and_dedup_with_codes(
    sources = list(PX = px_dates, DRG = drg_dates),
    type_name = "SCT"
  )
}

#' Extract all immunotherapy dates with triggering codes
#' Mirrors extract_immunotherapy_dates() from R/43a_treatment_durations.R but adds triggering_code
extract_immunotherapy_dates_with_codes <- function() {
  cart_icd10pcs_rx <- paste0("^(", paste(TREATMENT_CODES$cart_icd10pcs_prefixes, collapse = "|"), ")")

  # 1. PROCEDURES: HCPCS J-codes + ICD-10-PCS CAR T-cell codes — bare code = PX
  px_dates <- NULL
  if (!is.null(get_pcornet_table("PROCEDURES"))) {
    px_dates <- get_pcornet_table("PROCEDURES") %>%
      filter(
        (PX_TYPE == "CH" & PX %in% TREATMENT_CODES$immunotherapy_hcpcs) |
          (PX_TYPE == "10" & str_detect(PX, cart_icd10pcs_rx))
      ) %>%
      filter(!is.na(PX_DATE)) %>%
      select(ID, treatment_date = PX_DATE, triggering_code = PX, ENCOUNTERID) %>%
      collect()
  }

  # 2. ENCOUNTER: DRG 018 — bare DRG code
  drg_dates <- NULL
  if (!is.null(get_pcornet_table("ENCOUNTER"))) {
    drg_dates <- get_pcornet_table("ENCOUNTER") %>%
      filter(DRG %in% TREATMENT_CODES$immunotherapy_drg) %>%
      filter(!is.na(ADMIT_DATE)) %>%
      select(ID, treatment_date = ADMIT_DATE, triggering_code = DRG, ENCOUNTERID) %>%
      collect()
  }

  # 3. PRESCRIBING: RXNORM_CUI — bare RxNorm CUI
  rx_dates <- NULL
  if (!is.null(get_pcornet_table("PRESCRIBING")) &&
    "RXNORM_CUI" %in% colnames(get_pcornet_table("PRESCRIBING"))) {
    rx_dates <- get_pcornet_table("PRESCRIBING") %>%
      filter(RXNORM_CUI %in% TREATMENT_CODES$immunotherapy_rxnorm) %>%
      mutate(treatment_date = coalesce(RX_ORDER_DATE, RX_START_DATE)) %>%
      filter(!is.na(treatment_date)) %>%
      select(ID, treatment_date, triggering_code = RXNORM_CUI, ENCOUNTERID) %>%
      collect()
  }

  # 4. DISPENSING: NDC->RxNorm crosswalk (mirrors extract_chemo_dates_with_codes section 5)
  #    Phase 200 fix 2026-11-12: DISPENSING has no RXNORM_CUI column in this extract;
  #    previous guard `"RXNORM_CUI" %in% colnames(...)` always evaluated FALSE and
  #    silently returned NULL.  Use get_chemo_hits() NDC crosswalk path instead.
  # D-200-R2: exclude multivitamin RxNorm CUIs from MED_ADMIN/DISPENSING branches
  # (expected ~19 codes pre-task-2c; re-confirm after rituximab CUI move)
  immuno_ma_codes <- setdiff(
    TREATMENT_CODES$immunotherapy_rxnorm,
    names(QUESTIONABLE_IMMUNO_CODES)[QUESTIONABLE_IMMUNO_CODES == "questionable-vitamin"]
  )
  immuno_ndc_crosswalk <- load_ndc_crosswalk()
  disp_dates <- get_chemo_hits("DISPENSING", immuno_ma_codes,
                               immuno_ndc_crosswalk)
  if (!is.null(disp_dates)) {
    disp_dates <- disp_dates %>% mutate(ENCOUNTERID = NA_character_)
    message(glue("  Immunotherapy DISPENSING: {nrow(disp_dates)} rows, ",
                 "{n_distinct(disp_dates$ID)} patients"))
  }

  # 5. MED_ADMIN: MEDADMIN_CODE + MEDADMIN_TYPE (mirrors extract_chemo_dates_with_codes section 6)
  #    Phase 200 fix 2026-11-12: MED_ADMIN has no RXNORM_CUI column in this extract;
  #    previous guard always evaluated FALSE.  Use get_chemo_hits() RX/ND path instead.
  # Phase 219.6 stage 2: name first for the immunotherapy drugs (incl. the three own-label drugs); off = as before.
  ma_dates <- if (MEDADMIN_NAME_MATCH_SWITCH) {
    get_chemo_hits("MED_ADMIN", immuno_ma_codes, immuno_ndc_crosswalk,
                   return_raw_name = TRUE, return_source = TRUE,
                   name_first_types = c("Immunotherapy", OWN_DRUG_LABELS))
  } else {
    get_chemo_hits("MED_ADMIN", immuno_ma_codes, immuno_ndc_crosswalk)
  }
  if (!is.null(ma_dates)) {
    if (MEDADMIN_NAME_MATCH_SWITCH) {
      ma_dates <- drop_name_rows_on_file(ma_dates, list(px_dates, rx_dates, drg_dates, disp_dates))
      message(glue("[R/26 219.6] Immunotherapy name-first rows dropped (already on file from another source): ",
                   "{supp_cell(as.numeric(attr(ma_dates, 'name_first_dropped_other_sources') %||% 0L))}"))
    }
    ma_dates <- ma_dates %>% mutate(ENCOUNTERID = NA_character_)
    message(glue("  Immunotherapy MED_ADMIN: {nrow(ma_dates)} rows, ",
                 "{n_distinct(ma_dates$ID)} patients"))
  }

  # 6. DIAGNOSIS: Z51.12 (ICD-10), V58.12 (ICD-9) — bare DX code
  dx_dates <- NULL
  if (isTRUE(DX_AS_TREATMENT_SWITCH) && !is.null(get_pcornet_table("DIAGNOSIS"))) {
    dx_dates <- get_pcornet_table("DIAGNOSIS") %>%
      filter(
        (DX_TYPE == "10" & DX %in% TREATMENT_CODES$immunotherapy_dx_icd10) |
          (DX_TYPE == "09" & DX %in% TREATMENT_CODES$immunotherapy_dx_icd9)
      ) %>%
      filter(!is.na(DX_DATE)) %>%
      select(ID, treatment_date = DX_DATE, triggering_code = DX, ENCOUNTERID) %>%
      collect()
  }

  # Before/after count checkpoint by triggering_code (Phase 200 fix 2026-11-12)
  all_pre_dedup <- dplyr::bind_rows(
    if (!is.null(px_dates))   dplyr::mutate(px_dates,  src = "PX")   else NULL,
    if (!is.null(drg_dates))  dplyr::mutate(drg_dates, src = "DRG")  else NULL,
    if (!is.null(rx_dates))   dplyr::mutate(rx_dates,  src = "RX")   else NULL,
    if (!is.null(disp_dates)) dplyr::mutate(disp_dates,src = "DISP") else NULL,
    if (!is.null(ma_dates))   dplyr::mutate(ma_dates,  src = "MA")   else NULL,
    if (!is.null(dx_dates))   dplyr::mutate(dx_dates,  src = "DX")   else NULL
  )
  if (nrow(all_pre_dedup) > 0) {
    drug_cts <- all_pre_dedup %>%
      dplyr::count(triggering_code, src, name = "n_rows") %>%
      dplyr::arrange(dplyr::desc(n_rows))
    message("  Immunotherapy rows by code+source (pre-dedup):")
    for (i in seq_len(nrow(drug_cts))) {
      message(glue("    {drug_cts$triggering_code[i]} [{drug_cts$src[i]}]: {drug_cts$n_rows[i]} rows"))
    }
    message(glue("  Total pre-dedup rows: {nrow(all_pre_dedup)}"))
  }

  stack_and_dedup_with_codes(
    sources = list(PX = px_dates, DRG = drg_dates, RX = rx_dates,
                   DISP = disp_dates, MA = ma_dates, DX = dx_dates),
    type_name = "Immunotherapy"
  )
}

#' Dispatch to the appropriate type-specific extraction function with triggering codes
#' @param type Character. One of "Chemotherapy", "Radiation", "Proton Therapy", "SCT", "Immunotherapy"
#' @return Tibble with columns: ID, treatment_date, triggering_code
extract_dates_with_codes <- function(type) {
  message(glue("\n--- Extracting {type} dates (with triggering codes) ---"))

  if (type == "Chemotherapy") {
    return(extract_chemo_dates_with_codes())
  } else if (type == "Radiation") {
    return(extract_radiation_dates_with_codes())
  } else if (type == "Proton Therapy") {
    return(extract_proton_dates_with_codes())
  } else if (type == "SCT") {
    return(extract_sct_dates_with_codes())
  } else if (type == "Immunotherapy") {
    return(extract_immunotherapy_dates_with_codes())
  } else {
    stop(glue("Unknown treatment type: {type}"))
  }
}


# --- SECTION 3: EPISODE CALCULATION FUNCTION ---

# assign_episode_ids() is defined in R/43a_treatment_durations.R (sourced above)

#' Calculate detailed episode-level data with triggering codes and encounter IDs
#'
#' Phase 60: Updated to accept 4-column input (ID, treatment_date, triggering_code, ENCOUNTERID)
#' and aggregate encounter IDs per episode.
#'
#' Adapted from Phase 44 original calculate_episodes_detailed() — now accepts
#' dates_df with 4 columns and aggregates triggering codes AND encounter IDs per episode
#' via paste(sort(unique(na.omit(...))), collapse=",").
#'
#' Per D-46-07: ALL matching codes within the episode date window are included.
#' Per D-46-08: bare codes only (no type prefix).
#' Per Phase 60 D-03, D-04: encounter_ids aggregated per episode, NULL/missing omitted.
#'
#' @param dates_df Tibble with columns ID, treatment_date, triggering_code, ENCOUNTERID, source_hint
#' @param gap_threshold Integer. Max days from episode start to define cycle boundary
#' @return Tibble with one row per patient per episode: patient_id, episode_number,
#'   episode_start, episode_stop, episode_length_days, distinct_dates_in_episode,
#'   historical_flag, triggering_codes, source_hints, encounter_ids
calculate_episodes_detailed <- function(dates_df, gap_threshold = GAP_THRESHOLD) {
  # Empty input guard — must include triggering_codes, source_hints, and encounter_ids
  if (nrow(dates_df) == 0) {
    return(tibble(
      patient_id = character(0),
      episode_number = integer(0),
      episode_start = as.Date(character(0)),
      episode_stop = as.Date(character(0)),
      episode_length_days = numeric(0),
      distinct_dates_in_episode = integer(0),
      historical_flag = logical(0),
      triggering_codes = character(0),
      source_hints = character(0),
      encounter_ids = character(0)
    ))
  }

  # Core pipeline: window-based episode splitting (date - episode_start >= threshold)
  dates_df %>%
    group_by(ID) %>%
    arrange(treatment_date, .by_group = TRUE) %>%
    mutate(
      episode_id = assign_episode_ids(treatment_date, gap_threshold)
    ) %>%
    # Per-episode summary (THIS is the output level for Phase 44)
    group_by(ID, episode_id) %>%
    summarise(
      episode_start = min(treatment_date),
      episode_stop = max(treatment_date),
      episode_length_days = as.numeric(max(treatment_date) - min(treatment_date)),
      distinct_dates_in_episode = n_distinct(treatment_date),
      # D-46-07: ALL matching codes in episode window; na.omit for TR/DRG/date-only sources
      triggering_codes = paste(sort(unique(na.omit(triggering_code))), collapse = ","),
      # Phase 124: source_hints parallel to triggering_codes — one hint per distinct code,
      # in the SAME ascending-alphabetical sort order as triggering_codes.
      # For each distinct non-NA triggering_code, look up its source_hint (already priority-
      # collapsed at the raw row level by stack_and_dedup_with_codes), sort codes ascending,
      # then paste the matching hints in the same order.
      source_hints = {
        code_hint_tbl <- dplyr::distinct(
          dplyr::tibble(
            triggering_code = na.omit(triggering_code),
            source_hint     = source_hint[!is.na(triggering_code)]
          )
        ) %>%
          dplyr::arrange(triggering_code)
        paste(code_hint_tbl$source_hint, collapse = ",")
      },
      # Phase 60 D-03, D-04: aggregate encounter IDs per episode
      encounter_ids = paste(sort(unique(na.omit(ENCOUNTERID))), collapse = ","),
      .groups = "drop"
    ) %>%
    # Add episode_number per patient (per D-08, D-09)
    group_by(ID) %>%
    mutate(episode_number = row_number()) %>%
    ungroup() %>%
    # Add historical_flag per D-02/D-03
    # (using episode_stop < HISTORICAL_CUTOFF because if the LAST date is pre-2012,
    #  ALL dates are pre-2012)
    mutate(historical_flag = episode_stop < HISTORICAL_CUTOFF) %>%
    # Final select — triggering_codes, source_hints, encounter_ids as last columns
    select(
      patient_id = ID,
      episode_number,
      episode_start,
      episode_stop,
      episode_length_days,
      distinct_dates_in_episode,
      historical_flag,
      triggering_codes,
      source_hints,
      encounter_ids
    )
}


#' Annotate raw date+code+ENCOUNTERID rows with episode context
#'
#' Phase 60: Updated to handle 4-column input (ID, treatment_date, triggering_code, ENCOUNTERID).
#'
#' Takes the raw 4-column data (before episode collapsing) and the episode-level
#' output, assigns episode IDs to each raw row, then joins episode context.
#' Returns one row per unique (patient, date, code, ENCOUNTERID) — the detail-level output.
#'
#' @param dates_df Tibble with columns: ID, treatment_date, triggering_code, ENCOUNTERID
#' @param episodes_df Tibble from calculate_episodes_detailed() with episode-level data
#' @param gap_threshold Integer. Max days from episode start (must match episodes_df)
#' @return Tibble with columns: patient_id, treatment_date, triggering_code, ENCOUNTERID,
#'   episode_number, episode_start, episode_stop, historical_flag
annotate_detail_with_episodes <- function(dates_df, episodes_df, gap_threshold = GAP_THRESHOLD) {
  if (nrow(dates_df) == 0 || nrow(episodes_df) == 0) {
    return(tibble(
      patient_id = character(0),
      treatment_date = as.Date(character(0)),
      triggering_code = character(0),
      ENCOUNTERID = character(0),
      episode_number = integer(0),
      episode_start = as.Date(character(0)),
      episode_stop = as.Date(character(0)),
      historical_flag = logical(0)
    ))
  }

  # Assign episode IDs to each raw row (same logic as calculate_episodes_detailed)
  dated_with_episodes <- dates_df %>%
    group_by(ID) %>%
    arrange(treatment_date, .by_group = TRUE) %>%
    mutate(episode_id = assign_episode_ids(treatment_date, gap_threshold)) %>%
    ungroup()

  # Build episode lookup from episodes_df (which has episode_number per patient)
  # episodes_df has one row per (patient_id, episode_number) with episode_start/stop
  # We need to map (ID, episode_id) -> episode context
  # episode_id is sequential per patient, matching episode_number
  episode_lookup <- episodes_df %>%
    select(patient_id, episode_number, episode_start, episode_stop, historical_flag)

  # Join: episode_id in dated_with_episodes corresponds to episode_number in episodes_df
  dated_with_episodes %>%
    left_join(
      episode_lookup,
      by = c("ID" = "patient_id", "episode_id" = "episode_number")
    ) %>%
    select(
      patient_id = ID,
      treatment_date,
      triggering_code,
      ENCOUNTERID,
      episode_number = episode_id,
      episode_start,
      episode_stop,
      historical_flag
    ) %>%
    arrange(patient_id, treatment_date)
}


# --- SECTION 4: CONSOLE SUMMARY FUNCTION ---

#' Log episode statistics for a treatment type
#' @param episodes_df Tibble from calculate_episodes_detailed()
#' @param type_name Character. Treatment type name for logging
log_episode_stats <- function(episodes_df, type_name) {
  if (nrow(episodes_df) == 0) {
    message(glue("\n  {type_name} Summary: 0 episodes (no data)"))
    return(invisible(NULL))
  }

  n_patients <- n_distinct(episodes_df$patient_id)
  n_episodes <- nrow(episodes_df)
  n_historical <- sum(episodes_df$historical_flag)
  pct_historical <- round(100 * mean(episodes_df$historical_flag), 1)
  median_length <- median(episodes_df$episode_length_days)
  median_dates <- median(episodes_df$distinct_dates_in_episode)

  # Count episodes with at least one triggering code
  n_with_codes <- sum(nchar(episodes_df$triggering_codes) > 0)
  pct_with_codes <- round(100 * n_with_codes / n_episodes, 1)

  # Phase 60: Count episodes with at least one encounter ID
  n_with_encounters <- sum(nchar(episodes_df$encounter_ids) > 0, na.rm = TRUE)
  pct_with_encounters <- round(100 * n_with_encounters / n_episodes, 1)

  message(glue("\n  {type_name} Summary:"))
  message(glue("    Patients: {n_patients}"))
  message(glue("    Episodes: {n_episodes} ({n_historical} historical, {pct_historical}%)"))
  message(glue("    Episode length (days): median={median_length}"))
  message(glue("    Dates per episode: median={median_dates}"))
  message(glue("    Episodes with triggering codes: {n_with_codes} ({pct_with_codes}%)"))
  message(glue("    Episodes with encounter IDs: {n_with_encounters} ({pct_with_encounters}%)"))

  invisible(NULL)
}


# --- SECTION 5: MAIN EXECUTION LOOP ---

message("=== Phase 44: Treatment Episode Start/Stop Dates ===\n")

# Phase 76: Episode count baseline for >20% drop detection after TR source removal
# Update these values after first successful post-TR-removal pipeline run.
# Set to NULL to skip assertion (e.g., during initial calibration run).
EPISODE_COUNT_BASELINE <- NULL

episodes_list <- list()
detail_list <- list()

for (type_extract in TREATMENT_TYPES) {
  # Use new extract_dates_with_codes() instead of extract_all_dates()
  # Returns 3 columns: ID, treatment_date, triggering_code
  dates_df_extract <- extract_dates_with_codes(type_extract)

  # Phase 219.6 follow-up (am_Q Task 3.5): Phase 204 name-tier rows of the three own-label drugs, captured by the
  # Chemotherapy extractor, move to the Immunotherapy frame so they take the drug's own label (Chemotherapy runs first).
  # Both switches off = unchanged. The 180-day loop below reads the detail, where these rows are already Immunotherapy.
  if (type_extract == "Chemotherapy") {
    mv_own <- split_own_label_name_rows(dates_df_extract)
    dates_df_extract <- mv_own$keep
    own_name_rows_moved <- mv_own$moved
    message(glue("[R/26 219.6] Chemotherapy name-tier rows of the three own-label drugs moved to their own label: ",
                 "{supp_cell(nrow(own_name_rows_moved))} rows, {supp_cell(dplyr::n_distinct(own_name_rows_moved$ID))} patients"))
  } else if (type_extract == "Immunotherapy" && exists("own_name_rows_moved") && nrow(own_name_rows_moved) > 0L) {
    dates_df_extract <- dplyr::bind_rows(dates_df_extract, own_name_rows_moved) %>% dplyr::distinct()
  }

  # Phase 219.5 (am_N): the Immunotherapy extractor's rows are split into one stream per own
  # label (Brentuximab Vedotin, Nivolumab, Pembrolizumab) BEFORE episodes are formed, so a
  # patient's nivolumab and brentuximab dates never share an episode and each drug's rows keep
  # their own label. Row count is unchanged (a row goes to exactly one stream). With the switch
  # off, or for any other type, this is a single stream named type_extract (old behaviour).
  dates_streams <- split_dates_by_own_label(dates_df_extract, type_extract)

  for (type in names(dates_streams)) {
    dates_df <- dates_streams[[type]]

    # Calculate per-episode detail (now includes triggering_codes aggregation)
    episodes_df <- calculate_episodes_detailed(dates_df)

    # Phase 76: Guard against unexpected episode count drop after TR removal
    # Percentage-based threshold (>20%) prevents silent data loss from source changes.
    # Baseline will be populated after first post-TR-removal run.
    # If assertion fires, investigate whether upstream cohort changes or source
    # modifications caused the drop — do NOT simply increase the threshold.
    if (exists("EPISODE_COUNT_BASELINE") && !is.null(EPISODE_COUNT_BASELINE[[type]])) {
      expected <- EPISODE_COUNT_BASELINE[[type]]
      actual <- nrow(episodes_df)
      pct_delta <- abs(actual - expected) / expected * 100
      checkmate::assert_true(
        pct_delta <= 20,
        .var.name = glue(
          "[R/26] {type} episode count delta {round(pct_delta, 1)}% exceeds 20% threshold ",
          "(expected ~{expected}, got {actual})"
        )
      )
    }

    # Add treatment type column
    episodes_df <- episodes_df %>%
      mutate(treatment_type = type)

    # Log summary stats
    log_episode_stats(episodes_df, type)

    episodes_list[[type]] <- episodes_df

    # Build detail-level data: one row per (patient, date, code) with episode context
    detail_df <- annotate_detail_with_episodes(dates_df, episodes_df) %>%
      mutate(treatment_type = type)
    detail_list[[type]] <- detail_df
  }
}

# Combine all types into single dataset — triggering_codes, source_hints, and encounter_ids flow through bind_rows automatically
all_episodes <- bind_rows(episodes_list) %>%
  select(
    patient_id, treatment_type, episode_number, episode_start, episode_stop,
    episode_length_days, distinct_dates_in_episode, historical_flag, triggering_codes, source_hints, encounter_ids
  )

# Combine detail-level data
all_detail <- bind_rows(detail_list) %>%
  select(
    patient_id, treatment_type, treatment_date, triggering_code, ENCOUNTERID,
    episode_number, episode_start, episode_stop, historical_flag
  )


# --- SECTION 5B: JOIN DRUG NAMES TO EPISODE DETAIL ---
# 3-tier cascade (D-06 order):
#   Tier 1: MEDICATION_LOOKUP (reference Excel, canonical source — highest priority)
#   Tier 2: raw_med_name_canonical (canonicalized RAW_MEDADMIN_MED_NAME — D-07: never verbatim)
#   Tier 3: RxNorm API cache (drug_name_lookup.rds — existing fallback)

message("\n--- Joining drug names to episode detail ---")

# Tier 1: MEDICATION_LOOKUP from reference Excel (canonical source)
if (length(MEDICATION_LOOKUP) > 0) {
  medication_ref <- tibble(
    triggering_code = names(MEDICATION_LOOKUP),
    ref_drug_name = unname(MEDICATION_LOOKUP)
  )

  all_detail <- all_detail %>%
    left_join(medication_ref, by = "triggering_code")

  n_ref_matched <- sum(!is.na(all_detail$ref_drug_name))
  message(glue("  MEDICATION_LOOKUP (reference Excel): {n_ref_matched} detail rows matched"))
} else {
  all_detail <- all_detail %>% mutate(ref_drug_name = NA_character_)
  message("  MEDICATION_LOOKUP empty — skipping reference Excel lookup")
}

# Tier 2 (Phase 124): raw MED_ADMIN free-text names, canonicalized via canonicalize_drug_name()
# raw_name_lookup is populated by extract_chemo_dates_with_codes() via <<- when Chemotherapy
# is processed. Guard for NULL/zero-row in case the loop order changes or chemo is skipped.
if (exists("raw_name_lookup") && nrow(raw_name_lookup) > 0) {
  all_detail <- all_detail %>%
    left_join(raw_name_lookup, by = "triggering_code")
  message(glue("  raw_name_lookup (MED_ADMIN free-text): {nrow(raw_name_lookup)} codes available"))
} else {
  all_detail <- all_detail %>% mutate(raw_med_name = NA_character_)
  message("  raw_name_lookup empty or absent — skipping MED_ADMIN free-text fallback")
}
# Canonicalize: collapse spelling variants and brand->generic aliases (D-07).
# CRITICAL: raw_med_name_canonical is ALWAYS the canonicalized form — never the raw string.
all_detail <- all_detail %>%
  mutate(raw_med_name_canonical = canonicalize_drug_name(toupper(trimws(raw_med_name))))

# Tier 3: RxNorm API lookup (fallback for codes not in reference or raw free-text)
DRUG_LOOKUP_RDS <- file.path(CONFIG$cache$outputs_dir, "drug_name_lookup.rds")

if (file.exists(DRUG_LOOKUP_RDS)) {
  drug_lookup <- readRDS(DRUG_LOOKUP_RDS)
  message(glue("  Loaded {nrow(drug_lookup)} RxNorm drug name lookups"))

  all_detail <- all_detail %>%
    left_join(
      drug_lookup %>% select(code, drug_name) %>% rename(rxnorm_drug_name = drug_name),
      by = c("triggering_code" = "code")
    )
} else {
  warning("drug_name_lookup.rds not found. Run R/60_drug_name_resolution.R first. RxNorm fallback will be NA.")
  all_detail <- all_detail %>% mutate(rxnorm_drug_name = NA_character_)
}

# Resolve: 3-tier cascade — MEDICATION_LOOKUP > canonicalized raw name > RxNorm cache (D-06)
# raw_med_name_canonical is NEVER written verbatim — always passes through canonicalize_drug_name() (D-07)
# Tier 3 (rxnorm_drug_name) is also canonicalized here: the RxNorm cache may predate Phase 164
# DRUG_NAME_ALIASES, so brand/variant names (Adriamycin, Doxil, liposomal) must be collapsed
# to the bare generic before coalescing — same invariant as Tiers 1 and 2.
all_detail <- all_detail %>%
  mutate(
    rxnorm_drug_name_canonical = canonicalize_drug_name(rxnorm_drug_name),
    # Phase 219.6: a name-identified code "NAME:<drug>" names its drug directly (the raw-name lookup keeps one raw
    # string per code and cannot hold a strength or dose form). Skipped with the switch off.
    name_code_drug = if (MEDADMIN_NAME_MATCH_SWITCH) ifelse(startsWith(triggering_code, "NAME:"), substring(triggering_code, 6L), NA_character_) else NA_character_,
    drug_name = dplyr::coalesce(ref_drug_name, name_code_drug, raw_med_name_canonical, rxnorm_drug_name_canonical)
  ) %>%
  select(-ref_drug_name, -name_code_drug, -raw_med_name, -raw_med_name_canonical, -rxnorm_drug_name, -rxnorm_drug_name_canonical)

n_with_names <- sum(!is.na(all_detail$drug_name))
n_chemo_rows <- sum(all_detail$treatment_type == "Chemotherapy")
n_blank <- sum(is.na(all_detail$drug_name) | all_detail$drug_name == "", na.rm = TRUE)
message(glue("  Drug names resolved: {n_with_names} detail rows have drug names ({n_chemo_rows} chemotherapy rows total)"))
message(glue("  Still blank: {n_blank} detail rows (no match in reference or RxNorm)"))

# Aggregate drug_names per episode from detail level
# Per D-12: comma-separated unique drug names per episode
drug_names_per_episode <- all_detail %>%
  filter(!is.na(drug_name)) %>%
  group_by(patient_id, treatment_type, episode_number) %>%
  summarise(
    drug_names = paste(sort(unique(canonicalize_drug_name(drug_name))), collapse = ","),
    .groups = "drop"
  )

# Join to episodes
all_episodes <- all_episodes %>%
  left_join(drug_names_per_episode, by = c("patient_id", "treatment_type", "episode_number")) %>%
  mutate(drug_names = ifelse(is.na(drug_names), "", drug_names))

n_with_drugs <- sum(nchar(all_episodes$drug_names) > 0)
message(glue("  Episodes with drug names: {n_with_drugs} / {nrow(all_episodes)}"))

# Update all_episodes select to include drug_names (and source_hints from Phase 124)
all_episodes <- all_episodes %>%
  select(
    patient_id, treatment_type, episode_number, episode_start, episode_stop,
    episode_length_days, distinct_dates_in_episode, historical_flag, triggering_codes,
    source_hints, encounter_ids, drug_names
  )

# Update all_detail select to include drug_name
all_detail <- all_detail %>%
  select(
    patient_id, treatment_type, treatment_date, triggering_code, ENCOUNTERID, drug_name,
    episode_number, episode_start, episode_stop, historical_flag
  )

# SAFE-02: Validate episode date ranges
warn_date_range(all_detail, "episode_start",
                as.Date("1990-01-01"), as.Date("2030-12-31"),
                script_name = "R/26")
warn_date_range(all_detail, "episode_stop",
                as.Date("1990-01-01"), as.Date("2030-12-31"),
                script_name = "R/26")

# Phase 219.5 (am_N): own labels were assigned per stream in the loop above, at row level, so
# detail and episodes already carry them and no episode-level relabelling is done (an
# episode-level relabel cannot handle an episode that holds more than one of the three drugs).
# all_detail_for_loop maps the own labels back to "Immunotherapy" so the 180-day loop below,
# which filters by the five extraction types and re-splits by label itself, sees every row.
all_detail_for_loop <- all_detail %>%
  dplyr::mutate(treatment_type = revert_own_labels(treatment_type))
if (DRUG_OWN_LABELS_SWITCH) {
  n_relabeled_det <- sum(all_detail$treatment_type %in% OWN_DRUG_LABELS)
  message(glue("[R/26 219.5] Own-label streams (90-day): {n_relabeled_det} detail rows"))
  stopifnot("own-label split changed the detail row count" =
              nrow(all_detail) == nrow(all_detail_for_loop))
}

# Save RDS artifacts (now with drug name columns)
saveRDS(all_episodes, OUTPUT_RDS)
message(glue("[R/26] treatment_episodes_stage1.rds written — {nrow(all_episodes)} rows"))

# --- Phase 204: post-name-capture snapshot (MCAP-04) ---
post_p204_rds <- file.path(CONFIG$output_dir, "internal",
                            "treatment_episodes_post_p204.rds")
dir.create(dirname(post_p204_rds), showWarnings = FALSE, recursive = TRUE)
saveRDS(all_episodes, post_p204_rds)
message(glue("[R/26] Phase 204: post-capture snapshot saved -> {post_p204_rds} ({nrow(all_episodes)} rows)"))

# --- Phase 204: QC table of newly matched RAW_MEDADMIN_MED_NAME strings (MCAP-05) ---
# ma_dates is local to the chemo extract function; use p204_ma_dates (set via <<-).
if (!exists("p204_ma_dates", inherits = TRUE)) p204_ma_dates <- NULL
if (!is.null(p204_ma_dates) && "source" %in% colnames(p204_ma_dates) &&
    "raw_med_name" %in% colnames(p204_ma_dates)) {
  p204_qc <- build_p204_name_qc(p204_ma_dates)

  p204_qc_rds <- file.path(CONFIG$output_dir, "internal", "p204_name_qc.rds")
  saveRDS(p204_qc, p204_qc_rds)
  message(glue("[R/26] Phase 204 QC table: {nrow(p204_qc)} distinct name strings saved -> {p204_qc_rds}"))
  message("[R/26] Phase 204 QC — top matched name strings (for manual false-positive review):")
  print(dplyr::select(p204_qc, canonical, raw_med_name, n_records_disp, n_patients_disp))
} else {
  message("[R/26] Phase 204 QC: no MED_ADMIN_NAME rows in ma_dates — QC table not written")
}

saveRDS(all_detail, OUTPUT_DETAIL_RDS)
message(glue("Detail RDS saved: {OUTPUT_DETAIL_RDS} ({nrow(all_detail)} rows)"))


# --- SECTION 5C: 180-DAY EPISODE CALCULATION (Phase 142) ---
# Re-run episode assignment on the same drug-name-resolved all_detail data
# using gap_threshold = 180. The expensive 3-tier drug-name lookup above runs
# only once; this block reuses the resolved drug_name column.
# D-01: Window logic identical to 90-day (date - episode_start >= threshold).
# D-04: RDS names use *_180.rds suffix.

message("\n--- Computing 180-day episodes (Phase 142) ---")

OUTPUT_RDS_180        <- file.path(CONFIG$cache$outputs_dir, "treatment_episodes_180.rds")
OUTPUT_DETAIL_RDS_180 <- file.path(CONFIG$cache$outputs_dir, "treatment_episode_detail_180.rds")

episodes_list_180 <- list()
detail_list_180   <- list()

for (type_extract in TREATMENT_TYPES) {
  # Subset all_detail to this treatment type, carrying drug_name.
  # source_hint is synthesized from treatment_type here because
  # annotate_detail_with_episodes() drops extra columns, so source_hint
  # does not survive into all_detail even though it existed in the per-type
  # dates_df frames used by the 90-day loop. Any non-NA string satisfies
  # calculate_episodes_detailed()'s summarise() reference to source_hint.
  dates_df_180_all <- all_detail_for_loop %>%   # own labels mapped back to "Immunotherapy"
    filter(treatment_type == type_extract) %>%
    select(ID = patient_id, treatment_date, triggering_code, ENCOUNTERID, drug_name)

  # Phase 219.5 (am_N): same per-drug stream split as the 90-day loop (code tier, so both loops
  # assign a row to the same stream). Identity for other types and with the switch off.
  dates_streams_180 <- split_dates_by_own_label(dates_df_180_all, type_extract)

  for (type in names(dates_streams_180)) {
    dates_df_180 <- dates_streams_180[[type]] %>%
      mutate(source_hint = type)

    episodes_df_180 <- calculate_episodes_detailed(dates_df_180, gap_threshold = 180L) %>%
      mutate(treatment_type = type)

    episodes_list_180[[type]] <- episodes_df_180

    # annotate_detail_with_episodes() uses dates_df for its join keys; drug_name is
    # NOT returned by that function automatically, so we join it back from dates_df_180
    # using the unique (ID, treatment_date, triggering_code, ENCOUNTERID) key —
    # which is fan-out-safe because dates_df_180 already has one drug_name per row.
    annotated_180  <- annotate_detail_with_episodes(dates_df_180, episodes_df_180, gap_threshold = 180L)
    n_before_join  <- nrow(annotated_180)

    detail_df_180 <- annotated_180 %>%
      mutate(treatment_type = type) %>%
      left_join(
        dates_df_180 %>% select(ID, treatment_date, triggering_code, ENCOUNTERID, drug_name),
        by = c("patient_id" = "ID", "treatment_date", "triggering_code", "ENCOUNTERID")
      )

    stopifnot("drug_name join fanned out" = nrow(detail_df_180) == n_before_join)

    detail_list_180[[type]] <- detail_df_180
  }
}

all_episodes_180 <- bind_rows(episodes_list_180) %>%
  select(
    patient_id, treatment_type, episode_number, episode_start, episode_stop,
    episode_length_days, distinct_dates_in_episode, historical_flag,
    triggering_codes, source_hints, encounter_ids
  )

# Aggregate drug_names per 180-day episode from the detail rows (drug_name
# was carried in dates_df_180 and joined onto detail_df_180, so no fan-out).
drug_names_per_episode_180 <- bind_rows(detail_list_180) %>%
  filter(!is.na(drug_name)) %>%
  group_by(patient_id, treatment_type, episode_number) %>%
  summarise(
    drug_names = paste(sort(unique(canonicalize_drug_name(drug_name))), collapse = ","),
    .groups = "drop"
  )

all_episodes_180 <- all_episodes_180 %>%
  left_join(drug_names_per_episode_180, by = c("patient_id", "treatment_type", "episode_number")) %>%
  mutate(drug_names = ifelse(is.na(drug_names), "", drug_names)) %>%
  select(
    patient_id, treatment_type, episode_number, episode_start, episode_stop,
    episode_length_days, distinct_dates_in_episode, historical_flag,
    triggering_codes, source_hints, encounter_ids, drug_names
  )

all_detail_180 <- bind_rows(detail_list_180) %>%
  select(
    patient_id, treatment_type, treatment_date, triggering_code, ENCOUNTERID, drug_name,
    episode_number, episode_start, episode_stop, historical_flag
  )

# Phase 219.5 (am_N): the 180-day streams were split per own label in the loop above; no
# episode-level relabelling here (see the 90-day block).
if (DRUG_OWN_LABELS_SWITCH) {
  n_relabeled_180 <- sum(all_detail_180$treatment_type %in% OWN_DRUG_LABELS)
  message(glue("[R/26 219.5] Own-label streams (180-day): {n_relabeled_180} detail rows"))
  n_imm_total_180 <- sum(all_detail_180$treatment_type %in% c("Immunotherapy", OWN_DRUG_LABELS))
  message(glue("[R/26 219.5] 180-day Immunotherapy family detail rows (Immunotherapy + 3 labels): {n_imm_total_180}"))
}

saveRDS(all_episodes_180, OUTPUT_RDS_180)
message(glue("180-day RDS saved: {OUTPUT_RDS_180} ({nrow(all_episodes_180)} rows)"))

saveRDS(all_detail_180, OUTPUT_DETAIL_RDS_180)
message(glue("180-day detail RDS saved: {OUTPUT_DETAIL_RDS_180} ({nrow(all_detail_180)} rows)"))


# --- SECTION 6: PER-TYPE CSV OUTPUT ---

message("\n--- Writing per-type CSV files ---")

# Phase 219.5 (am_N): per-type outputs cover the five extraction types plus each own-label stream
# that has rows, so no relabelled row falls out of a CSV or workbook sheet. immunotherapy_*.csv now
# holds the other immunotherapy drugs only; brentuximab_vedotin_*.csv, nivolumab_*.csv and
# pembrolizumab_*.csv hold the three drugs (episode numbers are unique within each file).
R26_OUTPUT_TYPES <- c(TREATMENT_TYPES, intersect(OWN_LABELS_ACTIVE, names(episodes_list)))

for (type in R26_OUTPUT_TYPES) {
  # Get updated data from all_episodes (which now has drug_names)
  type_data <- all_episodes %>% filter(treatment_type == type)
  csv_name <- paste0(tolower(gsub(" ", "_", type)), "_episodes.csv")
  csv_path <- file.path(CONFIG$output_dir, csv_name)

  # Phase 60: encounter_ids as column 9, drug_names as column 10
  # Phase 124: source_hints added between triggering_codes and encounter_ids
  write_df <- type_data %>%
    select(
      patient_id, episode_number, episode_start, episode_stop,
      episode_length_days, distinct_dates_in_episode, historical_flag,
      triggering_codes, source_hints, encounter_ids, drug_names
    )

  write.csv(write_df, csv_path, row.names = FALSE)
  message(glue("  Wrote {csv_path} ({nrow(write_df)} episodes)"))
}


# --- SECTION 6b: PER-TYPE DETAIL CSV OUTPUT ---

message("\n--- Writing per-type detail CSV files ---")

for (type in R26_OUTPUT_TYPES) {
  # Get updated data from all_detail (which now has drug_name)
  type_detail <- all_detail %>% filter(treatment_type == type)
  csv_name <- paste0(tolower(gsub(" ", "_", type)), "_episode_detail.csv")
  csv_path <- file.path(CONFIG$output_dir, csv_name)

  write_df <- type_detail %>%
    select(
      patient_id, treatment_date, triggering_code, ENCOUNTERID, drug_name,
      episode_number, episode_start, episode_stop, historical_flag
    ) %>%
    arrange(patient_id, treatment_date)

  write.csv(write_df, csv_path, row.names = FALSE)
  message(glue("  Wrote {csv_path} ({nrow(write_df)} rows)"))
}


# --- SECTION 7: STYLED XLSX REPORT ---

message("\n--- Creating styled xlsx report ---")

wb <- wb_workbook()

# ---------- SHEET 1: SUMMARY ----------
wb$add_worksheet("Summary")

# Row 1: Title
wb$add_data(
  sheet = "Summary", x = "Treatment Episodes by Type",
  start_row = 1, start_col = 1
)
wb$add_font(
  sheet = "Summary", dims = "A1",
  name = "Calibri", size = 16, bold = TRUE, color = wb_color("FF1F2937")
)
wb$merge_cells(sheet = "Summary", dims = "A1:H1")

# Row 2: Subtitle
subtitle <- as.character(glue("Generated: {Sys.Date()} | Gap threshold: {GAP_THRESHOLD} days | Historical cutoff: 2012-01-01"))
wb$add_data(sheet = "Summary", x = subtitle, start_row = 2, start_col = 1)
wb$add_font(
  sheet = "Summary", dims = "A2",
  name = "Calibri", size = 10, color = wb_color("FF6B7280")
)
wb$merge_cells(sheet = "Summary", dims = "A2:H2")

# Row 4: Headers with dark fill and white font
headers <- c(
  "Treatment Type", "Patients", "Episodes", "Historical Episodes",
  "% Historical", "Median Length (days)", "Median Dates/Episode", "Max Episodes"
)
for (i in seq_along(headers)) {
  wb$add_data(sheet = "Summary", x = headers[i], start_row = 4, start_col = i)
}
wb$add_fill(sheet = "Summary", dims = "A4:H4", color = wb_color("FF374151"))
wb$add_font(
  sheet = "Summary", dims = "A4:H4",
  name = "Calibri", size = 11, bold = TRUE, color = wb_color("FFFFFFFF")
)

# Data rows (5-8): one per treatment type
for (i in seq_along(R26_OUTPUT_TYPES)) {
  type <- R26_OUTPUT_TYPES[i]
  type_data <- episodes_list[[type]]
  row_num <- 4 + i

  if (nrow(type_data) == 0) {
    wb$add_data(sheet = "Summary", x = type, start_row = row_num, start_col = 1)
    for (col in 2:8) wb$add_data(sheet = "Summary", x = 0L, start_row = row_num, start_col = col)
  } else {
    wb$add_data(sheet = "Summary", x = type, start_row = row_num, start_col = 1)
    wb$add_data(
      sheet = "Summary", x = as.integer(n_distinct(type_data$patient_id)),
      start_row = row_num, start_col = 2
    )
    wb$add_data(
      sheet = "Summary", x = as.integer(nrow(type_data)),
      start_row = row_num, start_col = 3
    )
    wb$add_data(
      sheet = "Summary", x = as.integer(sum(type_data$historical_flag)),
      start_row = row_num, start_col = 4
    )
    wb$add_data(
      sheet = "Summary", x = round(100 * mean(type_data$historical_flag), 1),
      start_row = row_num, start_col = 5
    )
    wb$add_data(
      sheet = "Summary", x = median(type_data$episode_length_days),
      start_row = row_num, start_col = 6
    )
    wb$add_data(
      sheet = "Summary", x = median(type_data$distinct_dates_in_episode),
      start_row = row_num, start_col = 7
    )
    wb$add_data(
      sheet = "Summary", x = as.integer(max(type_data$episode_number)),
      start_row = row_num, start_col = 8
    )
  }

  # Apply type-specific fill color to the type name cell
  type_dims <- glue("A{row_num}")
  wb$add_fill(
    sheet = "Summary", dims = type_dims,
    color = wb_color(TREATMENT_TYPE_COLORS[[type]]$fill)
  )
  wb$add_font(
    sheet = "Summary", dims = type_dims,
    name = "Calibri", size = 11, bold = TRUE,
    color = wb_color(TREATMENT_TYPE_COLORS[[type]]$font)
  )
}

# Number formatting
wb$add_numfmt(sheet = "Summary", dims = "B5:D8", numfmt = "#,##0")
wb$add_numfmt(sheet = "Summary", dims = "E5:E8", numfmt = "#,##0.0")
wb$add_numfmt(sheet = "Summary", dims = "F5:H8", numfmt = "#,##0")

# Column widths
wb$set_col_widths(sheet = "Summary", cols = 1:8, widths = c(20, 12, 12, 18, 14, 22, 20, 16))


# ---------- SHEETS 2-5: PER-TYPE DETAIL SHEETS ----------
for (type in R26_OUTPUT_TYPES) {
  # Get updated data from all_episodes (which now has drug_names)
  type_data <- all_episodes %>% filter(treatment_type == type)
  sheet_name <- as.character(glue("{type} Episodes"))
  wb$add_worksheet(sheet_name)

  n_episodes <- nrow(type_data)
  n_patients <- if (n_episodes > 0) n_distinct(type_data$patient_id) else 0

  # Row 1: Title — updated to span 10 columns (A1:J1) for Phase 60
  title_text <- as.character(glue("{type} Treatment Episodes ({n_episodes} episodes, {n_patients} patients)"))
  wb$add_data(sheet = sheet_name, x = title_text, start_row = 1, start_col = 1)
  wb$add_font(
    sheet = sheet_name, dims = "A1",
    name = "Calibri", size = 16, bold = TRUE, color = wb_color("FF1F2937")
  )
  wb$merge_cells(sheet = sheet_name, dims = "A1:J1")

  # Row 2: Headers — column 8 = "Triggering Codes", column 9 = "Encounter IDs", column 10 = "Drug Names"
  detail_headers <- c(
    "Patient ID", "Episode #", "Start Date", "Stop Date",
    "Length (days)", "Distinct Dates", "Historical", "Triggering Codes", "Encounter IDs", "Drug Names"
  )
  for (j in seq_along(detail_headers)) {
    wb$add_data(sheet = sheet_name, x = detail_headers[j], start_row = 2, start_col = j)
  }

  colors <- TREATMENT_TYPE_COLORS[[type]]
  # Updated dims from A2:I2 to A2:J2 for 10 columns
  wb$add_fill(sheet = sheet_name, dims = "A2:J2", color = wb_color(colors$fill))
  wb$add_font(
    sheet = sheet_name, dims = "A2:J2",
    name = "Calibri", size = 11, bold = TRUE, color = wb_color(colors$font)
  )

  # Data rows (row 3+)
  if (n_episodes > 0) {
    write_df <- data.frame(
      Patient_ID = type_data$patient_id,
      Episode_Num = type_data$episode_number,
      Start_Date = as.character(type_data$episode_start),
      Stop_Date = as.character(type_data$episode_stop),
      Length_Days = type_data$episode_length_days,
      Distinct_Dates = type_data$distinct_dates_in_episode,
      Historical = type_data$historical_flag,
      Triggering_Codes = type_data$triggering_codes,
      Encounter_IDs = type_data$encounter_ids,
      Drug_Names = type_data$drug_names,
      stringsAsFactors = FALSE
    )

    wb$add_data(sheet = sheet_name, x = write_df, start_row = 3, col_names = FALSE)

    # Apply gray fill to historical rows — updated dims from A{row}:I{row} to A{row}:J{row}
    historical_rows <- which(type_data$historical_flag)
    if (length(historical_rows) > 0) {
      for (row_idx in historical_rows) {
        row_num <- 2 + row_idx # +2 because data starts at row 3
        wb$add_fill(
          sheet = sheet_name, dims = glue("A{row_num}:J{row_num}"),
          color = wb_color("FFE5E5E5")
        )
      }
    }

    # Number formatting for numeric columns (E and F only; H, I, J are text)
    last_row <- 2 + n_episodes
    wb$add_numfmt(sheet = sheet_name, dims = glue("E3:F{last_row}"), numfmt = "#,##0")
  }

  # Column widths — column 8 (Triggering Codes), column 9 (Encounter IDs), column 10 (Drug Names) get width 30
  wb$set_col_widths(sheet = sheet_name, cols = 1:10, widths = c(20, 12, 15, 15, 15, 15, 12, 30, 30, 30))
}


# ---------- SHEET 6: HISTORICAL SUMMARY ----------
wb$add_worksheet("Historical Summary")

# Row 1: Title
wb$add_data(
  sheet = "Historical Summary", x = "Historical Episodes (pre-2012)",
  start_row = 1, start_col = 1
)
wb$add_font(
  sheet = "Historical Summary", dims = "A1",
  name = "Calibri", size = 16, bold = TRUE, color = wb_color("FF1F2937")
)
wb$merge_cells(sheet = "Historical Summary", dims = "A1:E1")

historical_episodes <- all_episodes %>% filter(historical_flag)

if (nrow(historical_episodes) == 0) {
  wb$add_data(
    sheet = "Historical Summary", x = "No historical episodes found",
    start_row = 3, start_col = 1
  )
} else {
  # By type
  message_text <- as.character(glue("{nrow(historical_episodes)} historical episodes found"))
  wb$add_data(sheet = "Historical Summary", x = message_text, start_row = 3, start_col = 1)

  # Headers (row 5)
  hist_headers <- c("Treatment Type", "Episodes", "Patients", "Earliest Date", "Latest Date")
  for (i in seq_along(hist_headers)) {
    wb$add_data(sheet = "Historical Summary", x = hist_headers[i], start_row = 5, start_col = i)
  }
  wb$add_fill(sheet = "Historical Summary", dims = "A5:E5", color = wb_color("FF374151"))
  wb$add_font(
    sheet = "Historical Summary", dims = "A5:E5",
    name = "Calibri", size = 11, bold = TRUE, color = wb_color("FFFFFFFF")
  )

  # By-type summary
  hist_summary <- historical_episodes %>%
    group_by(treatment_type) %>%
    summarise(
      n_episodes = n(),
      n_patients = n_distinct(patient_id),
      earliest = min(episode_start),
      latest = max(episode_stop),
      .groups = "drop"
    ) %>%
    mutate(
      earliest = as.character(earliest),
      latest = as.character(latest)
    )

  wb$add_data(sheet = "Historical Summary", x = hist_summary, start_row = 6, col_names = FALSE)

  # Decade distribution (row 10+)
  wb$add_data(
    sheet = "Historical Summary", x = "Decade Distribution:",
    start_row = 10, start_col = 1
  )

  decade_dist <- historical_episodes %>%
    mutate(decade = 10 * (as.integer(format(episode_start, "%Y")) %/% 10)) %>%
    count(decade, name = "n_episodes") %>%
    arrange(decade) %>%
    mutate(decade_label = paste0(decade, "s"))

  decade_headers <- c("Decade", "Episodes")
  for (i in seq_along(decade_headers)) {
    wb$add_data(sheet = "Historical Summary", x = decade_headers[i], start_row = 12, start_col = i)
  }
  wb$add_fill(sheet = "Historical Summary", dims = "A12:B12", color = wb_color("FF374151"))
  wb$add_font(
    sheet = "Historical Summary", dims = "A12:B12",
    name = "Calibri", size = 11, bold = TRUE, color = wb_color("FFFFFFFF")
  )

  decade_out <- decade_dist %>% select(decade_label, n_episodes)
  wb$add_data(sheet = "Historical Summary", x = decade_out, start_row = 13, col_names = FALSE)
}

wb$set_col_widths(sheet = "Historical Summary", cols = 1:5, widths = c(20, 12, 12, 15, 15))


# ---------- SHEETS 7-10: PER-TYPE DETAIL SHEETS (one row per date+code) ----------
for (type in R26_OUTPUT_TYPES) {
  # Get updated data from all_detail (which now has drug_name)
  type_detail <- all_detail %>% filter(treatment_type == type)
  sheet_name <- as.character(glue("{type} Detail"))
  wb$add_worksheet(sheet_name)

  n_rows <- nrow(type_detail)
  n_patients <- if (n_rows > 0) n_distinct(type_detail$patient_id) else 0

  # Row 1: Title — updated to span 9 columns (A1:I1) for Phase 60
  title_text <- as.character(glue("{type} Episode Detail ({n_rows} rows, {n_patients} patients)"))
  wb$add_data(sheet = sheet_name, x = title_text, start_row = 1, start_col = 1)
  wb$add_font(
    sheet = sheet_name, dims = "A1",
    name = "Calibri", size = 16, bold = TRUE, color = wb_color("FF1F2937")
  )
  wb$merge_cells(sheet = sheet_name, dims = "A1:I1")

  # Row 2: Headers — add ENCOUNTERID (col 4) and Drug Name (col 5)
  detail_headers <- c(
    "Patient ID", "Treatment Date", "Triggering Code", "ENCOUNTERID", "Drug Name",
    "Episode #", "Episode Start", "Episode Stop", "Historical"
  )
  for (j in seq_along(detail_headers)) {
    wb$add_data(sheet = sheet_name, x = detail_headers[j], start_row = 2, start_col = j)
  }

  colors <- TREATMENT_TYPE_COLORS[[type]]
  wb$add_fill(sheet = sheet_name, dims = "A2:I2", color = wb_color(colors$fill))
  wb$add_font(
    sheet = sheet_name, dims = "A2:I2",
    name = "Calibri", size = 11, bold = TRUE, color = wb_color(colors$font)
  )

  # Data rows (row 3+)
  if (n_rows > 0) {
    write_df <- data.frame(
      Patient_ID = type_detail$patient_id,
      Treatment_Date = as.character(type_detail$treatment_date),
      Triggering_Code = type_detail$triggering_code,
      ENCOUNTERID = type_detail$ENCOUNTERID,
      Drug_Name = type_detail$drug_name,
      Episode_Num = type_detail$episode_number,
      Episode_Start = as.character(type_detail$episode_start),
      Episode_Stop = as.character(type_detail$episode_stop),
      Historical = type_detail$historical_flag,
      stringsAsFactors = FALSE
    )

    wb$add_data(sheet = sheet_name, x = write_df, start_row = 3, col_names = FALSE)

    # Gray fill for historical rows — updated dims from A{row}:G{row} to A{row}:I{row}
    historical_rows <- which(type_detail$historical_flag)
    if (length(historical_rows) > 0) {
      for (row_idx in historical_rows) {
        row_num <- 2 + row_idx
        wb$add_fill(
          sheet = sheet_name, dims = glue("A{row_num}:I{row_num}"),
          color = wb_color("FFE5E5E5")
        )
      }
    }
  }

  # Column widths — ENCOUNTERID (col 4) and Drug Name (col 5) get width 20
  wb$set_col_widths(sheet = sheet_name, cols = 1:9, widths = c(20, 15, 20, 20, 25, 12, 15, 15, 12))
}


# Save workbook
wb$save(OUTPUT_XLSX)
message(glue("XLSX saved: {OUTPUT_XLSX}"))


# --- SECTION 7B: PHASE 60 AUDIT REPORT ---

message("\n--- Creating Phase 60 audit report ---")

AUDIT_XLSX <- file.path(CONFIG$output_dir, "phase_60_audit.xlsx")
wb_audit <- wb_workbook()

# Sheet 1: ENCOUNTERID Population Rates
wb_audit$add_worksheet("ENCOUNTERID Rates")
# Title row
wb_audit$add_data(
  sheet = "ENCOUNTERID Rates", x = "ENCOUNTERID Population Rates by Source Table",
  start_row = 1, start_col = 1
)
wb_audit$add_font(
  sheet = "ENCOUNTERID Rates", dims = "A1",
  name = "Calibri", size = 16, bold = TRUE, color = wb_color("FF1F2937")
)
wb_audit$merge_cells(sheet = "ENCOUNTERID Rates", dims = "A1:D1")

# Load profile from Plan 01
PROFILE_RDS <- file.path(CONFIG$cache$outputs_dir, "encounterid_profile.rds")
# SAFE-01: File existence validated by existing file.exists() guard
if (file.exists(PROFILE_RDS)) {
  encounterid_profile <- readRDS(PROFILE_RDS)

  # Headers
  profile_headers <- c("Table", "Total Rows", "ENCOUNTERID Populated", "Population Rate (%)")
  for (i in seq_along(profile_headers)) {
    wb_audit$add_data(sheet = "ENCOUNTERID Rates", x = profile_headers[i], start_row = 3, start_col = i)
  }
  wb_audit$add_fill(sheet = "ENCOUNTERID Rates", dims = "A3:D3", color = wb_color("FF374151"))
  wb_audit$add_font(
    sheet = "ENCOUNTERID Rates", dims = "A3:D3",
    name = "Calibri", size = 11, bold = TRUE, color = wb_color("FFFFFFFF")
  )

  wb_audit$add_data(sheet = "ENCOUNTERID Rates", x = encounterid_profile, start_row = 4, col_names = FALSE)
  wb_audit$add_numfmt(
    sheet = "ENCOUNTERID Rates",
    dims = glue("B4:C{3 + nrow(encounterid_profile)}"), numfmt = "#,##0"
  )
  wb_audit$add_numfmt(
    sheet = "ENCOUNTERID Rates",
    dims = glue("D4:D{3 + nrow(encounterid_profile)}"), numfmt = "#,##0.0"
  )
  wb_audit$set_col_widths(sheet = "ENCOUNTERID Rates", cols = 1:4, widths = c(20, 15, 25, 20))
} else {
  wb_audit$add_data(sheet = "ENCOUNTERID Rates", x = "encounterid_profile.rds not found", start_row = 3, start_col = 1)
}

# Sheet 2: SCT Source Audit
wb_audit$add_worksheet("SCT Source Audit")
wb_audit$add_data(
  sheet = "SCT Source Audit", x = "SCT Detection: Pre/Post ICD DX Code Removal",
  start_row = 1, start_col = 1
)
wb_audit$add_font(
  sheet = "SCT Source Audit", dims = "A1",
  name = "Calibri", size = 16, bold = TRUE, color = wb_color("FF1F2937")
)
wb_audit$merge_cells(sheet = "SCT Source Audit", dims = "A1:B1")

AUDIT_RDS <- file.path(CONFIG$cache$outputs_dir, "sct_audit_result.rds")
# SAFE-01: File existence validated by existing file.exists() guard
if (file.exists(AUDIT_RDS)) {
  sct_audit <- readRDS(AUDIT_RDS)

  audit_headers <- c("Metric", "Value")
  for (i in seq_along(audit_headers)) {
    wb_audit$add_data(sheet = "SCT Source Audit", x = audit_headers[i], start_row = 3, start_col = i)
  }
  wb_audit$add_fill(sheet = "SCT Source Audit", dims = "A3:B3", color = wb_color("FF374151"))
  wb_audit$add_font(
    sheet = "SCT Source Audit", dims = "A3:B3",
    name = "Calibri", size = 11, bold = TRUE, color = wb_color("FFFFFFFF")
  )

  wb_audit$add_data(sheet = "SCT Source Audit", x = sct_audit, start_row = 4, col_names = FALSE)
  wb_audit$set_col_widths(sheet = "SCT Source Audit", cols = 1:2, widths = c(45, 20))
} else {
  wb_audit$add_data(sheet = "SCT Source Audit", x = "sct_audit_result.rds not found", start_row = 3, start_col = 1)
}

# Sheet 3: Drug Name Resolution Summary
wb_audit$add_worksheet("Drug Name Resolution")
wb_audit$add_data(
  sheet = "Drug Name Resolution", x = "Drug Name Resolution via RxNorm API",
  start_row = 1, start_col = 1
)
wb_audit$add_font(
  sheet = "Drug Name Resolution", dims = "A1",
  name = "Calibri", size = 16, bold = TRUE, color = wb_color("FF1F2937")
)
wb_audit$merge_cells(sheet = "Drug Name Resolution", dims = "A1:D1")

if (file.exists(DRUG_LOOKUP_RDS)) {
  # Summary stats
  n_success <- sum(drug_lookup$lookup_status == "success", na.rm = TRUE)
  n_historystatus <- sum(drug_lookup$lookup_status == "success_historystatus", na.rm = TRUE)
  n_not_found <- sum(drug_lookup$lookup_status == "not_found", na.rm = TRUE)
  n_error <- sum(grepl("^error", drug_lookup$lookup_status), na.rm = TRUE)

  drug_summary <- tibble(
    metric = c("Total codes resolved", "Successful lookups (properties)", "Recovered via historystatus",
               "Not found", "Errors", "Unique drug names"),
    value = c(
      nrow(drug_lookup), n_success, n_historystatus, n_not_found, n_error,
      n_distinct(drug_lookup$drug_name[!is.na(drug_lookup$drug_name)])
    )
  )

  summary_headers <- c("Metric", "Value")
  for (i in seq_along(summary_headers)) {
    wb_audit$add_data(sheet = "Drug Name Resolution", x = summary_headers[i], start_row = 3, start_col = i)
  }
  wb_audit$add_fill(sheet = "Drug Name Resolution", dims = "A3:B3", color = wb_color("FF374151"))
  wb_audit$add_font(
    sheet = "Drug Name Resolution", dims = "A3:B3",
    name = "Calibri", size = 11, bold = TRUE, color = wb_color("FFFFFFFF")
  )
  wb_audit$add_data(sheet = "Drug Name Resolution", x = drug_summary, start_row = 4, col_names = FALSE)

  # Full lookup table below summary
  wb_audit$add_data(
    sheet = "Drug Name Resolution", x = "Full Lookup Table:",
    start_row = 10, start_col = 1
  )
  lookup_headers <- c("Code", "Code Type", "Drug Name", "Status", "Source Tables")
  for (i in seq_along(lookup_headers)) {
    wb_audit$add_data(sheet = "Drug Name Resolution", x = lookup_headers[i], start_row = 11, start_col = i)
  }
  wb_audit$add_fill(sheet = "Drug Name Resolution", dims = "A11:E11", color = wb_color("FF374151"))
  wb_audit$add_font(
    sheet = "Drug Name Resolution", dims = "A11:E11",
    name = "Calibri", size = 11, bold = TRUE, color = wb_color("FFFFFFFF")
  )
  wb_audit$add_data(sheet = "Drug Name Resolution", x = drug_lookup, start_row = 12, col_names = FALSE)
  wb_audit$set_col_widths(sheet = "Drug Name Resolution", cols = 1:5, widths = c(15, 12, 50, 15, 25))
} else {
  wb_audit$add_data(sheet = "Drug Name Resolution", x = "drug_name_lookup.rds not found", start_row = 3, start_col = 1)
}

wb_audit$save(AUDIT_XLSX)
message(glue("Phase 60 audit saved: {AUDIT_XLSX}"))


# --- SECTION 8: FINAL SUMMARY ---

# ==============================================================================
# SECTION 2: OUTPUT ----
# ==============================================================================

message("\n=== Phase 44 Complete ===")
message(glue("Total episodes: {nrow(all_episodes)}"))
message(glue("Unique patients: {n_distinct(all_episodes$patient_id)}"))
message(glue("Historical episodes: {sum(all_episodes$historical_flag)} ({round(100*mean(all_episodes$historical_flag), 1)}%)"))
message(glue("Total detail rows: {nrow(all_detail)}"))
message(glue("\nOutputs:"))
message(glue("  RDS (episodes):  {OUTPUT_RDS}"))
message(glue("  RDS (detail):    {OUTPUT_DETAIL_RDS}"))
message(glue("  XLSX: {OUTPUT_XLSX}"))
message(glue("  CSVs: {CONFIG$output_dir}/*_episodes.csv"))
message(glue("  CSVs: {CONFIG$output_dir}/*_episode_detail.csv"))

# Phase 204 MCAP-03 regression check moved to R/204_gantt_before_after.R (run after R/142).
# The in-R/26 version ran before R/52 and R/142 rebuilt the Gantt CSVs, so it always passed.
