# PCORnet Payer Variable Investigation (R Pipeline)

## What This Is

A standalone R-based exploration pipeline that loads raw PCORnet CDM CSV files for a Hodgkin Lymphoma cohort (OneFlorida+), builds a filtered cohort using human-readable named predicates, extracts treatment episodes with encounter-level cancer linkage and regimen identification, and produces payer-stratified analyses. Runs on RStudio on HiPerGator (production) and locally on Windows (testing with synthetic fixtures).

## Core Value

A working cohort filter chain that reads like a clinical protocol — with logged attrition at every step and clear payer-stratified visualizations showing how patients flow from enrollment through diagnosis to treatment.

## Current Milestone: v3.17 Decision support: insurance tiers and ADI fallback (D07 to D10)

**Goal:** Give the team the numbers to decide D07 (self-pay tier), D08 (Other government), D09 (Tricare codes) and D10 (ADI 5-digit fallback). Read-only; no option implemented, no default changed. Brief phases A-C = roadmap phases 222-224. Brief: `.planning/prompts/MILESTONE_decision_support_d07_d10.md`.

### Concurrent milestone (active): v3.16 Analytic Manual Conformance, Tumor Registry Diagnosis and Age Rules

**Goal:** Confirm rule by rule that the code matches the Analytic Manual and extract every open GG task; correct TR HL/NHL classification so no TR HL patient is excluded; fix the DOB source and apply >89 masking consistently; write it all back into the AM.

**Target features (brief phases A-F = roadmap phases 216-221):**
- AM rule audit workbook `am_conformance` with rule_matrix, gg_tasks, am_ambiguities; read-only (Phase 216)
- TR histology classification fixes (96573, 9650-9667), code-level table, 129-patient mapping (Phase 217)
- DEMOGRAPHIC.BIRTH_DATE as single DOB source, `dob_masked`, age category with ">89" (Phase 218)
- HL diagnosis date rule, TR-HL never excluded, chemo-path guard, old-vs-new waterfall (Phase 219)
- Backed-up chain rerun and AC hand-off columns and cover note (Phase 220)
- AM write-back (append and date only), REFERENCE_MANUAL regeneration, registration (Phase 221)

**Open decisions (team owns; milestone reports counts only):** D-AGE-1 and known points KP-1..KP-6; see `.planning/REQUIREMENTS.md`. Brief: `.planning/prompts/MILESTONE_am_conformance_tr_dx.md`.

**Out of scope:** AC's master ID list and counts for items 4.4/4.5; filling in the 29 new chemo combination codes (SC); deciding the 129-patient fate, the AM-R04 conflict, or D-AGE-1.

### Previous milestone (complete 2026-11-17): v3.15 ABVD/AVD Flag Simplification and Cohort Rule Change

**Goal:** Replace abvd_class-derived ABVD flags with drug-composition TRUE/FALSE flags (abvd_episode, avd_episode; patient ever_abvd, ever_avd); change the cohort rule (drop 7-day HL confirmation; >=2 HL dx on distinct encounters; always include TR-HL; exclude TR-NHL unless TR-HL); rerun the chain on HiPerGator.

**Target features:**
- Episode and patient ABVD/AVD flags, mutual exclusion asserted, ever_abvd_plus deprecated (Phase 210)
- Before/after ABVD impact table reconciled with R/209 (Phase 211)
- New cohort rule with old-vs-new waterfall by site (Phase 212)
- Backed-up chain rerun and R/88 update (Phase 213)

**Note:** v3.14 (phases 202-205) is still open (205 candidate not shipped). v3.15 phases start at 210 because R/206-R/209 scripts exist outside ROADMAP numbering. v3.15 deliberately changes cohort membership, which v3.14 prohibited.

### Previous milestone (still open): v3.14 HL Treatment Detection Quality

**Goal:** Validate pipeline treatment-capture sensitivity against the tumor registry, characterize confirmed-cohort patients with no captured treatment, close the MED_ADMIN name-based capture gap in R/26, and replace R/28 regimen_label with a date-level regimen + line-of-therapy engine covering all treatment types.

**Target features:**
- TR sensitivity analysis: inventory TR1/TR2/TR3 first-course treatment fields; compare registry "treatment given" + dates vs Gantt pipeline capture by SOURCE and diagnosis year (Phase 202)
- No-treatment characterization: 3,246 confirmed-cohort patients with HL dx but zero treatment vs 4,450 treated; propose "treatment observable" eligibility rule as team decision (Phase 203)
- MED_ADMIN name-based capture: add RAW_MEDADMIN_MED_NAME matching alongside code-based capture in R/26; rerun R/26→R/28→R/29→R/52→R/142 with before/after counts (Phase 204)
- Regimen + line-of-therapy engine: regimen dict in config covering all treatment types; replace R/28 regimen_label and Phase 201 relabel block in R/142; LOT counter (Phase 205)

## Requirements

### Validated

- [x] Load PCORnet CDM CSV tables from HiPerGator with correct data types — v1.0 Phase 1
- [x] Multi-format date parsing for PCORnet data — v1.0 Phase 1
- [x] Attrition logging infrastructure — v1.0 Phase 1
- [x] Harmonize payer variables into 9 categories matching Python pipeline — v1.0 Phase 2
- [x] Dual-eligible detection (Medicare+Medicaid) — v1.0 Phase 2
- [x] ICD code normalization and HL diagnosis matching (149 codes) — v1.0 Phase 2
- [x] Named predicate cohort filter chain (has_*, with_*, exclude_*) — v1.0 Phase 3
- [x] Automatic attrition logging at every filter step — v1.0 Phase 3
- [x] HL_SOURCE tracking (DIAGNOSIS, TR, Both) with Neither exclusion — v1.0 Phase 6
- [x] Treatment-anchored payer mode (+/-30 day window) — v1.0 Phase 8
- [x] Expanded treatment detection (7 source types) — v1.0 Phase 9
- [x] Surveillance modality + survivorship encounter detection — v1.0 Phase 10
- [x] Auto-generated variable documentation (.md + .docx) — v1.0 Phase 10
- [x] PPTX presentation with glossary, footnotes, encounter analysis — v1.0 Phases 11-12
- [x] RDS caching with FORCE_RELOAD and time-savings logging — v1.1 Phase 15
- [x] Cohort + output snapshots as .rds files — v1.1 Phase 16
- [x] 1900 sentinel date filtering + stacked histograms — v1.1 Phase 17
- [x] DuckDB ingest with atomic write and round-trip verification — v1.3 Phase 29
- [x] Backend abstraction layer (get_pcornet_table dispatcher) — v1.3 Phase 30
- [x] Cohort pipeline DuckDB migration with parity testing — v1.3 Phase 31
- [x] Diagnostic scripts DuckDB migration + speedup report — v1.3 Phase 32
- [x] AV+TH multi-source overlap detection (R/33) — v1.4 Phase 33
- [x] AV+TH overlap classification (Identical/Partial/Distinct, R/34) — v1.4 Phase 33
- [x] Payer code frequency analysis with xlsx cross-reference (R/35) — v1.5 Phase 34
- [x] Tiered same-day payer resolution with Amy Crisp hierarchy (R/36) — v1.5 Phase 35
- [x] AMC 8-category centralized payer mapping in R/00_config.R — v1.5 Phase 36
- [x] 8-tier resolution hierarchy with distinct Other govt tier — v1.5 Phase 37
- [x] Encounter-level cancer category linkage replacing patient-level join — v1.8 Phase 61
- [x] HL flag on encounter, not patient — v1.8 Phase 61
- [x] Drop ICD diagnosis codes from SCT detection — v1.8 Phase 60
- [x] First-line therapy regimen labeling (ABVD, BV+AVD, Nivo+AVD) for adults 21+ — v1.8 Phase 61/62
- [x] Death date analysis table — v1.8 Phase 62
- [x] New Gantt output files preserving existing versions — v1.8 Phase 63
- [x] Renumber all R scripts sequentially in logical execution order — v2.0 Phase 66
- [x] Update all cross-references (source() calls, comments, docs) to match new numbering — v2.0 Phase 66
- [x] Add section header comments and key-logic comments to every script — v2.0 Phase 69
- [x] Create full reference manual for the pipeline — v2.0 Phase 74
- [x] Auto-format all R scripts with styler tidyverse style — v2.0 Phase 70
- [x] Configure lintr with project .lintr file and fix violations — v2.0 Phases 70-71
- [x] Add input validation (checkmate assert_file_exists) before each script — v2.0 Phase 72
- [x] Add defensive checks (type/structure, row-count assertions) — v2.0 Phase 72
- [x] Create smoke test script to verify pipeline integrity — v2.0 Phases 66-74
- [x] Consolidate duplicated lookup tables to R/00_config.R — v2.0 Phase 73
- [x] Extract repeated code patterns into shared utility functions — v2.0 Phase 73
- [x] Fix cancer_summary_table_pre_post to require 7-day gap for ALL cancer categories — v2.1 Phase 77
- [x] Break out NLPHL (C81.0 / 201.4x) from Hodgkin Lymphoma as distinct cancer category — v2.1 Phase 75/77
- [x] Drop all treatment data sourced from tumor registry — v2.1 Phase 76
- [x] Include cause of death in outputs — v2.1 Phase 75/78
- [x] Cancer_category and triggering code description per episode — v2.1 Phase 78
- [x] Environment auto-detection (local Windows vs HiPerGator Linux) — v2.2 Phase 83
- [x] Hand-crafted test fixtures (20 patients, 11 edge cases, 15 CDM tables) — v2.2 Phase 84
- [x] DuckDB integration validation and end-to-end local test runner — v2.2 Phase 85
- [x] All new/modified scripts follow v2.0 quality standards — v2.2 Phase 86
- [x] Unified ICD-9/ICD-10 cancer code handling via shared utils_cancer.R — v2.2 Phase 87
- [x] Instance-level drug grouping tables with human-readable names (R/57) — v2.2 Phase 88
- [x] Episode vs encounter grain labeling for drug grouping outputs — v2.2 Phase 89
- [x] Broadened drug grouping output with cancer_linked flag and dual-output (all encounters + linked-only) — v3.1 Phase 101
- [x] SCT code 0362 investigation (overlap rate with standard SCT codes) — v2.1 Phase 79
- [x] Replaced-by code verification (pairwise + chain analysis) — v2.1 Phase 79
- [x] Drug grouping summary tables (sub-category + encounter treatment) — v2.1 Phases 79/81/82
- [x] Remove 5 false-positive SCT codes from treatment detection — v2.3 Phase 90
- [x] F/S/E/N treatment line labels per code in Gantt output — v2.3 Phase 91
- [x] Medication names (human-readable) in Gantt output — v2.3 Phase 91
- [x] Code Type column (RXNORM, CPT/HCPCS, ICD-10-CM) in Gantt output — v2.3 Phase 91
- [x] Source Table column (PRESCRIBING, PROCEDURES, DIAGNOSIS) in Gantt output — v2.3 Phase 91
- [x] SCT conditioning / immunotherapy cross-use flags in Gantt output — v2.3 Phase 91
- [x] Flag questionable immunotherapy codes (vitamin combos, CAR-T classification) — v2.3 Phase 93
- [x] Proton Therapy as distinct treatment category from Radiation (4 CPT codes split) — v2.3 Phase 94
- [x] data.table infrastructure with conversion helpers and 6 keyed lookup tables — v3.0 Phase 95
- [x] classify_payer_tier_dt() data.table variant with output parity — v3.0 Phase 96
- [x] R/60 same-day payer resolution migrated to data.table — v3.0 Phase 97
- [x] R/28 episode classification lookups replaced with keyed joins — v3.0 Phase 98
- [x] Gantt v1/v2 consolidation with dynamic schema verification — v3.0 Phase 99
- [x] Curated rituximab + methotrexate non-malignant ICD-9/ICD-10 code set centralized in R/00_config.R (DOI_CODE_MAP + DOI_CODE_TIER + drug/window constants) + tested utils_doi.R matching layer — v3.3 Phase 127
- [x] Diagnosis-of-interest classification flag/category (patient + encounter level), non-overlapping with cancer categories (R/111: DuckDB prefix-pushdown DIAGNOSIS pull, mutual-exclusivity hard-stop, L10.81 paraneoplastic_flag, doi_encounters.rds + doi_patients.rds) — v3.3 Phase 128
- [x] Treatment-attribution linkage (rituximab/MTX administration ↔ non-malignant diagnosis, temporal window) — two-tier join (ENCOUNTERID direct → ±90-day PATID window via DOI_ATTRIBUTION_WINDOW_DAYS), three-state likely_non_lymphoma_directed flag (NA never coerced to FALSE), attribution_method column — v3.3 Phase 129
- [x] Standalone Tableau-ready diagnosis-of-interest prevalence + drug co-occurrence table/report (R/112: 4-sheet doi_attribution_report.xlsx — Patient Prevalence, Encounter Co-occurrence, Drug×DoI Summary, Metadata with ±30/±90/±180 sensitivity; RAW counts + internal-only note per D-07/D-01, co-occurrence language enforced, CAVEATS footnote on every sheet) — v3.3 Phase 129
- [x] ACC-01/02/03/04: Encounter-level `far_from_care_100mi` (km→miles, CONFIG cutoff); Rao-Scott methods memo; cluster-adjusted chi-square (encounter-level, clustered on patient ID); suppressed counts + QC exclusion report — v3.7 Phase 165 (OR=0.553, p=6.8e-13)
- [x] SRATE-01/02/03/04: Modality rate audit; per-patient survivorship rates table; time from last anthracycline dose to first echo with cumulative incidence at 1/2/5 years; echo rate per person-year — v3.7 Phase 166
- [x] SRC-01/02/03: Binary `single_source_care` (whole-record + post-anchor) from ENCOUNTER.SOURCE only; NA-SOURCE flagged in QC; `single_source_care_post = NA` for no-anchor or zero-post-encounter patients — v3.7 Phase 167
- [x] NHLSUB-01/02/03/04: NHL-only (849 patients) and HL+NHL (176 patients, 0 overlap) subsets of gantt_episodes_180 joined to chemo-combos columns E-J at treatment-period grain; QC of unmatched IDs and group overlap — v3.7 Phase 168
- [x] REG-37-01/SMOKE-37-01/RUN-37-01: All v3.7 scripts registered in R/39 and SCRIPT_INDEX; R/88 smoke checks; HiPerGator run with four workbooks dated 20261008 — v3.7 Phase 169
- [x] RFSH-01: R/147 fail-safe verify harness (`verify_vs_1006.R`): pinned-path PASS/FAIL design (sink-first, no stop(), OVERALL always written, exit 0/1); SMOKE-163-01 (Section 15as) in R/88; `147_verify_last_pass.txt` pointer for downstream gating; 14/14 truths HiPerGator-confirmed — v3.8 Phase 170
- [x] RFSH-02: Survivorship workbooks (R/166/R/167/R/168) refreshed from Phase 163-corrected R/147 output; primary-tier clinical results identical to 10-08 workbook; R/171 verify script with provenance check — v3.8 Phase 171
- [x] RFSH-03: Phase 164 doxorubicin rename confirmed in both 90-day and 180-day Gantt outputs (0 liposomal rows, 2384/2384 patient count preserved); R/170 NHL subsets unchanged (2615/592 episode-tab rows, 849/1261/176 group counts); `_PINNED` snapshot protection in R/00_config.R — v3.8 Phase 172
- [x] DOI-REG-01/02/03: R/111 and R/112 registered in R/39 (L217/L218, dependency order) and SCRIPT_INDEX (L157/L158); Section 15w (SMOKE-130-01) in R/88; HiPerGator runtime confirmed — 920 checks PASS, 32,249 DoI encounters — v3.8 Phase 173
- [x] FIX-01: R/147_verify_vs_1006.R quit() guarded with `!interactive()`; "Confirmed-cohort N" and QC label lookups use exact-match (`==` / `fixed = TRUE`) — v3.10 Phase 178
- [x] FIX-02: R/122 workbook KEY note added — temporal ZIP match fills 0 encounters (patient_zip_missing patients are UNREACHABLE_NO_ZIP9 or absent from R/121) — v3.10 Phase 178
- [x] MISS-01/02/03: R/180_cbc_missing_capture.R breakdowns missing-exposure patients into 6 reason groups; bounding ORs (far=1: 0.776, far=0: 0.872) both same side as primary 0.845 → limitation row added to R/179 KEY — v3.10 Phase 180
- [x] MISS-04: CBC capture check — OR moves toward 1 (37.4% shrinkage, ≥25% threshold) when restricted to patient-years with ≥1 in-system non-CBC lab → consistent with out-of-system care; reported to Amy/Erin with D-165-01 — v3.10 Phase 180
- [x] RATE-01/02/03: Annual and biannual (6-month) survivorship rates per modality stacked into one team-facing table (one row per modality × far × window × half); annual values carried verbatim from R/184 (112 cells, 0 drift); complementary suppression applied (Secondary: 1 event/rate cell changed); KEY leftmost; UF colours — v3.12 Phase 186
- [x] ANTH-01/02/03: Anthracycline exposure variables (any_anthracycline, last_anthracycline_date, years_since_last_anthracycline) for all cohort patients; doxorubicin liposomal collapsed per Phase 164; mitoxantrone excluded (D-187-02); patient-grain RDS in output/internal/ only; aggregate summary in output/ — v3.12 Phase 187
- [x] ECHO-01/02: Echo rate since last anthracycline = 0.2501/py among any_anthracycline patients; echoes on/before last dose counted separately; reconciliation vs Phase 166 first-vs-last anchoring: delta = 0 — v3.12 Phase 188
- [x] COMM-01: Script-generated NHL subset explainer (R/189_nhl_explainer.R); NHL-only (849 patients), HL+NHL (176 patients, 0 overlap), Chemo_combos columns E–J explained; HIPAA suppression applied — v3.12 Phase 189
- [x] REG-01: All Phase 185–189 scripts registered in R/39, R/SCRIPT_INDEX.md, R/88 Sections 15av–15az; R/88 ALL CHECKS PASSED 2026-10-23 — v3.12 Phase 189

## Carry-Forward Backlog

- D-165-01: Amy/Erin confirmation of primary analysis method (patient-level Fisher vs Rao-Scott)
- Phase 168: Team review of NHL Gantt episode subsets
- D-09 capture finding (Phase 180): OR moves toward 1 (37.4%) when restricted to patients with ≥1 in-system lab — consistent with out-of-system care; to be reported to Amy/Erin with D-165-01

### Active

#### v3.4 R Pipeline Code Review Remediation (open — v3.4/v3.3 stalled)

#### v3.4 R Pipeline Code Review Remediation
- [ ] Fix 8 critical/high-severity findings (crashers, wrong published numbers, inert SCT feature, silent DB-promotion bug, empty reference manual, wrong age-at-episode)
- [x] Standardize 8 cross-cutting patterns (A-H) at the shared-helper layer — Phase 135 (PATTERN-A R/23 deferred: pre-aggregated RDS has no raw PATID; upstream fix needed in Phase 39/40)
- [ ] Confirm 2 loose ends (suppress_small/clean_multi_value/union_field location; date_range_max vs. extract-date cutoff)
- [x] Ingest integrity and honest tests — R/03 abort-on-partial-failure, R/81 type-coercion removed, R/82 5-script benchmark, R/88 skip counter + cause_of_death guard, R/96 FLM fixture, R/98 independent baseline — Phase 134

#### v3.3 Rituximab/Methotrexate-Associated Diagnoses of Interest (closed — v3.8 Phase 173)
- [x] Smoke-test coverage + SCRIPT_INDEX / R/39 registration for new scripts — Phase 173

#### v3.2 Meeting Gap Resolution Report

- [x] Radiation before HL diagnosis investigation — flag/quantify treatments occurring before first HL dx date — v3.2 Phase 104
- [x] HL+NHL code overlap validation report — focused analysis of ~4,000/8,000 dual-code patients — v3.2 Phase 105
- [x] "Ethna" immunotherapy code investigation — verify/correct classification — v3.2 Phase 105
- [x] Organ transplant code verification — cross-check line 11 inclusion — v3.2 Phase 105
- [x] SCT codes above line 22 verification — validate patient data and appropriateness — v3.2 Phase 105
- [x] Secondary malignancy table — 7-day gap criterion, population-based columns — v3.2 Phase 104
- [x] TABLE 1: Encounter ID → all cancer diagnosis codes (Tableau-ready) — v3.2 Phase 106
- [x] TABLE 2: Chemo drugs by class/category + cancer codes (Tableau-ready) — v3.2 Phase 106
- [x] TABLE 2 date-grain collapse: per-patient+date agents string with merged cancer codes — v3.2 Phase 111
- [x] Temporal cancer diagnosis enrichment in Gantt episodes (+/-30 day buffer) — v3.2 Phase 112
- [x] Universal ascending alphabetical sort on all multi-value fields — v3.2 Phase 112
- [x] Drug name consistency remediation — MEDICATION_LOOKUP centralized, blank fills, 5-source precedence, audit xlsx — v3.2 Phase 114
- [x] MED_ADMIN/DISPENSING chemo-detection gap fix (RXNORM_CUI mismatch + NDC→RxNorm crosswalk) — v3.2 Phase 122
- [x] Fix-impact before/after diff + unmatched-NDC audit (R/109, 9-sheet xlsx) — v3.2 Phase 123
- [x] Integrate MED_ADMIN/DISPENSING chemo into all downstream outputs — episodes/Gantt/timing/regimens/payer/cohort regenerated with source-provenance labeling (source_hints → DISPENSING/MED_ADMIN + code_type NDC), canonical drug names across all outputs, output-level before/after report (R/110) — v3.2 Phase 124
- [x] RMarkdown gap resolution report compiling all investigation findings — v3.2 Phase 107 (structural; HTML render deferred to HiPerGator)
- [x] Update meeting notes to mark resolved gaps and remove stale items — v3.2 Phase 107

#### v3.0 Remaining

- [x] Smoke test R/88 passes with all existing sections after v3.0 optimization (VALID-01) — v3.2 Phases 125-126 (Section 15o Check 6 DEATH_CAUSE guard fixed; stale episode_classification_audit.xlsx regenerated; R/88 exit 0 confirmed on HiPerGator)

### Out of Scope

- Statistical modeling / regression — exploration only
- Payer x treatment initiation timing analysis — v2
- Payer x diagnosis timing analysis — v2
- Replicating Python pipeline's data cleaning — R pipeline applies its own filter chain
- Publication-ready figure formatting — exploratory quality is sufficient
- PREFIX_MAP centralization to R/00_config.R — moved to Active for v2.0 (DRY-01)
- Stanford V / BEACOPP regimen identification — only 3 regimens (ABVD, BV+AVD, Nivo+AVD) cover ~95% of adult first-line
- Pediatric protocols (age <21) — adult protocols only for v1.x
- Multi-line therapy sequencing — requires episode boundary formalization first
- Insurance category consolidation (self-pay+uninsured, other govt+other merge) — superseded by AMC 8-category framework

## Last Shipped: v3.12 Team To-Do Close-out (2026-10-27)

Phases 185–189 (5 phases, 12 plans). R/184 formally closed on HiPerGator; per-modality survivorship rates at annual and biannual (6-month) windows in one team-facing table; anthracycline exposure variables (any_anthracycline, last_anthracycline_date, years_since_last_anthracycline) for all cohort patients; echo rate since last anthracycline = 0.2501/py with Phase 166 reconciliation; NHL subset explainer generated; all Phase 185–189 scripts registered; R/88 ALL CHECKS PASSED 2026-10-23.

## Prior Shipped: v3.11 CBC Team Deliverable, Distance Completeness, Survivorship Modeling (2026-10-17)

Phases 181–184 (5 phases incl. 182.1). Patient-level prior-year CBC × far-from-care 2×2 (OR 0.833, p=0.071); tier-1 facility ZIP fill wired into R/122; ZIP→ZCTA crosswalk fallback; MICE sensitivity (pooled ORs 0.842/0.834, FMI 0.049/0.160); R/184 modality rate model written and bug-fixed (HiPerGator checkpoint pending, carried to Phase 185).

## Prior Shipped: v3.10 Distance Missingness & Script Fixes (2026-10-13)

R/179 patient-year CBC analysis confirmed Phase 165 OR (0.845) robust to how missing-exposure patients are classified (both bounded ORs same side). R/180 capture check: OR moves 37.4% toward 1 when restricted to patient-years with in-system lab activity — consistent with out-of-system CBC receipt. D-05 limitation row added to R/179 KEY. D-09 result flagged to Amy/Erin with D-165-01. FIX-01/02 (R/147 quit guard + R/122 KEY note) shipped in Phase 178.

## Prior Shipped: v3.9 Pipeline Hygiene (2026-10-12)

R/88 counter bugs fixed. Three-way exit guard + skip_check() + R88_FORCE_FAIL sentinel added. Phase 151 formally closed. NEEDS_TEMPORAL_MATCH sizing: 0 fillable encounters. R/.planning/ parallel tree retired.

## Shipped: v3.8 Pipeline Refresh & Phase 130 Close-out (2026-10-12)

All HiPerGator runtime gates closed. Survivorship workbooks regenerated from Phase 163-corrected R/147 output. Phase 164 doxorubicin rename confirmed clean in both Gantt outputs. Phase 130 DoI layer (R/111, R/112) fully registered.

## Shipped: v3.7 Access, Survivorship Rates & NHL Episode Subsets (2026-10-09)

**Delivered:** Four team requests — (1) Rao-Scott CBC association analysis (OR=0.553, p=6.8e-13 for far-from-care encounters vs CBC); (2) survivorship modality rates + anthracycline-to-echo timing workbook; (3) single-health-system care flag (whole-record + post-anchor windows); (4) NHL-only (849 patients) and HL+NHL (176 patients, 0 overlap) gantt episode subsets joined to chemo-combos. All four workbooks produced on HiPerGator 2026-10-08.

**Open work (deferred milestones):**
- v3.3: Phase 130 (R/88 smoke test for DoI scripts) — HiPerGator runtime gate pending
- v3.4/v3.5/v3.6: ZIP/SES/episode phases — stalled or deferred

## Current State

**Phase 165 complete (2026-10-09):** Distance >100 mi Indicator and CBC Association. `R/163_distance_cbc_prototype.R` prototyped four candidate tests (naive chi-square, Rao-Scott, GEE, patient-level Fisher); `165-METHODS.md` recommended Rao-Scott. `R/165_distance_cbc_association.R` implements primary Rao-Scott encounter-level analysis (clustered on patient ID) and adjusted sensitivity; `output/distance_cbc_association_20261008.xlsx` (KEY/A_crosstab/B_test/C_sensitivity/QC). Primary result: OR = 0.553 [0.470, 0.651], p = 6.8e-13, DEFF = 130 (whole record). ACC-01–04 satisfied.

**Phase 167 complete (2026-10-09):** Single-Health-System Care Flag. `R/169_single_source_care.R` produces patient-level `single_source_care` and `single_source_care_post` binary flags from DuckDB ENCOUNTER.SOURCE (NULLIF/UPPER/TRIM normalisation; blanks excluded from n_sources, counted in QC). Delivers `output/internal/single_source_care_<date>.csv` + `.rds` (joinable by ID) and `output/single_source_care_<date>.xlsx` (KEY/A_summary/B_post_anchor/QC sheets with encounter-band crosstab, 4+ n_sources cap, complementary suppression, blank-SOURCE sensitivity row). Registered in R/39, SMOKE-167-01 in R/88, SLURM wrapper at slurm/167_single_source_care.sbatch. Verified passed (5/5 must-haves; SRC-01/02/03 satisfied).

**Phase 154 complete (2026-09-18):** Distribution and histogram deliverable. `R/utils/utils_distance_hist.R` provides four functions (`bin_distance`, `plot_distance_hist`, `make_distance_histograms`, `summarise_distance`) sourced in R/122 SECTION 1. `ENC_TYPE` wired through SECTION 3 and SECTION 7. SECTION 12 fully replaced: 4 histogram PNGs written to `output/figures/`, per-patient `distance_patient_<date>.rds`, and a 6-sheet xlsx (KEY, A_distribution_summary, B_histogram_bins, C_completeness, D_fill_offsets, QC) with row-count reconciliation stopifnots. 26 unit tests (test-utils-distance-hist.R) + 152-02 zipcodeR-vs-haversine cross-check test (test-encounter-distance.R, skips locally).

**Phase 137 complete (2026-07-25):** ZIP9 temporal lookup utility and investigation script. `R/utils/utils_address.R` provides `normalize_zip9()`, `normalize_zip5()`, `normalize_zip5_raw()`, and `get_zip9_at_date(ids, dates)` — a pure-function module auto-loaded by `R/00_config.R`. `R/114_zip9_temporal_lookup.R` validates `get_zip9_at_date()` with a sample call, computes per-patient address timeline diagnostics (gaps, overlaps, open-ended periods), and appends an "Address Timeline Diagnostics" sheet to `output/zip_change_frequency.xlsx` via `wb_load`. Registered in R/39, R/88 Section 15ab, and SCRIPT_INDEX.md. This is the last phase in the current roadmap.

**In progress:** v3.3 Rituximab/Methotrexate-Associated Diagnoses of Interest — Phase 129 (Attribution Linkage and Output) complete (2026-07-16). `R/112_doi_attribution_report.R` links rituximab/MTX administrations (read from `treatment_episode_detail.rds`, filtered to RITUXIMAB_CODES | MTX_CODES) to the Phase 128 DoI encounters via a two-tier join — tier 1 direct ENCOUNTERID equi-join, tier 2 ±90-day PATID temporal window keyed on the named `DOI_ATTRIBUTION_WINDOW_DAYS` constant (no magic number, no literal 90 in any predicate). Attribution honesty is enforced by a three-state `likely_non_lymphoma_directed` flag (TRUE = drug co-occurs with DoI and no HL active in the same window / NA = HL also active, genuinely ambiguous / FALSE = no drug co-occurrence) derived from a dated HL-diagnosis DuckDB pull, with NA never collapsed to FALSE; an `attribution_method` column ("encounter_id"/"temporal_window"/"none") records how each link was established. The single deliverable `doi_attribution_report.xlsx` carries 4 sheets (Patient Prevalence, Encounter Co-occurrence, Drug×DoI Summary, Metadata with ±30/±90/±180 sensitivity counts) with RAW counts + a mandatory internal-only note (D-07/D-01 formally amended DOI-OUT-02 to substitute the internal-only note for suppress_small()), co-occurrence "with [dx]" language throughout (no `_for_` column names or prose), and the CAVEATS footnote on every sheet; `close_pcornet_con()` tears down the connection. Verified passed (7/7 must-haves; structural-only on Windows — real-data counts + xlsx render gated to the Phase 130 HiPerGator run). Next: Phase 130 (Registration, Smoke Test, and HiPerGator Runtime — R/39 + SCRIPT_INDEX + R/88 section + runtime gate = v3.3 definition-of-done).

**Prior:** Phase 128 (DoI Classification) complete (2026-07-15). `R/111_doi_classification.R` produces the encounter- and patient-grain DoI artifacts from the real DIAGNOSIS table: a DuckDB-native `LEFT(DX,3) IN (...)` prefix pushdown (built from `DOI_CODE_MAP` keys) runs before `collect()` so the multi-million-row DIAGNOSIS table is never loaded into R; `is_doi_code()`/`classify_doi_codes()` refine the classification across all diagnosis positions; a mutual-exclusivity hard-stop (`sum(is_doi_code & is_cancer_code) == 0`, DOI-CLASS-04) halts before any write; L10.81 encounters carry `paraneoplastic_flag = TRUE` while staying in doi_category "Pemphigus" (DOI-CLASS-05); `in_hl_cohort` tagged from `get_hl_patient_ids()`. Writes `doi_encounters.rds` (encounter grain, DOI-CLASS-02) then derives `doi_patients.rds` from it (one row per ID with has_any_doi/doi_categories/dates/n_doi_encounters/in_hl_cohort, DOI-CLASS-03), logs the `tabyl(doi_category)` clinical-plausibility review, and tears down the DuckDB connection. Verified passed (8/8 must-haves; structural-only on Windows — real-data counts + tabyl review gated to the Phase 130 HiPerGator run). Next: Phase 129 (treatment-attribution linkage).

**Shipped:** v3.2 Meeting Gap Resolution Report (2026-07-15). 23 phases (104-126), 37 plans. What began as a 4-phase charter (104-107: meeting gap investigations + RMarkdown report) grew into a 23-phase milestone that also absorbed pipeline warning cleanup, output reshaping (V2 HL-only 7-day summary, TABLE-2 date-grain collapse, Gantt temporal-dx + universal alphabetical sort, post-death encounter investigation, drug-name consistency remediation), RUCA rurality + lifespan-Gantt + ZIP-change enrichment, the death-cause-NHL-flag chain (sourced from the DEATH_CAUSE table, 16th PCORNET_TABLES entry), the MED_ADMIN/DISPENSING chemo-detection fix and its full downstream integration (+1,328 patients / +13,762 chemo dates vs the PRESCRIBING baseline, with source-provenance labeling and canonical drug names across every output), and two R/88 smoke-test fixes so the comprehensive smoke test exits 0. Runtime confirmed on HiPerGator for the chemo-detection chain (122-124), the DEATH_CAUSE fix (119), and the R/88 pass (125-126); ~8 structural-only phases have runtime deferred to a consolidated HiPerGator run.

**Pipeline status:** 126 phases completed across 17 milestones (v1.0-v3.2). 110+ R scripts total (77 numbered in decade-based organization + 11 utils + 8 archived + validation/test scripts). DuckDB backend with dual-environment support (HiPerGator production + Windows local testing). data.table infrastructure with 6 keyed lookup tables, classify_payer_tier_dt() for hot-path payer classification. Treatment episodes with encounter-level cancer linkage, first-line regimen identification, unified ICD-9/ICD-10 cancer code handling, instance-level drug grouping tables, SCT conditioning temporal context flags, 5 treatment categories, consolidated Gantt export with dynamic schema verification, and comprehensive smoke test with 35+ validation sections.

## Previous Milestones

### v3.2 Meeting Gap Resolution Report (Shipped 2026-07-15)

**Goal:** Close all remaining meeting-note gaps with investigation scripts + a compiled report, then (scope-expanded) reshape outputs, enrich cohort geography/rurality, fix the death-cause-NHL flag, and close the MED_ADMIN/DISPENSING chemo-detection gap end-to-end.

**Shipped:**
- Meeting gap investigations: pre-diagnosis treatment flagging + secondary-malignancy table (Phase 104), Ethna/transplant/SCT code & HL+NHL overlap verification (Phase 105), Tableau-ready encounter tables (Phase 106), RMarkdown gap-resolution report + delivery manifest + meeting-notes update (Phase 107)
- Pipeline hardening: zero-warning run (Phase 108), date-grain co-administration analysis with ICD9 noise removed (Phase 109)
- Output reshaping: HL-only 7-day V2 summary (Phase 110), TABLE-2 date-grain collapse (Phase 111), Gantt temporal-dx enrichment + universal ascending sort (Phase 112), post-death encounter investigation (Phase 113), drug-name consistency remediation (Phase 114), Gantt 7-day-confirmed + age-at-episode (Phase 115)
- Enrichment: USDA RUCA rurality (Phase 116), lifespan Gantt collapse (Phase 117), ZIP-change frequency investigation (Phase 121), Supportive Care meaning normalization via RxNav (Phase 120)
- Death-cause NHL flag: created (Phase 118) then fixed to source from the DEATH_CAUSE table (Phase 119)
- MED_ADMIN/DISPENSING chemo-detection: root-cause RXNORM_CUI col_spec fix + NDC→RxNorm crosswalk + get_chemo_hits() helper across 7 consumers (Phase 122), before/after fix-impact + unmatched-NDC audit (Phase 123), full downstream integration into episodes/Gantt/timing/regimens/payer/cohort with source provenance (Phase 124) — +1,328 patients / +13,762 chemo dates
- R/88 smoke-test: stale DEATH_CAUSE guard check fixed (Phase 125), stale episode_classification_audit.xlsx regenerated so R/88 exits 0 (Phase 126)

### v3.1 Meeting Gap Closure — Clinical Data Coverage (Shipped 2026-06-12)

**Goal:** Close analytical gaps identified in team meetings by quantifying unlinked treatments, analyzing single-agent co-administration patterns, producing death date cross-tabs, and improving cancer linkage rates via the CONDITION table.

**Shipped:**
- CONDITION table cancer linkage investigation as 3rd-tier supplement to DIAGNOSIS-based linkage (Phase 100)
- Broadened drug grouping output with cancer_linked flag and dual-output (all encounters + linked-only) (Phase 101)
- Single-agent co-administration analysis with +/-30 day temporal window and pattern summary (Phase 102)
- Death date cross-tab summary with cascading 4-row metrics and styled xlsx (Phase 103)

### v2.3 Gantt Data Enrichment (Shipped 2026-06-08)

**Goal:** Enrich Gantt export data with per-code treatment line labels, medication names, code metadata, and cross-use flags from all_codes_resolved2.xlsx, while fixing false-positive SCT codes.

**Shipped:**
- False-positive SCT code removal: 5 status/complication codes removed from DRUG_GROUPINGS, smoke test Section 15c validates absence (Phase 90)
- Reference data loader: R/utils/utils_xlsx_lookups.R parses all_codes_resolved2.xlsx, enriches R/28 with 5 metadata columns (medication_name, code_type, source_table, treatment_line, sct_cross_use_flag) (Phase 91)
- Gantt v2 schema extension: Episodes 16→22 columns, detail 14→20 columns with defensive fallbacks, backward-compatible v1 exports (Phase 92)
- Cross-use flag implementation: SCT conditioning temporal context (30-day window), immunotherapy confidence column for 11 questionable codes (8 vitamin, 3 CAR-T), smoke test Section 15f with 16 checks (Phase 93)

### v2.2 Local Testing Infrastructure & Clinical Refinements (Shipped 2026-06-05)

**Goal:** Add environment auto-detection and local test fixtures, unify ICD-9/ICD-10 cancer code handling, create instance-level drug grouping tables, and label output grain.

**Shipped:**
- Environment auto-detection: IS_LOCAL flag via Sys.info() with R_TESTING_ENV env var override, conditional paths for data/cache/DuckDB (Phase 83)
- Test fixtures: FIXTURE_DESIGN.md mapping 20 patients to 11 clinical edge cases, 15 PCORnet CDM fixture CSVs (Phase 84)
- DuckDB integration validation and end-to-end test runner (tests/run_local_test.R) (Phase 85)
- Quality standards validation and milestone documentation (Phase 86)
- Unified ICD-9/ICD-10 cancer code handling via shared utils_cancer.R with is_cancer_code() and 4-tier classify_codes() cascade (Phase 87)
- Instance-level drug grouping tables (R/57) with human-readable sub-category and cancer site names (Phase 88)
- Episode vs encounter grain labeling: self-documenting filenames, grain-prefixed sheet names, backward-compatible old filenames (Phase 89)

### v2.1 Clinical Data Refinements & NLPHL Breakout (Shipped 2026-06-03)

**Goal:** Refine cancer summary tables, break out NLPHL as a distinct category, remove tumor registry treatment data, and add cause of death and per-episode cancer categorization to outputs.

**Shipped:**
- NLPHL breakout as distinct cancer category with 4-char prefix matching (Phase 75)
- Tumor registry treatment data removal with coverage analysis (Phase 76)
- 7-day gap filter for all cancer categories, drug groupings centralization (Phase 77)
- Episode enrichment with code descriptions + drug groups, cause of death integration (Phase 78)
- SCT 0362 investigation, replaced-by code verification, drug grouping summary tables (Phase 79)
- Comprehensive smoke test updates for all v2.1 changes (Phase 80)
- CODE_SUBCATEGORY_MAP, category column, NA filtering in drug grouping tables (Phase 81)
- Encounter-level dx code deduplication with orphan preservation (Phase 82)

### v2.0 Codebase Cleanup & Documentation (Shipped 2026-06-02)

**Goal:** Reorganize, harden, and document the entire R pipeline for maintainability and onboarding.

**Shipped:**
- Full renumbering of 69 scripts into decade-based scheme (Phases 65-68)
- Script documentation: headers, section headers, inline WHY comments (Phase 69)
- styler formatting + lintr configuration and cleanup (Phases 70-71)
- Checkmate assertions and input validation across all scripts (Phase 72)
- DRY consolidation: CANCER_SITE_MAP, TIER_MAPPING centralized, utility functions extracted (Phase 73)
- Comprehensive smoke test (R/88) and reference manual generator (R/89) (Phase 74)

### v1.8 Episode-Level Cancer Linkage & First-Line Therapy Identification (Shipped 2026-06-01)

**Goal:** Link cancer diagnoses to specific treatment episodes via encounter IDs, identify first-line HL therapy regimens, tighten treatment source validation, and produce death date analysis.

**Shipped:**
- ENCOUNTERID propagation through treatment episodes + drug name resolution via RxNorm API (Phase 60)
- Encounter-level cancer linkage replacing patient-level joins (Phase 61)
- First-line HL regimen detection (ABVD, BV+AVD, Nivo+AVD) with dropped-agent tolerance (Phase 61)
- First-line therapy flagging for adults 21+ + death date analysis tables (Phase 62)
- Gantt v2 CSV export with encounter-level cancer, regimen labels, first-line flags (Phase 63)

### v1.7 Cancer Summary Refinement & Gantt Enhancements (Shipped 2026-05-28)

**Goal:** Refine cancer summary table by removing benign D-codes and enforcing HL cohort confirmation, add temporal filtering relative to HL diagnosis, and enhance Gantt chart data with cancer category labels, HL flags, and death dates.

**Shipped:**
- Refined cancer summary with D-code removal and HL cohort confirmation (Phase 55)
- Temporal filtering relative to HL diagnosis date (Phase 56)
- Gantt chart enhancements: cancer categories, HL flags, death dates (Phase 57)
- Cancer summary table with pre/post HL counts (Phase 58)
- Death date validation with impossible death exclusion, HL Diagnosis pseudo-treatment rows (Phase 59)

### v1.6 Treatment Code Validation & Cancer Site Analysis (Shipped 2026-05-22)

**Goal:** Validate treatment code coverage, audit radiation CPT codes, add triggering codes to treatment episodes, and produce cancer site frequency and summary tables.

**Shipped:**
- Radiation CPT audit with imaging vs treatment classification (Phase 45)
- Treatment code cross-reference + triggering codes in episode output (Phase 46)
- Cancer site frequency table from CancerSiteCategories.xlsx (Phase 47)
- Gantt chart CSV export with human-readable code descriptions (Phases 48-49)
- Cancer site confirmation with 2-date and 7-day separation (Phases 50-51)
- All codes resolved xlsx regeneration (Phase 52)
- Cancer summary dataset and summary table (Phases 53-54)

### v1.5 Payer Analysis Expansion (Shipped 2026-05-01)

**Goal:** Payer code frequency analysis, hierarchical same-day payer resolution, AMC 8-category mapping, and 8-tier resolution hierarchy.

**Shipped:**
- R/35_payer_code_frequency_av_th.R — payer code frequency with xlsx cross-reference (Phase 34)
- R/36_tiered_same_day_payer.R — dual-scope frequency + hierarchical same-day payer resolution (Phase 35)
- AMC_PAYER_LOOKUP centralized in R/00_config.R, eliminating xlsx runtime dependency (Phase 36)
- 8-tier hierarchy with distinct "Other govt" tier (Phase 37)

### v1.4 AV+TH Subset Analysis (Shipped 2026-04-27)

**Goal:** AV+TH-restricted multi-source overlap detection and classification with preserved baseline outputs.

**Shipped:**
- R/33_multi_source_overlap_av_th.R — same-date and same-week detection for AV+TH encounters
- R/34_overlap_classification_av_th.R — Identical/Partial/Distinct classification with per-site recommendations
- ENC_TYPE subset analysis pattern (clone-and-filter with _av_th suffix)

### v1.3 DuckDB Backend Migration (Shipped 2026-04-23)

**Goal:** Migrate data access layer from RDS/CSV to DuckDB with dual-backend abstraction.

**Shipped:**
- Atomic DuckDB ingest (13 tables, PATID + ENCOUNTERID indexes) — Phase 29
- Backend abstraction layer (get_pcornet_table dispatcher with USE_DUCKDB flag) — Phase 30
- Cohort pipeline migration with full parity testing — Phase 31
- 5 diagnostic scripts migrated with speedup report and migration guide — Phase 32

### v1.2 Multi-Source Overlap Investigation (On Hold)

**Goal:** Determine whether multi-source same-date encounters represent duplicates or genuine encounters.

**Shipped:** Same-date/same-week detection (Phase 25), all-source missingness and all-site duplicate profiling (Phases 19-23).
**Deferred:** Phase 24, 26, 27, 28.

### v1.1 RDS Cache & Visualization Polish (Shipped 2026-04-03)

**Goal:** RDS caching, 1900 sentinel date filtering, post-treatment encounter analysis.

**Shipped:** RDS cache infrastructure, cohort snapshots, output-backing datasets, stacked histograms.

### v1.0 MVP (Shipped 2026-04-01)

**Goal:** Working cohort filter chain with payer-stratified visualizations.

**Shipped:** Foundation (Phases 1-4), data quality fixes (Phases 5-7), treatment-anchored payer (Phase 8), expanded treatment detection (Phase 9), surveillance/survivorship (Phase 10), PPTX presentations (Phases 11-14).

## Context

- **Current state**: 189 phases completed across 21 milestones (v1.0-v3.12), 190+ R scripts total, DuckDB backend with dual-environment support, data.table infrastructure, AMC 8-category payer system, DoI layer (R/111/R/112) fully registered and HiPerGator-confirmed, survivorship workbooks regenerated and verified, anthracycline exposure variables in output/internal/, echo rate since last dose = 0.2501/py, R/88 comprehensive smoke test **ALL CHECKS PASSED 2026-10-23** (Sections 15av–15az added for Phase 185–189 scripts). Phase 165 far-CBC OR (0.845) confirmed robust to missing-exposure assignment (D-05); D-09 capture check flags 37.4% shrinkage toward 1 → out-of-system care hypothesis; reported to Amy/Erin with D-165-01.
- **Existing Python pipeline** at `C:\cygwin64\home\Owner\Data loading and cleaing\` — parallel exploration tool, not a replacement
- **Data source**: OneFlorida+ PCORnet CDM extract (Mailhot HL cohort, extracted 2025-09-15), 22 CSV tables on HiPerGator
- **Study**: UFPTI 2405-HLX17A — investigating insurance disparities in Hodgkin Lymphoma treatment
- **PCORnet CDM tables in scope**: 13 tables loaded via DuckDB (ENROLLMENT, DIAGNOSIS, PROCEDURES, PRESCRIBING, ENCOUNTER, DEMOGRAPHIC, DISPENSING, MED_ADMIN, LAB_RESULT_CM, PROVIDER, TUMOR_REGISTRY1/2/3)
- **Partner sites**: AMS, UMI, FLM (claims-only), VRT (death-only), UFH
- **Payer analysis**: AMC 8-category payer mapping centralized in R/00_config.R, 8-tier hierarchical same-day resolution, dual-scope (all encounters + AV+TH) output

## Constraints

- **Runtime environment**: RStudio on UF HiPerGator (production) and local Windows (testing via IS_LOCAL flag)
- **R packages**: tidyverse ecosystem (dplyr, ggplot2, stringr, lubridate), data.table for performance-critical joins and aggregations, ggalluvial for Sankey, scales, janitor, glue
- **Data access**: Raw CSVs on HiPerGator filesystem — paths configured in `R/00_config.R`
- **HIPAA compliance**: All patient counts 1-10 must be suppressed in any output
- **Code style**: Filtering logic uses named predicate functions (`has_*`, `with_*`, `exclude_*`) — no opaque one-liners
- **Payer fidelity**: AMC 8-category payer mapping (centralized in R/00_config.R), with dual-eligible detection and hierarchical same-day resolution

## Key Decisions

| Decision | Rationale | Outcome |
|----------|-----------|---------|
| Standalone R (not consuming Python output) | Enables independent exploration without Python pipeline dependency | ✓ Good |
| Replicate exact payer logic from Python pipeline | Ensures results are comparable across both pipelines | ✓ Phase 2 |
| Named predicate functions for filtering | Readability — code should read like a clinical protocol | ✓ Phase 3 |
| Treatment flag detection from multiple sources | TUMOR_REGISTRY dates (primary) + PROCEDURES/PRESCRIBING codes (supplemental) for maximum coverage | ✓ Phase 3 |
| Primary site strategy for multi-site patients | Inner join on SOURCE to keep enrollment from patient's primary site | ✓ Phase 3 |
| Treatment-anchored payer mode via +/-30 day window | Reuses Section 4c mode pattern from payer harmonization, anchors on PX_DATE per treatment type | ✓ Phase 8 |
| Expanded treatment detection across all docx-specified sources | Maximizes sensitivity by querying DISPENSING, MED_ADMIN, DIAGNOSIS, ENCOUNTER DRG, and PROCEDURES revenue codes | ✓ Phase 9 |
| `.rds` over `.RData` for caching | `readRDS()` returns a single named object directly into an assignment — no namespace side-effects | ✓ Phase 15/16 |
| Cache at `/blue/erin.mobley-hl.bcu/clean/rds/` | Keeps large binary files on blue storage, outside repo root, gitignored | ✓ Phase 15/16 |
| Cohort + output snapshots via `save_output_data()` helper | Consistent path construction, logging, and RDS serialization for all 21 snapshot files | ✓ Phase 16 |
| DuckDB as default backend with RDS fallback | DuckDB provides faster queries; USE_DUCKDB flag enables transparent switching | ✓ Phase 32 |
| Clone-and-filter for encounter type subsetting | Clone baseline script with ENC_TYPE filter + _suffix outputs preserves baseline while enabling focused analysis | ✓ Phase 33 |
| PayerVariable.xlsx for independent cross-reference | Provides independent view of raw code mapping separate from R pipeline's PAYER_MAPPING | ✓ Phase 34 |
| Amy Crisp hierarchical same-day payer resolution | Medicaid > Medicare > Private priority resolves same-day multi-payer encounters deterministically | ✓ Phase 35 |
| AMC 8-category centralized mapping in R/00_config.R | Single source of truth for payer categories, eliminates runtime xlsx dependency | ✓ Phase 36 |
| Other govt as distinct tier (rank 4) | Government programs (VA, TRICARE) distinguished from generic "Other" for payer analysis | ✓ Phase 37 |
| Encounter-level cancer linkage replaces patient-level | Episode-specific cancer categories are clinically meaningful; patient-level conflates unrelated diagnoses | ✓ Phase 61 |
| Drop ICD DX codes from SCT detection | Diagnosis codes indicate history/status, not procedure occurrence — PROCEDURES/PRESCRIBING/DISPENSING are authoritative | ✓ Phase 60 |
| New Gantt files instead of overwriting | Preserves existing v1.7 output for comparison | ✓ Phase 63 |
| Drug name resolution for chemotherapy only | Other treatment types identified adequately by code; chemotherapy requires specific drug names for regimen matching | ✓ Phase 60 |
| Regimen detection via 28-day cycle composition | ABVD/BV+AVD/Nivo+AVD have distinct drug fingerprints; dropped-agent tolerance handles real-world practice variation | ✓ Phase 61 |
| First-line therapy: 60-day clean period | Standard oncology definition; no prior chemotherapy in 60 days before regimen start | ✓ Phase 62 |
| Gantt v2 as superset of v1 schema | All 14 v1 columns preserved plus 3 new columns; downstream tools can consume either version | ✓ Phase 63 |
| ICD-9 + ICD-10 unified cancer code detection | Map-based is_cancer_code() from shared utility ensures gap-free coverage; classify_codes() 4-tier cascade (ICD-10 4/3-char → ICD-9 4/3-char) | ✓ Phase 87 |
| ICD-9 201.x in HL cohort confirmation | Cross-system category-level confirmation allowed (1x 201.x + 1x C81 with 7-day gap); code-level summaries keep systems separate | ✓ Phase 87 |
| IS_LOCAL via OS detection with env var override | Windows-only local dev in project; env var enables Linux VM testing without OS misdetection | ✓ Phase 83 |
| tempdir() for all local cache paths | Avoids gitignore conflicts, R session cleanup automatically removes cache | ✓ Phase 83 |
| Hand-crafted 20-patient fixtures over synthetic generator | Targeted edge case coverage (11 cases) beats statistical realism for logic testing | ✓ Phase 84 |
| Fully-qualified DBI::/dplyr:: calls in R/88 Sections 32-33 | Avoids namespace pollution; smoke test only loads glue at top | ✓ Phase 85 |
| Instance-level tables with descriptive names (R/57) | Patient-traceable rows with human-readable names enable clinical review | ✓ Phase 88 |
| Dual wb$save() for backward compatibility | Old filenames preserved alongside new grain-labeled filenames | ✓ Phase 89 |
| Broadened output as primary, linked-only as _linked_only suffix | Broadened (all encounters) is the default; linked-only preserved for backward compatibility | ✓ Phase 101 |
| cancer_linked derived from encounter-level DX presence | !is.na(cancer_codes) at encounter level — self-contained within R/57, no R/28 dependency | ✓ Phase 101 |
| Adopt data.table for performance | Named vector lookups and dplyr group_by are bottlenecks at scale on ENCOUNTER table (millions of rows); data.table keyed joins are 10-50x faster | -- v3.0 |
| Cause of death from DEATH_CAUSE table, not DEATH.DEATH_CAUSE | The DEATH_CAUSE column never existed in this extract; DEATH_CAUSE is the only ICD-classifiable source (TR cause fields are NAACCR-coded) | ✓ Phase 119 |
| Shared get_chemo_hits() + NDC→RxNorm crosswalk for chemo detection | Phantom RXNORM_CUI col_specs made DISPENSING/MED_ADMIN silently contribute zero chemo; one helper (RX-direct + ND-crosswalk) fixes all 7 consumers | ✓ Phase 122 |
| Source-provenance labeling (source_hints → source_table/code_type) in downstream outputs | Newly-detected MED_ADMIN/DISPENSING chemo must be traceable to its source in episodes/Gantt without conflating with PRESCRIBING | ✓ Phase 124 |
| Dual-environment verification: structural on Windows, runtime on HiPerGator | Raw PCORnet data only lives on HiPerGator; grep/parse checks gate locally, runtime pass confirmed on cluster | ⚠️ Revisit (Phase 126 attested-by-prose only) |
| Fail-safe verify harness pattern (sink-first, no stop(), OVERALL always written, exit 0/1, pointer file) | HPC scripts that crash before writing OVERALL silently pass; this design makes every exit observable and downstream gates can read the pointer without env vars | ✓ Phase 170 — standardized for all future verify scripts |
| `_PINNED` snapshot for shared input files | When R/142 overwrites gantt_episodes_180.csv, R/170 must read the frozen August baseline; CONFIG$gantt_180_snapshot_path permanently points to `_PINNED` copy | ✓ Phase 172 |
| Per-token canonicalize_drug_name() before dedup in R/142 Section 4D | Enriched RDS drug_names may predate alias changes; applying canonicalization at aggregation makes R/142 defensively correct regardless of RDS vintage | ✓ Phase 172 |
| Three-way exit guard for R/88 (testthat no-op / interactive stop() / batch quit) | HPC batch scripts must exit non-zero on failure; interactive sessions must survive with a message; testthat must not call quit() | ✓ Phase 175 |
| skip_check() replaces check(..., TRUE) for runtime-skips | Fake-TRUE checks inflate PASS count and mask real skip context; named helper + skipped counter makes skips visible in the footer | ✓ Phase 175 |
| Downstream phases cite "PASS == total, FAIL == 0" not a fixed check count | Total shifts as checks are added/converted to skip_check(); a fixed number becomes stale immediately | ✓ Phase 175 |
| NEEDS_TEMPORAL_MATCH sizing: Document only — no new imputation tier | 410 NEEDS_TEMPORAL_MATCH patients generate zero patient_zip_missing encounters; R/122 already resolves their ZIPs from LDS_ADDRESS_HISTORY | ✓ Phase 177 |
| Always launch GSD from repo root, never from R/ | Launching from R/ creates R/.planning/ as a parallel planning tree; CLAUDE.md now enforces this | ✓ Phase 176/177 |
| D-05 bounding: add stated limitation, not team-flag | Both bounded ORs (far=1: 0.776, far=0: 0.872) same side as primary 0.845 → limitation row added to R/179 KEY; Phase 165 primary estimate robust to missing-exposure classification | ✓ Phase 180 |
| D-09 capture rule (≥25% shrinkage threshold): move toward 1 = non-capture signal | Restricting to patient-years with ≥1 in-system non-CBC lab shrinks log-OR by 37.4%; OR movement toward 1 under restriction is pre-specified as evidence of out-of-system care, not a true far/CBC difference | ✓ Phase 180 — reported to Amy/Erin with D-165-01 |

## Evolution

This document evolves at phase transitions and milestone boundaries.

**After each phase transition** (via `/gsd:transition`):
1. Requirements invalidated? → Move to Out of Scope with reason
2. Requirements validated? → Move to Validated with phase reference
3. New requirements emerged? → Add to Active
4. Decisions to log? → Add to Key Decisions
5. "What This Is" still accurate? → Update if drifted

**After each milestone** (via `/gsd:complete-milestone`):
1. Full review of all sections
2. Core Value check — still the right priority?
3. Audit Out of Scope — reasons still valid?
4. Update Context with current state

---
*Last updated: 2026-11-14 — Phase 202 complete (tumor-registry-treatment-sensitivity): R/202_tr_sensitivity.R created with IS_LOCAL guard, pinned inputs, classify_capture() function, all 7 output sheets (KEY leftmost, UF colours), and R/88 SECTION 15be smoke checks. Human verification pending HiPerGator probe run + xlsx execution. Phase 203 (no-treatment-patient-characterization) is next.*
