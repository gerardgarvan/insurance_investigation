# ==============================================================================
# utils_am_audit.R -- Phase 216 (AUDIT-01..04): Analytic Manual conformance audit helpers
# ==============================================================================
# Pure helpers (no DuckDB, no file reads) used by R/216_am_conformance_audit.R.
# Static tables (rule matrix, GG tasks, ambiguities) hold the code-reading part of the
# audit. Statuses that depend on a HiPerGator count stay "Pending HiPerGator" until
# am_apply_counts() fills them from the run.
# Source of every AM text quote: AnalyticManual_2026.11.24.docx.
# Source of every line range: code read 2026-12-09 (git HEAD 15c0cec); re-check if the
# files change.
# ==============================================================================

AM_STATUS_VOCAB <- c("Confirmed", "Differs", "Not implemented", "AM ambiguous", "Blocked",
                     "Pending HiPerGator")

# Distinct-HL-diagnosis-date profile per patient (216 close-out, task 1).
# d: data frame with ID and a Date column `d`; rows with NA ID or date are ignored.
# Returns integer counts only: patients with any dated HL dx, exactly one distinct date, two or more.
am_hl_date_profile <- function(d) {
  stopifnot(is.data.frame(d), all(c("ID", "d") %in% names(d)))
  k <- d[!is.na(d$ID) & !is.na(d$d), c("ID", "d"), drop = FALSE]
  k <- k[!duplicated(k), , drop = FALSE]
  n_dates <- table(k$ID)
  list(n_ids = length(n_dates),
       n_one_date = sum(n_dates == 1L),
       n_two_plus = sum(n_dates >= 2L))
}

#' Format a count: 1-10 -> "<11", else big-mark string. NA -> NA.
am_fmt_n <- function(n) {
  vapply(n, function(x) {
    if (is.na(x)) NA_character_
    else if (x >= 1 && x <= 10) "<11"
    else format(x, big.mark = ",", scientific = FALSE, trim = TRUE)
  }, character(1))
}

#' Counts stated in the AM (or in the team notes that restate it), one row each.
#' These are the AM-side values compared with code counts; they are not used in logic.
am_stated_counts <- function() {
  tibble::tribble(
    ~count_id, ~am_value, ~rule_id,  ~what,                                                           ~stated_in,
    "C01",     8420L,     "AM-R05",  "Cohort total",                                                  "AM 2.1 header '(8420 total)'",
    "C02",     543L,      "AM-R04",  "MTX or rituximab without corresponding autoimmune dx",          "AM 2.1 Exclusion",
    "C03",     76L,       "AM-R04",  "Of the 543, ever brentuximab",                                  "AM 2.1 Exclusion",
    "C04",     14L,       "AM-R04",  "Of the 76, ABVD",                                               "AM 2.1 Exclusion",
    "C05",     16L,       "AM-R04",  "Of the 76, AVD",                                                "AM 2.1 Exclusion",
    "C06",     710L,      "AM-R03",  "Patients with HL in TR",                                        "AM 2.1 line 'Of the 710 w/ HL in TR'",
    "C07",     129L,      "AM-R03",  "TR '129 F/F' (axes unlabelled; read as TR HL FALSE / TR NHL FALSE)", "AM 2.1 Exclusion",
    "C08",     30L,       "AM-R04",  "ABVD/AVD with brentuximab (14 + 16)",                           "Team notes item 4.5 (brief); AM gives 14 and 16 separately",
    "C09",     215L,      "AM-R25",  "DEMOGRAPHIC BIRTH_DATE masked to 01JAN1900",                    "DatasetCoverPage (brief Phase C); not in AM text"
  )
}

#' One row per audited rule. Columns follow the brief. Code count / evidence are filled
#' after the HiPerGator run by am_apply_counts().
am_rule_matrix_static <- function() {
  r <- function(rule_id, domain, am_text, status, script, lines, evidence, am_count, action, owner)
    tibble::tibble(rule_id = rule_id, am_section_domain = domain, am_text = am_text,
                   status = status, script = script, line_range = lines, evidence = evidence,
                   am_count = am_count, code_count = NA_character_, action = action, owner = owner)
  dplyr::bind_rows(
    r("AM-R01", "2.1 Inclusion",
      "Two visits with HL diagnosis on two different dates [struck: ... at least 7 days apart]",
      "Differs",
      "R/utils/utils_cohort_rule.R; R/47_cancer_summary_refined.R; R/00_config.R; R/49_cancer_summary_pre_post.R",
      "28-79 (rule A); 137-156 (R/47 applies it); 785-788 (config switch); R/49 128-135 (residual 7-day span)",
      "Cohort rule matches the AM (2 distinct encounters on different dates; DISTINCT_ENC_REQUIRE_DIFF_DATES = TRUE). Residual: R/49 still restricts the cancer-summary V2 population to HL patients with a 7-day span.",
      NA_character_,
      "Decide with team whether the R/49 V2 7-day restriction stays (report only, not cohort membership). Script reports n rule A vs n with 7-day span.",
      "GG / team"),
    r("AM-R02", "2.1 Inclusion",
      "Per chemo_combos file (column B): (1) HL plan without MTX/rituximab; (2) with MTX/rituximab and matching autoimmune dx; (3) with MTX/rituximab, no autoimmune dx, and brentuximab",
      "Not implemented",
      "R/170_nhl_gantt_subsets.R; R/00_config.R",
      "R/170 173-175, 396-397, 737 (combos file joined for NHL subsets only); config 276-277 (path, tab)",
      "No cohort or inclusion step reads the chemo-combos workbook. Cohort = AM-R01 rule + TR (R/212 / R/47). Combos workbook columns now known (probe 216): sheet 'Just Chemo' = Drug.Names | Definitely.HL (column B) | Initial | Relapse | Definitely.NHL | Look.for.additional.Diagnoses | Notes; sheet 'Chemo and Cancer Dx' = patient_id | episode_number | drug_names | episode_dx_categories | Definitely.HL | Definitely.NHL | Initial | Relapse | Notes | HL.and.NHL. Value labels are not in the probe, so R/216 prints the label counts of Definitely.HL and the share of gantt drug_names found in Drug.Names; the per-path audit waits for those labels.",
      NA_character_,
      "Probe combos workbook (see 216 SUMMARY), then audit column B against code. Log as next-milestone task unless team asks sooner.",
      "GG"),
    r("AM-R02b", "2.1 Inclusion",
      "(same) 29 new chemo combination codes awaiting Sharon (AC email 12/1, follow-up 12/8)",
      "Blocked",
      "n/a", "n/a",
      "Blocked by SC: treatments for the 29 new combination codes not yet supplied.",
      NA_character_,
      "Re-audit AM-R02 when SC returns the 29 codes (follow-up phase).",
      "SC"),
    r("AM-R03", "2.1 Exclusion",
      "First look at Tumor Registry table. Include those with HL, exclude those with NHL. 129 F/F: what diagnoses do they have in TR? 11 T/F: look at dates of diagnoses.",
      "Pending HiPerGator",
      "R/utils/utils_cohort_rule.R; R/utils/utils_cancer.R; R/47_cancer_summary_refined.R",
      "87-110 (apply_cohort_rule_v315: TR-NHL-only removed, TR-HL kept); utils_cancer 240-348 (build_tr_lymphoma_flags); R/47 137-156",
      "Logic matches (TR-HL never removed; TR-NHL removed unless also TR-HL). Classification lists are the weak point: ICD_CODES$nhl_histology is UNVERIFIED (D-201-03) and 96573 is not in the HL list (Phase 217). Count evidence: TR HL x NHL crosstab.",
      "710; 129",
      "Run crosstab; Phase 217 fixes lists; AM text to name the axes (Phase 221).",
      "GG"),
    r("AM-R03b", "2.1 Exclusion",
      "11 T/F: look at dates of diagnoses.",
      "AM ambiguous",
      "R/216_am_conformance_audit.R (crosstab only)", "see crosstab sheet",
      "Axes not labelled in the AM; cell '11' may be TR HL TRUE / TR NHL FALSE or the reverse. Crosstab prints all four cells.",
      "11",
      "Team to confirm which cell the AM means; dates review is not part of Phase 216.",
      "AC / team"),
    r("AM-R04", "2.1 Exclusion",
      "Those receiving Methotrexate OR Rituximab WITHOUT a corresponding autoimmune diagnosis (543). Remove all of these. Of those, 76 ever had brentuximab. 14 of those 76 have ABVD, and 16 have AVD.",
      "AM ambiguous",
      "R/utils/utils_doi.R; R/142_gantt_180_export.R; R/00_config.R",
      "utils_doi 506-646 (build_immune_flags); R/142 655-744; config 832-870 (IMMUNE_FLAG_*)",
      "Conflicts with AM-R02 path 3 (keeps the 76). Code: immune_flag = (rituximab OR methotrexate) AND narrow immune dx list, i.e. MTX/RTX WITH a qualifying dx; it marks, never filters (2026-11-12 team decision). The AM's population (WITHOUT dx) is not a column in the Gantt. Script counts under both 'without' definitions and three cohort readings.",
      "543; 76; 14; 16",
      "Decided (GG 2026-12-18, D03 option C): flag only, remove none; this replaced 'remove all' (2026-12-10). The Phase 219.2 exclusion stays in the code behind R2192_EXCLUSION, off by default. Script still reports the counts for each reading.",
      "Team"),
    r("AM-R05", "2.1 header",
      "Current Cohort Definition (Authoritative) (8420 total)",
      "Pending HiPerGator",
      "R/212_cohort_rule_waterfall.R; R/utils/utils_cohort_rule.R",
      "212 whole script; utils_cohort_rule 87-110",
      "8,420 is an outdated figure: it was the Gantt patient count in probe 203 (7,696 old cohort + 558 treatment-only + 166 death-only). The current gantt has 9,179 patients (probe 216, 2026-12-09), equal to the v3.15 cohort count from R/212. The AM header should be updated to the current count.",
      "8,420",
      "Script reports Gantt, old-cohort and new-cohort counts and their overlaps; AM header to state which population it means.",
      "GG / AC"),
    r("AM-R06", "4 Cancer Diagnosis Date",
      "Use diagnosis date from Tumor Registry as default. Ensure using HL diagnosis date. If no diagnosis date: use first date with HL diagnosis code.",
      "Differs",
      "R/47_cancer_summary_refined.R; R/utils/utils_treatment.R",
      "R/47 168-235 (first_hl_dx_date = min of DIAGNOSIS HL date and earliest TR DATE_OF_DIAGNOSIS of ANY TR record); utils_treatment 401-430 (get_hl_any_dx_ids, DIAGNOSIS only)",
      "TR date is not restricted to the HL-histology record, so an earlier non-HL TR record can set the date. TR is not a 'default' either: the earlier of TR and DIAGNOSIS wins.",
      NA_character_,
      "Phase 219 (DX-01, DX-02). AM flag 'HL diagnosis date' goes to Phase 221 (DOC-03). D02 decided option B (GG 2026-12-18): patients whose registry birth year differs from DEMOGRAPHIC by more than one year are reported, no rule applied; they keep the registry HL date (HL_DX_DOB_CONFLICT_SWITCH off by default).",
      "GG"),
    r("AM-R07", "4 One health care system",
      "Create a binary variable indicating all care at one health system. Unresolved: Medicaid subset sensitivity; patients with all care at one source.",
      "Confirmed",
      "R/169_single_source_care.R", "54-95 (build_single_source_result)",
      "Binary single_source_care exists (R/169; probe 203 section 3). Medicaid-subset and single-source sensitivity analyses not found in R/ (grep).",
      NA_character_,
      "Log Medicaid-subset sensitivity as next-milestone task.",
      "GG"),
    r("AM-R08", "4 Brentux and Nivolumab",
      "Classify brentuximab and nivolumab with their own labels. Immunotherapy bucket for relapse: nivolumab, pembrolizumab. Remove brentuximab from immunotherapy bucket.",
      "Not implemented",
      "R/00_config.R", "866-868 (BRENTUXIMAB_DRUG); 2199 (RxNorm 1147324 -> Immunotherapy)",
      "Brentuximab still maps to Immunotherapy. A separate brentuximab drug label exists (BRENTUXIMAB_DRUG) and drives ever_brentuximab, but the treatment category is unchanged.",
      NA_character_,
      "Next-milestone task (relabel); out of scope for v3.16.",
      "GG"),
    r("AM-R09", "4 Episodes",
      "Episodes are defined as 180 days after first treatment, by treatment type (chemo, immunotherapy, SCT, Proton Therapy, Radiation).",
      "Confirmed",
      "R/26_treatment_episodes.R; R/142_gantt_180_export.R", "R/26 998-1088 (Section 5C); R/142 whole",
      "180-day gap episodes written to *_180.rds; Gantt treatment types are Chemotherapy, Immunotherapy, Proton Therapy, Radiation, SCT (probe 203 section 2).",
      NA_character_, "none", "GG"),
    r("AM-R10", "4 Source",
      "Patient counts use unique ID across sources; LNK only in demographic table.",
      "Confirmed",
      "R/191_am_verification.R", "V1_SOURCE check",
      "Phase 191 verdict S4-SRC-02 MATCH (AM-VERDICTS.md).",
      NA_character_, "none", "GG"),
    r("AM-R11", "4 Cancer Diagnosis",
      "Only counting cancer diagnoses with at least two separate encounters with a diagnosis of the same cancer type at least 7 days apart. Applies to all cancer types outside of HL/NHL.",
      "Differs",
      "R/45_cancer_summary.R; R/49_cancer_summary_pre_post.R; R/142_gantt_180_export.R",
      "R/45 256-314 (flag per ID x DX_norm x category: 2+ distinct dates and max-min >= 7 days); R/49 183-185 (filter on flag, V2); R/142 170-172 (filter on flag, then classify_codes)",
      "Re-read in follow-up. Flag is built per patient x code (DX_norm), not per cancer type, and no step excludes HL/NHL from it; R/49 and R/142 apply it to every category. AM says 'cancer type' and 'outside of HL/NHL'. Same finding as Phase 191 S4-DX-03.",
      NA_character_,
      "Team to confirm scope (code vs type; HL/NHL excluded or not).",
      "GG / team"),
    r("AM-R12", "4 Insurance",
      "Same-day hierarchy: Medicaid (incl. 93, 14, FLM) > Medicare > Private (incl. Tricare) > Other > Self-pay/Uninsured as Uninsured > missing. Gerard to confirm code matches this.",
      "Differs",
      "R/60_tiered_same_day_payer.R; R/utils/utils_payer.R; R/00_config.R",
      "R/60 92-98, 228-266, 336-340; utils_payer 158-219 (classify_payer_tier), 110-123 (CODE_TO_TIER); config 968-1032 (AMC_PAYER_LOOKUP), 1499-1508 (TIER_MAPPING)",
      "Re-read in follow-up, six steps. (1) 93/14 -> Medicaid: matches (utils_payer 196-203 row level; R/60 244-251 same day; 93 is only handled by the override, not in AMC_PAYER_LOOKUP). (2) FLM source -> Medicaid: matches same-day (R/60 249); row-level override only in R/61 and R/62 (utils_payer 207-211). (3) Tricare as Private: matches for code 311 only (config 1001); other 3xx codes fall to prefix '3' = Other govt (utils_payer 183-184). (4) Self-pay as Uninsured: differs, 81 = Self-pay and is its own tier (config 1018; TIER_MAPPING rank 6 vs Uninsured 7). (5) Order: differs, code has 8 tiers (Medicaid > Medicare > Private > Other govt > Other > Self-pay > Uninsured > Missing); AM has no Other govt and merges Self-pay with Uninsured. (6) Same-day scope: matches, one payer per ID x ADMIT_DATE, run on all encounters and on AV+TH.",
      NA_character_,
      "Answer to the AM flag goes to Phase 221 (DOC-03): confirm five tiers; AM to list Other govt and Self-pay separately or code to merge (team).",
      "GG"),
    r("AM-R13", "4 ADI",
      "Three ZIP rules: extrapolate ZIP9 to matching ZIP5 encounter; no ZIP: temporally closest ZIP9 or population-weighted ZIP5 ADI; non-matching ZIP5: population-weighted ZIP5 ADI.",
      "Differs",
      "R/utils/utils_address.R; R/116_encounter_ses_index.R; R/118_build_zip5_adi_summary.R",
      "utils_address 133-280 (get_zip9_at_date: interval, then most recent before), 321-387 (.classify_zip9_source), 467-682 (approximate_zip9: modal ZIP+4, centroid); R/116 156-191 (ZIP5 ADI join); R/118 38-112 (ZIP5 median ADI)",
      "Re-read in follow-up; changed from Confirmed (Phase 191 S4-ADI-01..05 MATCH). Patient ZIP9 is taken from address history by date (interval, else most recent before), which covers 'temporally closest ZIP9'. Differences: (a) the ZIP5 ADI fallback is the unweighted median of Atlas ZIP+4 ADI ranks (R/118 header and line 42), not population-weighted; (b) rows with no ZIP9 first get the modal ZIP+4 of the ZIP5, then a centroid ZIP9, which the AM does not describe; (c) no step compares an encounter ZIP5 with the ZIP9's ZIP5 or applies a separate non-matching-ZIP5 rule (grep of R/116, utils_address).",
      NA_character_,
      "Team to confirm: accept modal ZIP+4 / centroid tiers, or switch the ZIP5 fallback to population-weighted ADI. Goes to Phase 221 (DOC-03). V5 count check was PARTIAL in Phase 191.",
      "GG / team"),
    r("AM-R14", "4 Treatment Window",
      "End of initial treatment (five cases) and end of relapse treatment (SCT and second-line cases), each + 1 year.",
      "Not implemented",
      "none found", "n/a",
      "No code derives an end-of-treatment + 1 year treatment window or the dx-date fallbacks (grep 2026-12-09: no match for treatment-window or +1 year rules; survivorship follow-up uses other anchors). Provisional: confirm no other script defines it.",
      NA_character_,
      "Next-milestone task; team to confirm.",
      "GG"),
    r("AM-R15", "4 Initial vs. relapse",
      "Regimen change with a break of 90+ days is relapse; under 90 days is refractory.",
      "Differs",
      "R/00_config.R; R/205_lot_output.R; R/28_episode_classification.R",
      "config 4507-4509 (LOT_GAP_DAYS = 90); R/205 151; R/28 441",
      "A 90-day treatment-free gap starts a new line of therapy. No relapse / refractory labels (grep 'refractory': none in R/).",
      NA_character_,
      "Next-milestone task: add relapse vs refractory labels on line changes.",
      "GG"),
    r("AM-R16", "4 Initial vs. relapse",
      "Created any ABVD flag and any AVD flag at the patient level as well as the episode level for those episodes that include (but are not limited to) [sentence incomplete]",
      "AM ambiguous",
      "R/utils/utils_abvd_flags.R; R/142_gantt_180_export.R", "utils_abvd_flags 44-97, 107-; R/142 ever_abvd, ever_avd, abvd_episode, avd_episode",
      "Flags exist at both levels (ever_abvd, ever_avd, abvd_episode, avd_episode). The AM sentence ends mid-clause, so the episode definition cannot be checked against text.",
      NA_character_,
      "Phase 221 proposes final wording.",
      "GG"),
    r("AM-R17", "4 Death",
      "If death date is 14 days prior to last treatment encounter, ignore death. Do not use Cause of Death. Do not use NHL as cause of death to exclude patients.",
      "Differs",
      "R/utils/utils_death.R; R/142_gantt_180_export.R", "utils_death 51-95 (grace_days = 30L); R/142 364-389 (call at 382)",
      "Code ignores a death date when any recorded activity is more than 30 days after it (activity basis = last_observed, not last treatment encounter). Cause of death is not used (Phase 191 S4-DTH-04 MATCH). The AM '14 days prior' has two readings.",
      NA_character_,
      "Script counts patients under: gap >= 14, gap > 14, gap 1..14, and the code's gap > 30. Team to pick the reading.",
      "Team"),
    r("AM-R18", "4 Survivorship encounters",
      "Per-modality patient-level counts; annual and biannual rates; 100-mile x modality interaction; any-anthracycline binary and time since last anthracycline.",
      "Confirmed",
      "R/166_survivorship_modality_rates.R; R/184_modality_rate_model.R; R/187_anthracycline_exposure.R; R/188_echo_rate_since_anthracycline.R",
      "R/184 667-746 (annual, half-year rates), 846 (far x modality Wald); R/187 71, 187-190",
      "All four unresolved AM items exist in code (counts R/166; annual and half-year rates R/184; interaction R/184; any_anthracycline and years_since_last_anthracycline R/187). The AM still lists them as to do.",
      NA_character_,
      "AM to mark them done (Phase 221); 'variabledetails.xlsx needs to be completed' is an AM-side task.",
      "GG / AC"),
    r("AM-R19", "4 Distance",
      "zipcodeR distance on ZIP5 (ZIP5 from ZIP9); temporally closest ZIP when missing; 100-mile binary (Confirm with Gerard); distance vs CBC after first year still open.",
      "Differs",
      "R/utils/utils_zip_calendar.R; R/122_encounter_distance.R; R/00_config.R; R/165_distance_cbc_association.R",
      "utils_zip_calendar 174-215 (pick_best_zip), 244-282 (compute_encounter_distance, zipcodeR::zip_distance on ZIP5); R/122 351-427 (tier 2-3 fallback); config 239 (CONFIG$far_from_care_cutoff_mi = 100); R/165 60 onward",
      "Re-read in follow-up. Matches: zipcodeR distance on ZIP5, patient ZIP chosen by nearest period in time (in-range first, else smallest abs days_offset), 100-mile cutoff in config. Differs: R/122 adds tier 2 (HRSA crosswalk then zipcodeR) and tier 3 (haversine on gazetteer centroids) for zip_not_in_db rows, which the AM does not mention. Distance vs CBC analysis exists (R/165, R/179) though the AM lists it as open.",
      NA_character_,
      "Answer to AM flag 'Confirm with Gerard': code uses 100 miles. Goes to Phase 221 (DOC-03).",
      "GG"),
    r("AM-R20", "2.1 Index Date / Observation Window",
      "Index Date Definition: [blank]. Observation Window Requirements: [blank].",
      "AM ambiguous",
      "R/47_cancer_summary_refined.R; R/169_single_source_care.R", "R/47 168-235 (first_hl_dx_date); R/169 hl_anchor_date",
      "Both fields are empty in the AM; code uses first_hl_dx_date as anchor.",
      NA_character_, "Team to state index date and window; AM write-back in Phase 221.", "AC / team"),
    r("AM-R21", "2.1 Cohort question",
      "Of the 710 w/ HL in TR, how many would be correctly ID'ed by our incl./excl. rules?",
      "Pending HiPerGator",
      "R/216_am_conformance_audit.R", "TR-HL patients with rule A (DIAGNOSIS-only) in the cohort sheet",
      "Script counts TR-HL (no TR-NHL) patients who also meet the diagnosis rule A without the TR force-include.",
      "710",
      "Patient-level flag for AC is Phase 220 (HAND-02); AC owns the answer (item 4.4).",
      "AC"),
    r("AM-R22", "4 Treatment Window (unresolved)",
      "Do we need to challenge the assumption or play with sensitivity analyses for assuming people without treatment enter post-treatment versus just outside of the healthcare system?",
      "Not implemented",
      "none found", "n/a", "No sensitivity analysis on this assumption found.", NA_character_,
      "Team question; next milestone.", "Team"),
    r("AM-R23", "7 Rad onc subgroup",
      "Rad onc subgroup analysis using provider specialty: time from diagnosis to first rad onc encounter, which patients have a rad onc encounter, who goes on to treatment.",
      "Not implemented",
      "R/01_load_pcornet.R", "387-393 (PROVIDER_SPECIALTY_PRIMARY loaded)",
      "Provider specialty is loaded; no rad onc subgroup analysis script found (grep).", NA_character_,
      "Next-milestone task.", "GG"),
    r("AM-R24", "0 Front matter",
      "Date last updated: 9/3/2026",
      "AM ambiguous",
      "n/a", "n/a",
      "File is dated 2026.11.24; front matter reads 9/3/2026. Project title, grant number, data freeze and version fields are empty.",
      NA_character_, "Update in Phase 221 (append and date).", "GG"),
    r("AM-R25", "n/a (DatasetCoverPage)",
      "DEMOGRAPHIC BIRTH_DATE = 01JAN1900 if age >89 at report creation (n=215)",
      "Pending HiPerGator",
      "R/142_gantt_180_export.R", "202-205, 354 (1900 birth year -> age 90)",
      "Code treats a 1900 birth year as age 90 (a number). Count of masked BIRTH_DATE reproduced by the script. Phase 218 (D-AGE-1 closed 2026-12-10): age_from_dob() stores 90 (90 or older) for a masked birth date; ages 90-120 are capped at 90.",
      "215",
      "Phase 218 (AGE-01..06).", "GG")
  )
}

#' Every AM item assigned to Gerard or highlighted as unfinished.
am_gg_tasks <- function() {
  t <- function(task_id, rule_id, section, am_text, task, status, target_phase, owner = "GG")
    tibble::tibble(task_id = task_id, rule_id = rule_id, am_section = section,
                   am_text = am_text, task = task, status = status,
                   target_phase = target_phase, owner = owner)
  dplyr::bind_rows(
    t("T01", "AM-R12", "4 Insurance", "Gerard to confirm code matches this.",
      "Confirm same-day payer hierarchy against code; report differences (8 tiers vs 6)", "Answer drafted in rule_matrix", "221 (DOC-03)"),
    t("T02", "AM-R12", "4 Insurance", "Need to discuss dual eligibility.",
      "Discuss dual eligibility with team (code has detect_dual_eligible, R/02:113)", "Open (team)", "Next milestone", "Team"),
    t("T03", "AM-R19", "4 Distance", "Created binary option using 100mi as the cutoff. Confirm with Gerard.",
      "Confirm 100-mile cutoff: CONFIG$far_from_care_cutoff_mi = 100 (config 239)", "Answer drafted in rule_matrix", "221 (DOC-03)"),
    t("T04", "AM-R06", "4 Cancer Diagnosis Date", "Ensure using HL diagnosis date.",
      "TR default date must come from the HL record, not any TR record; D02 decided option B (2026-12-18): birth-year conflict patients also take the registry HL date (reported only)", "Open", "219 (DX-01, DX-02)"),
    t("T05", "AM-R18", "4 Survivorship", "Gerard to create a binary variable indicating any anthracycline, and then another variable of the time since last anthracycline administration.",
      "Variables exist (R/187 any_anthracycline, years_since_last_anthracycline); AM to record as done", "Done in code; AM update pending", "221"),
    t("T06", "AM-R18", "4 Survivorship", "For each screening modality, finish creating the rate at the pt level (annually and biannually).",
      "Rates exist (R/184 667-746); AM to record as done", "Done in code; AM update pending", "221"),
    t("T07", "AM-R18", "4 Survivorship", "Create an interaction term of travel time 100-mile cut-off * screening modality.",
      "Interaction exists (R/184, far x modality Wald, line 846); AM to record as done", "Done in code; AM update pending", "221"),
    t("T08", "AM-R18", "4 Survivorship", "Variabledetails.xlsx file needs to be completed.",
      "Complete variabledetails.xlsx (AM-side file; not in repo)", "Open", "Next milestone", "AC / GG"),
    t("T09", "AM-R08", "4 Brentux and Nivolumab", "Classify brentuximab and nivolumab w/ their own labels ... Remove brentuximab from immunotherapy bucket.",
      "Relabel brentuximab and nivolumab; immunotherapy bucket = nivolumab, pembrolizumab", "Open", "Next milestone"),
    t("T10", "AM-R07", "4 One health care system", "Use Medicaid subset as sensitivity analysis ... Also use patients with all care at one source.",
      "Medicaid-subset and single-source sensitivity analyses", "Open", "Next milestone"),
    t("T11", "AM-R14", "4 Treatment Window", "Need to create treatment window.",
      "Derive treatment window (end of initial and relapse treatment + 1 year)", "Open", "Next milestone"),
    t("T12", "AM-R22", "4 Treatment Window", "Do we need to challenge the assumption ... sensitivity analyses",
      "Sensitivity analysis on the no-treatment-means-post-treatment assumption", "Open (team question)", "Next milestone", "Team"),
    t("T13", "AM-R15", "4 Initial vs. relapse", "Relapse: ... break of 90+ days. Refractory: ... <90 days.",
      "Add relapse vs refractory labels on line changes", "Open", "Next milestone"),
    t("T14", "AM-R16", "4 Initial vs. relapse", "Created any ABVD flag and any AVD flag ... (sentence incomplete)",
      "Propose final wording", "Open", "221 (DOC-01)"),
    t("T15", "AM-R02", "2.1 Inclusion", "Per chemo_combos file from Sharon (column B) ...",
      "Audit column B against code; 29 new codes await SC", "Blocked by SC", "Follow-up phase", "SC"),
    t("T16", "AM-R03", "2.1 Exclusion", "129 F/F: what diagnoses do they have in TR? 11 T/F: look at dates of diagnoses.",
      "Map diagnoses of the 129 (frequency table + internal patient file); dates review for the 11", "Open", "217 (TR-04)"),
    t("T17", "AM-R04", "2.1 Exclusion", "Remove all of these (543).",
      "Report counts per reading; team decides (KP-1)", "Decided 2026-12-18 (D03 option C): flag only, nobody removed; exclusion switch R2192_EXCLUSION off by default", "Team"),
    t("T18", "AM-R21", "2.1 Cohort", "Of the 710 w/ HL in TR, how many would be correctly ID'ed by our incl./excl. rules?",
      "Supply per-patient flag to AC", "AC item 4.4; support in 220 (HAND-02)", "220", "AC"),
    t("T19", "AM-R20", "2.1 Index Date", "Index Date Definition / Observation Window Requirements (blank)",
      "State index date and observation window", "Open", "Next milestone", "AC / team"),
    t("T20", "AM-R23", "7 Rad onc subgroup", "Rad onc subgroup analysis",
      "Time from dx to first rad onc encounter etc.", "Open", "Next milestone"),
    t("T21", "AM-R24", "0 Front matter", "Date last updated: 9/3/2026", "Update front matter fields", "Open", "221"),
    t("T22", "AM-R05", "2.1 header", "(8420 total)", "State which population 8,420 refers to", "Open", "221"),
    t("T23", "AM-R25", "n/a", "DOB masking (n=215)", "Single DOB source and >89 category", "Open", "218")
  )
}

#' AM wording that cannot be mapped to one code behavior. Counts per option are filled
#' by am_apply_counts() from the run.
am_ambiguities_static <- function() {
  a <- function(amb_id, rule_id, am_text, option, meaning, count_key)
    tibble::tibble(amb_id = amb_id, rule_id = rule_id, am_text = am_text, option = option,
                   meaning = meaning, count_key = count_key, count = NA_character_)
  dplyr::bind_rows(
    a("A01", "AM-R04", "Remove all of these (543) vs path 3 keeps those with brentuximab (76)",
      "code", "immune_flag marks only; nobody removed (2026-11-12 decision; D03 option C, 2026-12-18: current rule, exclusion switch off)", "r04_code_remaining"),
    a("A01", "AM-R04", "", "all", "Remove every MTX/RTX patient without a corresponding dx (former D03 option A, 2026-12-10; now only with R2192_EXCLUSION=on)", "r04_all_remaining"),
    a("A01", "AM-R04", "", "keep_bv", "Remove MTX/RTX without dx unless ever brentuximab (path 3)", "r04_keepbv_remaining"),
    a("A02", "AM-R04", "'corresponding autoimmune diagnosis'",
      "broad", "has_autoimmune_dx (AUTOIMMUNE_DX_CODES, broad list)", "r04_without_broad"),
    a("A02", "AM-R04", "", "narrow", "immune_flag dx list (13 codes, narrower)", "r04_without_narrow"),
    a("A03", "AM-R05", "8420 total",
      "gantt", "Patients in output/gantt_episodes_180.csv", "r05_gantt"),
    a("A03", "AM-R05", "", "old_cohort", "Pinned pre-v3.15 confirmed cohort", "r05_old"),
    a("A03", "AM-R05", "", "new_cohort", "v3.15 rule recomputed (R/212 steps)", "r05_new"),
    a("A04", "AM-R17", "death date is 14 days prior to last treatment encounter",
      "ge14", "ignore death when gap (last activity - death) >= 14 days", "r17_ge14"),
    a("A04", "AM-R17", "", "gt14", "ignore death when gap > 14 days", "r17_gt14"),
    a("A04", "AM-R17", "", "within14", "ignore death when gap is 1..14 days (death shortly before last activity)", "r17_within14"),
    a("A04", "AM-R17", "", "code_gt30", "code today: ignore death when gap > 30 days (grace_days = 30)", "r17_gt30"),
    a("A05", "AM-R03", "129 F/F; 11 T/F", "crosstab", "TR HL x TR NHL, four cells plus not-in-TR", "r03_crosstab"),
    a("A06", "AM-R16", "...for those episodes that include (but are not limited to)",
      "incomplete", "Sentence ends mid-clause; final wording proposed in Phase 221", NA_character_),
    a("A07", "AM-R11", "same cancer type", "type vs code",
      "Code applies the 7-day rule per cancer_code; AM says cancer type; HL/NHL excluded in AM", NA_character_),
    a("A08", "AM-R12", "Self-pay/Uninsured as Uninsured; Other",
      "tiers", "AM 6 tiers vs code 8 tiers (Other govt, Self-pay separate)", NA_character_)
  )
}

#' Cohort readings for AM-R04 on a patient-level table.
#' @param pt tibble with logical columns: in_scope, drug_mtx_rtx, has_dx_broad, immune_flag,
#'   ever_bv, ever_abvd, ever_avd (one row per patient). NA is treated as FALSE.
#' @return named list of integer counts (keys used by am_ambiguities_static).
am_immune_readings <- function(pt) {
  need <- c("in_scope", "drug_mtx_rtx", "has_dx_broad", "immune_flag", "ever_bv", "ever_abvd", "ever_avd")
  stopifnot(is.data.frame(pt), all(need %in% names(pt)))
  for (nm in need) pt[[nm]] <- dplyr::coalesce(as.logical(pt[[nm]]), FALSE)
  s <- pt[pt$in_scope, , drop = FALSE]
  wo_broad  <- s$drug_mtx_rtx & !s$has_dx_broad
  wo_narrow <- s$drug_mtx_rtx & !s$immune_flag
  pick <- function(w) list(
    without = sum(w), bv = sum(w & s$ever_bv),
    bv_abvd = sum(w & s$ever_bv & s$ever_abvd), bv_avd = sum(w & s$ever_bv & s$ever_avd),
    bv_abvd_or_avd = sum(w & s$ever_bv & (s$ever_abvd | s$ever_avd)))
  b <- pick(wo_broad); n <- pick(wo_narrow)
  list(
    n_in_scope = nrow(s),
    r04_without_broad = b$without, r04_bv_broad = b$bv, r04_bv_abvd_broad = b$bv_abvd,
    r04_bv_avd_broad = b$bv_avd, r04_bv_abvd_or_avd_broad = b$bv_abvd_or_avd,
    r04_without_narrow = n$without, r04_bv_narrow = n$bv, r04_bv_abvd_narrow = n$bv_abvd,
    r04_bv_avd_narrow = n$bv_avd, r04_bv_abvd_or_avd_narrow = n$bv_abvd_or_avd,
    # cohort remaining under each reading (broad definition of 'corresponding dx')
    r04_code_remaining    = nrow(s),
    r04_all_remaining     = nrow(s) - b$without,
    r04_keepbv_remaining  = nrow(s) - (b$without - b$bv),
    r04_n_immune_flag     = sum(s$immune_flag),
    r04_n_drug            = sum(s$drug_mtx_rtx)
  )
}

#' Death-date readings for AM-R17.
#' @param gap_days integer vector, one per patient with a death date:
#'   (last activity date - death date) in days. Positive = activity after death.
am_death_gap_readings <- function(gap_days) {
  g <- gap_days[!is.na(gap_days)]
  list(r17_n_with_death = length(g),
       r17_ge14 = sum(g >= 14), r17_gt14 = sum(g > 14),
       r17_within14 = sum(g >= 1 & g <= 14), r17_gt30 = sum(g > 30),
       r17_any_after = sum(g > 0))
}

#' TR HL x NHL crosstab from a flags tibble (columns tr_hl_dx, tr_nhl_dx; NA = not in TR).
#' Returns one row per combination with raw n and displayed n.
am_tr_crosstab <- function(flags) {
  stopifnot(is.data.frame(flags), all(c("tr_hl_dx", "tr_nhl_dx") %in% names(flags)))
  lab <- function(x) ifelse(is.na(x), "NA (not in TR)", ifelse(x, "TRUE", "FALSE"))
  d <- flags |>
    dplyr::transmute(`TR HL` = lab(as.logical(tr_hl_dx)), `TR NHL` = lab(as.logical(tr_nhl_dx))) |>
    dplyr::count(`TR HL`, `TR NHL`, name = "n")
  d$n_display <- am_fmt_n(d$n)
  d
}

#' Fill code_count / evidence in a rule matrix, and counts in the ambiguity table.
#' @param rm rule matrix from am_rule_matrix_static()
#' @param code_counts named list: rule_id -> list(code_count = chr, evidence = chr, status = chr optional)
am_apply_counts <- function(rm, code_counts) {
  for (id in names(code_counts)) {
    i <- which(rm$rule_id == id)
    if (length(i) != 1L) stop("am_apply_counts: rule not found or duplicated: ", id)
    cc <- code_counts[[id]]
    if (!is.null(cc$code_count)) rm$code_count[i] <- cc$code_count
    if (!is.null(cc$evidence))   rm$evidence[i]   <- paste(rm$evidence[i], cc$evidence)
    if (!is.null(cc$status)) {
      if (!cc$status %in% AM_STATUS_VOCAB) stop("am_apply_counts: bad status ", cc$status)
      rm$status[i] <- cc$status
    }
  }
  rm
}

am_fill_ambiguity_counts <- function(amb, counts) {
  for (i in seq_len(nrow(amb))) {
    k <- amb$count_key[i]
    if (!is.na(k) && !is.null(counts[[k]]) && !is.data.frame(counts[[k]]) && length(counts[[k]]) == 1L)
      amb$count[i] <- am_fmt_n(counts[[k]])
  }
  amb$count_key <- NULL
  amb
}

#' Write the audit workbook. KEY is the first sheet; UF blue headers, orange KEY header.
am_write_workbook <- function(sheets, path) {
  stopifnot(names(sheets)[1] == "KEY")
  wb <- openxlsx::createWorkbook()
  hdr <- openxlsx::createStyle(fontName = "Arial", fontSize = 10, fontColour = "#FFFFFF",
                               fgFill = "#0021A5", textDecoration = "bold")
  acc <- openxlsx::createStyle(fontName = "Arial", fontSize = 10, fontColour = "#FFFFFF",
                               fgFill = "#FA4616", textDecoration = "bold")
  wrap <- openxlsx::createStyle(wrapText = TRUE, valign = "top")
  for (nm in names(sheets)) {
    openxlsx::addWorksheet(wb, nm)
    openxlsx::writeData(wb, nm, as.data.frame(sheets[[nm]]), headerStyle = hdr)
    openxlsx::setColWidths(wb, nm, cols = seq_len(ncol(sheets[[nm]])), widths = 28)
    if (nrow(sheets[[nm]]) > 0)
      openxlsx::addStyle(wb, nm, wrap, rows = 2:(nrow(sheets[[nm]]) + 1),
                         cols = seq_len(ncol(sheets[[nm]])), gridExpand = TRUE)
  }
  openxlsx::addStyle(wb, "KEY", acc, rows = 1, cols = 1)
  openxlsx::saveWorkbook(wb, path, overwrite = TRUE)
  invisible(path)
}
