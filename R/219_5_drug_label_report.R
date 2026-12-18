# R/219_5_drug_label_report.R
# Phase 219.5 — Brentuximab / Nivolumab / Pembrolizumab label report (am_N rewrite)
#
# Read-only: console output only, no files written. No patient IDs are printed; counts 1-10 print "<11".
#
# Inputs (all pinned by env var; stop if a required one is missing; nothing is picked as "newest"):
#   R219_5_GANTT_CSV               current gantt_episodes_180.csv      (default output/gantt_episodes_180.csv, the R/142 output)
#   R219_5_PRE_PHASE_GANTT_CSV     switch-off / pre-219.5 copy of it   (no default; needed for Sections 4-7)
#   R219_5_DETAIL_CSV              current gantt_detail_180.csv        (default output/gantt_detail_180.csv)
#   R219_5_PRE_PHASE_DETAIL_CSV    pre-219.5 copy of the detail file   (no default; needed for the stopping checks)
#   R219_5_STAGE2_POST_RDS / R219_5_STAGE2_PRE_RDS
#                                  treatment_episodes_stage2.rds after / before the phase (optional; regimen block)
# Column names used (gantt_episodes_180.csv, from .planning/schemas/216_am_audit_schema_20261209.md):
#   patient_id, treatment_type, drug_names, triggering_codes, plus the ever_* flags.
# Column names used (gantt_detail_180.csv, from DETAIL_SCHEMA in R/142 — NOT yet probed):
#   patient_id, treatment_type, triggering_code, drug_name.  If a column is missing the detail
#   section prints the available names and stops that section only. Probe call: see 219.5-SUMMARY.md.
#
# Interactive HiPerGator: source("R/219_5_drug_label_report.R", local = new.env(parent = globalenv()))

suppressPackageStartupMessages({ library(dplyr); library(vroom) })
# Config (and R/utils/*, auto-sourced) into the global env: TREATMENT_CODES, DRUG_GROUPINGS and
# the label constants must be visible below.
source(here::here("R", "00_config.R"))

fmt11 <- function(n) ifelse(is.na(n), "NA", ifelse(n >= 1 & n <= 10, "<11", format(n, big.mark = ",")))
isT   <- function(x) x %in% c("TRUE", "true", "T", "1")
pin_note <- function(var) sprintf("%s (pinned = %s)", Sys.getenv(var, ""), nzchar(Sys.getenv(var, "")))

# ---- Section 0: pins -------------------------------------------------------
R219_5_GANTT_CSV <- Sys.getenv("R219_5_GANTT_CSV", here::here("output", "gantt_episodes_180.csv"))
stopifnot("current gantt_episodes_180.csv not found (set R219_5_GANTT_CSV)" = file.exists(R219_5_GANTT_CSV))
R219_5_PRE_PHASE_GANTT_CSV <- Sys.getenv("R219_5_PRE_PHASE_GANTT_CSV", "")
PRE_OK <- nzchar(R219_5_PRE_PHASE_GANTT_CSV) && file.exists(R219_5_PRE_PHASE_GANTT_CSV)
R219_5_DETAIL_CSV <- Sys.getenv("R219_5_DETAIL_CSV", here::here("output", "gantt_detail_180.csv"))
R219_5_PRE_PHASE_DETAIL_CSV <- Sys.getenv("R219_5_PRE_PHASE_DETAIL_CSV", "")
DET_OK <- file.exists(R219_5_DETAIL_CSV) && nzchar(R219_5_PRE_PHASE_DETAIL_CSV) &&
  file.exists(R219_5_PRE_PHASE_DETAIL_CSV)
cat(sprintf("[219.5] pins: current gantt %s; pre-phase gantt %s; detail pre-phase %s\n",
            R219_5_GANTT_CSV, if (PRE_OK) "set" else "NOT SET", if (DET_OK) "set" else "NOT SET"))

# ---- Section 1: load current gantt ----------------------------------------
gantt <- vroom::vroom(R219_5_GANTT_CSV, col_types = vroom::cols(.default = "c"), show_col_types = FALSE)
EPISODES_SCHEMA_219_5 <- episodes_schema_from_r142()          # column names and count come from R/142
cat(sprintf("[219.5] gantt loaded: %s rows, %d cols (R/142 EPISODES_SCHEMA has %d)\n",
            fmt11(nrow(gantt)), ncol(gantt), length(EPISODES_SCHEMA_219_5)))
stopifnot("current gantt columns differ from R/142 EPISODES_SCHEMA" =
            identical(names(gantt), EPISODES_SCHEMA_219_5))

# ---- Section 2: type distribution crosswalk --------------------------------
type_counts <- gantt |> count(treatment_type, name = "n_rows") |> arrange(desc(n_rows)) |>
  mutate(n_rows = fmt11(n_rows))
cat("[219.5] Treatment type distribution (episodes, current):\n")
print(as.data.frame(type_counts), row.names = FALSE)
cat(sprintf("[219.5] Crosswalk rows: %d\n", nrow(type_counts)))

# ---- Section 3: ever_* flag counts (patients) ------------------------------
flag_cols <- c("ever_brentuximab", "ever_nivolumab", "ever_pembrolizumab")
gantt_pt  <- gantt |> distinct(patient_id, across(all_of(flag_cols)))
stopifnot("an ever_* flag varies within patient" = !anyDuplicated(gantt_pt$patient_id))
for (col in flag_cols) cat(sprintf("[219.5] %s TRUE: %s\n", col, fmt11(sum(isT(gantt_pt[[col]])))))

# ---- Section 4: death rule -------------------------------------------------
cat("[219.5] Death-date effect is not in the Gantt file: run R/219_3_death_rule_report.R before and after (DEATH_RULE_TREATMENT_TYPES now includes the three labels).\n")

# ---- Section 5: consistency checks -----------------------------------------
NEW_LABELS <- OWN_DRUG_LABELS
if (PRE_OK) {
  pre <- vroom::vroom(R219_5_PRE_PHASE_GANTT_CSV, col_types = vroom::cols(.default = "c"), show_col_types = FALSE)
  stopifnot("pre-phase gantt lacks patient_id/treatment_type/drug_names/triggering_codes" =
              all(c("patient_id", "treatment_type", "drug_names", "triggering_codes") %in% names(pre)))
  cat(sprintf("[219.5] pre-phase gantt: %s rows, %d cols\n", fmt11(nrow(pre)), ncol(pre)))
  # 5a: ever_brentuximab patient count unchanged
  n_bv_new <- sum(isT(distinct(gantt, patient_id, ever_brentuximab)$ever_brentuximab))
  n_bv_pre <- sum(isT(distinct(pre,   patient_id, ever_brentuximab)$ever_brentuximab))
  stopifnot("ever_brentuximab patient count changed" = n_bv_new == n_bv_pre)
  cat(sprintf("[219.5] ever_brentuximab patient count: %s (unchanged)\n", fmt11(n_bv_new)))
} else {
  cat("[219.5] PENDING: set R219_5_PRE_PHASE_GANTT_CSV to a pre-219.5 (switch-off) copy for Sections 5a, 6b, 6c and 8.\n")
}

# 5c: detection list parity and the J9268 correction (config checks; no data)
stopifnot(
  "parity: J9042 missing from immunotherapy_hcpcs" = "J9042" %in% TREATMENT_CODES$immunotherapy_hcpcs,
  "parity: J9271 missing from immunotherapy_hcpcs" = "J9271" %in% TREATMENT_CODES$immunotherapy_hcpcs,
  "parity: J9299 missing from immunotherapy_hcpcs" = "J9299" %in% TREATMENT_CODES$immunotherapy_hcpcs,
  "J9268 (pentostatin) must not be in immunotherapy_hcpcs" = !"J9268" %in% TREATMENT_CODES$immunotherapy_hcpcs,
  "J9268 (pentostatin) must be in chemo_hcpcs"             = "J9268" %in% TREATMENT_CODES$chemo_hcpcs,
  "J9268 must be Chemotherapy in DRUG_GROUPINGS"           =
    identical(unname(DRUG_GROUPINGS[names(DRUG_GROUPINGS) == "J9268"]), "Chemotherapy"),
  "PEMBRO_HCPCS must be J9271 only"                        = identical(PEMBRO_HCPCS, "J9271")
)
cat("[219.5] HCPCS parity: J9042/J9271/J9299 in immunotherapy_hcpcs; J9268 in chemo_hcpcs and Chemotherapy: PASS\n")
n_hcpcs_on <- length(TREATMENT_CODES$immunotherapy_hcpcs)
withr::with_envvar(c(R2195_OWN_LABELS = "off"), {
  cfg_rc <- new.env(parent = globalenv()); source(here::here("R", "00_config.R"), local = cfg_rc)
  stopifnot("immunotherapy_hcpcs length differs between switch on and off" =
              n_hcpcs_on == length(cfg_rc$TREATMENT_CODES$immunotherapy_hcpcs))
  cat(sprintf("[219.5] Row-count parity: immunotherapy_hcpcs length switch-on=%d switch-off=%d: PASS\n",
              n_hcpcs_on, length(cfg_rc$TREATMENT_CODES$immunotherapy_hcpcs)))
})

# ---- Section 6: switch-off config check -------------------------------------
withr::with_envvar(c(R2195_OWN_LABELS = "off"), {
  cfg_off <- new.env(parent = globalenv()); source(here::here("R", "00_config.R"), local = cfg_off)
  stopifnot("Switch-off: own labels must not be in TREATMENT_TYPES" =
              !any(c("Brentuximab Vedotin", "Nivolumab", "Pembrolizumab") %in% cfg_off$TREATMENT_TYPES),
            "Switch-off: OWN_LABELS_ACTIVE must be empty" = length(cfg_off$OWN_LABELS_ACTIVE) == 0L)
  cat("[219.5] Switch-off config check: PASS (Brentuximab Vedotin, Nivolumab and Pembrolizumab absent from TREATMENT_TYPES)\n")
})
cat("[219.5] Full switch-off check: rerun R/26 and R/142 with R2195_OWN_LABELS=off and compare (Section 6b/6c) on HiPerGator.\n")

# ---- Helpers for 6b/6c ------------------------------------------------------
DRUGS <- c(`Brentuximab Vedotin` = "brentuximab", Nivolumab = "nivolumab", Pembrolizumab = "pembrolizumab")
# J9268 rows are pentostatin: before the correction they were named "Pembrolizumab". They are listed
# separately (Section 8) and excluded from the pembrolizumab comparison, so that comparison isolates
# the label change from the J9268 correction.
has_j9268_codes <- function(x) grepl("(^|,)J9268(,|$)", x)
match_drug <- function(names_col, pat) grepl(pat, tolower(names_col), fixed = FALSE)

# ---- Section 6b: invariants, switch off (pre-phase) vs on (current) --------
if (PRE_OK) {
  cat("\n[219.5] Section 6b: per-drug invariants, pre-phase (off) vs current (on)\n")
  # Episode level: patients must be identical; episode rows are reported only (episodes split by drug).
  rows <- lapply(names(DRUGS), function(dr) {
    pat <- DRUGS[[dr]]
    m_pre <- match_drug(pre$drug_names, pat);  m_new <- match_drug(gantt$drug_names, pat)
    if (dr == "Pembrolizumab") m_pre <- m_pre & !has_j9268_codes(pre$triggering_codes)
    data.frame(drug = dr, episodes_off = sum(m_pre), episodes_on = sum(m_new),
               patients_off = n_distinct(pre$patient_id[m_pre]), patients_on = n_distinct(gantt$patient_id[m_new]))
  })
  tab <- do.call(rbind, rows)
  print(transform(tab, episodes_off = fmt11(episodes_off), episodes_on = fmt11(episodes_on),
                  patients_off = fmt11(patients_off), patients_on = fmt11(patients_on)), row.names = FALSE)
  if (any(tab$patients_off != tab$patients_on))
    stop("[219.5] 6b STOP: distinct patients per drug differ between switch off and on")
  cat("[219.5] 6b episode level: patients per drug identical off vs on: PASS (episode counts may differ: episodes are formed per drug)\n")

  # Detail level: administration rows. This is the stopping check.
  if (DET_OK) {
    det_now <- vroom::vroom(R219_5_DETAIL_CSV, col_types = vroom::cols(.default = "c"), show_col_types = FALSE)
    det_pre <- vroom::vroom(R219_5_PRE_PHASE_DETAIL_CSV, col_types = vroom::cols(.default = "c"), show_col_types = FALSE)
    need <- c("patient_id", "treatment_type", "triggering_code", "drug_name")
    miss <- setdiff(need, intersect(names(det_now), names(det_pre)))
    if (length(miss)) {
      cat("[219.5] 6b detail: columns missing (", paste(miss, collapse = ", "), "); available in current: ",
          paste(names(det_now), collapse = ", "), "\n", sep = "")
      stop("[219.5] 6b detail: probe gantt_detail_180.csv and fix the column names (see 219.5-SUMMARY.md)")
    }
    j_pre <- det_pre$triggering_code %in% "J9268"; j_now <- det_now$triggering_code %in% "J9268"
    drows <- lapply(names(DRUGS), function(dr) {
      pat <- DRUGS[[dr]]
      m_pre <- match_drug(det_pre$drug_name, pat) & !(dr == "Pembrolizumab" & j_pre)
      m_new <- match_drug(det_now$drug_name, pat)
      data.frame(drug = dr, rows_off = sum(m_pre), rows_on = sum(m_new),
                 patients_off = n_distinct(det_pre$patient_id[m_pre]), patients_on = n_distinct(det_now$patient_id[m_new]),
                 rows_on_own_label = sum(det_now$treatment_type == dr))
    })
    dtab <- do.call(rbind, drows)
    print(transform(dtab, rows_off = fmt11(rows_off), rows_on = fmt11(rows_on), patients_off = fmt11(patients_off),
                    patients_on = fmt11(patients_on), rows_on_own_label = fmt11(rows_on_own_label)), row.names = FALSE)
    if (any(dtab$rows_off != dtab$rows_on | dtab$patients_off != dtab$patients_on))
      stop("[219.5] 6b STOP: administration rows or distinct patients per drug differ between switch off and on")
    # Every administration row of a drug carries that drug's own label (rows_on == rows_on_own_label).
    if (any(dtab$rows_on != dtab$rows_on_own_label))
      cat("[219.5] 6b FINDING: some rows named for a drug do not carry its own label (see Section 9: Chemotherapy rows found by name)\n")
    imm_pre <- sum(det_pre$treatment_type == "Immunotherapy")
    imm_pre_j9268 <- sum(det_pre$treatment_type == "Immunotherapy" & j_pre)
    imm_on  <- sum(det_now$treatment_type == "Immunotherapy")
    labels_on <- sum(det_now$treatment_type %in% NEW_LABELS)
    cat(sprintf("[219.5] 6b Immunotherapy rows: off %s - J9268 moved to Chemotherapy %s = on Immunotherapy %s + three labels %s\n",
                fmt11(imm_pre), fmt11(imm_pre_j9268), fmt11(imm_on), fmt11(labels_on)))
    if ((imm_pre - imm_pre_j9268) != (imm_on + labels_on))
      stop("[219.5] 6b STOP: Immunotherapy (off) minus J9268 != Immunotherapy + three labels (on)")
    cat("[219.5] 6b detail level: administration rows and patients per drug identical; Immunotherapy accounting: PASS\n")
  } else {
    cat("[219.5] PENDING: set R219_5_DETAIL_CSV and R219_5_PRE_PHASE_DETAIL_CSV for the administration-row invariants (stopping check).\n")
  }
}

# ---- Section 6c: episode streams before and after ---------------------------
if (PRE_OK) {
  cat("\n[219.5] Section 6c: episodes by type, pre-phase vs current\n")
  ct <- full_join(count(pre, treatment_type, name = "episodes_pre"),
                  count(gantt, treatment_type, name = "episodes_now"), by = "treatment_type") |>
    mutate(across(starts_with("episodes_"), ~ coalesce(.x, 0L)))
  print(as.data.frame(mutate(ct, episodes_pre = fmt11(episodes_pre), episodes_now = fmt11(episodes_now))), row.names = FALSE)
  fam <- c("Immunotherapy", NEW_LABELS)
  per_pre <- pre   |> count(patient_id, name = "n_pre");  per_now <- gantt |> count(patient_id, name = "n_now")
  fam_pre <- pre   |> filter(treatment_type %in% fam) |> count(patient_id, name = "f_pre")
  fam_now <- gantt |> filter(treatment_type %in% fam) |> count(patient_id, name = "f_now")
  pp <- full_join(per_pre, per_now, by = "patient_id") |> full_join(fam_pre, by = "patient_id") |>
    full_join(fam_now, by = "patient_id") |> mutate(across(-patient_id, ~ coalesce(.x, 0L)))
  cat(sprintf("[219.5] 6c patients whose total episode count changed: %s; whose Immunotherapy-family episode count changed: %s\n",
              fmt11(sum(pp$n_pre != pp$n_now)), fmt11(sum(pp$f_pre != pp$f_now))))
  multi <- Reduce(`+`, lapply(DRUGS, function(p) match_drug(gantt$drug_names, p))) > 1L
  cat(sprintf("[219.5] 6c current episodes whose drug_names match more than one of the three drugs: %s (0 expected)\n",
              fmt11(sum(multi))))
}

# ---- Section 8: J9268 (pentostatin) correction — block for the team ---------
cat("\n[219.5] Section 8: J9268 pentostatin, Pembrolizumab/Immunotherapy -> Pentostatin/Chemotherapy (suppressed counts)\n")
if (PRE_OK) {
  e_pre <- pre   |> filter(has_j9268_codes(triggering_codes))
  e_now <- gantt |> filter(match_drug(drug_names, "pentostatin"))
  cat(sprintf("[219.5] 8a episodes: pre-phase episodes with J9268 in triggering_codes: %s (types: %s); current episodes naming Pentostatin: %s (types: %s)\n",
              fmt11(nrow(e_pre)),
              paste0(names(table(e_pre$treatment_type)), "=", fmt11(as.integer(table(e_pre$treatment_type))), collapse = "; "),
              fmt11(nrow(e_now)),
              paste0(names(table(e_now$treatment_type)), "=", fmt11(as.integer(table(e_now$treatment_type))), collapse = "; ")))
  cat(sprintf("[219.5] 8a patients: pre-phase %s; current %s\n",
              fmt11(n_distinct(e_pre$patient_id)), fmt11(n_distinct(e_now$patient_id))))
  if (nrow(e_now) > 0L && any(e_now$treatment_type %in% c("Immunotherapy", NEW_LABELS)))
    cat("[219.5] 8a FINDING: some Pentostatin episodes are not Chemotherapy (an episode that also holds other agents is typed by its stream)\n")
}
if (DET_OK) {
  jp <- det_pre |> filter(triggering_code %in% "J9268"); jn <- det_now |> filter(triggering_code %in% "J9268")
  cohort_note <- "gantt files hold the cohort only"
  cat(sprintf("[219.5] 8b administration rows with J9268 (%s): pre-phase %s rows, %s patients, drug names %s, types %s; current %s rows, %s patients, drug names %s, types %s\n",
              cohort_note, fmt11(nrow(jp)), fmt11(n_distinct(jp$patient_id)),
              paste(unique(jp$drug_name), collapse = "/"), paste(unique(jp$treatment_type), collapse = "/"),
              fmt11(nrow(jn)), fmt11(n_distinct(jn$patient_id)),
              paste(unique(jn$drug_name), collapse = "/"), paste(unique(jn$treatment_type), collapse = "/")))
  stopifnot("a J9268 row is still labelled Pembrolizumab or Immunotherapy" =
              !any(jn$treatment_type %in% c("Immunotherapy", NEW_LABELS)) && !any(match_drug(jn$drug_name, "pembrolizumab")))
}
# Regimen labels (R/28 stage2 RDS). Column names are not probed yet: used only if all are present.
R219_5_STAGE2_POST_RDS <- Sys.getenv("R219_5_STAGE2_POST_RDS", "")
R219_5_STAGE2_PRE_RDS  <- Sys.getenv("R219_5_STAGE2_PRE_RDS", "")
if (nzchar(R219_5_STAGE2_POST_RDS) && nzchar(R219_5_STAGE2_PRE_RDS) &&
    file.exists(R219_5_STAGE2_POST_RDS) && file.exists(R219_5_STAGE2_PRE_RDS)) {
  s_post <- readRDS(R219_5_STAGE2_POST_RDS); s_pre <- readRDS(R219_5_STAGE2_PRE_RDS)
  need2 <- c("patient_id", "treatment_type", "triggering_codes", "drug_names", "regimen_label")
  if (all(need2 %in% names(s_post)) && all(need2 %in% names(s_pre))) {
    lab_tab <- function(d) { t <- table(ifelse(is.na(d$regimen_label), "(none)", d$regimen_label))
      if (!length(t)) "none" else paste0(names(t), "=", fmt11(as.integer(t)), collapse = "; ") }
    r_pre <- s_pre |> filter(has_j9268_codes(triggering_codes))
    r_now <- s_post |> filter(match_drug(drug_names, "pentostatin"))
    cat(sprintf("[219.5] 8c regimen labels, pre-phase episodes with J9268 (%s): %s\n", fmt11(nrow(r_pre)), lab_tab(r_pre)))
    cat(sprintf("[219.5] 8c regimen labels, current episodes naming Pentostatin (%s): %s\n", fmt11(nrow(r_now)), lab_tab(r_now)))
  } else {
    cat("[219.5] PENDING: stage2 RDS columns not probed; available (current): ", paste(names(s_post), collapse = ", "), "\n", sep = "")
  }
} else {
  cat("[219.5] PENDING: set R219_5_STAGE2_PRE_RDS and R219_5_STAGE2_POST_RDS for the regimen-label counts (Section 8c).\n")
}

# ---- Section 9: Chemotherapy rows identified by name (finding, not a stop) ---
# The chemotherapy extractor also captures MED_ADMIN rows by free-text name (triggering_code NAME:<drug>).
# Those rows are typed Chemotherapy and are not relabelled (relabelling only applies to rows the
# immunotherapy extractor found). Count them so the team can decide.
cat("\n[219.5] Section 9: Chemotherapy episodes whose drug_names mention one of the three drugs (finding)\n")
for (dr in names(DRUGS)) {
  m <- gantt$treatment_type == "Chemotherapy" & match_drug(gantt$drug_names, DRUGS[[dr]])
  cat(sprintf("[219.5] 9: %s: %s Chemotherapy episodes, %s patients\n", dr, fmt11(sum(m)), fmt11(n_distinct(gantt$patient_id[m]))))
}

# ---- Section 10: summary -----------------------------------------------------
cat("\n[219.5] REPORT COMPLETE\n")
cat("[219.5] Paste back: gantt loaded line, Crosswalk rows, ever_* TRUE lines, Section 6b/6c tables and PASS lines, Section 8 and 9 lines\n")
