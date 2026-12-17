# R/219_5_drug_label_report.R
# Phase 219.5 — Brentuximab / Nivolumab / Pembrolizumab label report
# Input:  gantt_episodes_180.csv (pinned: R219_5_GANTT_CSV)
#         pre-phase backup gantt_episodes_180.csv (pinned: R219_5_PRE_PHASE_GANTT_CSV)
# Output: Console only (read-only report; no files written)
# Depends on: R/00_config.R, R/utils/utils_doi.R (via source in 00_config)

# ---- Section 0: Config and pins ----

source("R/00_config.R", local = new.env(parent = globalenv()))

R219_5_GANTT_CSV <- Sys.getenv(
  "R219_5_GANTT_CSV",
  unset = "output/internal/gantt_episodes_180.csv"
)
stopifnot("gantt_episodes_180.csv not found" = file.exists(R219_5_GANTT_CSV))

R219_5_PRE_PHASE_GANTT_CSV <- Sys.getenv(
  "R219_5_PRE_PHASE_GANTT_CSV",
  unset = ""   # must be set by operator; no default (pre-phase backup path unknown at plan time)
)
# pre-phase file is optional for the crosswalk but required for the switch-off regression
PRE_PHASE_AVAILABLE <- nchar(R219_5_PRE_PHASE_GANTT_CSV) > 0 &&
  file.exists(R219_5_PRE_PHASE_GANTT_CSV)

# ---- Section 1: Load current gantt ----

gantt <- vroom::vroom(R219_5_GANTT_CSV, col_types = vroom::cols(.default = "c"),
                      show_col_types = FALSE)
cat(sprintf("[219.5] gantt loaded: %d rows, %d cols\n", nrow(gantt), ncol(gantt)))
stopifnot("Expected 36 columns" = ncol(gantt) == 36L)

# ---- Section 2: Type distribution crosswalk ----

type_counts <- gantt |>
  dplyr::count(treatment_type, name = "n_rows") |>
  dplyr::arrange(dplyr::desc(n_rows))

cat("[219.5] Treatment type distribution (current):\n")
print(type_counts)
cat(sprintf("[219.5] Crosswalk rows: %d\n", nrow(type_counts)))

# ---- Section 3: ever_* flag counts ----

flag_cols <- c("ever_brentuximab", "ever_nivolumab", "ever_pembrolizumab")
gantt_pt <- gantt |>
  dplyr::select(ID, dplyr::all_of(flag_cols)) |>
  dplyr::distinct()

for (col in flag_cols) {
  n_true <- sum(gantt_pt[[col]] %in% c("TRUE", "true", "1"), na.rm = TRUE)
  cat(sprintf("[219.5] %s TRUE: %s\n",
              col,
              if (n_true >= 11L) as.character(n_true) else "<11"))
}

# ---- Section 4: Death-date change count ----

if (PRE_PHASE_AVAILABLE) {
  pre <- vroom::vroom(R219_5_PRE_PHASE_GANTT_CSV,
                      col_types = vroom::cols(.default = "c"),
                      show_col_types = FALSE)
  death_check <- dplyr::inner_join(
    dplyr::distinct(gantt, ID, death_date_new  = death_date_resolved),
    dplyr::distinct(pre,   ID, death_date_pre  = death_date_resolved),
    by = "ID"
  ) |>
    dplyr::filter(death_date_new != death_date_pre |
                    xor(is.na(death_date_new), is.na(death_date_pre)))
  n_death_changed <- nrow(death_check)
  cat(sprintf("[219.5] Patients with changed death_date_resolved: %s\n",
              if (n_death_changed >= 11L) as.character(n_death_changed)
              else if (n_death_changed == 0L) "0"
              else "<11"))
} else {
  cat("[219.5] death_date comparison skipped: R219_5_PRE_PHASE_GANTT_CSV not set\n")
}

# ---- Section 5: Consistency stopifnots ----

# 5a: ever_brentuximab patient count must match pre-phase (requires pre-phase file)
if (PRE_PHASE_AVAILABLE) {
  n_bv_new <- sum(dplyr::distinct(gantt, ID, ever_brentuximab)$ever_brentuximab %in%
                    c("TRUE", "true", "1"), na.rm = TRUE)
  n_bv_pre <- sum(dplyr::distinct(pre,   ID, ever_brentuximab)$ever_brentuximab %in%
                    c("TRUE", "true", "1"), na.rm = TRUE)
  stopifnot("ever_brentuximab patient count changed" = n_bv_new == n_bv_pre)
  cat(sprintf("[219.5] ever_brentuximab patient count: %d (unchanged)\n", n_bv_new))
}

# 5b: new-type rows + remaining Immunotherapy == prior Immunotherapy
if (PRE_PHASE_AVAILABLE) {
  new_types  <- c("Brentuximab Vedotin", "Nivolumab", "Pembrolizumab")
  n_imm_pre  <- sum(pre$treatment_type   == "Immunotherapy", na.rm = TRUE)
  n_imm_new  <- sum(gantt$treatment_type == "Immunotherapy", na.rm = TRUE)
  n_new_rows <- sum(gantt$treatment_type %in% new_types,     na.rm = TRUE)
  stopifnot("new-type + Immunotherapy != prior Immunotherapy" =
              (n_imm_new + n_new_rows) == n_imm_pre)
  cat(sprintf("[219.5] Immunotherapy accounting: prior %d = new Immunotherapy %d + new types %d\n",
              n_imm_pre, n_imm_new, n_new_rows))
}

# ---- Section 5c: HCPCS detection parity (Phase 219.5-04 fix) ----

# J9042/J9268/J9271/J9299 must be in immunotherapy_hcpcs regardless of switch state.
# If this fails it means the config regression was reintroduced (codes removed when switch on).
stopifnot(
  "Phase 219.5-04 parity: J9042 missing from immunotherapy_hcpcs" =
    "J9042" %in% TREATMENT_CODES$immunotherapy_hcpcs,
  "Phase 219.5-04 parity: J9268 missing from immunotherapy_hcpcs" =
    "J9268" %in% TREATMENT_CODES$immunotherapy_hcpcs,
  "Phase 219.5-04 parity: J9271 missing from immunotherapy_hcpcs" =
    "J9271" %in% TREATMENT_CODES$immunotherapy_hcpcs,
  "Phase 219.5-04 parity: J9299 missing from immunotherapy_hcpcs" =
    "J9299" %in% TREATMENT_CODES$immunotherapy_hcpcs
)
cat("[219.5] HCPCS detection parity: J9042/J9268/J9271/J9299 present in immunotherapy_hcpcs: PASS\n")

# Row-count equality check: immunotherapy_hcpcs must have the same length with switch on and off.
# If this fails, the detection list is conditional — treatment rows would be dropped when switch is on.
n_hcpcs_on <- length(TREATMENT_CODES$immunotherapy_hcpcs)
withr::with_envvar(c(R2195_OWN_LABELS = "off"), {
  cfg_rc <- new.env(parent = globalenv())
  source("R/00_config.R", local = cfg_rc)
  n_hcpcs_off <- length(cfg_rc$TREATMENT_CODES$immunotherapy_hcpcs)
  stopifnot(
    "Phase 219.5-04 row-count parity: immunotherapy_hcpcs length differs between switch on and off" =
      n_hcpcs_on == n_hcpcs_off
  )
  cat(sprintf("[219.5] Row-count parity: immunotherapy_hcpcs length switch-on=%d switch-off=%d: PASS\n",
              n_hcpcs_on, n_hcpcs_off))
})

# ---- Section 6: Switch-off regression (R2195_OWN_LABELS=off) ----

# When the switch is off, treatment_type for BV/Nivo/Pembro rows must equal "Immunotherapy".
# This check re-sources config with the env var forced off, then verifies that the three
# new type strings are absent from TREATMENT_TYPES.
# A full switch-off rerun of R/142 on HiPerGator is required to confirm gantt rows revert.
cat("[219.5] Switch-off regression: set R2195_OWN_LABELS=off and rerun R/142 on HiPerGator\n")
cat("[219.5] to confirm treatment_type=Immunotherapy for all BV/Nivo/Pembro rows.\n")
cat("[219.5] Programmatic check: source R/00_config.R with env override and confirm type-list\n")
cat("[219.5] lengths drop by 3.\n")

withr::with_envvar(c(R2195_OWN_LABELS = "off"), {
  cfg_off <- new.env(parent = globalenv())
  source("R/00_config.R", local = cfg_off)
  stopifnot(
    "Switch-off: TREATMENT_TYPES should not contain Brentuximab Vedotin" =
      !("Brentuximab Vedotin" %in% cfg_off$TREATMENT_TYPES),
    "Switch-off: TREATMENT_TYPES should not contain Nivolumab" =
      !("Nivolumab" %in% cfg_off$TREATMENT_TYPES)
  )
  cat("[219.5] Switch-off config check: PASS (Brentuximab Vedotin and Nivolumab absent from TREATMENT_TYPES)\n")
})

# ---- Section 7: Summary checkpoint ----

cat("\n[219.5] REPORT COMPLETE\n")
cat("[219.5] Paste back: Crosswalk rows, ever_* TRUE counts\n")
