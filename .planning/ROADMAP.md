# Roadmap: PCORnet Payer Variable Investigation (R Pipeline)

## Milestones

- ✅ **v1.0 MVP** - Phases 1-14 (shipped 2026-04-01)
- ✅ **v1.1 RDS Cache & Visualization Polish** - Phases 15-17 (shipped 2026-04-03)
- ✅ **v1.2 Multi-Source Overlap Investigation** - Phases 19-25 (on hold)
- ✅ **v1.3 DuckDB Backend Migration** - Phases 29-32 (shipped 2026-04-23)
- ✅ **v1.4 AV+TH Subset Analysis** - Phase 33 (shipped 2026-04-27)
- ✅ **v1.5 Payer Analysis Expansion** - Phases 34-37 (shipped 2026-05-01)
- ✅ **v1.6 Treatment Code Validation & Cancer Site Analysis** - Phases 45-54 (shipped 2026-05-22)
- ✅ **v1.7 Cancer Summary Refinement & Gantt Enhancements** - Phases 55-59 (shipped 2026-05-28)
- ✅ **v1.8 Episode-Level Cancer Linkage & First-Line Therapy Identification** - Phases 60-63 (shipped 2026-06-01)
- ✅ **v2.0 Codebase Cleanup & Documentation** - Phases 65-74 (shipped 2026-06-02)
- ✅ **v2.1 Clinical Data Refinements & NLPHL Breakout** - Phases 75-82 (shipped 2026-06-03)
- ✅ **v2.2 Local Testing Infrastructure & Clinical Refinements** - Phases 83-89 (shipped 2026-06-05)
- ✅ **v2.3 Gantt Data Enrichment** - Phases 90-94 (shipped 2026-06-08)
- ✅ **v3.0 data.table Infrastructure** - Phases 95-99 (shipped 2026-06-11)
- ✅ **v3.1 Meeting Gap Closure — Clinical Data Coverage** - Phases 100-103 (shipped 2026-06-12)
- ✅ **v3.2 Meeting Gap Resolution Report** - Phases 104-126 (shipped 2026-07-15)
- ✅ **v3.3 Rituximab/Methotrexate-Associated Diagnoses of Interest** - Phases 127-131 (shipped 2026-07-22)
- ✅ **v3.4 R Pipeline Code Review Remediation** - Phases 132-136 (shipped 2026-07-25 — Pattern-A partial: R/23 receives pre-aggregated input; accepted limitation)
- ✅ **v3.5 Encounter Distance (AM §4)** - Phases 152-156 (shipped — Phase 156 AM write-back dropped 2026-10-09; registration covered by Phase 169)
- ✅ **v3.6 Treatment Episode Refinement** - Phase 157 (closed — delivered by Phase 142)
- ✅ **v3.7 Access, Survivorship Rates & NHL Episode Subsets** - Phases 165-169 (shipped 2026-10-09)
- ✅ **v3.8 Pipeline Refresh & Phase 130 Close-out** - Phases 170-173 (shipped 2026-10-12)
- ✅ **v3.9 Pipeline Hygiene** - Phases 174-177 (shipped 2026-10-12)
- ✅ **v3.10 Distance Missingness & Script Fixes** - Phases 178-180 (shipped 2026-10-13)
- ✅ **v3.11 CBC Team Deliverable, Distance Completeness, Survivorship Modeling** - Phases 181-184 (shipped 2026-10-17)
- ✅ **v3.12 Team To-Do Close-out** - Phases 185-189 (shipped 2026-10-27)
- ✅ **v3.13 Analytic Manual Fill-out and Verification** - Phases 190-194 (shipped 2026-11-06)

## Phases

<details>
<summary>✅ v1.0 through v3.2 (Phases 1-126) - SHIPPED 2026-07-15</summary>

See MILESTONES.md for full details on all shipped milestones.

126 phases completed across 16 milestones. Key capabilities delivered:
- PCORnet CDM loading, payer harmonization, cohort filter chain
- DuckDB backend with dual-environment support (HiPerGator + Windows)
- data.table infrastructure with 6 keyed lookup tables
- Treatment episodes with encounter-level cancer linkage and regimen identification
- Unified ICD-9/ICD-10 cancer code handling via utils_cancer.R
- Instance-level drug grouping tables, consolidated Gantt export
- MED_ADMIN/DISPENSING chemo-detection fix (+1,328 patients / +13,762 chemo dates)
- Comprehensive smoke test (R/88) exits 0 on HiPerGator

</details>

### ✅ v3.3 Rituximab/Methotrexate-Associated Diagnoses of Interest (Shipped 2026-07-22)

**Milestone Goal:** Identify the non-malignant diagnoses that rituximab and methotrexate treat (autoimmune, inflammatory, hematologic), add them as a new diagnosis-of-interest (DoI) class distinct from the cancer cascade, and use them to disambiguate treatment attribution — flagging when a patient's rituximab/MTX co-occurs with a non-lymphoma condition. The cancer cascade and all existing outputs are read-only throughout.

## Phases (v3.3)

- [x] **Phase 127: Code-Set and Infrastructure Centralization** (2 plans) - DOI_CODE_MAP + utils_doi.R + fixture augmentation (completed 2026-07-15)
- [x] **Phase 128: DoI Classification** (2 plans) - DuckDB DIAGNOSIS pull, classify, mutual-exclusivity hard-stop, cached artifacts (completed 2026-07-15)
- [x] **Phase 129: Attribution Linkage and Output** - Two-tier join, three-state flag, 4-sheet xlsx, HIPAA suppression (completed 2026-07-16)
- [x] **Phase 130: Registration, Smoke Test, and HiPerGator Runtime** - R/39 + SCRIPT_INDEX + R/88 section + runtime gate (completed 2026-07-22)
- [x] **Phase 131: All-Codes-Resolved MED_ADMIN/DISPENSING NDC Coverage + Medication Column** - Generalized NDC crosswalk detection across all RXNORM vectors, per-code Source Table tagging, normalized Medication column (completed 2026-07-22)

## Phase Details

### Phase 127: Code-Set and Infrastructure Centralization
**Goal**: All downstream DoI classification code has a correct, complete, versioned code map and a tested utility layer to match against
**Depends on**: Phase 126 (v3.3 starting point — cancer cascade unchanged)
**Requirements**: DOI-CODE-01, DOI-CODE-02, DOI-CODE-03, DOI-CODE-04, DOI-CLASS-01, DOI-QA-04

**Design constraints:**
- DOI_CODE_MAP placed in R/00_config.R Section 4c, mirroring CANCER_SITE_MAP structure (3-char and 4-char prefix keys)
- D69 disambiguation via 4-char keys (D692 = IgA vasculitis, D693 = ITP) mirroring C810/C81 NLPHL precedent
- RITUXIMAB_CODES, MTX_CODES, and DOI_ATTRIBUTION_WINDOW_DAYS (90L) placed in Section 4d — separate from TREATMENT_CODES$chemo_rxnorm to prevent chemo-detection contamination
- utils_doi.R auto-sourced via R/00_config.R utils glob — zero additional config changes needed
- is_doi_code() must gate on DX_TYPE ("09"/"10") before prefix matching, mirroring is_hl_diagnosis() — never mix systems in one undifferentiated lookup
- I77.82 explicitly excluded (seed error: "Dissection of artery", not ANCA vasculitis)
- D47.Z2 explicitly excluded (already owned by CANCER_SITE_MAP as MDS/Myeloproliferative)
- RITDIS_CODE_VERSION constant pinned to FY2026 with inline audit comments per code group
- Fixture: at least one ICD-10 DoI patient (e.g., M05.9 RA) and one ICD-9 DoI patient (e.g., 714.0 RA) added to test fixtures

**Success Criteria** (what must be TRUE):
  1. DOI_CODE_MAP exists in R/00_config.R with all 14 clinical categories: RA, GPA/MPA vasculitis, pemphigus, pemphigoid, inflammatory myopathy, neurological autoimmune, hematologic autoimmune, SLE, Sjogren's, psoriasis, IBD, and EDGE conditions — including the five categories absent from the seed RTF (hematologic, SLE, Sjogren's, GPA codes, MTX-specific IBD/psoriasis)
  2. I77.82 is absent from DOI_CODE_MAP with an inline exclusion comment; D47.Z2 is absent with a cancer-cascade-conflict comment
  3. is_doi_code("M05.9") returns TRUE and is_doi_code("C81.90") returns FALSE; DX_TYPE gating prevents ICD-9/ICD-10 numeric collision
  4. RITUXIMAB_CODES and MTX_CODES vectors exist and do not appear in TREATMENT_CODES$chemo_rxnorm or DRUG_GROUPINGS — no chemo-detection contamination
  5. Local test fixture exercises is_doi_code() on at least one ICD-10 and one ICD-9 DoI code without errors
**Plans**: 2 plans
- [x] 127-01-PLAN.md — R/00_config.R Section 4c (DOI_CODE_MAP, DOI_CODE_TIER, RITDIS_CODE_VERSION) + Section 4d (RITUXIMAB_CODES, MTX_CODES, DOI_ATTRIBUTION_WINDOW_DAYS) [DOI-CODE-01/02/03/04] (Wave 1)
- [x] 127-02-PLAN.md — R/utils/utils_doi.R (is_doi_code DX_TYPE-gated + classify_doi_codes) + DIAGNOSIS fixture augmentation (ICD-10 M05.9, ICD-9 714.0) [DOI-CLASS-01, DOI-QA-04] (Wave 2, depends on 127-01)

### Phase 128: DoI Classification
**Goal**: Encounter-level and patient-level DoI classification artifacts are produced from the real DIAGNOSIS table with a hard guarantee that no oncology code leaks into the DoI layer
**Depends on**: Phase 127
**Requirements**: DOI-CLASS-02, DOI-CLASS-03, DOI-CLASS-04, DOI-CLASS-05

**Design constraints:**
- DuckDB-native prefix filter pushes WHERE LEFT(DX, 3) IN (...) into SQL before collect() — never load full DIAGNOSIS table into R (OOM risk on HiPerGator with multi-million-row tables)
- Mutual-exclusivity hard-stop: sum(is_doi_code(DX) & is_cancer_code(DX)) == 0 runs before any output is produced; script halts if non-zero
- L10.81 (paraneoplastic pemphigus) included in classification but receives paraneoplastic_flag = TRUE — not silently treated as an independent autoimmune indication
- doi_encounters.rds: one row per (PATID, ENCOUNTERID, DX_DATE, doi_code, doi_category)
- doi_patients.rds: one row per PATID (has_any_doi, doi_categories ascending, doi_first_date, doi_last_date, n_doi_encounters)
- utils_cancer.R, R/28, and treatment_episodes.rds are strictly read-only from R/111's perspective
- tabyl(doi_category) count review confirms clinical plausibility (RA should dominate; NMO and pemphigus should be rare)

**Success Criteria** (what must be TRUE):
  1. doi_encounters.rds is produced with encounter-level DoI flags; doi_patients.rds is derived from it at patient grain — both cached in the standard output cache directory
  2. The mutual-exclusivity assertion sum(is_doi_code(DX) & is_cancer_code(DX)) == 0 fires correctly and halts the script if any code maps to both layers — zero tolerance for double-classification
  3. Encounters carrying L10.81 (paraneoplastic pemphigus) have paraneoplastic_flag = TRUE in doi_encounters, distinguishable from primary autoimmune pemphigus
  4. The DIAGNOSIS DuckDB query uses a native prefix filter (LEFT(DX, ...) IN (...)) and does not load the full DIAGNOSIS table into R memory
**Plans**: 2 plans
- [x] 128-01-PLAN.md — R/111 setup + DuckDB-native prefix pushdown pull of DIAGNOSIS + classify + paraneoplastic_flag + in_hl_cohort + mutual-exclusivity hard-stop + doi_encounters.rds [DOI-CLASS-02/04/05] (Wave 1)
- [x] 128-02-PLAN.md — R/111 Section 7: patient-grain rollup + tabyl(doi_category) clinical-plausibility review + doi_patients.rds + close_pcornet_con [DOI-CLASS-03] (Wave 2, depends on 128-01)

### Phase 129: Attribution Linkage and Output
**Goal**: Drug co-occurrence linkage is produced with honest three-state attribution semantics, HIPAA suppression applied, and co-occurrence language enforced throughout all four output sheets
**Depends on**: Phase 128
**Requirements**: DOI-ATTR-01, DOI-ATTR-02, DOI-ATTR-03, DOI-OUT-01, DOI-OUT-02, DOI-OUT-03

**Design constraints:**
- Two-tier join: ENCOUNTERID direct match (tier 1, higher confidence) before ±90-day PATID temporal window (tier 2) — mirrors R/28 D-01/D-02 pattern; DOI_ATTRIBUTION_WINDOW_DAYS is the named constant, not a magic number
- Three-state likely_non_lymphoma_directed: TRUE (drug co-occurs with DoI AND no HL active in same window) / NA (HL also active in same ±90-day window — ambiguous) / FALSE (no drug co-occurrence) — NA must NOT be silently collapsed to FALSE
- attribution_method column: "encounter_id" / "temporal_window" / "none" — records how each link was established
- All column names and all prose use "with [dx]" language, never "for [dx]" — no output column named rituximab_for_* or mtx_reason_*
- CAVEATS footnote on every sheet: "Co-occurrence does not imply treatment attribution. Clinical chart review required for confirmation."
- HIPAA suppression: suppress_small() (threshold 11L) applied to every n_patients and n_encounters column in Sheet 3 before xlsx write — rare DoI categories (NMO, pemphigus, GPA) expected to produce single-digit cells
- Metadata sheet documents ±90-day window with ±30-day and ±180-day sensitivity comparison counts for SME review
- drug co-occurrence reads from treatment_episode_detail.rds (read-only) filtered to RITUXIMAB_CODES | MTX_CODES — no additional DuckDB query for drug administrations

**Success Criteria** (what must be TRUE):
  1. A 4-sheet Tableau-ready xlsx (doi_attribution_report.xlsx) is produced: Sheet 1 Patient Prevalence, Sheet 2 Encounter Co-occurrence with attribution_method column, Sheet 3 Drug x DoI Summary with HIPAA-suppressed counts, Sheet 4 Metadata with window documentation
  2. likely_non_lymphoma_directed is a three-state logical column (TRUE / FALSE / NA) — NA represents ambiguous cases where HL is also active in the same ±90-day window; no NA values are silently coerced to FALSE
  3. Every count column (n_patients, n_encounters) in Sheet 3 passes through suppress_small() before write — cells with values 1-10 appear as "<11", never as raw integers
  4. No output column name contains "_for_" (causal language); all drug-diagnosis relationship columns use "_with_" (co-occurrence language); the CAVEATS footnote appears on all four sheets
  5. The Metadata sheet records DOI_ATTRIBUTION_WINDOW_DAYS = 90 and includes comparison counts for ±30-day and ±180-day windows as sensitivity context
**Plans**: 2 plans
- [x] 129-01-PLAN.md — Attribution engine: inputs load, dated HL pull, two-tier linkage, three-state flag, attribution_method (DOI-ATTR-01/02/03)
- [x] 129-02-PLAN.md — 4-sheet doi_attribution_report.xlsx: raw counts + internal-only note + CAVEATS footnote + +/-30/+/-180 sensitivity (DOI-OUT-01/02/03)

### Phase 130: Registration, Smoke Test, and HiPerGator Runtime
**Goal**: R/111 is fully registered in the pipeline's discovery/validation infrastructure and the DoI layer's correctness is gated by a HiPerGator runtime pass on real DIAGNOSIS data
**Depends on**: Phase 129
**Requirements**: DOI-QA-01, DOI-QA-02, DOI-QA-03

**Design constraints:**
- R/39_run_all_investigations.R: R/111 added to investigation_scripts vector and doi_attribution_report.xlsx added to expected_xlsx list
- R/SCRIPT_INDEX.md: R/111 row added to Post-Renumber Investigations (100+) table
- R/88 new section [30/30]: 10+ checks — DOI_CODE_MAP existence, length >= 20, no-overlap with cancer maps (the critical hard-stop assertion), is_doi_code() / classify_doi_codes() functional spot-checks, utils_doi.R and R/111 file existence, doi_encounters.rds and doi_patients.rds existence and column validation, IS_LOCAL-gated HiPerGator runtime block that queries real DIAGNOSIS table and logs DoI hit counts
- HiPerGator runtime confirmation (real DIAGNOSIS table, logged DoI category counts) recorded in phase transition notes — this is the definition-of-done gate; structural-only pass is insufficient
- Dual-environment strategy: structural verify on Windows (grep/parse), runtime confirm on HiPerGator

**Success Criteria** (what must be TRUE):
  1. R/111_doi_attribution_report.R appears in R/39 investigation_scripts and expected_xlsx; doi_attribution_report.xlsx is listed in the expected outputs
  2. R/88 Section [30/30] passes with all 10+ checks green, including the no-overlap assertion between DOI_CODE_MAP keys and CANCER_SITE_MAP / ICD9_CANCER_SITE_MAP keys — zero tolerance for key collision
  3. HiPerGator runtime is confirmed: R/111 executes against the real DIAGNOSIS table, DoI category counts are logged (RA expected to dominate; NMO and pemphigus expected rare), and the confirmation is explicitly recorded in phase transition notes (not prose-only attestation)
**Plans**: 2 plans
- [x] 130-01-PLAN.md — Register R/111 (classification) + R/112 (attribution) in R/39 (dependency order) + expected_xlsx; add two SCRIPT_INDEX.md rows + tally [DOI-QA-01] (Wave 1)
- [x] 130-02-PLAN.md — R/88 Section 15w DoI validation (mutual-exclusivity hard-stop + IS_LOCAL-gated runtime) + SMOKE-130-01; HiPerGator runtime human-verify checkpoint with logged DoI counts [DOI-QA-02, DOI-QA-03] (Wave 1)

## Progress

| Phase | Milestone | Plans Complete | Status | Completed |
|-------|-----------|----------------|--------|-----------|
| 127. Code-Set and Infrastructure | v3.3 | 2/2 | Complete    | 2026-07-15 |
| 128. DoI Classification | v3.3 | 2/2 | Complete    | 2026-07-15 |
| 129. Attribution Linkage and Output | v3.3 | 2/2 | Complete    | 2026-07-16 |
| 130. Registration, Smoke Test, HiPerGator | v3.3 | 2/2 | Complete | 2026-07-22 | ✓ Section 15w + HiPerGator DoI counts confirmed |
| 131. All-Codes-Resolved MED_ADMIN/DISPENSING + Medication Column | 4/4 | Complete   | 2026-07-22 |  |

### Phase 131: Update all_codes_resolved.xlsx to include MED_ADMIN NDC-resolved codes and a normalized drug-name column

**Goal:** all_codes_resolved.xlsx (and its 5 per-type siblings) reflect true MED_ADMIN/DISPENSING NDC-resolved code coverage across all 4 RXNORM vector categories, with a per-code-accurate Source Table label and a normalized Medication column on every drug-relevant sheet
**Requirements**: MEDXLSX-01, MEDXLSX-02, MEDXLSX-03, MEDXLSX-04, MEDXLSX-05, MEDXLSX-06, MEDXLSX-07, SMOKE-131-01 (ad-hoc IDs -- this phase has no formal ROADMAP requirement entries in REQUIREMENTS.md; derived from CONTEXT.md's locked decisions per the discuss-phase discussion)
**Depends on:** Phase 130
**Plans:** 4/4 plans complete

**Design constraints:**
- Reuses get_chemo_hits() (Phase 122, R/utils/utils_treatment.R) generalized across chemo_rxnorm/sct_rxnorm/immunotherapy_rxnorm/supportive_care_rxnorm via an additive return_source parameter -- zero behavior change for its 5 existing callers (R/10, R/11, R/25, R/26, R/76)
- Records/Patients counts deduplicated on (ID, treatment_date, triggering_code) to avoid inflating counts when the same administration is reachable via multiple source paths (RX+ND, or PRESCRIBING+MED_ADMIN)
- MEDICATION_LOOKUP (Phase 114) extended to consult Phase 120's orphaned Supportive Care "Normalized Meaning" col G when materialized, falling back gracefully to column 3 today (col G not yet written in this repo's copy of the reference Excel -- R/105 has not executed against real data yet)
- New fallback_normalize_medication() heuristic (adapted from Phase 120's rule_based_ingredient()) covers RxNorm-STR salt/dose stripping, HCPCS J-code "Injection, X, dose" stripping, and unchanged multi-ingredient (" / "-delimited) passthrough
- Medication column added to Chemotherapy/Supportive Care/Immunotherapy/SCT (SCT gated to Code Type == RXNORM rows only); explicitly excluded from Radiation
- Both write_resolved_xlsx() (per-type files) and the combined-workbook per-category loop share one resolved_xlsx_layout() helper so they cannot silently diverge

**Success Criteria** (what must be TRUE):
  1. Codes only detectable via MED_ADMIN NDC-type or DISPENSING now appear with non-zero record/patient counts, across all 4 RXNORM vector categories (not chemo-only)
  2. The Source Table column distinguishes MED_ADMIN (RX) / MED_ADMIN (NDC) / DISPENSING (NDC) / PRESCRIBING per code, replacing the old static per-vector label
  3. Chemotherapy, Supportive Care, Immunotherapy, and SCT sheets each show a populated Medication column (never blank for a code that should have one); SCT shows Medication only for RXNORM rows; Radiation has no Medication column at all
  4. Records/Patients counts are not inflated by double-counting administrations reachable via multiple source paths
  5. R/88 Section 15x validates all of the above structurally, with a SMOKE-131-01 summary line
**Plans**: 4 plans
- [x] 131-01-PLAN.md -- MEDICATION_LOOKUP Supportive Care col G wiring + fallback_normalize_medication() heuristic normalizer (R/00_config.R) [MEDXLSX-01, MEDXLSX-02] (Wave 1)
- [x] 131-02-PLAN.md -- get_chemo_hits() additive return_source tagging + R/50 Section 3/4 MED_ADMIN/DISPENSING NDC generalization across all 4 RXNORM vectors with dedup [MEDXLSX-03, MEDXLSX-04, MEDXLSX-05] (Wave 1)
- [x] 131-03-PLAN.md -- Medication column population (Section 4) + shared xlsx-writer layout across write_resolved_xlsx() and the combined workbook (Section 6) [MEDXLSX-06, MEDXLSX-07] (Wave 2, depends on 131-01 + 131-02)
- [x] 131-04-PLAN.md -- R/88 Section 15x structural smoke-test validation + SMOKE-131-01 summary line [SMOKE-131-01] (Wave 3, depends on 131-01/02/03)

### 🔄 v3.4 R Pipeline Code Review Remediation (Active)

**Milestone Goal:** Fix the crash-causing and wrong-published-number defects surfaced by the 2026-07-23 full-pipeline code review, and standardize the 8 recurring cross-cutting bug patterns (record-vs-patient-count confusion, code-normalization drift, can't-fail tests, etc.) at the shared-helper layer so they stop recurring script-by-script. Source: `R_pipeline_code_review.md`.

**Phase sequencing rationale:** Phases follow the review's own "Suggested fix order" (its 5 numbered stages), used as the primary phase-sequencing signal per REQUIREMENTS.md's locked scope: (1) unblock the crashers, (2) fix wrong published numbers, (3) harden the ingest gate + make tests honest, (4) standardize the 8 cross-cutting patterns once at the shared-helper layer, (5) confirm the two flagged loose ends. `DOCS-01` (the empty reference manual, critical/high finding #7) and `DATA-07` (finding #8) are folded into stage 2's phase since the review's own critical/high findings table lists them adjacent to the other "wrong output" findings without a separate stage, and splitting them into their own single-requirement phases would violate this milestone's coarse granularity.

## Phases (v3.4)

- [x] **Phase 132: Crash Fixes** - Unblock 6 scripts (`74`,`81`-`85`) that abort immediately on editor artifacts
 (completed 2026-07-25)
- [x] **Phase 133: Critical Correctness Fixes** - Fix wrong published numbers (SCT filter, total_records, HL anchor date, same-week desync, age_at_episode) + the content-empty reference manual (completed 2026-07-25)
- [x] **Phase 134: Ingest Integrity and Honest Tests** - Harden the DuckDB ingest promotion gate + fix 5 can't-fail validators (completed 2026-07-25)
- [x] **Phase 135: Shared-Helper Standardization** - Standardize 7 cross-cutting patterns (A, B, C, D, F, G, H) once at the shared-helper layer (completed 2026-07-25)
- [x] **Phase 136: Confirm Loose Ends** - Locate `suppress_small`/`clean_multi_value`/`union_field`; reconcile `date_range_max` vs. the extract cutoff (completed 2026-07-25)

## Phase Details (v3.4)

### Phase 132: Crash Fixes
**Goal**: The six scripts that currently abort immediately on an editor artifact run past that point and execute their intended logic
**Depends on**: Phase 131 (v3.4 starting point; independent of v3.3's open work)
**Requirements**: CRASH-01, CRASH-02

**Design constraints:**
- Stray bare `n` line appears immediately after `source("R/00_config.R")` in `R/74`, `R/81`, `R/82`, `R/83`, `R/84`, `R/85` (three separate occurrences within `84`/`85`) — delete each occurrence outright, don't comment it out
- `R/84`'s triggered branch calls unqualified `walk()` with no `library(purrr)` attached — align with `R/85`'s correct `purrr::walk()` usage (either qualify the call or attach purrr)
- These are one-character/one-line fixes per the review; verification is that each script no longer throws `object 'n' not found` or `could not find function "walk"` at the point it previously crashed

**Success Criteria** (what must be TRUE):
  1. `R/74`, `R/81`, `R/82`, `R/83`, `R/84`, `R/85` no longer abort with `object 'n' not found` immediately after sourcing `R/00_config.R`
  2. `R/84`'s previously-crashing branch resolves its `walk()` call via `purrr::walk()` (or an attached `library(purrr)`) without `could not find function "walk"`
  3. Each of the six scripts proceeds past its former abort point to execute its intended logic instead of halting on the editor artifact
**Plans**: 4 plans
- [x] 132-01-PLAN.md -- Remove stray bare `n` from R/74, R/81, R/82, R/83 (1 occurrence each) [CRASH-01] (Wave 1)
- [x] 132-02-PLAN.md -- Remove 3 stray bare `n` occurrences from R/84 + attach library(purrr) to fix walk() crash [CRASH-01, CRASH-02] (Wave 1)
- [x] 132-03-PLAN.md -- Remove 3 stray bare `n` occurrences from R/85 (purrr::walk() calls untouched) [CRASH-01] (Wave 1)
- [x] 132-04-PLAN.md -- R/88 Section 15y structural regression-guard checks for CRASH-01/CRASH-02 [CRASH-01, CRASH-02] (Wave 2, depends on 132-01/02/03)

### Phase 133: Critical Correctness Fixes
**Goal**: The pipeline's published numbers and generated reference manual are correct — no analytic output is silently wrong or inert, and the documentation generator produces real content
**Depends on**: Phase 132
**Requirements**: DATA-01, DATA-02, DATA-03, DATA-04, DATA-05, DATA-06, DATA-07, DOCS-01

**Design constraints:**
- `R/28`: `treatment_type == "Stem Cell Transplant"` changes to `treatment_type == "SCT"` to match the value used everywhere else in the pipeline
- `R/46`: `total_records` must collapse to distinct code-level counts (e.g. aggregate `dx_record_counts` by category directly) instead of joining per-code counts onto the patient-grain frame before `sum()`
- `R/47`: `first_hl_dx_date` must filter `DX_DATE >= 1910-01-01` (the same `SENTINEL_CUTOFF` used by `48`/`49`) **before** `min()`, removing the post-hoc `== 1900` nullify
- `R/48` must exclude HL anchor codes (C81 + 201.x) from its post-HL "second cancer" set, matching `R/49`'s existing exclusion — both scripts inherit the corrected `R/47` anchor date
- `R/49`'s category/total `both_count` must reflect the true pre∩post **patient** intersection at category grain, not a per-code sum, so `pre + post − both` reconciles
- `R/67`→`R/68` and `R/95`→`R/96`: after `pmin`/`pmax` reorders `source_1`/`source_2`, `admit_date_1`/`admit_date_2` must be swapped as a bound unit (or the two `(date, source)` tuples grouped without breaking their correspondence) so the downstream `(ID, date, source)` join back to ENCOUNTER stays correct
- `R/89`'s `parse_script_header()` must anchor `header_end` to the field block's closing bar (3rd `===` bar / first non-comment line), not the 2nd bar
- `R/101`: `age_at_episode` must be computed **before** `episode_start` is reassigned to the group's `min()`, or indexed against a separately-named min column, so it reflects the row at the group's earliest `episode_start`

**Success Criteria** (what must be TRUE):
  1. `R/28`'s `sct_dates`, `is_sct_conditioning_context`, and `days_to_nearest_sct` are populated for patients with `treatment_type == "SCT"` instead of permanently empty/FALSE/NA
  2. `R/46`'s `total_records` (including the TOTAL row) reflects true code-level record counts, not per-code records multiplied by patient count
  3. `R/47`'s `first_hl_dx_date` retains a patient's true HL anchor date when both a real date and a sentinel are present; `R/48` excludes HL anchor codes from its post-HL "second cancer" set; `R/49`'s `both_count` reconciles at category grain (`pre + post − both`)
  4. `R/68` and `R/96`'s same-week detail files keep each `(admit_date, source)` pair correctly bound after the `pmin`/`pmax` reordering, so the downstream ENCOUNTER join no longer misclassifies pairs into Distinct/Partial or undercounts near-duplicates
  5. `R/89`'s generated reference manual captures each script's actual Purpose/Inputs/Outputs/Dependencies/Requirements text instead of "Not documented"; `R/101`'s `age_at_episode` reflects the row at each group's earliest `episode_start`
**Plans**: 1 plan
- [x] 133-01-PLAN.md -- All 8 correctness fixes (R/28, R/46, R/47, R/48, R/49, R/67, R/68, R/95, R/96, R/89, R/101) [DATA-01..07, DOCS-01] (Wave 1)

### Phase 134: Ingest Integrity and Honest Tests
**Goal**: A "passing" DuckDB ingest and a "passing" test/validator run are both strong evidence again — neither can silently succeed while the thing they check is actually broken
**Depends on**: Phase 133
**Requirements**: INGEST-01, PATTERN-E

**Design constraints:**
- `R/03`: `stop()` on any table write failure before the atomic swap (discard the `.tmp` database); assert `setequal(ingested, expected)` before promotion; summary reports real per-table pass/fail counts, not a hardcoded `"N/N passed"`
- `R/81`: remove/adjust `coerce_types()` so it no longer normalizes DuckDB vs. RDS types before `waldo::compare()` — real type divergence must be visible
- `R/82`/`R/83`: the "≥3× speedup on 3 of 5 scripts" check must actually benchmark all 5 scripts, not just 1
- `R/88`: separate skip counters from pass counters in the summary tally; invert the `cause_of_death` "drop" check so it fails when the value is genuinely absent (not when present)
- `R/96_validate_payer_tier_dt`: the FLM-override fixture must start from a non-Medicaid state so the override is provably exercised
- `R/98_validate_r28_migration`: compare against an independently-generated baseline, not a copy of its own output

**Success Criteria** (what must be TRUE):
  1. `R/03` aborts via `stop()` and discards the `.tmp` database when any table fails to write, asserts `setequal(ingested, expected)` before promoting, and its summary reports the real per-table pass/fail counts
  2. `R/81` no longer coerces types before `waldo::compare()`, so genuine type divergence between DuckDB and RDS outputs is detectable
  3. `R/82`/`R/83`'s speedup check benchmarks all 5 scripts (not 1) before evaluating the "≥3× on 3 of 5" claim; `R/88` separates skip counts from pass counts and its `cause_of_death` check fails when the value is genuinely absent
  4. `R/96_validate_payer_dt`'s FLM-override fixture starts from a non-Medicaid state so the override path is provably exercised; `R/98_validate_r28_migration` compares against an independently-generated baseline instead of a copy of its own output
**Plans**: complete — R/03 verified: stop() on write failure (line 139), setequal before promotion (line 349), real per-table counts (line 418). No separate plan files generated.

### Phase 135: Shared-Helper Standardization
**Goal**: The 7 recurring cross-cutting bug patterns still in scope are fixed once at the shared-helper layer, so they stop recurring script-by-script
**Depends on**: Phase 134
**Requirements**: PATTERN-A, PATTERN-B, PATTERN-C, PATTERN-D, PATTERN-F, PATTERN-G, PATTERN-H

**Design constraints:**
- PATTERN-A: de-duplicate to `n_distinct(ID)` / distinct code before totaling in `R/23`, `R/33` (CODE-03), `R/43`/`R/44` (TOTAL rows), `R/50` (grand total), `R/91`, `R/100` (Sheet 1) — `R/46`'s instance is already covered by DATA-02 in Phase 133, not re-touched here
- PATTERN-B: one shared code-normalization convention (strip **all** dots + `toupper()` + dotted/undotted union) applied consistently to `R/13_survivorship_encounters.R`, `R/42_build_code_descriptions.R`, `utils_cancer.R` (`classify_codes`/`is_cancer_code`), and `utils_doi.R` (`classify_doi_codes()`)
- PATTERN-C: replace the over-inclusive `^[CD]` with `is_cancer_code()` (or `"^C|^D[0-4]"`) in `R/40`, `R/43`, `R/44`, `R/46`
- PATTERN-D: classify transient (429/503/504/timeout/500/502) vs. permanent "not found" errors in `R/21_investigate_unmatched.R` (currently no retry at all), `R/27`, `R/105`, `R/108`; retry transient errors; never persist a transient failure as a permanent cache miss / dropped crosswalk entry
- PATTERN-F: harden in-place `R/00_config.R` rewriting in `R/21`, `R/22`, `R/50`, `R/98` (regex/quote-handling) so newly-discovered codes are never silently dropped on a parse/write failure — a full move to a data-driven config source is explicitly out of scope for this milestone (see REQUIREMENTS.md Out of Scope) unless the hardened guard proves insufficient
- PATTERN-G: add a death-before-birth check to `R/53_death_date_validation.R`; apply NA-safe `min_or_na`/`max_or_na` guards consistently in `R/14`, `R/31`, `R/93`
- PATTERN-H: rename or re-aggregate `R/56`'s `encounter_count` (actually episode count), `R/57_explore_dx_deduplication`'s same mislabel, `R/62`'s `date_tier_detail` (patient×type×episode×date grain, not one-row-per-patient-per-date), and `R/67`'s `n_total_encounters` (double-counts dates used in both roles)

**Success Criteria** (what must be TRUE):
  1. Record/patient totals in `R/23`, `R/33`, `R/43`/`R/44`, `R/50`, `R/91`, `R/100` are computed by de-duplicating to the intended grain before totaling
  2. A single shared code-normalization convention (strip all dots + `toupper` + dotted/undotted union) is applied consistently across `R/13`, `R/42`, `utils_cancer.R`, and `utils_doi.R`
  3. Neoplasm filters in `R/40`, `R/43`, `R/44`, `R/46` use `is_cancer_code()` (or `^C|^D[0-4]`) instead of the over-inclusive `^[CD]`
  4. External-API calls in `R/21`, `R/27`, `R/105`, `R/108` classify transient errors separately from genuine "not found," retry transient errors, and never persist a transient failure as a permanent miss
  5. In-place `R/00_config.R` rewriting in `R/21`, `R/22`, `R/50`, `R/98` is hardened so newly-discovered codes are never silently dropped; `R/53` gets a death-before-birth guard and `R/14`/`R/31`/`R/93` use NA-safe `min_or_na`/`max_or_na` consistently; `R/56`, `R/57_explore_dx_deduplication`, `R/62`, and `R/67`'s grain-mislabeled columns are renamed or re-aggregated to match their documented grain
**Plans**: 6/7 — Pattern-A partial: R/23 receives pre-aggregated input, so n_distinct() de-duplication cannot be applied there (R/50 implements it fully). Accepted limitation, not fixed. No separate plan files generated.

### Phase 136: Confirm Loose Ends
**Goal**: The review's two flagged unknowns are resolved with a documented answer, not left as open questions
**Depends on**: Phase 135
**Requirements**: CONFIRM-01, CONFIRM-02

**Design constraints:**
- `suppress_small()`/`clean_multi_value()`/`union_field()` were not found in any of the 14 `utils_*.R` modules during the review; `clean_multi_value` is referenced as "reused from R/52" — locate the actual definitions (likely `R/00_config.R` or inline in a script) and confirm they load correctly in every consumer
- `CONFIG$analysis$date_range_max` (2025-03-31) vs. the actual extract cutoff (20250915) — determine whether valid Apr-Sep 2025 encounters/deaths are currently flagged out-of-range and dropped by `R/01`'s date validation, and correct the bound if so

**Success Criteria** (what must be TRUE):
  1. The actual file/line definitions of `suppress_small()`, `clean_multi_value()`, and `union_field()` are located and documented; each is confirmed to load correctly in every script/module that calls it
  2. `CONFIG$analysis$date_range_max` is reconciled against the 20250915 extract cutoff, with an explicit finding on whether Apr-Sep 2025 encounters/deaths were being dropped
  3. If criterion 2 finds real data being dropped, `R/01`'s date validation bound is corrected; if not, the finding documents why 2025-03-31 is intentional and no data is lost
**Plans**: complete — date_range_max (2025-03-31) verified informational-only (flag, not filter); no Apr-Sep 2025 records dropped; documented in R/00_config.R comments and R/01_load_pcornet.R CONFIRM-02 block. No separate plan files generated.

### Phase 137: ZIP9 Temporal Assignment
**Goal**: A shared utility `get_zip9_at_date()` exists that resolves any patient's ZIP9/ZIP5 at any query date using interval overlap with a most-recent-before fallback — ready for consumption by future SES-index phases without duplicated logic
**Depends on**: Phase 136 (independent; addresses ZIP/address domain, not the code-review remediation chain)
**Requirements**: (none mapped in REQUIREMENTS.md — new capability phase)

**Design constraints:**
- get_zip9_at_date(ids, dates) in R/utils/utils_address.R — pure-function module, no side effects, auto-loaded by R/00_config.R
- Primary rule: ADDRESS_PERIOD_START <= date < ADDRESS_PERIOD_END; NA ADDRESS_PERIOD_END treated as open-ended (coerced to 9999-12-31)
- Fallback: most-recent ADDRESS_PERIOD_START on or before date; no match → NA for ZIP9 and ZIP5
- Returns 5-column tibble: ID, query_date, ZIP9, ZIP5, match_type ("interval" / "most_recent_before" / "none")
- R/114 uses probe-first gate for both LDS_ADDRESS_HISTORY CSV and the existing zip_change_frequency.xlsx before doing any work
- R/114 appends via wb_load() (never wb_workbook()) to preserve R/106's existing sheets
- ZIP normalization helpers (normalize_zip9, normalize_zip5, normalize_zip5_raw) copied verbatim from R/106 — not duplicated from scratch

**Success Criteria** (what must be TRUE):
  1. R/utils/utils_address.R defines get_zip9_at_date(), normalize_zip9(), normalize_zip5(), normalize_zip5_raw() with no side effects
  2. get_zip9_at_date() correctly classifies interval matches, most-recent-before fallbacks, and no-match rows; NA ADDRESS_PERIOD_END rows are included in interval matching
  3. R/114_zip9_temporal_lookup.R validates the function with a sample call and appends "Address Timeline Diagnostics" sheet to output/zip_change_frequency.xlsx without overwriting R/106's existing sheets
  4. R/88 Section 15ab passes all structural checks (artifact existence, function definitions, wb_load anti-pattern guard, R/39 registration, SCRIPT_INDEX entries)
**Plans**: 2 plans
- [x] 137-01-PLAN.md — R/utils/utils_address.R: normalize_zip9/zip5/zip5_raw + get_zip9_at_date() temporal lookup (Wave 1)
- [x] 137-02-PLAN.md — R/114_zip9_temporal_lookup.R + R/39 registration + R/88 Section 15ab + R/SCRIPT_INDEX.md update (Wave 2, depends on 137-01)

## Progress (v3.4)

| Phase | Milestone | Plans Complete | Status | Completed |
|-------|-----------|----------------|--------|-----------|
| 132. Crash Fixes | v3.4 | 4/4 | Complete    | 2026-07-25 |
| 133. Critical Correctness Fixes | v3.4 | 1/1 | Complete    | 2026-07-25 |
| 134. Ingest Integrity and Honest Tests | v3.4 | complete | Complete    | 2026-07-25 |
| 135. Shared-Helper Standardization | v3.4 | 6/7 — Pattern-A partial: R/23 pre-aggregated input, accepted limitation | Complete    | 2026-07-25 |
| 136. Confirm Loose Ends | v3.4 | complete | Complete    | 2026-07-25 |
| 137. ZIP9 Temporal Assignment | standalone | 2/2 | Complete    | 2026-07-25 |

### Phase 138: resolve log2.txt problems

**Goal:** Fix the 3 root-cause bugs behind the 9 script failures in log2.txt (real HiPerGator R/39 run): DuckDB gsub-in-lazy-filter in R/13, `tables_ingested <<-` scoping bug in R/03, and PATID column rename in R/53. Cascading failures (R/70, R/71, R/72, R/52, R/101, R/104) resolve automatically.
**Requirements**: D-01 through D-09
**Depends on:** Phase 137
**Plans:** 5/5 plans complete

Plans:
- [x] 138-01-PLAN.md — Fix R/13 DuckDB gsub-in-lazy-filter: pre-compute combined dotted+undotted IN-list (D-01, D-02, D-03) (Wave 1)
- [x] 138-02-PLAN.md — Fix R/03 `tables_ingested <<-` scoping bug: change to `<-` (D-04, D-05) (Wave 1)
- [x] 138-03-PLAN.md — Fix R/53 `select(ID = PATID, ...)` PATID column bug: change to `select(ID, ...)` (D-06, D-07) (Wave 1)
- [x] 138-04-PLAN.md — R/88 Section 15ac: 3 static grep assertions for each fix + SMOKE-138-01 footer (D-08, D-09) (Wave 2, depends on 138-01/02/03)

### Phase 139: ZIP Stability & Imputation Occurrence Counts

**Goal:** A counting-and-validation deliverable (R/115_zip_stability_counts.R) that measures how often patients' 9-digit and 5-digit ZIP codes actually change (Part A, including a carry-forward validation curve), counts how often each imputation scenario S1-S4 from the 08/04 team notes would fire (Part B, ordered + unordered, encounter + patient level, direction-split), and reports a cumulative completeness waterfall reconciled against the notes' 26-patient control total (Part C) — to inform, not decide, the team's carry-forward time-window and ADI-vs-SDI design choices. This phase measures; it does not modify `get_zip9_at_date()` or build `approximate_zip9()`.
**Requirements**: none mapped in REQUIREMENTS.md (standalone investigation deliverable) — plans use CONTEXT.md decision IDs (A-01..A-06, B-01..B-04, C-01..C-02) as acceptance criteria instead
**Depends on:** Phase 138 (independent; addresses ZIP/address domain like Phase 137, not the code-review remediation chain)
**Plans:** 4/4 plans complete

**Design constraints:**
- The source notes (139-CONTEXT.md) assumed a prior "zip9-approximation" phase had shipped `approximate_zip9()`, `is_sentinel_zip5()`, and an "AMEND-01" ZIP5-coalesce fix — none of that exists. Resolution: `approximate_zip9()` is not needed (Part B/C count occurrences, they do not write imputed values); `is_sentinel_zip5()` is added as a small new sibling function in `R/utils/utils_address.R` (Plan 01); the ZIP5-coalescing logic is applied locally inside R/115 (mirroring R/106's already-proven raw-column-preferred-with-derived-fallback pattern), not inside `utils_address.R` — `get_zip9_at_date()` itself is never modified (Out of Scope, honored)
- Part A is computed on the LDS_ADDRESS_HISTORY universe; Part B and C are computed on the ENCOUNTER universe (Pitfall 1) — stated explicitly in every sheet header, never mixed
- A-06's carry-forward validation curve (not in the source notes, added as a recommended analysis) runs as a leave-one-out hold-out test on address-history spells, binned by gap-days, at exact-ZIP9 and same-ZIP5 accuracy tiers; a block-group tier is attempted only if a Neighborhood Atlas crosswalk file is found (none exists in this repo currently) and degrades gracefully otherwise
- B's S1→S2→S3 ordered scenario assignment plus unordered eligible-for counts plus backward/forward/either direction split (S1, S2 only — S3 stays backward-only per its own definition) are all reported so the numbers reconcile against each other; S3 is counted but explicitly flagged as unresolved (still pending as of 08/04 notes), never presented as a decided resolution
- C-02's reconciliation against the notes' "only 26 patients with no 5-digit ZIP code at any single point" is computed from the full address-history universe (not encounter-level scenario logic) and produces a loud, unmissable warning — in console AND as a flagged QC-sheet cell in the xlsx itself — if it fails to reconcile within tolerance, since CONTEXT.md calls this "the single most useful validation in the phase"
- Deliverable is a single 8-sheet styled xlsx (`output/zip_stability_counts_YYYYMMDD.xlsx`, KEY sheet leftmost) using UF colors (#0021A5, #FA4616); registered in R/39's `investigation_scripts` (not `expected_xlsx`, matching R/106's own precedent for a dated-filename output) and validated structurally by a new R/88 section

**Success Criteria** (what must be TRUE):
  1. `is_sentinel_zip5()` exists in `R/utils/utils_address.R`; `get_zip9_at_date()` is unmodified
  2. `R/115_zip_stability_counts.R` computes Part A per-patient ZIP9/ZIP5 stability metrics (distinct counts, transitions, plus4-only transitions, exposure-denominator rate, gap-time distribution) and the A-06 carry-forward validation curve
  3. `R/115` computes Part B's S1-S4 imputation-scenario occurrence counts (ordered + unordered, encounter + patient level, backward/forward/either direction split) from the real ENCOUNTER table
  4. `R/115` computes Part C's completeness waterfall and the C-02 26-patient reconciliation, with a visible, unmissable flag if reconciliation fails
  5. `output/zip_stability_counts_YYYYMMDD.xlsx` is produced with all 8 sheets; R/115 is registered in R/39, R/88 (new structural-checks section), and R/SCRIPT_INDEX.md
**Plans**: 4 plans
- [x] 139-01-PLAN.md — `is_sentinel_zip5()` utility + R/115 setup/probe-gate/ZIP5-coalescing address load + Part A-01/A-02/A-03/A-04/A-05 per-patient stability metrics [A-01, A-02, A-03, A-04, A-05] (Wave 1)
- [x] 139-02-PLAN.md — Part A-06 carry-forward leave-one-out validation curve, gap-binned, exact-ZIP9/same-ZIP5/block-group tiers [A-06] (Wave 2, depends on 139-01)
- [x] 139-03-PLAN.md — Part B: ENCOUNTER pull + S1-S4 ordered/unordered scenario counts + backward/forward/either direction split [B-01, B-02, B-03, B-04] (Wave 3, depends on 139-01, 139-02)
- [x] 139-04-PLAN.md — Part C completeness waterfall + C-02 26-patient reconciliation + QC sheet + full 8-sheet xlsx assembly + R/39/R/88/SCRIPT_INDEX registration [C-01, C-02] (Wave 4, depends on 139-01, 139-02, 139-03)

### Phase 140: Resolve C-02 reconciliation gate and finalize ZIP assignment design (ZIP5 unit, uncapped carry-forward, backward-only primary spec) for zip_stability_counts workbook

**Goal:** Phase 139's `zip_stability_counts_20260806.xlsx` is unblocked for release: the C-02 reconciliation gate failure (computed 665 vs. expected 26) is resolved via an explicit, recorded team decision rather than a silently-widened tolerance; the coverage gaps behind it are classified and reported; ZIP5-vs-ZIP9 as the analysis unit, uncapped carry-forward with a gap-days covariate, and backward-only-primary/forward-inclusive-sensitivity scenario reporting are all implemented and confirmed by explicit team decisions (D-1..D-4) rather than silently assumed.
**Requirements**: none mapped in REQUIREMENTS.md (standalone remediation/investigation deliverable) — plans use 140-CONTEXT.md's own task/decision IDs (P-01a..P-07c, D-1..D-4) as acceptance criteria instead
**Depends on:** Phase 139 (resolves its C-02 gate failure on the real HiPerGator run)
**Plans:** 8/8 plans complete

**Design constraints:**
- 656 of the 665 C-02 gap (98.6%) are cohort patients with ZERO rows in `addr_coal` at all (a coverage question); only 9 are cohort patients present in `addr_coal` with no usable ZIP5 (the only population a genuine coalescing defect could produce) — the working hypothesis is that the team's "26" control total is stale relative to the now-correctly-cohort-scoped denominator, not a pipeline defect; `C02_TOLERANCE` (5L) is never widened to absorb this gap regardless of how D-1 resolves
- D-1 through D-4 (Owner: Erin/Amy) are team decisions the executing agent cannot unilaterally resolve — each is implemented as a `checkpoint:decision` task presenting the evidence and recording the team's answer, not silently assumed; P-01a (locating the originating 26-patient control total's denominator) and P-03a (obtaining the Neighborhood Atlas block-group crosswalk) additionally require human action Claude cannot automate (no record of the exact denominator exists in this repo; no CLI/API for the restricted crosswalk dataset)
- S1 is folded into S3 universally in the ordered scenario assignment (no longer a distinct bucket); a backward-only ordered waterfall is computed independently (its own case_when, never derived by summing `B_direction_split` rows) and reported as parallel columns alongside the existing forward-inclusive waterfall
- ZIP5 carried forward with NO hard time-window cap; `gap_days_at_assignment` (signed: positive = backward, negative = forward inference) is written into the analytic dataset as a covariate instead of a discard rule
- A second, encounter-anchored validation curve (sampling real `ADMIT_DATE`s) is added alongside A-06's existing record-anchored curve, which is explicitly relabeled a LOWER BOUND everywhere it appears (record-anchored sampling over-represents recently-changed addresses and structurally excludes single-record/most-stable patients)
- Out of scope: changes to `normalize_zip9()`/`normalize_zip5()`/`normalize_zip5_raw()`; caching `LDS_ADDRESS_HISTORY`; releasing the current-form `zip_stability_counts_20260806.xlsx`; building the P-06d forward-lookup production utility unless D-4 explicitly selects it (scoped as a follow-up plan, not built here)

**Success Criteria** (what must be TRUE):
  1. The 665-vs-26 C-02 gap is broken down by the script itself (cohort-absent-from-addr_coal vs. present-but-no-usable-ZIP5), and the original 26-patient denominator is either confirmed (with `C02_EXPECTED` reset and a documented basis) or explicitly recorded as unresolved (D-1) — never silently assumed either way
  2. Unparseable-date failure modes and the 280-patient filter-loss gap are classified/reported by the script, with any parser-extension decision (P-02b) explicitly flagged as pending real-data review
  3. The block-group crosswalk staging contract is fully documented (no code changes needed to activate it) and its acquisition is logged as a human action; ZIP5-as-analysis-unit (D-2) is an explicit recorded decision
  4. S1 is folded into S3 in the ordered assignment; a backward-only ordered waterfall is computed independently and reported as parallel columns on `C_completeness`; whether forward lookup becomes primary (D-4) is an explicit recorded decision
  5. `gap_days_at_assignment` exists as a signed per-encounter covariate (uncapped carry-forward, D-3 recorded); a second encounter-anchored validation curve exists alongside A-06, which is explicitly labeled a lower bound; Part A's universe difference from Part B/C is documented and self-checking
**Plans**: 8 plans (140-09 inserted as Wave 2a by 140-09-PATCH)
- [x] 140-01-PLAN.md — C-02 present-vs-absent breakdown (n_present_no_usable_zip5) + D-1 blocking decision on the 26-patient denominator + C02_EXPECTED/KEY-sheet resolution [P-01a, P-01b, P-01c, D-1] (Wave 1) — D-1 resolved as a comparison-basis correction (n_present_no_usable_zip5 vs C02_EXPECTED, not either anticipated option-a/option-b branch); C02_EXPECTED/C02_TOLERANCE unchanged, gate remains a documented, open FAIL pending team follow-up on the original 26's provenance
- [x] 140-02-PLAN.md — Block-group crosswalk staging contract (data/reference/README.md) + human-action acquisition checkpoint + D-2 ZIP5-as-analysis-unit decision [P-03a, P-03b, P-03c, D-2] (Wave 1) — crosswalk acquisition deferred (not available); D-2 resolved option-a (ZIP5 accepted now)
- [x] 140-09-PLAN.md — Retire unverifiable C-02_EXPECTED=26 control total as a gate input; rewire `c02_reconciled` onto two internally-checkable invariants (C-02a monotonicity via `compute_c02_baseline()`, C-02b partition identity) + D-5 coverage-floor decision [P-01d, P-01e, D-5] (Wave 2a, depends on 140-01) — inserted by 140-09-PATCH ahead of 140-03; D-5 resolved option-c ("no floor -- report only"); confirmed on real HiPerGator data 2026-08-08 via 140-03 Task 3 (both invariants PASS)
- [x] 140-03-PLAN.md — classify_unparseable_dates() + SECTION 3 wiring + explicit 280-patient filter-loss QC row [P-02a, P-02b, P-02c] (Wave 2b, depends on 140-01, 140-09) — real HiPerGator run confirmed 2026-08-08: all figures matched assumptions (656 vs 9 for C-02, 92.9% coverage, 4,912 unparseable dates, 280-patient filter loss); testthat 35/35 pass; P-02b resolved "genuinely unparseable, no parser gap" (100% of unparseable dates are blank_or_null); Wave 2.5 gate (140-08-PATCH FIX-14) passed, Wave 3 unblocked
- [x] 140-04-PLAN.md — assign_scenarios() dual-mode (S1 folded into S3, conditional on D-2 = option-a) + independent backward-only ordered waterfall parallel columns + D-4 forward-lookup-as-primary decision [P-06a, P-06b, P-06c, P-06d, D-2, D-4] (Wave 3, depends on 140-01, 140-02, 140-03) — D-4 resolved 2026-08-08 as option-a (backward-only PRIMARY, forward-inclusive SENSITIVITY-only, matching 140-CONTEXT.md's own recommendation); P-06d explicitly not triggered/not built (out of scope, `R/utils/utils_address.R` untouched)
- [x] 140-05-PLAN.md — gap_days_at_assignment signed covariate + non-monotonicity diagnostic (median_gap_within_bin) + D-3 uncapped-carry-forward decision [P-04a, P-04b, D-3] (Wave 4, depends on 140-04) — D-3 resolved 2026-08-10 as option-a (uncapped carry-forward accepted, gap covariates serve as analytic/sensitivity variables; already implemented by Task 1, no code changes required); option-b (capped at team-specified N) not selected/not built
- [x] 140-06-PLAN.md — build_encounter_anchored_validation_cases() (second estimate) + A-06 lower-bound relabeling [P-05a, P-05b] (Wave 5, depends on 140-05) — encounter-anchored curve (9th workbook sheet) added; A-06's record-anchored curve and both curves' own selection limitations explicitly labeled in the KEY sheet and each sheet's own subtitle; no checkpoint encountered
- [x] 140-07-PLAN.md — Part A universe-difference documentation (self-checking) + sentinel-nulling close-out + optional get_zip9_at_date() addr_full test seam [P-07a, P-07b, P-07c] (Wave 6, depends on 140-06) — universe cross-check relocated to SECTION 12 (n_distinct() both sides, 140-08-PATCH FIX-07); KEY sheet + all 4 Part A sheet subtitles carry an explicit universe note; sentinel-nulling documented reviewed-and-closed; get_zip9_at_date() gains an additive addr_full=NULL test seam (140-08-PATCH FIX-10) with a new dedicated test-utils-address.R; normalize_*()/is_sentinel_zip5() confirmed byte-for-byte unchanged. This was the final plan in Phase 140 (8/8) — all 24 of 140-CONTEXT.md's task/decision IDs addressed; phase-level goal verification (real HiPerGator run) still pending

### Phase 141: CONTEXT-zip9-imputation

**Goal:** Wire approximate_zip9() into R/115 and re-issue the xlsx workbook with imputation QC rows (D-01 through D-04).
**Requirements**: D-01, D-02, D-03, D-04
**Depends on:** Phase 140
**Plans:** 1/1 plans complete

Plans:
- [x] 141-01-PLAN.md — Wire approximate_zip9() into R/115: SECTION 11B (get_zip9_at_date |> approximate_zip9, RDS write, join onto encounter_zip), SECTION 13 imputation QC rows (8-level zip9_source breakdown + summary rows), SECTION 12 reviewer note, fixture tests. HiPerGator re-run confirmed 2026-08-13: 76.5% post-imputation coverage, 42,651 encounters gained via carry-forward, 0 via zip5_modal, c02_reconciled PASS. [D-01, D-02, D-03, D-04]

### Phase 142: 180-Day Treatment Episodes + Drug-Name Deduplication

**Goal:** Produce 180-day Gantt CSVs (gantt_episodes_180.csv, gantt_detail_180.csv) with the same schema as the 90-day files, and fix drug-name deduplication so salt variants like "Vinblastine Sulfate" collapse to the canonical name
**Requirements**: EP-DEDUP-01, EP-180-01, EP-180-02
**Depends on:** Phase 141
**Plans:** 2 plans

Plans:
- [x] 142-01-PLAN.md — Add vinblastine sulfate alias to DRUG_NAME_ALIASES in R/00_config.R; audit bleomycin, vincristine, dacarbazine salt variants [EP-DEDUP-01] (Wave 1)
- [x] 142-02-PLAN.md — Extend R/26 to produce treatment_episodes_180.rds + treatment_episode_detail_180.rds (Section 5C); create R/142_gantt_180_export.R writing gantt_episodes_180.csv + gantt_detail_180.csv with same 20/14-column schema as R/52 [EP-180-01, EP-180-02] (Wave 2, depends on 142-01)

### Phase 143: 180-Day File: Enrichment Parity and Review Follow-ups

**Goal:** Populate the six blank enrichment columns in the 180-day Gantt file (or remove them with documentation), verify patient-count and single-event-type invariants, document the episode definition with observed-maxima evidence, and investigate the Death-episode anomaly (1,300 to 1,299 across windows).
**Requirements**: EP-180-DISC-01, EP-180-ENRICH-01, EP-180-ENRICH-02, EP-180-EXPORT-01, EP-180-DOC-01
**Depends on:** Phase 142
**Plans:** 3/3 plans complete

Plans:
- [x] 143-01-PLAN.md -- D-01 decision checkpoint (boundaries vs content); read-only discovery: producer disposition table, 90-day fill rates, death anomaly, patient-count reconciliation -> 143-DISCOVERY.md [EP-180-DISC-01] (Wave 1)
- [x] 143-02-PLAN.md -- Parameterise R/28 (EPISODES_RDS_PATH / OUT_SUFFIX options, fix episode_number join keys); verify 90-day byte-identity; run 180-day enrichment pass on HiPerGator [EP-180-ENRICH-01, EP-180-ENRICH-02] (Wave 2, depends on 143-01, D-01b path only)
- [x] 143-03-PLAN.md -- Wire enrichment join into R/142 or drop blank columns (D-01a/D-01b); write output/gantt_180_README.txt with episode rule + observed maxima; update 142-CONTEXT.md D-01 [EP-180-EXPORT-01, EP-180-DOC-01] (Wave 3, depends on 143-01 and 143-02)

### Phase 144: Centroid ZIP9 Imputation, ZIP9-Level SDI, and Areal-Mean SDI

**Goal:** Extend `approximate_zip9()` with a Tier 3 centroid ZIP9 imputation fallback (probe-first gated, new `zip9_source = "zip5_centroid"` value), and build a new standalone investigation script (R/116) that resolves ZIP9/ZIP5 per encounter and joins SDI, ADI, SVI, and RUCA SES index scores from staged reference files.
**Requirements**: none mapped in REQUIREMENTS.md (standalone investigation deliverable) — plans use 144-CONTEXT.md decision IDs (D-01..D-08) as acceptance criteria
**Depends on:** Phase 143
**Plans:** 3/3 plans complete

Plans:
- [x] 144-01-PLAN.md — Tier 3 centroid ZIP9 imputation in `utils_address.R`: Census ZCTA crosswalk README, `.centroid_zip9_lookup_cache`, `.empty_centroid_lookup()`, probe-first gate, `zip5_centroid` value in `.classify_zip9_source()`, 5 unit tests [D-01, D-02, D-03] (Wave 1)
- [x] 144-02-PLAN.md — R/116_encounter_ses_index.R: DuckDB ENCOUNTER pull, `get_zip9_at_date() |> approximate_zip9()`, probe-first SDI/ADI/SVI/RUCA joins, encounter-level RDS + 3-sheet xlsx [D-04, D-05, D-06, D-07, D-08] (Wave 2, depends on 144-01)
- [x] 144-03-PLAN.md — R/39 registration + SCRIPT_INDEX.md row + R/88 Section 15ae (21 structural smoke-test checks) [D-08] (Wave 3, depends on 144-01 + 144-02)

### Phase 145: R/116 Fan-Out Fix and SES Reference Gap Fill

**Goal:** Fix the 13.3% row-count inflation in R/116's encounter-SES join (fan-out from duplicate `(ID, query_date)` keys in `get_zip9_at_date()`), regenerate the corrected RDS and summary workbook, diagnose why the ZIP5-modal imputation tier fired zero rows, and document column contracts for the three absent SES reference files (SDI, SVI, ADI).
**Requirements**: FANOUT-01, ZIP5MODAL-01, SESDOC-01
**Depends on:** Phase 144
**Plans:** 3/3 plans complete

Plans:
- [x] 145-01-PLAN.md — Audit committed fan-out fix + trace ZIP5-modal path + document SDI/SVI/ADI reference contracts in README (Wave 1, autonomous)
- [x] 145-02-PLAN.md — Blocking HiPerGator checkpoint: run R/116, capture zip9_source breakdown + row-count guard (Wave 2)
- [x] 145-03-PLAN.md — Diagnose ZIP5-modal (data-driven vs bug), conditionally fix/document, regenerate corrected RDS + workbook (Wave 3)

### Phase 146: Acquire and Stage the SES Reference Files (SDI, SVI, ADI)

**Goal:** Acquire and stage the three absent SES reference files for R/116 — download SDI (ZCTA), derive SVI to ZCTA (CDC publishes no 2020 ZCTA file), and register-and-download ADI (ZIP9) — quantify each geography-mismatch haircut below the 77.7% ZIP ceiling, correct the 68.6% ADI figure to 77.7%, and re-run R/116 so each staged index reports honest sub-ceiling coverage while probe gates still degrade absent indices to NA.
**Requirements**: SES-01, SES-02, SES-03, SES-04
**Depends on:** Phase 145
**Plans:** 6/6 plans complete

Plans:
- [x] 146-01-PLAN.md — Discovery: verify SDI/SVI/ADI publications, network policy, sentinel-ZIP + normalizer-disagreement probes -> 146-DISCOVERY.md (Wave 1, autonomous)
- [x] 146-02-PLAN.md — Human-action gate: D-02 (SVI method), ADI registration (P-03a), per-file redistribution rights (Wave 2)
- [x] 146-03-PLAN.md — Stage SDI at data/reference/zip5_sdi_reference.csv + quantify ZIP5-with-no-ZCTA haircut + D-01 label (Wave 3)
- [x] 146-04-PLAN.md — Derive SVI: R/147_build_svi_zcta.R + svi_2020_zcta_derived.csv with coverage floor (D-02a), or record drop (D-02c) (Wave 3)
- [x] 146-05-PLAN.md — Wire R/116 to staged files + §4 ceiling sheet + rewrite README (derived SVI, D-01 SDI, 77.7% ADI) (Wave 4)
- [x] 146-06-PLAN.md — HiPerGator re-run: R/116 + R/88 + sentinel-ZIP/SDI-unmatched queries against real data (Wave 5)

### Phase 147: Read ADDRESS_ZIP5 and retract downstream artefacts

**Goal:** Read the long-ignored `ADDRESS_ZIP5` column in `get_zip9_at_date()`, re-run R/115 and R/116, and issue written retractions for the six conclusions in phases 145–147 that were artefacts of deriving ZIP5 from `ADDRESS_ZIP9` only (50.1% apparent coverage → 96.9% actual availability).
**Requirements**: TBD
**Depends on:** Phase 146
**Plans:** 4 plans

Plans:
- [x] 147-01-PLAN.md — Discovery: column audit, 2x2 table, 12-row disagreement print, 148-DISCOVERY.md (Wave 1)
- [x] 147-02-PLAN.md — Code fix: get_zip9_at_date() ADDRESS_ZIP5 coalesce, guard, fixture extension, new test (Wave 2)
- [x] 147-03-PLAN.md — HiPerGator re-run: archive pre-148 outputs, R/115 → R/116 → R/88, fill before/after table (Wave 3, checkpoint)
- [x] 147-04-PLAN.md — Retraction: annotate six affected conclusions, update README.md (Wave 4)

### Phase 148: Centroid ZIP9 Crosswalk (Tier 3)

**Goal:** Build `data/reference/zip5_centroid_zip9_crosswalk.csv` to resolve the 59,818 encounters in the `zip5_no_zip9` tier — ZIP5-only cohort encounters where Tier 2 (modal) found no observed ZIP9 within the same ZIP5. Decide between a centroid crosswalk (D-03 route) and a ZIP5-level ADI summary (§2 cheaper route), stage the chosen file, re-run R/116, and record cohort-relevant coverage and rural degradation.
**Requirements**: none mapped (investigation deliverable — uses 148-CONTEXT.md decision IDs)
**Depends on:** Phase 147
**Plans:** 4 plans

Plans:
- [x] 148-01-PLAN.md — Gate decision (D-01: build), D-05/D-02/D-03 answers, 148-DISCOVERY.md, R/118_build_centroid_crosswalk.R (Wave 1, autonomous)
- [x] 148-02-PLAN.md — HiPerGator: run R/118, produce zip5_adi_summary.csv, record D-04(a) (Wave 2, checkpoint)
- [x] 148-03-PLAN.md — Wire utils_address.R + R/116, archive pre-148 outputs, re-run R/116 + R/88, record D-04(b/c) (Wave 3, checkpoint)
- [x] 148-04-PLAN.md — Fill D-04 figures into DISCOVERY.md + README.md, commit Phase 148 (Wave 4, autonomous)

### Phase 149: Close the ZIP Residue: Sentinel ZIPs, ADI State Coverage, Phase 148 Closure

**Goal:** [To be planned]
**Requirements**: TBD
**Depends on:** Phase 148
**Plans:** 3/3 plans complete

Plans:
- [x] 149-01-PLAN.md, 149-02-PLAN.md, 149-03-PLAN.md — 3/3 complete (VERIFICATION.md confirmed; completed 2026-08-21)

### Phase 150: ZIP5-Missing but ZIP9-Elsewhere: Patient Count and First-5 Concordance Check

**Goal:** For patients who have at least one address record with a missing ZIP5, determine how many also have a ZIP9 on another record, and for those patients check whether the first 5 digits of that ZIP9 match the non-missing ZIP5 they have on other records — quantifying whether ZIP9 can reliably backfill ZIP5 gaps.
**Requirements**: ZIP5-BACKFILL-01
**Depends on:** Phase 149
**Plans:** 1/1 plans complete

Plans:
- [x] 150-01-PLAN.md — R/120_zip5_backfill_concordance.R: load LDS_ADDRESS_HISTORY, compute 4 patient-level counts (missing-ZIP5 patients, ZIP9-elsewhere, concordant/discordant/no-compare), concordance rate + interpretation; register in R/39 + R/88 Section 15af + SCRIPT_INDEX.md; HiPerGator run checkpoint [ZIP5-BACKFILL-01] (Wave 1)

### Phase 151: Per-Patient ZIP Problem Inventory

**Goal:** Produce a per-patient roster with one row per patient ID and flags for every ZIP-related problem that patient exhibits (address coverage, sentinel ZIPs, concordance issues) and a triage category, turning Phase 150's aggregate counts into an addressable patient list.
**Depends on:** Phase 150
**Plans:** 1/1 plans complete

- [x] 151-01-PLAN.md — per-patient ZIP flag table + triage categories + R/121 registration (HiPerGator run confirmed 2026-10-09: all 8 reconciliation quantities PASS; 3,769 patients in roster; output/zip_problem_inventory_2026-10-09.xlsx + .rds written)

### Phase 152: Encounter-ZIP to Residence Distance

**Goal:** For each cohort encounter, compute the geographic distance between the ZIP recorded on the ENCOUNTER row and the patient's residential address in effect on the encounter date (LDS_ADDRESS_HISTORY, via get_zip9_at_date()). Produce an encounter-level distance table and a patient-level summary that characterizes how far patients travel for care and flags encounters whose ZIP is implausibly far from the residence on file.
**Requirements**: TBD
**Depends on:** Phase 151
**Plans:** 6/6 plans complete

Plans:
- [x] 152-01-PLAN.md — Add haversine_km() + get_zip_centroid() helpers to utils_address.R, CONFIG paths, test-122-distance.R
- [x] 152-02-PLAN.md — R/122 SECTION 1-7: encounter pull (FACILITY_LOCATION), residence resolution, centroid resolution, distance compute
- [x] 152-03-PLAN.md — R/122 SECTION 8-12: summaries, QC waterfall, xlsx+rds; register in R/39/R/88/SCRIPT_INDEX; HiPerGator run checkpoint
- [x] 152-04-PLAN.md — GAP CLOSURE: replace vroom::vroom(bg_path) with DuckDB filtered read in get_zip_centroid() ZIP9 branch
- [x] 152-05-PLAN.md — GAP CLOSURE: add CONFIG$adi_zip9_parquet and CONFIG$tiger_bg_dir to R/00_config.R

### Phase 153: Patient ZIP Calendar and Best-ZIP Selection

**Goal:** `R/utils/utils_zip_calendar.R` provides `build_patient_zip_calendar()`, `pick_best_zip()`, and `compute_encounter_distance()`; these are wired into R/122 replacing any direct call to `get_zip9_at_date()` for the encounter-distance domain, implementing AM rules 2-3 with provenance tracking.
**Requirements:** DIST-02, DIST-03, DIST-07
**Depends on:** Phase 152
**Plans:** 3/3 plans complete
- [x] 153-01-PLAN.md — Create R/utils/utils_zip_calendar.R (build_patient_zip_calendar, pick_best_zip, compute_encounter_distance; AM rules 2-3, D-04 two-zone ranking)
- [x] 153-02-PLAN.md — Wire compute_encounter_distance() into R/122 SECTION 4 + completeness waterfall sheet + SCRIPT_INDEX registration
- [x] 153-03-PLAN.md — Unit tests (test-utils-zip-calendar.R) + R/88 Section 15ai structural checks

**Success Criteria:**
1. `zip5_patient_source` is in {in_range_zip9, in_range_zip5, nearest_zip9, nearest_zip5} for every encounter row; `days_offset` is a signed integer
2. Completeness waterfall reconciles row for row with `distance_status` counts
3. `n_candidates_in_range > 1` count (patients with multiple ZIPs active on the same encounter date) is reported in QC
4. Unit tests in `tests/testthat/test-utils-zip-calendar.R` pass: duplicate periods collapse, overlapping same-ZIP periods merge, ZIP9 beats ZIP5, equal before/after offset chooses earlier period, no-address-history yields `patient_zip_missing`, open-ended period closes at study end

### Phase 154: Distribution and Histogram Deliverable

**Goal:** `encounter_distance_<date>.xlsx` is produced with 6 sheets (KEY, A_distribution_summary, B_histogram_bins, C_completeness, D_fill_offsets, QC) and 4 histogram PNGs in UF colors — figure and workbook are driven from the same binning function so they cannot drift.
**Requirements:** DIST-04
**Depends on:** Phase 153
**Plans:** 1/1 plans complete

**Success Criteria:**
1. All 4 PNGs produced per run (`encounter_distance_hist_{level}_{scale}_{date}.png` for encounter/patient x linear/log)
2. Row counts in `A_distribution_summary` equal the `computed` count from Phase 152; figure and workbook cannot disagree because both read from the same `bin_distance()` output
3. Both encounter-level and patient-level distributions are delivered; reference lines (median solid, p90 dashed) appear in UF Orange (#FA4616); bars in UF Blue (#0021A5)
4. `B_histogram_bins` sheet contains the exact bin edges and counts used to draw the PNGs

### Phase 155: Binary Indicator and Cutoff Memo

⊘ Superseded by Phase 165 (2026-10-09) — Team chose >100 mi (2026-10-08); Phase 165 delivered `far_from_care_100mi` and the CBC association workbook. 155's remaining items (sensitivity sweep sheet, PNG cutoff lines, cutoff memo) dropped as no longer needed.

**Goal:** `far_from_care` (0/1) exists in all output rows when `CONFIG$distance_cutoff_mi` is set (default NA — indicator not emitted until set), and `docs/distance_cutoff_memo.md` gives Amy/Erin the distribution-based, literature-based, and sensitivity candidates they need to make the call.
**Requirements:** DIST-05
**Depends on:** Phase 154
**Plans:** 3 plans (not executed — superseded)

Plans:
- [ ] 155-01-PLAN.md — CONFIG gate + far_from_care indicator + E_binary_by_cutoff sheet + histogram dotted lines
- [ ] 155-02-PLAN.md — docs/distance_cutoff_memo.md + D-06 AM §3 row
- [ ] 155-03-PLAN.md — F_sensitivity_cutoffs sheet (always written)


**Success Criteria:**
1. With `distance_cutoff_mi = NA` the pipeline output is byte-identical to Phase 154's — no behavioral change when cutoff is unset
2. When set, `far_from_care` (0/1) and `far_from_care_cutoff_mi` appear in every output row and the workbook gains an `E_binary_by_cutoff` sheet
3. `docs/distance_cutoff_memo.md` delivers three candidate families (distribution-based, literature-based, drive-time proxy note) with % encounters and % patients flagged at each, cross-tabulated by insurance category
4. A D-06 row is opened in AM §3 with "Decision made: pending team"

### Phase 156: Analytic Manual Write-Back and Registration

⊘ Dropped (2026-10-09) — Registration delivered by Phase 169. AM §4 Distance write-back scoped against a document that does not exist; REFERENCE_MANUAL in docs/ is the closest analogue but does not use the §3/§4 decision-row structure. No further action planned.

**Goal:** AM §4 Distance block has no empty bullets — every rule corresponds to a named function or config value — and all six AM §3 decision rows (D-01..D-06) are populated; `R/122` and `utils_zip_calendar.R` are fully registered in the pipeline's discovery/validation infrastructure and the R/88 smoke test is green.
**Requirements:** DIST-06, DIST-07
**Depends on:** Phases 152-155


**Success Criteria:**
1. AM §4 Expected Structure, Observed Issues, Cleaning Rules, and Unresolved Issues sections are all populated; every rule names a function or `CONFIG` key
2. AM §3 rows D-01..D-06 are added with date and "Affected analyses" column filled
3. `R/122` appears in `R/39_run_all_investigations.R` and `R/88_smoke_test_comprehensive.R`; both `R/122` and `R/utils/utils_zip_calendar.R` have rows in `R/SCRIPT_INDEX.md`
4. R/88 smoke test passes on HiPerGator; workbook re-issued from HiPerGator with a run date after all six phases merged

### Phase 157: 180-Day Treatment Episodes + Drug-Name Deduplication

⊘ Superseded by Phase 142 — Phase 142 delivered gantt_episodes_180.csv, gantt_detail_180.csv, and drug-name deduplication (all SUMMARY files present; R/142_gantt_180_export.R delivered). Phase 157 was written before Phase 142 was recognised as complete.

**Goal:** (1) Collapse duplicate drug names (e.g. Vinblastine variants) to one canonical label via a normalization step in the pipeline; (2) change the treatment-episode window from 90 days to 180 days and re-run all Gantt outputs. Deduplication runs first since episode boundaries depend on drug identity.
**Requirements:** TBD (see EPISODE-180-SPEC.md)
**Depends on:** Phase 156


**Source spec:** `EPISODE-180-SPEC.md` — Assign phase number 157 before use.

### Phase 158: Surveillance Modality Frequency

**Goal:** Deliver an R investigation script that counts Surveillance Strategy modalities (VariableDetails.xlsx codes, audited codeset staged as data/reference/surveillance_codeset.xlsx) among all patients with >=1 HL diagnosis code (C81* ICD-10 / 201* ICD-9), with a confirmed-cohort flag from get_hl_patient_ids(). Outputs: surveillance_modality_frequency_<date>.xlsx (KEY leftmost, A_code_presence with one row per codeset code incl. zero-count codes, B_modality_primary, C_modality_with_sensitivity, D_pre_vs_post_anchor, QC) plus a patient x modality .rds. Events counted at ID x modality x date grain, post-first-HL-dx only for surveillance. Registered in R/39, R/88, SCRIPT_INDEX; HiPerGator run with team review of A_code_presence before B/C circulate.
**Requirements:** SURV-01, SURV-02, SURV-03, SURV-04, SURV-05, SURV-06
**Depends on:** Phase 157
**Plans:** 4/4 plans complete

**Source spec:** `.planning/phases/158-surveillance-modality-frequency/158-SURVEILLANCE-BRIEF.md` — decisions L-1..L-5, open D-1..D-5.

### Phase 159: Lab Surveillance Modalities and Per-Patient Date Counts

**Goal:** Add BMP, CMP, LIPID, LFT and KIDNEY as surveillance modalities in R/147, using `lab_code_crosswalk.xlsx` as the code dictionary. Then produce a per-patient table: one row per HL any-dx patient, one column per modality (all 14), holding the number of unique dates the modality occurred after the HL anchor, within follow-up.
**Requirements**: LAB-01 .. LAB-07
**Depends on:** Phase 158
**Plans:** 4/4 plans complete

Plans:
- [x] 159-01: Stage codeset, loader extensions (load_lab_analytes, load_modality_lookup), TDD tests
- [x] 159-02: build_analyte_events(), build_analyte_presence() in utils_surveillance.R; R/147 integration
- [x] 159-03: Wire Phase 159 into R/147 (Section 4B analyte pull, an_rules, A2/E sheets, SC-4/SC-5/SC-6, per-patient .rds/.csv)
- [x] 159-04: HiPerGator run, workbook output, R/88 checks — 149 tests pass, R/147 cleanly completes (9,331 patients), release workbook cleared (2026-09-25)

### Phase 160: Surveillance Lab Accuracy and Reporting Improvements

**Goal:** Fix two lab-counting problems found in the 2026-09-25 R/147 run: raise the CMP sensitivity threshold so a plain BMP no longer qualifies; add a missing-analyte diagnostic (A3) to identify and then add the missing CO2 code. Also add female-denominator columns for breast imaging modalities, and auto-generate a codeset summary sheet on every run.
**Requirements**: IMP-01 .. IMP-06
**Depends on:** Phase 159
**Plans:** 4/4 plans complete

Plans:
- [x] 160-01-PLAN.md — Codeset edits (CMP min_analyte_count=11) + Modalities.eligible_sex + loader support [IMP-01, IMP-04] (Wave 1)
- [x] 160-02-PLAN.md — Pure functions: summarise_missing_analyte, rank_candidate_codes, compute_eligible_modality_stats, build_codeset_summary + tests [IMP-02, IMP-04, IMP-05] (Wave 2, depends on 160-01)
- [x] 160-03-PLAN.md — R/147 wiring: DEMOGRAPHIC.SEX + eligibility on B/C, A3 build + sampled candidate query, Codeset_summary, sheet order + suppression [IMP-02, IMP-04, IMP-05] (Wave 3, depends on 160-01, 160-02)
- [x] 160-04-PLAN.md — R/88 Phase 160 block + SCRIPT_INDEX + README; HiPerGator run + A3 review + add confirmed code(s) to Lab_Analytes checkpoints [IMP-03, IMP-06] (Wave 4, depends on 160-03)
 (completed 2026-09-25)

### Phase 161: Death-date Plausibility and Follow-up End Definition

**Goal:** Fix the 46 patients with `hl_anchor_date >= follow_end` and the 261 decedents (19.4%) whose recorded death date precedes confirmed clinical activity. Implement a shared `resolve_death_date()` utility (30-day grace period, earliest-consistent-date rule for conflicts, D2 flag-not-exclude for implausible dates), redefine `follow_end` to use latest observed activity rather than admit date only, and audit every script that reads DEATH to confirm it uses the shared utility.
**Requirements**: TBD
**Depends on:** Phase 160
**Plans:** 9/9 plans complete

Plans:
- [x] 161-01-PLAN.md — Fix R/03 ingest: type DEATH_DATE_IMPUTE as VARCHAR; rebuild DuckDB (Wave 1)
- [x] 161-02-PLAN.md — Re-run diagnostic on rebuilt DB; record n_conflicting / n_death_max_reconciles (Wave 2)
- [x] 161-03-PLAN.md — Shared resolve_death_date() utility in utils_death.R; sensitivity table at N=0/30/60/90/365 (Wave 3, team sign-off required)
- [x] 161-04-PLAN.md — Redefine compute_followup(): obs_end + resolved death date + 3-level fu_status (Wave 3)
- [x] 161-05-PLAN.md — R/147 reporting: death_flag counts, sensitivity exclusion analysis, anchor-day classification (Wave 4)
- [x] 161-06-PLAN.md — Tests: test-161-death-plausibility.R fixtures + R/88 assertions (Wave 4)
- [x] 161-07-PLAN.md — Audit all DEATH-reading scripts for resolve_death_date() usage (Wave 4)
- [x] 161-08-PLAN.md — HiPerGator full pipeline re-run + before/after comparison (Wave 5)

### Phase 162: Export Patient Modality Dates (no _any columns)

**Goal:** Wire `R/162_export_patient_modality_dates.R` into the pipeline's registration and validation infrastructure. The script already exists; this phase adds the INTERNAL header comment, RDS-source logging, R/39 registration, SCRIPT_INDEX row, and R/88 Section 15an (8 checks), then confirms the CSV is produced on HiPerGator.
**Requirements**: REG-162-01, REG-162-02, SMOKE-162-01, RUN-162-01
**Depends on:** Phase 161
**Plans:** 1/1 plans complete

Plans:
- [x] 162-01-PLAN.md — INTERNAL comment + RDS-date log (R/162), R/39 + SCRIPT_INDEX registration, R/88 Section 15an (8 checks: 4 structural + 4 output-level), HiPerGator run checkpoint [REG-162-01, REG-162-02, SMOKE-162-01, RUN-162-01] (Wave 1)

### Phase 163: Drop diagnosis-code surveillance rows; Codeset_summary by modality

**Goal:** Stop R/147 from counting DIAGNOSIS-table Z-codes as surveillance events (4 rows excluded); rebuild Codeset_summary as per-modality stacked blocks replacing the cross-modality layout.
**Requirements**: TBD
**Depends on:** Phase 162
**Plans:** 1/1 plans complete

Plans:
- [x] 163-01-PLAN.md — R/147 changes: exclude DIAGNOSIS rows, downstream sheets, Codeset_summary by modality, KEY/QC updates (Wave 1)

### Phase 164: Doxorubicin generic name

**Goal:** [To be planned]
**Requirements**: TBD
**Depends on:** Phase 163
**Plans:** 1/1 plans complete

Plans:
- [x] 164-01-PLAN.md — Doxorubicin generic name collapse: DRUG_NAME_ALIASES + MEDICATION_LOOKUP + R/88 checks (SUMMARY confirmed; R/164_dox_baseline_counts.R delivered)


<details>
<summary>✅ v3.10 Distance Missingness & Script Fixes (Phases 178-180) — SHIPPED 2026-10-13</summary>

- [x] Phase 178: Script Fixes (3/3 plans) — completed 2026-10-13
- [x] Phase 179: CBC Patient-Year Analysis — Missing-Distance Bias Check (2/2 plans) — completed 2026-10-13
- [x] Phase 180: CBC Missing-Exposure Bounding and Capture Check (1/1 plan) — completed 2026-10-13

See `.planning/milestones/v3.10-ROADMAP.md` for full phase details.

</details>

## ✅ v3.7 Access, Survivorship Rates & NHL Episode Subsets (Shipped 2026-10-09) — 5 phases, 10 plans — see [milestones/v3.7-ROADMAP.md](.planning/milestones/v3.7-ROADMAP.md)


## ✅ v3.8 Pipeline Refresh & Phase 130 Close-out (Shipped 2026-10-12) — 4 phases, 6 plans — see [milestones/v3.8-ROADMAP.md](.planning/milestones/v3.8-ROADMAP.md)

<details>
<summary>✅ v3.8 Pipeline Refresh & Phase 130 Close-out (Phases 170-173) — SHIPPED 2026-10-12</summary>

- [x] Phase 170: R/147 Re-run and Verification (3/3 plans) — completed 2026-10-09
- [x] Phase 171: Survivorship Workbook Refresh (1/1 plan) — completed 2026-10-12
- [x] Phase 172: Phase 164 Close-out and R/170 NHL Subsets (1/1 plan) — completed 2026-10-12
- [x] Phase 173: Phase 130 DoI Registration and HiPerGator Gate (1/1 plan) — completed 2026-10-12

</details>



<details>
<summary>✅ v3.9 Pipeline Hygiene (Phases 174-177) — SHIPPED 2026-10-12</summary>

- [x] Phase 174: Smoke-Check Discrepancy (1/1 plans) — completed 2026-10-12
- [x] Phase 175: R/88 Exit-Status Hardening (1/1 plans) — completed 2026-10-12
- [x] Phase 176: Phase 151 Close-Out (1/1 plans) — completed 2026-10-12
- [x] Phase 177: NEEDS_TEMPORAL_MATCH Sizing Memo (2/2 plans) — completed 2026-10-12 (Document only — 0 fillable encounters)

See `.planning/milestones/v3.9-ROADMAP.md` for full phase details.

</details>

### Phase 201: ABVD and Tumor-Registry Lymphoma Flags in gantt_episodes_180

**Goal:** [To be planned]
**Requirements**: TBD
**Depends on:** Phase 200
**Plans:** 0 plans

Plans:
- [ ] TBD (run /gsd:plan-phase 201 to break down)

---

<details>
<summary>✅ v3.11 CBC Team Deliverable, Distance Completeness, Survivorship Modeling (Phases 181–184) — SHIPPED 2026-10-17</summary>

- [x] Phase 181: CBC Prior-Year vs Distance (1/1 plan) — completed 2026-10-14
- [x] Phase 182: Facility ZIP Recovery (3/3 plans) — completed 2026-10-14
- [x] Phase 182.1: ZIP Centroid Mapping for Unique/PO-Box and Placeholder ZIPs (4/4 plans) — completed 2026-10-15
- [x] Phase 183: MICE Sensitivity for Distance (2/2 plans) — completed 2026-10-15
- [x] Phase 184: Survivorship Modality Rates and Distance × Modality Interaction (2/2 plans) — completed 2026-10-22

See `.planning/milestones/v3.11-ROADMAP.md` for full phase details.

</details>


<details>
<summary>✅ v3.12 Team To-Do Close-out (Phases 185–189) — SHIPPED 2026-10-27</summary>

- [x] Phase 185: Phase 184 Close-out and Modality Rates (1/1 plan) — completed 2026-10-22
- [x] Phase 186: Survivorship Rate Granularity (1/1 plan) — completed 2026-10-22
- [x] Phase 187: Anthracycline Exposure Variables (1/1 plan) — completed 2026-10-22
- [x] Phase 188: Echo Rate Since Anthracycline (4/4 plans) — completed 2026-10-27
- [x] Phase 189: Team Deliverables and Milestone Close-out (4/4 plans) — completed 2026-10-27

See `.planning/milestones/v3.12-ROADMAP.md` for full phase details.

</details>

## ✅ **v3.13 Analytic Manual Fill-out and Verification** (Shipped 2026-11-06)

**Milestone Goal:** Bring `AnalyticManual_2026.01.30.docx` up to date with the work done in this repo. Every existing statement is checked against code and given a verdict. Every empty section the repo can answer is drafted from code, config, planning decisions, and team meeting notes. The result is a tracked-change new version of the manual and an evidence workbook tying each statement to its code source.

### Phases

- [x] **Phase 190: Evidence Map** — Read-only crosswalk from manual to repo sources; every item has a status (completed 2026-10-27)
- [x] **Phase 191: Verify Existing Entries** — Verdicts for all FILLED-NEEDS-CHECK rows; L1–L9 leads answered; D-191-NN decisions created for mismatches (completed 2026-10-28)
- [x] **Phase 192: Draft New Content** — New paragraphs for all EMPTY-REPO-CAN-ANSWER domains; mismatches parked in §8
 (completed 2026-10-28)
- [ ] **Phase 193: Produce Updated Manual** (5 plans) — Tracked-change .docx (lxml OOXML) + c0/c1 replies + evidence workbook + Word review
- [ ] **Phase 194: Team Review Package and Close-out** — Cover email, decision log, SCRIPT_INDEX; R/88 only if script is pipeline-registered

### Phase Details

### Phase 190: Evidence Map
**Goal**: Every item in the analytic manual has a documented status and a repo source reference so Phase 191 knows exactly where to start checking
**Depends on**: Nothing (first v3.13 phase; manual inputs must be copied to docs/analytic_manual/ before starting)
**Requirements**: AM-MAP-01, AM-MAP-02, AM-MAP-03

**Success Criteria** (what must be TRUE):
  1. `AM-EVIDENCE-MAP.md` exists in `.planning/phases/190-evidence-map/` with every manual section represented and every item assigned a status from {FILLED-NEEDS-CHECK, EMPTY-REPO-CAN-ANSWER, EMPTY-NEEDS-TEAM, OUT-OF-SCOPE}
  2. `am_evidence_<date>.xlsx` (draft) exists in `output/` with KEY leftmost and one row per manual item; no patient IDs and no unsuppressed counts 1–10
  3. Repo domains not yet in the manual are listed (AM-MAP-02 list: single-health-system flag, MED_ADMIN/DISPENSING chemo, drug-name normalization, first-line regimens, anthracycline exposure, CBC definition, RUCA/RUCC rurality, SDI, DoI, HL vs NHL classification, post-death encounters)
  4. Team decisions mined from TeamMtgNotes2026.docx and phase CONTEXT.md files are catalogued; D-190-01 (OneFLquestions document location) is recorded with its default resolution
**Plans**: 3 plans
Plans:
- [x] 191-01-PLAN.md — R verification script (V1_SOURCE..V6_DEATH) + HiPerGator checkpoint
- [x] 191-02-PLAN.md — Write AM-VERDICTS.md and D-191-NN rows in AM-MAP-03
- [x] 191-03-PLAN.md — verdicts-export subcommand + am_verdicts workbook + STATE.md update

### Phase 191: Verify Existing Entries
**Goal**: Every `FILLED-NEEDS-CHECK` item from Phase 190 has a documented verdict with a code citation; Amy's open comments and the Insurance "Gerard to confirm" item are answered; mismatches are logged as team decisions, not fixed
**Depends on**: Phase 190
**Requirements**: AM-VER-01, AM-VER-02, AM-VER-03, AM-VER-04

**Success Criteria** (what must be TRUE):
  1. `am_verification_<date>.xlsx` exists with KEY leftmost and one sheet per verification check; every FILLED-NEEDS-CHECK row has a verdict (MATCH, MISMATCH, PARTIAL, or CANNOT-VERIFY) and an evidence citation (script + line, CONFIG key, or decision ID)
  2. Leads L1–L9 are each answered — L1–L6 via read-only HiPerGator queries from the verification script; L5/L7/L8/L9 via code-reading citations (no queries)
  3. Amy's comments c0 and c1 and the Insurance "Gerard to confirm" item each have an explicit written answer recorded in the workbook
  4. Every MISMATCH has a corresponding D-191-NN row in the decision log; no manual text and no code changed in this phase
**Plans**: 3 plans
Plans:
- [x] 191-01-PLAN.md — R verification script (V1_SOURCE..V6_DEATH) + HiPerGator checkpoint
- [x] 191-02-PLAN.md — Write AM-VERDICTS.md and D-191-NN rows in AM-MAP-03
- [ ] 191-03-PLAN.md — verdicts-export subcommand + am_verdicts workbook + STATE.md update

### Phase 192: Draft New Content
**Goal**: Every section the repo can answer has a drafted paragraph tagged to its source; mismatches are parked in §8 as open questions, not resolved
**Depends on**: Phase 191
**Requirements**: AM-FILL-01, AM-FILL-02, AM-FILL-03, AM-FILL-04

**Success Criteria** (what must be TRUE):
  1. `AM-DRAFT.md` in `.planning/phases/192-draft-new-content/` contains drafted text for §0 front matter, §1 Data Ingest, §2 Cohort, and §3 Decision Log; every statement is tagged with its source (script:line, CONFIG key, or decision ID)
  2. Each EMPTY-REPO-CAN-ANSWER domain from Phase 190 has a new §4 block in AM-DRAFT.md using the manual's format (Expected structure / Observed issues / Cleaning rules applied / Unresolved issues)
  3. §5 EHR vs Claims, §7 Status Tracker, §8 Parking Lot, and §11 Known Limitations are drafted where the repo has a source; §6 sign-off boxes are annotated with the responsible party but left unfilled
  4. Every Phase 191 MISMATCH appears in §8 as an open question attributed to its D-191-NN decision ID — none appear as resolved text anywhere else in the draft
**Plans**: 3 plans
Plans:
- [x] 192-01-PLAN.md — Add draft-check subcommand to am_evidence_map.py (D-26 rules)
- [x] 192-02-PLAN.md — Write AM-DRAFT.md §0–§3, §5–§8, §11 and Appendices A1–A4
- [x] 192-03-PLAN.md — Write all 12 repo-only §4 domain blocks (SHS–PDE)

### Phase 192.1: Autoimmune Diagnosis Flags in Gantt Episodes

**Goal:** Add has_autoimmune_dx (logical) and first_autoimmune_dx_date (Date) as patient-level columns 21-22 to every Gantt episode output, sourced from DuckDB DIAGNOSIS via prefix-matched ICD-10/ICD-9 autoimmune codes; existing rows, columns, and values unchanged
**Requirements**: AUTOIMMUNE-FLAG-01, AUTOIMMUNE-FLAG-02, AUTOIMMUNE-FLAG-03, AUTOIMMUNE-FLAG-04, AUTOIMMUNE-FLAG-05
**Depends on:** Phase 192
**Plans:** 1/1 plans complete

Plans:
- [x] 192.1-01-PLAN.md -- AUTOIMMUNE_DX_CODES constant + is_autoimmune_code() helper + Gantt column injection (R/52, R/142, R/170 D-09 re-pin) + R/88 checks + testthat fixtures [AUTOIMMUNE-FLAG-01 through 05] (Wave 1-5)

### Phase 192.2: ICD-9 Autoimmune Codes in Gantt Episodes (INSERTED)

**Goal:** Add ICD-9 equivalents from the team workbook to the Phase 192.1 autoimmune flag, so a patient whose only qualifying diagnosis is an ICD-9 code gets `has_autoimmune_dx = TRUE` and a `first_autoimmune_dx_date` in `gantt_episodes.csv` and `gantt_episodes_180.csv`; add `autoimmune_dx_code_system` column
**Requirements**: AUTOIMMUNE-FLAG-01, AUTOIMMUNE-FLAG-02, AUTOIMMUNE-FLAG-03, AUTOIMMUNE-FLAG-04
**Depends on:** Phase 192.1
**Plans:** 3/3 plans complete

Plans:
- [x] 192.2-01-PLAN.md — Populate AUTOIMMUNE_DX_CODES$icd9 (12 keys) + extend summarise_autoimmune_dx() with autoimmune_dx_code_system
- [x] 192.2-02-PLAN.md — Write autoimmune_dx_code_system as 23rd column in R/52, R/142, R/170; D-08 regression + PRE1922 baselines
- [x] 192.2-03-PLAN.md — R/88: remove outdated 15ba checks, add SECTION 15bb Phase 192.2 checks (a)-(h)
 (completed 2026-11-03)

### Phase 192.3: Distance >100 mi vs CBC stratified by SOURCE (Medicare reassigned to address source) (INSERTED)

**Goal:** Re-run the far-from-care (>100 mi) × CBC association (R/165_distance_cbc_association.R / utils_distance_cbc.R) stratified by data SOURCE. Encounters whose SOURCE is Medicare get the SOURCE of the patient's address record instead. New sheets BY_SOURCE_enc, BY_SOURCE_pat, SOURCE_REASSIGN_QC added to the distance-CBC workbook; Mantel–Haenszel pooled OR + Breslow–Day.
**Requirements**: TBD
**Depends on:** Phase 192.2
**Plans:** 2/3 plans executed

Plans:
- [x] 192.3-01-PLAN.md — Step-0 SOURCE discovery probe (R/192); prints ENCOUNTER/LDS SOURCE freq tables; blocks Plans 02 and 03
- [x] 192.3-02-PLAN.md — R/165 SOURCE stratification: assign_analytic_source() helper, CONFIG keys, BY_SOURCE_enc/pat/_addr, SOURCE_REASSIGN_QC, MH+Breslow-Day, regression check
- [ ] 192.3-03-PLAN.md — R/181 SOURCE stratification: same new sheets as Plan 02 for prior-year CBC workbook, with year-1 window patient SOURCE and whole-record fallback

### Phase 192.4: Distance x CBC telehealth payer source composition (INSERTED)

**Goal:** TBD
**Requirements**: TBD
**Depends on:** Phase 192.3
**Plans:** 0/0 plans executed

### Phase 193: Produce Updated Manual
**Goal**: A new versioned manual copy exists with all Phase 192 content inserted as tracked changes; the evidence workbook is finalized; the original file is untouched
**Depends on**: Phase 192
**Requirements**: AM-DOC-01, AM-DOC-02, AM-DOC-03

**Success Criteria** (what must be TRUE):
  1. `AnalyticManual_<YYYY.MM.DD>.docx` exists in `docs/analytic_manual/` as a new versioned copy with all Phase 192 drafted content inserted as Word tracked changes authored "Gerard Garvan"; the original `AnalyticManual_2026.01.30.docx` is byte-for-byte unchanged
  2. Amy's existing comments in the original have replies citing Phase 191 answers; the document version field and "Date last updated" field are updated in the new copy
  3. `am_evidence_<date>.xlsx` (finalized) exists in `output/` with KEY leftmost; columns: AM section, item, manual text, verdict/status, repo source, decision ID, notes; all counts 1–10 suppressed; no patient IDs
**Plans**: 5 plans
Plans:
- [x] 193-01-PLAN.md — 193-PREFLIGHT.md inventory (D-11) + am_manual_lib.py OOXML helpers / ID-space scanner / anchor matcher [AM-DOC-01, AM-DOC-02] (Wave 1)
- [x] 193-02-PLAN.md — build_operations() classifier (M1/M2, D-13, D-34) + 193-OPERATIONS.json with dry-run anchor resolution (D-12a) [AM-DOC-01, AM-DOC-02] (Wave 2, depends on 193-01)
- [ ] 193-03-PLAN.md — tracked-change builders + reply threading (D-12/D-14) + apply_operations() producing AnalyticManual_2026.10.28.docx with reject-all/accept-all proofs (D-15) [AM-DOC-01, AM-DOC-02] (Wave 3, depends on 193-02)
- [ ] 193-04-PLAN.md — manual-export subcommand (D-08) + full D-15 QA suite + reconciliation + am_evidence_<date>.xlsx (D-09/D-17) + STATE.md AUTOMATED-QA-PASSED [AM-DOC-03] (Wave 4, depends on 193-03)
- [ ] 193-05-PLAN.md — human Word review checkpoint (D-16) + STATE.md WORD-REVIEW-APPROVED [AM-DOC-01, AM-DOC-02, AM-DOC-03] (Wave 5, depends on 193-04)

### Phase 194: Team Review Package and Close-out
**Goal**: The team has everything needed to review the manual changes and make the pending decisions; the planning record is closed out
**Depends on**: Phase 193
**Requirements**: AM-TEAM-01, AM-TEAM-02, AM-TEAM-03

**Success Criteria** (what must be TRUE):
  1. A cover email draft exists addressed to Amy (cc Erin, Ray) summarizing: what was filled, what was confirmed, each mismatch needing a team decision, and items requiring MPI input; signed "Best, Gerard"
  2. All team decision rows are current: D-190-01, D-190-02, D-193-01, and all D-191-NN rows exist in the decision log with status and default resolution documented
  3. The verification script (R/NNN_am_verification.R) is listed in R/SCRIPT_INDEX.md; if added to the R/39 pipeline, it is also registered in R/39 and structural checks added to R/88 with R/88 passing on HiPerGator; if kept standalone, no R/39 or R/88 change required
**Plans**: 3 plans
Plans:
- [ ] 191-01-PLAN.md — R verification script (V1_SOURCE..V6_DEATH) + HiPerGator checkpoint
- [ ] 191-02-PLAN.md — Write AM-VERDICTS.md and D-191-NN rows in AM-MAP-03
- [ ] 191-03-PLAN.md — verdicts-export subcommand + am_verdicts workbook + STATE.md update

### Progress

| Phase | Milestone | Plans Complete | Status | Completed |
|-------|-----------|----------------|--------|-----------|
| 190. Evidence Map | v3.13 | 1/1 | Complete    | 2026-10-27 |
| 191. Verify Existing Entries | v3.13 | 3/3 | Complete    | 2026-10-28 |
| 192. Draft New Content | v3.13 | 3/3 | Complete    | 2026-10-28 |
| 193. Produce Updated Manual | v3.13 | 4/5 | In Progress — pending Word review | — |
| 194. Reference Manual Regeneration | v3.13 | 4/4 | Complete | 2026-11-06 |
| 196. Phase A: Delivered-Output Fixes + Rerun | cross-milestone | 1/1 | Complete | 2026-11-11 |
| 197. Phase B: Pipeline Hardening | cross-milestone | 9/9 | Complete | 2026-11-12 |
| 198. NDC Crosswalk: Obsolete-NDC Fallback | cross-milestone | 0/1 | Planned |  |

### Phase 197: Phase B: Pipeline Hardening
**Goal**: Harden pipeline mechanics: fix run order, enforce single writer for treatment_episodes.rds, pin unpinned file picks, add overwrite protection, give rxnorm cache a single owner, add config safety rollback to R/98, and deliver an R/183 MICE convergence diagnostic.
**Depends on**: Phase 196
**Requirements**: audit findings from 2026-11-10-dependency-audit.md, 196-SUMMARY.md Phase B backlog
**Plans**: 9 plans
Plans:
- [x] 197-01-PLAN.md — Run order: R/53 before R/29 in R/39; R/26 writes stage1; treatment_episodes.rds single owner; column guards; R/02 dedup (Wave 1)
- [x] 197-02-PLAN.md — Column guard after R/29: post-write assert on treatment_episodes columns/types/keys (Wave 2, depends on 197-01)
- [x] 197-03-PLAN.md — Pin unpinned latest-file picks: resolve_input() helper; apply to R/162, R/163, R/167, R/168, R/180, R/183 and remaining audit list (Wave 2)
- [x] 197-04-PLAN.md — Overwrite protection: versioned_output_path() helper; apply to delivered-output writers; R/186/R/188 central run_date (Wave 2)
- [x] 197-05-PLAN.md — rxnorm cache single owner: R/105 writes, R/131 reads; staleness message; idempotency guard fix (Wave 2)
- [x] 197-06-PLAN.md — Config safety: R/98 .bak + rollback + source verify; trim_config_bak() helper; stale .bak cleanup note (Wave 1)
- [x] 197-07-PLAN.md — Small fixes: check_cohort_fingerprint path; R/02 sort by ID (Wave 1)
- [x] 197-08-PLAN.md — R/183 MICE diagnostic: COLLAPSE_RARE_SOURCE flag (OFF); convergence diagnostic tool; MICE-CONVERGENCE.md (Wave 2)
- [x] 197-09-PLAN.md — dep_map rerun: document HiPerGator command; write 197-SUMMARY.md and 197-RERUN-VERIFICATION.md (Wave 3)
- **HiPerGator verification PASS 2026-11-12:** fingerprint PASS (8770 rows/IDs, md5 4cee245c…); mice convergence PASS (maxit=20 retained — D-197-12); dep_map v6 gate 15/15 PASS.

### Phase 198: NDC Crosswalk: Obsolete-NDC Fallback
**Goal**: Apply `ndcstatus.json?ndc=` second pass for OBSOLETE NDCs in R/108, reusing the R/109 D-09 cache; propagate any new chemo matches through the downstream chain; get SME confirmation on chemo_rxnorm scope.
**Depends on**: Phase 197 (complete)
**Requirements**: 198-CONTEXT.md
**Plans**: 1 plan (TBD)
Plans:
- [ ] 198-01-PLAN.md — R/108 obsolete-NDC re-query; cache reuse; rerun chain R/108 → R/10 → R/11 → R/25 → R/26 → R/28 → R/53 → R/29 → consumers; SME confirmation on chemo_rxnorm scope

### Phase 199: Immune and Brentuximab Flags in gantt_episodes_180
**Goal**: Add three patient-level columns to gantt_episodes_180.csv (cols 24–26): `immune_flag` (ever Rituximab or Methotrexate AND ever dx M05, M06, M31.3, M31.7, L10.0 / 714.0, 714.1, 714.2, 714.8x, 714.9, 446.4, 446.0, 694.4), `ever_brentuximab`, and `immune_flag_dx` (plain-language qualifying diagnoses when immune_flag is TRUE). Logic lives in R/142.
**Depends on**: Phase 198
**Plans**: 3 plans
Plans:
- [x] 205-01-PLAN.md — Regimen dictionary + LOT engine in R/utils/utils_regimen.R (new utility; unit tests)
- [x] 205-02-PLAN.md — Wire engine into R/28 (replace regimen_label) + remove Phase 201b relabel block from R/142
- [ ] 205-03-PLAN.md — Per-patient LOT output (output/internal/), reconciliation table, Gantt regression guard, R/88 SMOKE-205-01
Plans:

### Phase 200: Immunotherapy MED_ADMIN DISPENSING capture fix
**Goal**: Fix extract_immunotherapy_dates_with_codes() in R/26, which currently filters MED_ADMIN and DISPENSING on RXNORM_CUI — a column neither table has — so immunotherapy never reads those tables. Switch to get_chemo_hits()-style matching (MEDADMIN_CODE/MEDADMIN_TYPE for MED_ADMIN; NDC→RxNorm crosswalk for DISPENSING) against immunotherapy_rxnorm; add rituximab RxNorm codes and biosimilar HCPCS Q5115/Q5119/Q5123 to the treatment code lists; report before/after counts by drug; rerun R/26 → R/28 → R/29 → R/52 → R/142 and dependent outputs.
**Depends on**: Phase 199
**Plans**: 3 plans
Plans:
- [x] 205-01-PLAN.md — Regimen dictionary + LOT engine in R/utils/utils_regimen.R (new utility; unit tests)
- [ ] 205-02-PLAN.md — Wire engine into R/28 (replace regimen_label) + remove Phase 201b relabel block from R/142
- [ ] 205-03-PLAN.md — Per-patient LOT output (output/internal/), reconciliation table, Gantt regression guard, R/88 SMOKE-205-01
Plans:


---

### v3.14 HL Treatment Detection Quality (Active)

**Milestone Goal:** Validate pipeline treatment-capture sensitivity against the tumor registry (Phase 202), characterize confirmed-cohort patients with no captured treatment (Phase 203), close the MED_ADMIN name-based drug capture gap in R/26 (Phase 204), and replace the R/28 `regimen_label` and Phase 201 relabel block with a date-level regimen + line-of-therapy engine covering all treatment types (Phase 205). No cohort-membership changes in any phase.

## Phases (v3.14)

- [x] **Phase 202: Tumor-Registry Treatment Sensitivity** -- Inspect TR columns, compare registry vs Gantt capture, deliver sensitivity workbook (TRVAL-01..07) (completed 2026-11-14)
- [x] **Phase 203: No-Treatment Patient Characterization** -- Side-by-side profile of 3,246 no-treatment vs 4,450 treated patients, with registry join and candidate eligibility rule (NOTX-01..07) (completed 2026-11-14)
- [x] **Phase 204: MED_ADMIN Name-Based Capture** -- Add RAW_MEDADMIN_MED_NAME matching in R/26, rerun downstream chain, regression guard (MCAP-01..05) (completed 2026-11-14; 204-03 R/88 section not executed; R/204_gantt_before_after.R pending HiPerGator run)
- [ ] **Phase 205: Regimen + Line-of-Therapy Engine** -- Date-level regimen dict + LOT counter, replaces R/28 `regimen_label` and Phase 201 relabel block; unit tests + Gantt regression guard (REGL-01..08) (candidate built 2026-11-14, run 5 QC pass; NOT shipped, pending team decisions; see 205-VERIFICATION.md)

## Phase Details (v3.14)

### Phase 202: Tumor-Registry Treatment Sensitivity

**Goal**: Analysts can quantify how completely the Gantt pipeline captures treatments documented in the tumor registry, with sensitivity reported by treatment type, partner site, and diagnosis year -- and the reverse (PPV-direction) agreement reported from the pipeline's side.
**Depends on**: Phase 201
**Requirements**: TRVAL-01, TRVAL-02, TRVAL-03, TRVAL-04, TRVAL-05, TRVAL-06, TRVAL-07

**Design constraints:**
- TR column names (TR1/TR2/TR3 chemo, radiation, immunotherapy, transplant summary + first-course dates) inspected by probe run before any comparison code is written (TRVAL-01)
- Denominator = TR HL patients present in gantt_episodes_180 (approx. 600); 121 TR-HL patients outside confirmed_hl_cohort.rds reported as a separate "not in pipeline" row, excluded from sensitivity denominator
- Capture classification: exact match, +/-30 d, +/-90 d, not captured, no treatment in registry
- <11 suppression on all patient counts in every output cell
- KEY sheet leftmost; sheets: KEY, A_sensitivity, B_date_diff, C_by_source, D_by_year, QC
- R/88 section verifies script exists, workbook sheets present, suppression applied
- Can run in parallel with Phase 203

**Success Criteria** (what must be TRUE):
  1. A schema probe of TR1/TR2/TR3 columns is documented and all comparison code uses only column names confirmed in that probe
  2. Sensitivity table (A_sensitivity) reports % of registry-flagged treatments captured by the pipeline for each treatment type, with numerators and denominators both shown and suppressed where < 11
  3. Date-difference distribution (B_date_diff) shows counts at exact/+/-30 d/+/-90 d/not-captured tiers by treatment type; the 121 not-in-pipeline TR patients appear as a footnote row, not in the denominator
  4. Reverse/PPV sheet reports, for each pipeline-captured treatment type, what fraction have a matching registry record
  5. R/88 smoke-test section exits 0: script file exists, workbook present, KEY leftmost, all five content sheets present, suppression confirmed
**Plans**: 3 plans
- [x] 202-01-PLAN.md — Schema probe (PENDING HIPERGATOR) + R/202 scaffold with IS_LOCAL guard, pin env vars, TR column constants, population join (denominator ≈600, footnote=121)
- [x] 202-02-PLAN.md — Capture classification function + A_sensitivity, B_date_diff, C_by_source, D_by_year, PPV_reverse sheets + styled xlsx (KEY leftmost, UF colours)
- [x] 202-03-PLAN.md — R/88 SECTION 15be smoke checks + SCRIPT_INDEX registration + parse verification

### Phase 203: No-Treatment Patient Characterization

**Goal**: The team has a complete, side-by-side profile of the approx. 3,246 confirmed-cohort patients with no captured treatment vs the 4,450 treated patients, with registry treatment fields joined and a candidate "treatment observable" eligibility rule documented for team decision -- but not applied.
**Depends on**: Phase 201 (and Phase 202 for the registry join in NOTX-04 -- plan Phase 202 first)
**Requirements**: NOTX-01, NOTX-02, NOTX-03, NOTX-04, NOTX-05, NOTX-06, NOTX-07

**Design constraints:**
- No cohort-membership changes; no eligibility rule applied in this phase
- All characteristics (NOTX-01 through NOTX-04) reported for both no-treatment and treated groups side by side (NOTX-06)
- Registry treatment fields joined from Phase 202 output (NOTX-04); Phase 203 must run after Phase 202 completes
- "Treatment observable" rule documented as a proposed team decision item with patient counts, not applied (NOTX-05)
- <11 suppression on all patient counts; KEY leftmost; sheets: KEY, A_profile, B_reasons_waterfall, C_by_source, D_candidate_rules, QC
- R/88 section for Phase 203 required

**Success Criteria** (what must be TRUE):
  1. A_profile sheet presents every NOTX-01..NOTX-04 characteristic with no-treatment and treated counts in adjacent columns; counts < 11 are suppressed
  2. B_reasons_waterfall documents the fraction of no-treatment patients where: first_hl_dx_date precedes the data window, encounters within +/-90 days of dx are absent, or registry shows treatment the pipeline did not capture
  3. Registry treatment fields from Phase 202 are joined for no-treatment patients; patients where the registry indicates treatment was given appear as a named stratum
  4. D_candidate_rules sheet documents the proposed "treatment observable" eligibility rule with patient counts for both groups, with a clear label that the rule is not applied
  5. R/88 smoke-test section exits 0: script exists, workbook present, KEY leftmost, all four content sheets and QC present
**Plans**: 4 plans
- [x] 203-01-PLAN.md — Schema probe (PENDING HiPerGator) + R/203 scaffold with pinned inputs and cohort split into no_tx/treated
- [x] 203-02-PLAN.md — NOTX-01..NOTX-04 characterization for both groups (data-window truncation, peri-dx encounters, demographics/care, registry treatment join)
- [x] 203-03-PLAN.md — NOTX-05 candidate treatment-observable rule (not applied) + styled xlsx (KEY, A_profile, B_reasons_waterfall, C_by_source, D_candidate_rules, QC) with <11 suppression
- [x] 203-04-PLAN.md — R/88 SECTION 15bf smoke checks

### Phase 204: MED_ADMIN Name-Based Capture

**Goal**: R/26 captures drug administrations from RAW_MEDADMIN_MED_NAME using DRUG_NAME_ALIASES canonicalization, adding a "MED_ADMIN_NAME" source tag; the before/after gain is quantified per drug; all downstream outputs are regression-checked; and a QC list of newly matched name strings is produced for manual false-positive review.
**Depends on**: Phase 201
**Requirements**: MCAP-01, MCAP-02, MCAP-03, MCAP-04, MCAP-05

**Design constraints:**
- Name-based capture added alongside existing code-based capture in R/26; source tagged "MED_ADMIN_NAME" for traceability
- DRUG_NAME_ALIASES canonicalization used for string matching (not ad-hoc regex)
- Minimum drugs reported in before/after: rituximab, brentuximab, MTX
- Downstream rerun: R/28 -> R/29 -> R/52 (90-day Gantt) AND R/142 (180-day Gantt); regression check on both outputs -- unchanged columns must match pre-Phase-204 values
- Script stops for manual review if any unexpected drug family appears in matched MED_NAME strings (MCAP-05 safety gate)
- output/internal/ before/after RDS snapshots written; R/88 checks added for name-based capture and regression guard
- Must precede Phase 205

**Success Criteria** (what must be TRUE):
  1. R/26 reads RAW_MEDADMIN_MED_NAME and produces name-matched rows tagged source = "MED_ADMIN_NAME"; DRUG_NAME_ALIASES is the sole canonicalization path (no ad-hoc regex)
  2. Before/after administration counts are reported for at minimum rituximab, brentuximab, and MTX; output/internal/ holds both the pre- and post-Phase-204 treatment RDS snapshots
  3. Regression check on gantt_episodes (90-day) and gantt_episodes_180 (180-day) confirms all pre-Phase-204 columns are byte-identical; any deviation halts the script
  4. The QC MED_NAME list (record counts, patient counts, suppressed to <11) is produced for manual review; script halts automatically if a name string maps to an unexpected drug family
  5. R/88 checks confirm name-based capture logic is present and the regression guard is active
**Plans**: 3 plans
Plans:
- [ ] 205-01-PLAN.md — Regimen dictionary + LOT engine in R/utils/utils_regimen.R (new utility; unit tests)
- [ ] 205-02-PLAN.md — Wire engine into R/28 (replace regimen_label) + remove Phase 201b relabel block from R/142
- [ ] 205-03-PLAN.md — Per-patient LOT output (output/internal/), reconciliation table, Gantt regression guard, R/88 SMOKE-205-01

### Phase 205: Regimen + Line-of-Therapy Engine

**Goal**: A date-level regimen + line-of-therapy engine exists in the pipeline, covering Chemotherapy and Immunotherapy administrations and SCT for LOT boundaries; it replaces R/28 `regimen_label` and the Phase 201 relabel block in R/142; per-patient LOT output is written to output/internal/; the Gantt schema change is guarded by regression; and unit tests cover the regimen dictionary and LOT rule.
**Depends on**: Phase 204
**Requirements**: REGL-01, REGL-02, REGL-03, REGL-04, REGL-05, REGL-06, REGL-07, REGL-08

**Design constraints:**
- Regimen dictionary in R/00_config.R covers all named families: ABVD, AVD, BV+AVD, Nivo+AVD, BEACOPP/escBEACOPP, pediatric regimens, NLPHL regimens, salvage regimens, BV consolidation, Other
- Concurrency window stored as a named config constant (default +/-7 days); not a magic number
- LOT counter: new line triggered by new non-maintenance drug class after a configurable gap or post-SCT; gap length is a named config constant
- Engine operates across both Chemotherapy and Immunotherapy treatment_type rows; SCT dates used for LOT boundary
- R/28 `regimen_label` column and Phase 201 R/142 relabel block are both replaced -- no duplicate labeling logic remains
- Reconciliation table compares Phase 205 `regimen_label` vs Phase 201 `abvd_class` across all episodes (REGL-05)
- Open decisions logged: SME regimen list confirmation, gap length, BV consolidation classification, NLPHL handling (REGL-06)
- Per-patient output/internal/ RDS + CSV: line-1 regimen, line-1 start date, N lines, regimen per line
- Gantt schema: regression guard on all pre-Phase-205 columns before schema change is merged
- Unit tests: synthetic-patient coverage of regimen dict matching and LOT counter rule

**Success Criteria** (what must be TRUE):
  1. Regimen dictionary in R/00_config.R has named entries for all 10 families; concurrency window and LOT gap are named config constants; unit tests on synthetic patients confirm dictionary matching returns the expected regimen label for at least ABVD, BV+AVD, NLPHL, and a salvage regimen
  2. LOT counter assigns line numbers correctly on synthetic cases: gap-triggered new line, post-SCT new line, maintenance drugs do not start a new line
  3. R/28 `regimen_label` column and the Phase 201 relabel block in R/142 are removed; no duplicate labeling path remains in the pipeline
  4. Reconciliation table (REGL-05) is present in phase output: for every episode the Phase 205 `regimen_label` and Phase 201 `abvd_class` are shown side by side; discrepancies are listed
  5. Per-patient output/internal/ file exists with columns for line-1 regimen, line-1 start date, N lines, and per-line regimen; Gantt regression guard confirms all pre-Phase-205 columns are unchanged; R/88 section exits 0
**Plans**: 3 plans
Plans:
- [ ] 205-01-PLAN.md — Regimen dictionary + LOT engine in R/utils/utils_regimen.R (new utility; unit tests)
- [ ] 205-02-PLAN.md — Wire engine into R/28 (replace regimen_label) + remove Phase 201b relabel block from R/142
- [ ] 205-03-PLAN.md — Per-patient LOT output (output/internal/), reconciliation table, Gantt regression guard, R/88 SMOKE-205-01

## Progress Table (v3.14)

| Phase | Plans Complete | Status | Completed |
|-------|----------------|--------|-----------|
| 202. Tumor-Registry Treatment Sensitivity | 3/3 | Complete    | 2026-11-14 |
| 203. No-Treatment Patient Characterization | 4/4 | Complete    | 2026-11-14 |
| 204. MED_ADMIN Name-Based Capture | 2/3 | Complete (caveat: 204-03 not run) | 2026-11-14 |
| 205. Regimen + Line-of-Therapy Engine | 2/3 | Code written; NOT run on HiPerGator; pending scope review after 202-204 | |

---

### v3.15 ABVD/AVD Flag Simplification and Cohort Rule Change (Complete 2026-11-17)

**Milestone Goal:** Simplify ABVD flags to drug-composition TRUE/FALSE (abvd/avd), change the cohort rule (no 7-day confirmation; >=2 HL dx on distinct encounters; TR-HL always in; TR-NHL out unless TR-HL), and rerun the chain on HiPerGator.

## Phases (v3.15)

- [x] **Phase 210: ABVD/AVD Episode and Patient Flags** -- abvd_episode, avd_episode, mutual-exclusion assertion, ever_abvd/ever_avd, deprecate ever_abvd_plus (ABVD-01..03)
- [x] **Phase 211: ABVD Impact Table** -- old vs new, crosstabs, R/209 reconciliation (ABVD-04)
- [x] **Phase 212: Cohort Rule Change and Waterfall** -- >=2 HL dx distinct encounters, TR-HL include, TR-NHL exclude, old-vs-new waterfall by site (COHORT-01..04)
- [x] **Phase 213: Chain Rerun and R/88 Update** -- backup, HiPerGator rerun with expected changes per step, R/88 update (CHAIN-01, CHAIN-02)

## Phase Details (v3.15)

### Phase 210: ABVD/AVD Episode and Patient Flags
**Goal**: Episodes carry abvd_episode / avd_episode computed from their drugs; patients carry ever_abvd / ever_avd.
**Depends on**: Phase 205 candidate decision (episode drug lists); independent of cohort phases
**Requirements**: ABVD-01, ABVD-02, ABVD-03
**Success Criteria**:
  1. Flags derive from episode drugs, not abvd_class; unit tests cover ABVD, ABVD_PLUS, AVD, BV+AVD, Nivo+AVD and partial-drug cases
  2. Assertion halts the run if any episode has both flags TRUE
  3. ever_abvd / ever_avd = any() over all episodes; ever_abvd_plus documented as deprecated
  4. KEY / data dictionary list all four flags; parse checks and testthat pass locally
**Plans**: 4 plans
Plans:
- [x] 210-01-PLAN.md — config AVD_INCLUDES_BV_NIVO + helper R/utils/utils_abvd_flags.R + testthat (wave 1)
- [x] 210-02-PLAN.md — R/142 flags, assertion, QC, 34-col schema, dictionary CSV; consumer/R/88 line list (wave 2)
- [x] 210-03-PLAN.md — R/206 recompute flags from drug_names, 34-col delivered file (wave 2)
- [x] 210-04-PLAN.md — HiPerGator run checkpoint, PENDING HIPERGATOR (wave 3)

### Phase 211: ABVD Impact Table
**Goal**: Team can see how the new flags differ from the old and reconcile with R/209.
**Depends on**: Phase 210
**Requirements**: ABVD-04
**Success Criteria**:
  1. Workbook (KEY leftmost) has episode old-vs-new crosstab by abvd_class and patient ever_abvd x ever_avd crosstab, <11 suppressed
  2. Reconciliation rows for 1,244 / 1,052 / 163 read from R/209 output by exact label (HiPerGator run: PENDING)
**Plans**: 4 plans
Plans:
- [x] 211-01-PLAN.md — helpers R/utils/utils_abvd_impact.R + testthat (wave 1)
- [x] 211-02-PLAN.md — R/211_abvd_impact_table.R core sheets (wave 2)
- [x] 211-03-PLAN.md — R/209 output probe + reconciliation (sheet code deferred) (wave 2)
- [x] 211-04-PLAN.md — HiPerGator run checkpoint, done 2026-11-17 (wave 3)


### Phase 212: Cohort Rule Change and Waterfall
**Goal**: Cohort built under the new rule with an old-vs-new waterfall.
**Depends on**: Open questions answered by defaults D-212-01/02 in 212-CONTEXT.md (flagged for user review)
**Requirements**: COHORT-01, COHORT-02, COHORT-03, COHORT-04
**Success Criteria**:
  1. 7-day confirmation removed; >=2 HL dx on distinct ENCOUNTERIDs and distinct dates required
  2. TR-HL patients (UFH, ORL, TMH) always included; TR-NHL excluded unless TR-HL
  3. Waterfall shows gained (7-day drop), gained (TR-HL), lost (TR-NHL), by site, <11 suppressed
  4. Latest schema probe file consulted for TR column names before code is written
**Plans**: 5 plans
Plans:
- [x] 212-01-PLAN.md - schema probe DIAGNOSIS/ENCOUNTER/DEMOGRAPHIC/TR, PENDING HIPERGATOR (wave 1)
- [x] 212-02-PLAN.md - helpers R/utils/utils_cohort_rule.R + testthat (wave 1)
- [x] 212-03-PLAN.md - R/212 read-only dry-run waterfall workbook (wave 2)
- [x] 212-04-PLAN.md - R/47 rule swap + rds backup (wave 3)
- [x] 212-05-PLAN.md - HiPerGator dry run, review, apply, verify, PENDING HIPERGATOR (wave 4)

### Phase 213: Chain Rerun and R/88 Update
**Goal**: Delivered outputs backed up and chain rerun with documented count changes; R/88 reflects new definitions.
**Depends on**: Phases 210, 212
**Requirements**: CHAIN-01, CHAIN-02
**Success Criteria**:
  1. Backup in output/internal/pre_v315_backup/ precedes any rerun; console steps and expected count changes per step documented
  2. Chain order: cohort -> R/26 -> R/28 -> R/28 p143 -> R/53 -> R/29 -> R/52 -> R/142 -> R/206 -> R/88 (HiPerGator: PENDING)
  3. R/88 updated; the 9 pre-v3.14 baseline failures unchanged
**Plans**: 5 plans
Plans:
- [x] 213-01-PLAN.md - backup, R/169 rerun, repoint R/208/R/212 pins, PENDING HIPERGATOR (wave 1)
- [x] 213-02-PLAN.md - R/26, R/28, R/28 p143 pass, expected unchanged, PENDING HIPERGATOR (wave 2)
- [x] 213-03-PLAN.md - R/53, R/29, R/52, PENDING HIPERGATOR (wave 3)
- [x] 213-04-PLAN.md - R/142, R/206 direct mode, label diff, PENDING HIPERGATOR (wave 4)
- [x] 213-05-PLAN.md - R/88 update, R/203 -> R/208, stale list, PENDING HIPERGATOR (wave 5)

### Phase 214: Chemo Combination Change Audit (old vs new Gantt)
**Goal**: Every change in the set of distinct chemo drug_names combinations between the old combination list (498 rows) and the new Gantt (504 rows + blank) accounted for, with a confirmed cause per new combination.
**Depends on**: Phase 213
**Requirements**: COMBO-01, COMBO-02, COMBO-03, COMBO-04, COMBO-05, COMBO-06, COMBO-07
**Success Criteria**:
  1. Combos classified unchanged/label_only/new/dropped (expected 314/161/29/21; differences reported in QC)
  2. Old snapshot that reproduces chemo_combo_check.csv identified, or script stops with a clear message
  3. Cause (a)-(g) attributed per affected episode and rolled up per combination
  4. Workbook in output/internal/ (KEY leftmost); registered in R/39, R/88, SCRIPT_INDEX; tests pass locally
**Plans**: 2 plans
Plans:
- [ ] 214-01-PLAN.md - helpers, R/214 script, testthat fixtures, registration (local)
- [ ] 214-02-PLAN.md - HiPerGator run and review, PENDING HIPERGATOR

### Phase 215: Histology Code Descriptions (tumor registry)
**Goal**: Every tumor-registry histology code has a complete ICD-O-3 description (with ICD-O-2 conversion fallback), so registry rows can be read without manual lookup.
**Depends on**: Phase 214 (numbering only; no data dependency)
**Requirements**: none assigned (see 215-CONTEXT.md D-01 to D-08)
**Success Criteria**:
  1. describe_histology() returns one row per input, with desc_source in icdo3 / icdo3_via_icdo2_conversion / extract_fallback / unmatched
  2. R/215 writes output/tr_histology_code_descriptions.csv and output/tr_histology_unmatched.csv (HiPerGator: PENDING)
  3. ICD_CODES$hl_histology / nhl_histology and cohort rules unchanged
**Plans**: 1 plan
Plans:
- [ ] 215-01-PLAN.md - lookup, describe_histology(), R/215 script, tests (local); HiPerGator run PENDING

## Progress Table (v3.15)

| Phase | Plans Complete | Status | Completed |
|-------|----------------|--------|-----------|
| 210. ABVD/AVD Flags | 4/4 | Complete | 2026-11-17 |
| 211. ABVD Impact Table | 4/4 | Complete | 2026-11-17 |
| 212. Cohort Rule Change | 5/5 | Complete | 2026-11-17 |
| 213. Chain Rerun + R/88 | 5/5 | Complete | 2026-11-17 |
| 214. Combo Change Audit | 0/2 | Planned | - |
| 215. Histology Code Descriptions | 0/1 | Planned | - |

---

### v3.16 Analytic Manual Conformance, Tumor Registry Diagnosis and Age Rules (Active, started 2026-12-09)

**Phase mapping (brief phase -> roadmap phase):** A -> 216, B -> 217, C -> 218, D -> 219, E -> 220, F -> 221. Brief: `.planning/prompts/MILESTONE_am_conformance_tr_dx.md`. Numbers 214-215 are taken by v3.15 follow-ups.

**Milestone Goal:** (1) Confirm rule by rule that the code does what the Analytic Manual (AnalyticManual_2026.11.24) says and extract every open task assigned to GG; (2) correct TR HL/NHL classification so no TR HL patient is excluded; (3) fix the DOB source and apply >89 masking consistently; (4) write it all back into the AM.

**Open decisions (recorded, not decided):** D-AGE-1 and Known points KP-1..KP-6; full text in `.planning/REQUIREMENTS.md` under "Open Decisions". The team owns these; phases report counts under each option.

## Phases (v3.16)

- [ ] **Phase 216: AM Rule Audit and Task Extraction** -- read-only audit of AM-R01..R19, `am_conformance` workbook (AUDIT-01..04). First priority.
- [ ] **Phase 217: TR Histology Classification** -- 96573 and 9650-9667 fixes, code-level table, 129 neither-HL-nor-NHL mapping, recomputed flags (TR-01..06)
- [ ] **Phase 218: DOB Source and >89 Age Masking** -- DEMOGRAPHIC.BIRTH_DATE single source, dob_masked, age category, D-AGE-1 switch (AGE-01..06)
- [ ] **Phase 218.1: DOB Discrepancy and Negative-Age Table** (INSERTED) -- patient list with all DOB sources and diagnosis dates; aggregate counts by source pair and level
- [ ] **Phase 219: Cohort Rules** -- HL date when HL+NHL, TR-HL never excluded, chemo-path guard, old-vs-new waterfall (DX-01..05)
- [ ] **Phase 219.2: Methotrexate/rituximab exclusion (drug-matched)** (INSERTED) -- D03 (option C since 2026-12-18: flag only, exclusion off by default via `R2192_EXCLUSION`), D14 drug-matched diagnoses, D16 no registry exemption; last step of the cohort rule when switched on
- [ ] **Phase 219.3: Death-date rule, 14 days to last treatment encounter** (INSERTED) -- D05: ignore death when last treatment encounter is 14+ days after it; config-switchable, old rule reproducible
- [ ] **Phase 219.4: ADI 5-digit fallback, population-weighted average** (INSERTED) -- D10 = A: tier-4 ZIP5 ADI from the population-weighted average (Analytic Manual); config-switchable, `median` reproduces delivered values
- [ ] **Phase 219.5: Brentuximab, nivolumab and pembrolizumab labels and flags** (INSERTED) -- own treatment-type label per drug; `ever_nivolumab` and `ever_pembrolizumab` flags; config-switchable, old `Immunotherapy` behaviour reproducible (LBL-01..LBL-08)
- [ ] **Phase 219.7: Raw text gap audit** (INSERTED, not a merge blocker) -- read-only audit of information held in text but not in codes: chemotherapy gap profile for name-identified MED_ADMIN rows and a schema-driven raw-versus-coded scan of every table (AUDIT-01..AUDIT-03)
- [ ] **Phase 219.8: Base-name terms in the shared name vocabulary** (INSERTED, brief am_U) -- recognise the base name of drugs listed with a salt or suffix (vincristine, fludarabine, leuprolide and others) in MED_ADMIN name matching, behind `NAME_BASE_TERMS_SWITCH`
- [ ] **Phase 219.9: Diagnosis codes are not evidence of treatment** (INSERTED, brief am_V) -- visit diagnosis codes (Z51.0, Z51.11, Z51.12, V58.0, V58.11, V58.12) no longer a treatment source in R/25 and R/26, behind `DX_AS_TREATMENT_SWITCH` (default off); before / after report
- [ ] **Phase 220: Rerun Chain and Hand-off Files for AC** -- backup, HiPerGator rerun, R/88, AC flags and cover note (CHAIN-01, HAND-01..04)
- [ ] **Phase 221: AM Write-back and Registration** -- AM text docx, decision log, REFERENCE_MANUAL regeneration, script registration (DOC-01..04)

## Phase Details (v3.16)

### Phase 216: AM Rule Audit and Task Extraction (brief Phase A)
**Goal**: Every AM rule is mapped to implementing code with a status, every AM-stated count is reproduced, and every GG task is listed.
**Depends on**: Nothing
**Requirements**: AUDIT-01, AUDIT-02, AUDIT-03, AUDIT-04
**Success Criteria**:
  1. `output/internal/am_conformance_<date>.xlsx` has KEY (leftmost), `rule_matrix`, `gg_tasks`, `am_ambiguities`; UF colours; 1-10 shown `<11`
  2. One `rule_matrix` row per AM-R01..R19 with status in {Confirmed, Differs, Not implemented, AM ambiguous, Blocked}, script, line range, evidence
  3. Counts 8,420; 543; 76; 14; 16; 710; 129; 30; 215 each have a reproduced code count (HiPerGator: PENDING)
  4. KP-1..KP-6 reported with counts per reading; no code changes in this phase
**Plans**: TBD (not yet planned)

### Phase 217: TR Histology Classification (brief Phase B)
**Goal**: TR HL/NHL/other categories correct for every histology code, held in one place.
**Depends on**: Nothing (inputs `tr_both` and `sitetype` staged on HiPerGator; probe first)
**Requirements**: TR-01, TR-02, TR-03, TR-04, TR-05, TR-06
**Success Criteria**:
  1. Schema probe of `tr_both` and `sitetype` read before code; 96573 classified HL
  2. Code-level table (code, description, old/new category, n patients `<11`) covers all codes in the three TR tables and the 9650-9667 range
  3. 129-patient mapping: frequency table plus internal-only patient file; no cohort decision
  4. HL x NHL crosstab before/after reported against control totals 710 / 129 (HiPerGator: PENDING)
**Plans**: TBD (not yet planned)

### Phase 218: DOB Source and >89 Age Masking (brief Phase C)
**Goal**: One DOB source; masked values never become numeric ages.
**Depends on**: Nothing
**Requirements**: AGE-01, AGE-02, AGE-03, AGE-04, AGE-05, AGE-06
**Success Criteria**:
  1. DOB origin in TR analysis file documented; 114-year hypothesis tested
  2. `dob_masked` reproduces n=215 for DEMOGRAPHIC; TR2 "1900" handled explicitly
  3. Age category with ">89"; assertion that no derived numeric age exceeds 89; 200 -> ">89", 999 -> missing
  4. Option (a) of D-AGE-1 behind a config switch with (b) available; affected-patient count reported
**Plans**: 1 plan (218-01 incomplete: helpers/tests done; TR probe and rewiring pending)

### Phase 218.1: DOB Discrepancy and Negative-Age Table (INSERTED, AM Domain: Date of Birth)
**Goal**: Count and list DOB discrepancies between sources and negative ages at diagnosis.
**Depends on**: Phase 218, 219 helpers
**Success Criteria**:
  1. `birth_year_diff_gt1` (DEMOGRAPHIC vs TR1/TR2) reproduces the Phase 218 conflict count or the script stops
  2. Internal patient-level workbook and suppressed aggregate workbook written
**Plans**: 1 plan (218.1-01 incomplete: PENDING HIPERGATOR)

### Phase 219: Cohort Rules (brief Phase D)
**Goal**: TR reclassification and HL date rule applied without excluding any TR HL patient.
**Depends on**: Phase 217
**Requirements**: DX-01, DX-02, DX-03, DX-04, DX-05
**Success Criteria**:
  1. HL date used when TR has both HL and NHL; TR default date from HL-histology record; count of changed dates
  2. Cohort assertion and R/88 test: no TR HL patient excluded
  3. Chemo-path guard assertion with count
  4. Waterfall old vs new by site, `<11` suppressed
**Plans**: 1 plan (219-01 code complete locally; HiPerGator run of R/219 pending)

### Phase 219.2: Methotrexate/rituximab exclusion (drug-matched) (INSERTED, Analytic Manual 2.1 exclusion)
**Goal**: Patients with methotrexate or rituximab exposure (entire record) and no diagnosis listed for that drug are identified; brentuximab and a tumor-registry HL diagnosis do not exempt. Since am_R (2026-12-18, D03 option C) they are flagged, not removed; they leave the HL cohort only with `R2192_EXCLUSION=on`.
**Depends on**: Phase 219
**Decisions**: D03 (remove all on 2026-12-10; changed to flag only on 2026-12-18), D14 (drug-matched pairing), D16 (no registry exemption); working assumption `MTX_RTX_BOTH_DRUGS_RULE = each` (GG to confirm)
**Success Criteria**:
  1. Exclusion applied once, after the existing cohort steps; `immune_flag` and Gantt column definitions unchanged
  2. DX-03 permits Final.Decision NHL, plus the MTX/RTX exclusion only with the switch on; DX-04 holds; switch `R2192_EXCLUSION` off (default since am_R) reproduces the earlier cohort
  3. `output/219_2_mtx_rtx_exclusion_<date>.xlsx` with counts under `each` and `any` (HiPerGator: PENDING)
**Plans**: 1 plan (219.2-01 code complete locally; HiPerGator run pending)

### Phase 219.3: Death-date rule, 14 days to last treatment encounter (INSERTED, Analytic Manual Domain: Death)
**Goal**: Death date ignored when the last treatment encounter is 14 or more days after it (manual rule, inclusive), replacing the 30-day any-activity code rule as default.
**Depends on**: Phase 219.2
**Decisions**: D05 (GG 2026-12-11); working assumptions in `219.3-CONTEXT.md` (GG to confirm)
**Success Criteria**:
  1. Rule in `resolve_death_date()` only; `DEATH_RULE_BASIS` / `_GRACE_DAYS` / `_INCLUSIVE` reproduce Phase 161 with `any_activity`, 30, FALSE
  2. `post_death_activity` stays descriptive; R/51 and R/59 unchanged
  3. `output/219_3_death_rule_<date>.xlsx` with four-combination counts and status change (HiPerGator: PENDING)
**Plans**: 1 plan (219.3-01 code complete locally; HiPerGator run pending)

### Phase 219.4: ADI 5-digit fallback, population-weighted average (INSERTED, Analytic Manual Domain: ADI)
**Goal**: When only a 5-digit ZIP is available, ADI is the population-weighted average (manual rule) instead of the unweighted ZIP5 median.
**Depends on**: Phase 219.3, Phase 223 findings
**Decisions**: D10 = A (GG 2026-12-11); working assumptions in `219.4-CONTEXT.md` (GG to confirm)
**Success Criteria**:
  1. `data/reference/zip5_adi_weighted.csv` built for all ZIP5s; reproduces the August values for the three weights (HiPerGator: PENDING)
  2. Tier-4 value and provenance set in one lookup (R/116); `R2194_ADI_METHOD=median` reproduces delivered outputs
  3. `output/219_4_adi_fallback_<date>.xlsx` with provenance counts and before/after ADI (HiPerGator: PENDING)
**Plans**: 1 plan (219.4-01 code complete locally; HiPerGator run pending)

### Phase 219.5: Brentuximab, nivolumab and pembrolizumab labels and flags (INSERTED, Analytic Manual §4 "Brentux and Nivolumab")
**Goal**: Give brentuximab, nivolumab and pembrolizumab their own treatment-type labels on the Gantt outputs; add patient-level `ever_nivolumab` and `ever_pembrolizumab` flags alongside `ever_brentuximab`. No relapse variable in this phase.
**Depends on**: Phase 199, Phase 201, Phase 219.3
**Decisions**: D06 (GG 2026-12-10); refinement GG 2026-12-16; working assumptions in `219.5-CONTEXT.md` (GG to confirm)
**Requirements**: LBL-01 .. LBL-08
**Success Criteria**:
  1. Three new treatment types in all type lists; `R2195_OWN_LABELS=off` reproduces pre-phase outputs
  2. `ever_nivolumab` and `ever_pembrolizumab` written to `gantt_episodes_180.csv`; `ever_brentuximab` unchanged for every patient
  3. BV+AVD / Nivo+AVD detection and `abvd_episode` / `avd_episode` / `ever_abvd` / `ever_avd` give identical values before and after
  4. `output/219_5_drug_label_report_<date>.xlsx` with old-vs-new type crosswalk and `ever_*` counts (HiPerGator: PENDING)
  5. R/88 block; AM insertion for the "Brentux and Nivolumab" domain
**Plans**: 3 plans created (219.5-01, 219.5-02, 219.5-03; 2026-12-16 to 2026-12-17). Local parse checks and unit tests PASS. HiPerGator run PENDING: re-run R/142 (36-col gantt), R/219_5_drug_label_report.R, R/88. am_N 2026-12-18 (local complete): J9268 restored to Chemotherapy / Pentostatin; per-drug episode streams; R/206 36-column fix; consumers fixed; report rewritten. HiPerGator steps in 219.5-03-SUMMARY.md. Note: the report is console-only (success criterion 4 mentions an xlsx; not built).

### Phase 219.7: Raw text gap audit (INSERTED, brief am_T; not a merge blocker)
**Goal**: Measure what the 219.6 finding left open: (1) what name-identified MED_ADMIN rows without a matching code carry and link to, and whether the drug name list is complete; (2) the same raw-text-versus-code gap in every other table. Read-only: no pipeline behaviour, code list, name list, alias or switch changes.
**Depends on**: Phase 219.6
**Requirements**: AUDIT-01 (chemotherapy gap profile), AUDIT-02 (raw text gap scan), AUDIT-03 (checks)
**Success Criteria**:
  1. `output/219_7_chemo_gap_profile_<date>.xlsx` (KEY first; groups G1 / G2 / G3 side by side, overall and chemotherapy alone; unrecognised-name screen) (HiPerGator: PENDING)
  2. `output/219_7_raw_text_gap_scan_<date>.xlsx` (KEY first; every raw column paired or listed unpaired; gap rows, conflict screen, pipeline-reads flag) (HiPerGator: PENDING)
  3. Unit tests and R/88 section pass locally; the full R/88 run stays at its nine known failures on HiPerGator
  4. `219.7-FINDING.md` table filled from the run; GG decides whether a fix phase follows
**Plans**: 1 plan (219.7-01 code complete locally 2026-12-21; HiPerGator run pending). Steps in 219.7-01-SUMMARY.md.

### Phase 219.8: Base-name terms in the shared name vocabulary (INSERTED, brief am_U)
**Goal**: A raw MED_ADMIN name that is the plain ingredient name of a listed drug resolves to that drug.
**Depends on**: Phase 219.7
**Success Criteria**:
  1. `ua_name_vocab()` adds base terms behind `NAME_BASE_TERMS_SWITCH` (env R2198_BASE_TERMS, default on); switch off reproduces the pre-219.8 vocabulary
  2. `added_terms.csv` lists every added term for review
  3. `output/219_8_base_terms_<date>.xlsx` (KEY first; A_drugs, B_rows, C_patients, D_regimens, E_combinations, QC) (HiPerGator: PENDING)
  4. Unit tests and R/88 section pass locally; R/88 stays at its nine known failures on HiPerGator
**Plans**: code complete locally 2026-12-21; HiPerGator run pending. Steps in 219.8-RESULT.md.

### Phase 219.9: Diagnosis codes are not evidence of treatment (INSERTED, brief am_V)
**Goal**: No visit diagnosis code counts as treatment for any treatment type; the size of the change is reported before the chain rerun.
**Depends on**: Phase 219.8
**Success Criteria**:
  1. `DX_AS_TREATMENT_SWITCH` (env R2199_DX_TREATMENT, default off) gates every diagnosis source in R/25 and R/26; on reproduces the old rows
  2. Cohort file untouched; cohort-file `HAD_*` flags left as they are (decision for GG in 219.9-RESULT.md)
  3. `output/219_9_no_dx_treatment_<date>.xlsx` (KEY first; A_rows, B_patients, C_episodes, D_dates, E_regimens, F_death_rule, G_immunotherapy, QC) (HiPerGator: PENDING)
  4. Unit tests and R/88 section pass locally; R/88 stays at its nine known failures on HiPerGator
**Plans**: code complete locally 2026-12-21; HiPerGator run pending. Steps in 219.9-RESULT.md.

### Phase 220: Rerun Chain and Hand-off Files for AC (brief Phase E)
**Goal**: Delivered outputs refreshed and AC has the columns needed for items 4.4 and 4.5.
**Depends on**: Phases 217, 218, 219
**Requirements**: CHAIN-01, HAND-01, HAND-02, HAND-03, HAND-04
**Success Criteria**:
  1. Backup precedes rerun; R/88 baseline failures unchanged, no new failures (HiPerGator: PENDING)
  2. `gantt_episodes_180` carries tr_hl_dx, tr_nhl_dx, confirmed HL date, age (numeric, 90 for a masked birth date; D-AGE-1 closed 2026-12-10)
  3. Diagnosis-rule-without-TR flag present; ever_abvd, ever_avd, ever_brentuximab, tr_nhl_dx together
  4. Cover note for AC with counts
  5. Rerun includes the NHL Final.Decision (decision 2026-12-10): those patients leave `gantt_episodes_180`, `confirmed_hl_cohort.rds` and every cohort-based output (see `220-NHL-DECISION-STEP.md`)
**Plans**: TBD (not yet planned)

### Phase 221: AM Write-back and Registration (brief Phase F)
**Goal**: AM updated by append-and-date only; scripts and reference manual registered.
**Depends on**: Phases 216-220
**Requirements**: DOC-01, DOC-02, DOC-03, DOC-04
**Success Criteria**:
  1. Proposed AM text covers 2.1, 2.2, 3, new 4 domains, Phase 216 corrections; no AM entry deleted
  2. >89 rule and DOB source recorded; AM-R12, R19, R06 outcomes written up
  3. `docs/REFERENCE_MANUAL.md` regenerated; new scripts in R/39, R/88, SCRIPT_INDEX
**Plans**: TBD (not yet planned)

## Progress Table (v3.16)

| Phase | Plans Complete | Status | Completed |
|-------|----------------|--------|-----------|
| 216. AM Rule Audit | 0/? | Not planned | - |
| 217. TR Histology Classification | 0/? | Not planned | - |
| 218. DOB and >89 Masking | 0/? | Not planned | - |
| 218.1 DOB Discrepancy Table | 0/1 | Local done, pending HiPerGator | - |
| 219.2 MTX/RTX Exclusion | 0/1 | Local done, pending HiPerGator | - |
| 219.3 Death-date rule | 0/1 | Local done, pending HiPerGator | - |
| 219.4 ADI 5-digit fallback | 0/1 | Local done, pending HiPerGator | - |
| 219.5 Drug labels | 0/3 | Plans 01-03 created; HiPerGator PENDING | - |
| 219.7 Raw text gap audit | 0/1 | Local done, pending HiPerGator (not a merge blocker) | - |
| 219.8 Base-name terms | 0/1 | Local done, pending HiPerGator | - |
| 219.9 No diagnosis treatment | 0/1 | Local done, pending HiPerGator | - |
| 219. Cohort Rules | 0/? | Not planned | - |
| 220. Rerun Chain + AC Hand-off | 0/? | Not planned | - |
| 221. AM Write-back | 0/? | Not planned | - |

---

### v3.17 Decision support: insurance tiers and ADI fallback (D07 to D10) (Active, started 2026-12-11)

**Phase mapping (brief phase -> roadmap phase):** A -> 222, B -> 223, C -> 224. Brief: `.planning/prompts/MILESTONE_decision_support_d07_d10.md`. Highest existing phase was 221.

**Milestone Goal:** Produce the numbers the team needs to decide D07 (self-pay tier), D08 (Other government tier), D09 (Tricare codes to Private) and D10 (ADI 5-digit fallback: unweighted median vs population-weighted average). Read-only; nothing delivered changes, no option is implemented.

## Phases (v3.17)

- [ ] **Phase 222: Insurance Scenarios (D07, D08, D09)** -- code inventory, hierarchy position, scenarios S0-S4, anchor effects, decision sheets (INS-01..INS-05)
- [ ] **Phase 223: ADI Fallback Comparison (D10)** -- reach, weighted-file inputs, ZIP-level and patient-level comparison, decision sheet (ADI-01..ADI-05)
- [ ] **Phase 224: Decision Summary and Checks** -- two-page summary with placeholders, R/88 checks (DOC-01, DOC-02); may fold into 222/223

## Phase Details (v3.17)

### Phase 222: Insurance Scenarios (D07, D08, D09) (brief Phase A)
**Goal**: For each of D07/D08/D09, the team can see how many patient-days and patients change tier, and what that does to the analysed anchors and insurance-change counts.
**Depends on**: Nothing
**Requirements**: INS-01, INS-02, INS-03, INS-04, INS-05
**Success Criteria**:
  1. Scenario S0 reproduces delivered payer/tier numbers exactly, or the script stops
  2. Workbook has KEY (leftmost, cohort N stated), inventory, hierarchy, scenario from-to, anchor, change, and decision sheets D07-D09; 1-10 shown `<11`
  3. No mapping constant or delivered output changed
**Plans**: 1 plan (222-01): code complete locally; HiPerGator run PENDING (see 222-01-SUMMARY.md)

### Phase 223: ADI Fallback Comparison (D10) (brief Phase B)
**Goal**: The team can see how far the 5-digit fallback reaches and how much the weighted average differs from the unweighted median in value and in ADI category.
**Depends on**: Nothing (stops at ADI-02 if the weighted ZIP5 file or its method cannot be found)
**Requirements**: ADI-01, ADI-02, ADI-03, ADI-04, ADI-05
**Success Criteria**:
  1. Current ADI reproduced, or the script stops
  2. KEY records weighted-file path, vintage, weight definition, missing handling
  3. Decision sheet D10 with reach, change size, patients whose category changes
**Plans**: 1 plan (223-01): STOPPED at ADI-02 (weighted ZIP5 file and method not found in repo); see 223-01-PLAN.md

### Phase 224: Decision Summary and Checks (brief Phase C)
**Goal**: A short neutral summary and R/88 checks cover both scripts.
**Depends on**: Phases 222, 223
**Requirements**: DOC-01, DOC-02
**Success Criteria**:
  1. Two-page markdown with four decision sheets and count placeholders; no recommendation unless nobody changes category
  2. R/88 checks skip cleanly when outputs are absent
**Plans**: TBD (not yet planned)

## Progress Table (v3.17)

| Phase | Plans Complete | Status | Completed |
|-------|----------------|--------|-----------|
| 222. Insurance Scenarios | 0/? | Not planned | - |
| 223. ADI Fallback Comparison | 0/? | Not planned | - |
| 224. Decision Summary and Checks | 0/? | Not planned | - |
