---
gsd_state_version: 1.0
milestone: v3.3
milestone_name: Rituximab/Methotrexate-Associated Diagnoses of Interest
status: completed
last_updated: "2026-11-17T17:19:23.140Z"
last_activity: 2026-11-17
progress:
  total_phases: 198
  completed_phases: 168
  total_plans: 400
  completed_plans: 395
---

# Project State

## Project Reference

See: .planning/PROJECT.md (updated 2026-10-27, v3.13 started)

**Core value:** A working cohort filter chain that reads like a clinical protocol — with logged attrition at every step and clear payer-stratified visualizations showing how patients flow from enrollment through diagnosis to treatment.

**Current focus:** v3.15 complete; next milestone starts with the later-cohort-readers follow-up (see .planning/v3.15-SUMMARY.md)

## v3.16 Status (2026-12-09)

Milestone v3.16 (Analytic Manual conformance, TR diagnosis, age rules) created headless from `.planning/prompts/MILESTONE_am_conformance_tr_dx.md`. Brief phases A-F = roadmap phases 216-221 (214-215 belong to v3.15). No phase planned or executed. Open decisions D-AGE-1 and KP-1..KP-6 recorded in REQUIREMENTS.md, undecided. v3.15 requirements archived to milestones/v3.15-REQUIREMENTS.md. Assumption (headless run): next version = v3.16; next free phase = 216 (checked ROADMAP and phases/ dirs); ROADMAP hand-edited (no gsd-tools parse attempted).

## v3.15 Status (2026-11-17)

Milestone v3.15 started; roadmap phases 210-213 created.

Phase 210: COMPLETE 2026-11-17 (plans 01-04; commits dcfe93a, 9a7d1d4, 8b4c794 + docs). HiPerGator run OK: 34 cols, 22,548 rows, abvd_episode 1,254, avd_episode 570, ever_abvd 1,169, ever_avd 520, both 51. Backup `output/internal/gantt_episodes_180_pre210_20261117_120409.csv`.
Phase 211: COMPLETE 2026-11-17 (4/4 plans). HiPerGator run OK: 22,548 rows old=new, 0 alignment mismatches, abvd_plus_no_bleo 37 episodes, BEACOPP-component 62. Reconciliation in 211-03-SUMMARY.md; `reconciliation` sheet code deferred (needs column-name probe).
Phase 212: PLANNED 2026-11-17 (5 plans; headless defaults D-212-01..09 flagged for user review). Plan 01 probe and plan 05 run are PENDING HIPERGATOR. User authorized cohort/7-day change for v3.15.
Phase 212: COMPLETE 2026-11-17. Final: 9,179 patients, 0 NA first_hl_dx_date; old 7,696 -> new 9,179 (gained_drop7 1,635; lost_trnhl 152). Old backup pinned: pre_v315_backup/confirmed_hl_cohort_pre212_20261117_133152.rds. Details 212-05-SUMMARY.md.
Phase 213: PLANNED 2026-11-17 (5 plans, hand-checked; DEC-213-01..05 flagged for review in 213-CONTEXT.md). All run steps PENDING HIPERGATOR; plans incomplete. Helper R/tools/213_chain_checks.R written and tested locally. DEC-213-01 DECIDED 2026-11-17 (Gerard): ship Phase 205 regimen labels for all rows (R/142 at HEAD + R206_MODE=direct). Plan-04 label diff vs delivered file stays for documentation, not a gate.
Phase 213 code (2026-11-17, headless): R/206 direct mode + utils_206_direct.R + test, R/208/R/212 SSC pin -> single_source_care_20261117.rds, R/88 v3.15 checks, chk_cohort_covered helper: committed locally, parse+tests OK. Plan 01 COMPLETE 2026-11-17 (backup 18/18, R/169 single-source 5,640, coverage OK; pins verified). Plan 02 COMPLETE 2026-11-17 (stage1/stage2 19,324, _180/_enriched 13,770, all OK, enriched mtime fresh). Plan 03 COMPLETE 2026-11-17 (R/53 cohort 9,179; R/29 19,324 rows; R/52 pre-filter run 29,585 rows / 9,307 patients). USER DECISION 2026-11-17: Gantt deliverables cohort-only (R/52 + R/142 filter, chk_gantt_cohort_only); Plan 04 COMPLETE 2026-11-17 (R/52 28,968 rows/9,179 patients; R/142 23,563 rows/34 cols/9,179 patients; R/206 direct all OK; 310 old episodes unmatched, breakdown in plan 05 Task 4b). Plan 05 COMPLETE 2026-11-17 (R/203 4,283/4,896; R/208 QC 0/0; R/88 updated to 34 cols, DECISIONS-206 [c] retired, R/203 constants updated). PHASE 213 COMPLETE; R/88 rerun 2026-11-17: 9/1165 failed = the 9 baseline failures, all v3.15 checks pass. MILESTONE v3.15 COMPLETE 2026-11-17 (summary: .planning/v3.15-SUMMARY.md). v3.15 follow-up: later cohort readers R/31, R/32, R/34, R/48, R/49, R/77, R/177, R/39 runner, R/202, R/59; R/115 wording; 4 failing test-205-regimen-dict.R tests (BV mono).
Phase 212 execution history (2026-11-17): plan 02 COMPLETE (helpers + tests pass); plan 03 code written, UNVERIFIED (column constants await probe); plan 01 probe PENDING HIPERGATOR; dry run reviewed and approved 2026-11-17 (new 9,179); D-212-06 revised to R/169 primary_source; plan 04 code COMPLETE, run PENDING HIPERGATOR; plan 05 apply/verify PENDING HIPERGATOR (incomplete). 211-03 reconciliation sheet waived by user. Commands: 212-05-SUMMARY.md.

### Open Questions (do not decide)

- Should BV+AVD / Nivo+AVD count as avd_episode? (ABVD-02 reads yes for now)
- Minimum EHR presence for TR-HL forced includes (COHORT-02)? Default D-212-01: none; review.
- TR NHL by ICD-O-3 histology vs site field, and which histology list (COHORT-03)?

### Assumptions (headless run)

- Phase numbering starts at 210 (R/206-R/209 exist outside ROADMAP numbering).
- Research skipped (research_enabled=false; no new libraries).
- Planning only; no R code or cohort logic changed in this step.
- R/209 is not in the local repo; figures 1,244 / 1,052 / 163 come from the request and must be verified on HiPerGator.

## Current Position (v3.14, preserved)

Phase: 205 (regimen-line-of-therapy-engine) — CANDIDATE BUILT, NOT SHIPPED (HiPerGator run 5, 2026-11-14; QC all pass; candidate in output/internal/p205_candidate_v4; delivered files remain Phase 204 versions)
Plan: 3 of 3 (205-03 R/88 section not executed; ship decision pending team review)
Status: Phases 202, 203, 204 COMPLETE 2026-11-14 (204 caveat: plan 204-03 R/88 section not executed)
Last activity: 2026-11-17

Phase 219.5 Plan 02 COMPLETE 2026-12-17: classification map (BV/Nivo/Pembro CUIs/HCPCS reclassified, disjoint guard, immunotherapy_hcpcs conditional), ever_nivolumab/ever_pembrolizumab flags in build_immune_flags(), R/142 cols 35-36, R/206 SCHEMA_36, R/88 col-count guards 34->36, regression test 4/4 passing. Commits: 760fa12 (config), f235ea8 (flags+test+R142+R206+R88). HiPerGator pending: re-run R/142 -> R/206 -> R/88.
Phase 219.5 Plan 03 LOCAL COMPLETE 2026-12-17 (PENDING HIPERGATOR): R/219_5_drug_label_report.R written (36-col check, crosswalk, ever_* counts, Immunotherapy accounting stopifnot, switch-off withr check). R/88 Phase 219.5 block added (LBL-01/03/04/05/07). SCRIPT_INDEX, ROADMAP, STATE updated. AM insert docs/analytic_manual/AM_insert_drug_labels_20261217.md written (LBL-08). Parse checks pass. HiPerGator steps in 219.5-03-SUMMARY.md: re-run R/142 (36 cols), set R219_5_PRE_PHASE_GANTT_CSV, run R/219_5_drug_label_report.R, run R/88. Task 4 (final commit of all Phase 219.5 files) pending user approval at Task 3 checkpoint.
Phase 219.5 Plan 04 LOCAL COMPLETE 2026-12-17 (PENDING HIPERGATOR): detection drop bug confirmed and fixed (J9042/J9268/J9271/J9299 now unconditional in immunotherapy_hcpcs); TREATMENT_TYPES restored to pre-phase 5-element set (new types in DEATH_RULE_TREATMENT_TYPES/TREATMENT_TYPE_COLORS only); apply_own_drug_type() helper added to R/00_config.R; relabeling applied in R/26 (90-day + 180-day, all_detail_for_loop preserved for loop) and R/142 (safety-net); R/88 LBL-03 fixed (new types must NOT be in TREATMENT_TYPES); HCPCS parity checks + row-count equality checks (LBL-row-count-c) in R/88 and R/219_5_drug_label_report.R; 11 new tests in test-utils-doi-219-5.R (all pass). Commits: 21223b3; headless fix (row-count checks). HiPerGator: re-run R/26 → R/142 → R/219_5_drug_label_report.R → R/88 (steps in 219.5-04-SUMMARY.md).
Phase 219.5 am_N LOCAL COMPLETE 2026-12-18 (PENDING HIPERGATOR; plans 02 and 03 incomplete until the run): (1) J9268 corrected to Chemotherapy / Pentostatin everywhere (config maps, chemo_hcpcs, DRUG_GROUPINGS, CODE_SUBCATEGORY_MAP, MEDICATION_LOOKUP; not in PEMBRO_HCPCS / IMMUNE_DRUG_DEFS), unconditional, GG decision 2026-12-18; (2) episodes now formed per drug in R/26 (split_dates_by_own_label), apply_own_drug_type() only acts on Immunotherapy rows, episode-level relabel removed from R/26 and R/142; (3) R/206 direct and apply mode work on the 36-column schema read from R/142 EPISODES_SCHEMA; (4) consumers fixed: R/26 outputs, REGIMEN_SYSTEMIC_TYPES / R/205 / R/28, R/203, R/202, R/57, R/56, death rule; (5) R/219_5_drug_label_report.R rewritten with invariants (6b, 6c), J9268 block (8) and finding (9). Local: parse OK, tests 219-5 0 failed; full suite 4 failures in test-205-regimen-dict.R (predate the phase; test-order issue). HiPerGator steps: 219.5-03-SUMMARY.md am_N section.
Phase 219.6 stage 1 LOCAL COMPLETE 2026-12-18 (PENDING HIPERGATOR; plan 219.6-01 incomplete until the run): read-only sizing of name-only (uncoded) MED_ADMIN rows. R/219_6_uncoded_admin_sizing.R, R/utils/utils_uncoded_admin.R, test-219-6-uncoded-admin.R, R/88 section, 219.6-FINDING.md. No R/26, R/28, R/142, code list or flag changed. HiPerGator steps in 219.6-01-SUMMARY.md; stage 2 (the fix) is decided from the numbers.
Phase 219.6 stage 2 (219.6-02) LOCAL COMPLETE 2026-12-18 (PENDING HIPERGATOR; plan 219.6-02 INCOMPLETE until the run): MED_ADMIN administrations identified by medication name first, behind MEDADMIN_NAME_MATCH_SWITCH (env R2196_NAME_MATCH, default on; off = identical output). medadmin_name_first_hits / get_chemo_hits(name_first_types) in utils_treatment.R, R/26 wiring (both extractors), own-label reading of NAME: codes, R/219_6_name_match_report.R, R/tools/run_2196_hpg.R (R/88 last; run_2195_hpg.R reordered), sizing workbook writer fixed + candidate_codes.csv, tests test-219-6-name-first.R, R/88 section. No code list, drug type map, PRESCRIBING/DISPENSING handling or cohort logic changed. HiPerGator steps in 219.6-02-SUMMARY.md.
Phase 219.6 follow-up (219.6-03, am_Q) LOCAL COMPLETE 2026-12-18 (PENDING HIPERGATOR; plan 219.6-03 INCOMPLETE until the rerun from R/26): report stopping checks split real types / Death / HL Diagnosis with observed counts, sheet J (first-chemo ABVD, R/205 key), own-label type move for Phase 204 name-tier rows (R/26), runner backup guard and step 88, R/205 sequences to output/internal, R/203 and R/202 expectations. Steps in 219.6-03-SUMMARY.md.
Phase 219.7 (219.7-01, am_T) LOCAL COMPLETE 2026-12-21 (PENDING HIPERGATOR; plan 219.7-01 INCOMPLETE until the run; not a merge blocker): read-only audit of information held in text but not in codes. R/219_7_chemo_gap_profile.R (G1 / G2 / G3 profile of name-identified MED_ADMIN rows, unrecognised-name screen), R/219_7_raw_text_gap_scan.R (catalogue-driven raw-versus-coded scan of every table), R/utils/utils_raw_text_gap.R, test-219-7-raw-text-gap.R, R/88 section, R/tools/run_2197_local_fixture.R, 219.7-FINDING.md. No R/26, code list, name list, alias or switch changed. HiPerGator steps in 219.7-01-SUMMARY.md; GG decides from the numbers whether a fix phase follows.
Phase 219.8 (am_U) LOCAL COMPLETE 2026-12-21 (PENDING HIPERGATOR; phase INCOMPLETE until the run): 17 base terms added to the shared name vocabulary (ua_base_terms in R/utils/utils_uncoded_admin.R) behind NAME_BASE_TERMS_SWITCH (R2198_BASE_TERMS, default on); R/219_8_base_terms_report.R, R/tools/run_2198_hpg.R, test-219-8-base-terms.R, R/88 section, 219.8-FINDING.md, added_terms.csv. PRESCRIBING / DISPENSING handling, code lists, DRUG_NAME_ALIASES and IMMUNE_DRUG_DEFS unchanged. HiPerGator steps in 219.8-RESULT.md.
Phase 219.9 (am_V) LOCAL COMPLETE 2026-12-21 (PENDING HIPERGATOR; phase INCOMPLETE until the run): visit diagnosis codes are no longer a treatment source in R/25 and R/26 (chemotherapy, radiation, immunotherapy) behind DX_AS_TREATMENT_SWITCH (R2199_DX_TREATMENT, default off); R/219_9_no_dx_treatment_report.R, R/tools/run_2199_hpg.R, utils_no_dx_treatment.R, test-219-9-no-dx-treatment.R, R/88 section; R/203 expectation follows the switch; 219.8 To_label table uses disp3. Cohort build (R/10, R/11, R/14 HAD_* flags) deliberately unchanged: decision for GG in 219.9-RESULT.md.

## Prior Position (v3.13 final)

Phase: 192 (draft-new-content) — COMPLETE 2026-10-28: all 3 plans done; AM-DRAFT.md with sourced sections for all MISMATCH/PARTIAL leads; verification 16/16 passed.
Phase 192.3 COMPLETE 2026-11-04: all 3 plans done; R/181 produces 9-sheet workbook with SOURCE stratification; regression check passed on HiPerGator.
Phase 193 (produce-updated-manual) — AUTOMATED-QA-PASSED 2026-11-05 (Plans 01–04 complete):

  - Output DOCX: docs/analytic_manual/AnalyticManual_2026.10.28.docx
    SHA-256: 74ebe4e05ec5d805cd850bf5fc3f4cc922adca12ae36810e5158fe4761f663e1

  - Evidence workbook: output/am_evidence_20261028.xlsx (KEY, Operations, Open Items, Reconciliation)
  - Reply outcomes: c0=THREADED-REPLY, c1=THREADED-REPLY
  - D-15 QA: package checks=PASS, reconciliation=PASS, pandoc=PASS, LibreOffice=SKIP(not installed), export regression=PASS
  - 324 revisions issued, 12 comments added
  - D-193-01 resolved: new versioned copy used (default)
  - NEXT GATE: WORD-REVIEW-APPROVED (Plan 05) — Phase 193 is NOT complete until human Word review passes.
    Required checks: file opens without repair; tracked changes visible attributed to Gerard Garvan;
    accept/reject works on a sample; c0/c1 replies show under Amy's comments; no layout damage.
Phase 194 (reference-manual-regeneration) — COMPLETE 2026-11-06: all 4 plans done; R/89 rewrote with dynamic discovery, header parser, three-digit stage grouping, coverage gate; 8 scripts backfilled with five-field banners; docs/REFERENCE_MANUAL.md regeneration ready for HiPerGator.
Last activity: 2026-11-14 - Completed quick task 261114-mpi: Remove RUN_PRE201B_REGRESSION block from R/142

## Phase Map (v3.13)

| Phase | Name | Depends on | Status |
|-------|------|------------|--------|
| 190 | Evidence Map | — | Complete |
| 191 | Verify Existing Entries | Phase 190 | Complete |
| 192 | Draft New Content | Phase 191 | Complete |
| 193 | Produce Updated Manual | Phase 192 | AUTOMATED-QA-PASSED (awaiting WORD-REVIEW-APPROVED) |
| 194 | Reference Manual Regeneration | Phase 193 | Complete |

## Accumulated Context

### Phase 201 Findings (Plan 01 HiPerGator run, 2026-11-13)

- **gantt_episodes_180.csv:** 22,520 rows, 30 columns. Regression PASS (26 original columns unchanged).
- **ABVD counts:** `abvd_episode` TRUE — ABVD 1,151, AVD 529, JCODE_ABVD 0; ABVD_PLUS 103 (top: Vincristine Sulfate 42, Etoposide 40, Cyclophosphamide 36). `ever_abvd` TRUE = 1,525 patients; first chemo = ABVD for 1,466.
- **14 FALSE/ABVD cross-tab episodes:** R/28 J-code fallback labels these ABVD because it counts only J9xxx codes; all 14 have RxNorm-coded added agents. `abvd_episode` flag is correct — no code change. 4 are ABVD + oral MTX 105585 (\<11 patients, most RA immune_flag).
- **B-01 revised:** Raw-token concern not supported (0 new-TRUE/R28-not-ABVD). Real issue: J-code fallback runs beyond blank `drug_names` and ignores non-J-code agents. Fix in a separate phase.
- **D-201-01 addendum:** Count ABVD + oral MTX 105585 as ABVD? 4 episodes, \<11 patients. Default: no.
- **TR flags:** `tr_present` 863; `tr_hl_dx` TRUE 600 / FALSE 263 / NA 7,557; `tr_nhl_dx` TRUE 154 / FALSE 709 / NA 7,557; both TRUE 11.
- **D-201-04:** 121 TR-HL patients absent from gantt_episodes_180, all r1 (not in confirmed_hl_cohort.rds). Follow-up phase needed.
- **D-201-03 unlisted lymphoid codes:** 9657, 9675, 9715, 9732, 9735, 9761, 9811, 9812, 9823 (n=13), 9831, 9834, 9836, 9837, 9861, 9867, 9920, 9950, 9962, 9980, 9986, 9989 (others \<11).

### Open Decisions (v3.14)

- **D-201-01..04:** see Phase 201 Findings above (all open).
- **Decided 2026-11-14 (Gerard):** D-201-01 = NO (GnRH agonists do not make ABVD_PLUS); 205-2 = NO (ABVD/AVD partial not in ever_abvd). Applied by R/206_apply_decisions_gantt180.R. All other open decisions deferred to 2026-12-07.
- **D-205 (run 5, remaining open, deferred to 2026-12-07):** NHL-family first-line (383 patients) vs D-203-02; LOT restart 365 d; ship 205 gantt_episodes_180.csv over delivered? RESOLVED 2026-11-17 (DEC-213-01: ship 205 labels for all rows). See phases/205-*/REGL-06-decisions.md, 205-TEAM-SUMMARY.md.
- **D-203-01:** NOTX-05 "treatment observable" eligibility rule is documented in R/203 sheet D_candidate_rules and NOT applied as a filter. Open.
- **D-203-02 (cohort definition, out of scope for v3.14):** Even claims-based FLM has about 1/3 untreated among observable patients (USF 79%, EMY 57%, AVH 55%, UCI 48%, AMS 45%, UFH 43%, UMI 37%, FLM 33%, UAB 31%). Many of the 2,085 unexplained no_tx patients (64.2%) may be prevalent cases or unconfirmed diagnoses rather than untreated incident HL. Consider requiring diagnostic workup (biopsy / PET near dx) or excluding history-of-HL-only patients for treatment analyses. No change to cohort membership.

### Phase 202-204 Findings (HiPerGator, 2026-11-14)

- **202:** denominator 600; chemo sensitivity 46.5% overall, 80.3% (236/294) within EHR coverage window; radiation capture gap (84 of 115 in window with no pipeline record); PPV chemo 92.6%, radiation 36.7%, immunotherapy 6.8% (definitional). R/88 TR-VAL-202 12/12.
- **203:** no_tx 3,246 / treated 4,450; unexplained 2,085 (64.2%); TR-treated AND observable 41. R/88 SMOKE-203-01 8/8.
- **204:** Gantt 180 rows 22,520 -> 22,548 (Chemotherapy only); ABVD / immune / BV flag counts unchanged. Drug-name attribution on episodes (54.6% carry `drug_names`) is the remaining gap; input to Phase 205 scope (REGL-06-decisions.md).
- **Retired checks:** R/142 PRE201 regression block removed; R/26 MCAP-03 block moved to R/204_gantt_before_after.R (HiPerGator run PENDING).

### Phase 200 Team Decision (D-200-01)

- **D-200-01 (2026-11-12, team):** Gantt treatment episodes capture ALL rituximab / methotrexate / immunotherapy administrations regardless of indication. Patients whose rituximab/MTX use may be for an autoimmune condition are identified by the Phase 199 `immune_flag` (with `immune_flag_dx` for the qualifying diagnosis), not removed from the timelines. No indication-based filtering is applied in R/26 or any downstream script.

### Phase 192.3 Decisions (Plan 01)

- **D-192.3-01:** All 15 ENCOUNTER SOURCE values are data partner institution codes (FLM, UMI, UFH, UAB, AVH, AMS, UCI, EMY, ORL, USF, TMA, CHP, NCH, TMC, BND). No Medicare, CMS, or payer-type SOURCE exists. `CONFIG$medicare_source_codes = character(0)`.
- **D-192.3-02:** LDS_ADDRESS_HISTORY has 14 institution SOURCE codes (same set minus UCI). Missing/blank SOURCE = 0. 4,810 patients have overlapping address periods (12,224 rows).
- **Reframing:** `assign_analytic_source()` will use in-effect address SOURCE for `interval_match` and `recency_fallback` encounters; encounter SOURCE for `no_match` encounters. No Medicare-reassignment branch needed.

### Roadmap Evolution

- Phase 215 added (v3.15): Histology code descriptions (tumor registry), 2026-11-20. CONTEXT + PLAN from phase_inbox/; script R/215_tr_histology_descriptions.R; HiPerGator run PENDING. Local work done (tests pass); plan 215-01 incomplete: term-list xlsx still in phase_inbox/ (move to data/reference/), R/215 run PENDING HIPERGATOR.
- Phase 214 added (v3.15): Chemo combination change audit, old vs new Gantt (2026-11-19). CONTEXT + 2 PLANs written; reference CSVs missing locally (A-214-02); plan 02 PENDING HIPERGATOR. Plan 214-01 complete locally 2026-11-19 (314/161/29/21 confirmed on reference CSVs; 214-02 incomplete, PENDING HIPERGATOR).
- Phase 192.1 inserted after Phase 192: Rebase v3.13 to the revised Analytic Manual (URGENT)
- Phase 192.2 inserted after Phase 192.1: ICD-9 autoimmune codes in Gantt episodes (URGENT)
- Phase 192.3 inserted after Phase 192.2: Distance >100 mi vs CBC stratified by SOURCE (Medicare reassigned to address source) (URGENT)
- Phase 192.4 inserted after Phase 192.3: Distance x CBC telehealth payer source composition (URGENT)
- Phase 192.1 renamed from "rebase-v3-13-to-the-revised-analytic-manual" to "autoimmune-diagnosis-flags-in-gantt-episodes" (canonical name)
- Phase 192.1 COMPLETE 2026-10-29: has_autoimmune_dx + first_autoimmune_dx_date added to gantt_episodes.csv and gantt_episodes_180.csv
- Phase 199 added: Immune and Brentuximab Flags in gantt_episodes_180 (immune_flag, ever_brentuximab, immune_flag_dx cols 24–26 via R/142)
- Phase 200 added: Immunotherapy MED_ADMIN/DISPENSING capture fix — switch R/26 extract_immunotherapy_dates_with_codes() from RXNORM_CUI filter to get_chemo_hits()-style matching; add rituximab codes + biosimilar HCPCS; rerun R/26→R/28→R/29→R/52→R/142
- Phase 201 added: ABVD and Tumor-Registry Lymphoma Flags in gantt_episodes_180
- Phase 200 rescoped (2026-11-12): the R/26 fix and code additions were already implemented in Phase 199. Phase 200 records the team analytic decision: D-200-01.

### v3.13 Milestone Context

- Phase numbering continues from v3.12 (Phases 185–189); v3.13 starts at Phase 190
- Milestone supersedes Phase 156 (AM §4 write-back, dropped 2026-10-09 — manual was not available in the repo; it is now)
- Ground rules: no pipeline behavior changes; all drafted statements require source citations; mismatches become team decisions (D-191-NN)
- A standalone `R/190_cbc_encounter_distance.R` was drafted outside GSD on 2026-10-23 — check SCRIPT_INDEX before assigning script slots
- Inputs to copy to `docs/analytic_manual/` before Phase 190: AnalyticManual_2026.01.30.docx, TeamMtgNotes2026.docx, VariableDetails.xlsx; OneFLquestions document status unknown (D-190-01)

### Known Leads for Phase 191 Verification

| # | AM location | Likely verdict |
|---|-------------|----------------|
| L1 | §4 Source | Check — LNK in ENCOUNTER vs DEMOGRAPHIC |
| L2 | §4 Insurance | Check — 6-tier manual vs 8-tier/8-category code |
| L3 | §4 Cancer Diagnosis Date | Check — TR-first rule vs code |
| L4 | §4 Cancer Diagnosis | Check — HL-only vs all cancer types for 7-day rule |
| L5 | §4 ADI | Check — manual likely out of date |
| L6 | §4 Death | Check — 14-day rule and NHL flag usage |
| L7 | §4 Distance | Mismatch — method and cutoff differ |
| L8 | §4 Treatment window | Partial — parked pending Sharon |
| L9 | §4 Survivorship | Update — codeset now in repo |

### Open Team Decisions for v3.13

| ID | Question | Default if no answer |
|----|----------|----------------------|
| D-190-01 | Location of the OneFLquestions document | Proceed without it; list as a gap in §8 |
| D-190-02 | Data freeze label to use in Front Matter | Extract filename + DuckDB build date |
| D-191-01..08 | see AM-EVIDENCE-MAP.md AM-MAP-03 (6 open, 2 manual-update-only) | — |
| D-193-01 | Tracked changes in the original file vs a new versioned copy | New versioned copy (recommended) |

### Carried from v3.12

- R/88 ALL CHECKS PASSED 2026-10-23 (Sections 15av–15az, Phase 185–189 scripts)
- R/88 ALL AUTOIMMUNE-FLAG checks PASSED 2026-10-29 (Section 15ba, Phase 192.1, 29 checks)
- Phase 192.1 decisions: 4460/6944 broader ICD-9 codes included; 71432/71433/3571/3596 excluded per GEM; SENTINEL_CUTOFF promoted to config; detail CSVs excluded from column injection; D-09 branch determined at R/170 runtime
- Survivorship cohort: 9,331 patients (R/147 baseline 2026-09-25)
- Anthracycline exposure variables in output/internal/ (Phase 187)
- Echo rate since last anthracycline = 0.2501/py (Phase 188)
- D-165-01 / D-09 carry-forward: Amy/Erin method confirmation still pending

### R/165 Backlog (Phase 195 close-out, 2026-11-10)

- **Regression check fix (D-165-11):** Select prior workbook BEFORE writing, honoring `R1923_PRIOR_DIST_CBC_WB` first, else newest file with run date < current run date. Never overwrite an existing same-date output silently — version as _v2/_v3 or add HHMM. `stop()` if prior path == new path.
- **Unattributed CBC events by SOURCE:** Record 17,384 unattributed (of 126,474) as a KEY/QC row split by SOURCE.
- **Decision pending Amy/Erin:** D-165-01 (Rao-Scott primary) and D-165-07 (D_excl_FLM role).
- **SOURCE_REASSIGN_QC cleanup:** Remove stray "Label" row; add title row for the second table (Task 4.5 incomplete).
- **D_excl_FLM / E_source_composition row 1:** Remove "X" placeholder (same issue already fixed on A_crosstab).
- **C_sensitivity coefficient table:** Confirm SOURCE coefficients are now |log-OR| < 5; full-precision raw log-odds in display (3.3 incomplete).
- **MH_POOLED chi_stat:** Populate MH chi2 column (currently blank, only p shown).

### Parked Items (no phases this milestone)

- End-of-treatment date rules (pending Sharon)
- Data-completeness check vs Medicaid claims
- D-15 primary analysis and D-165-01 method confirmation (awaiting Amy/Erin)
- Anthracycline as a covariate in the R/184 interaction model
- New CBC models beyond Phase 181/183 year-1 analysis

### HiPerGator Run Pattern (standard)

```r
module load R/4.5
R --no-save
source("R/<NNN>_<script>.R", local = new.env(parent = globalenv()))
```

## Quick Tasks Completed

| # | Description | Date | Commit | Directory |
|---|-------------|------|--------|-----------|
| 261106-ize | Write phase 194 SUMMARY.md, update STATE.md to mark Phase 194 complete, and update ROADMAP.md to mark Phase 194 and v3.13 milestone as shipped | 2026-11-06 | 5bf4445 | [261106-ize-write-phase-194-summary-md-update-state-](./quick/261106-ize-write-phase-194-summary-md-update-state-/) |
| 261114-qj1 | Apply Phase 202 schema probe to R/202_tr_sensitivity.R (per-SOURCE TR_MAP; HiPerGator run pending) | 2026-11-14 | 4e7cb88 | [261114-qj1](./quick/261114-qj1-apply-phase-202-schema-probe-to-r-202-tr/) |
| 261114-qv3 | Fix and extend R/202 after first run (not-captured split, E_coverage_window, year bands; HiPerGator rerun PENDING) | 2026-11-14 | 7165516 | [261114-qv3](./quick/261114-qv3-fix-and-extend-r-202-tr-sensitivity-r-af/) |
| 261114-r5e | Apply 203 schema probe to R/203; shared build_tr_treatment_flags() with R/202; sentinel guard (HiPerGator run PENDING) | 2026-11-14 | 5fbaa58 | [261114-r5e](./quick/261114-r5e-apply-203-schema-probe-to-r-203-shared-t/) |
| 261110-165-fix | Pin distance to 20261015, fix payer 1j to read CSV (fatal on missing), fatal has_payer branch; D-165-02 and D-165-03 decision entries | 2026-11-10 | 5d442e0 | R/165_distance_cbc_association.R |
| 261110-luq | Write R/tools/dep_map.R — static dependency mapper (AST-based, 10 sections, five outputs, R1–R9 risk report) | 2026-11-10 | 4c5a7e3 | [261110-luq-build-static-dependency-map-of-r-code](./quick/261110-luq-build-static-dependency-map-of-r-code/) |
| 261111-c91 | Update phase 192.4 frontmatter in CONTEXT, PLAN, SUMMARY | 2026-11-11 | 53faa42 | [261111-c91-update-phase-192-4-frontmatter-in-contex](./quick/261111-c91-update-phase-192-4-frontmatter-in-contex/) |
| 261113-t4d | Fix R/142 Section 4C4 ABVD cross-tab crash (subscript out of bounds — empty-string regimen_label column) | 2026-11-13 | a691134 | [261113-t4d-fix-r-142-section-4c4-abvd-cross-tab-cra](./quick/261113-t4d-fix-r-142-section-4c4-abvd-cross-tab-cra/) |
| 261111-ce7 | Phase A follow-ups: suppress_small NA fix, phase folder move, cancer_summary reader comments, RERUN-AND-REISSUE updates, check_cohort_fingerprint tool | 2026-11-11 | 435e067 | [261111-ce7-phase-a-follow-ups-suppress-small-na-fix](./quick/261111-ce7-phase-a-follow-ups-suppress-small-na-fix/) |
| 261111-cxn | Fix suppress_small applied before arithmetic in R/109/R/110: defer to display-only; raw integer tables for delta/sort; stopifnot guards; complementary suppression | 2026-11-11 | 6637ec4 | [261111-cxn-fix-suppress-small-applied-before-arithm](./quick/261111-cxn-fix-suppress-small-applied-before-arithm/) |
| 261111-e1j | Fix R/109 before/after name collision ($ operator on atomic vector in Section 6 D-03): rename source frames to chemo_before/chemo_after, pre-compute scalars before tibble() | 2026-11-11 | eb9dfc3 | [261111-e1j-fix-r-109-before-after-name-collision-ca](./quick/261111-e1j-fix-r-109-before-after-name-collision-ca/) |
| 261111-e84 | Fix R/47 overwriting R/46 cancer_summary_table.xlsx: rename R/47 OUTPUT_TABLE_XLSX to cancer_summary_refined_table.xlsx; rewire R/48 BASELINE_TABLE_XLSX; update R/39 comment; RERUN-AND-REISSUE updated | 2026-11-11 | 1afc456 | [261111-e84-fix-r-47-overwriting-r-46-cancer-summary](./quick/261111-e84-fix-r-47-overwriting-r-46-cancer-summary/) |
| 261111-eqg | Fix payer_path / n_payer_matched orphaned after load_payer_summary refactor: attach source_path/source_mtime/n_cohort_matched attrs to return value; fix R/165 KEY rows; R/183 confirmed clean | 2026-11-11 | 61c355a | [261111-eqg-fix-payer-path-leftovers-after-load-paye](./quick/261111-eqg-fix-payer-path-leftovers-after-load-paye/) |
| 261112-t3s | Phase 200 post-rerun fixes: R/88 [f] union check + [f2], R/142 staleness guard + exposure RDS, 200-02-PLAN.md p143_out_rds, 200-02-SUMMARY.md | 2026-11-13 | 957e3df | [261112-t3s-phase-200-post-rerun-fixes-update-r-88-r](./quick/261112-t3s-phase-200-post-rerun-fixes-update-r-88-r/) |
| 261112-tfm | Fix R/88 [f2] check to use IMMUNE_FLAG_DX_CODES set instead of has_autoimmune_dx proxy | 2026-11-13 | 11f3f09 | [261112-tfm-fix-r-88-f2-check-to-use-immune-flag-dx-](./quick/261112-tfm-fix-r-88-f2-check-to-use-immune-flag-dx-/) |
| 261114-s48 | Close out 2026-11-14 HiPerGator runs (202-204 complete; retire R/142 PRE201 check; R/204_gantt_before_after.R; D-203-01/02) | 2026-11-14 | (this commit) | [261114-s48](./quick/261114-s48-close-out-2026-11-14-hipergator-runs-202/) |
| 261113-hap | Fix three test-suite failures: code_system fixture column, canonicalize_drug_name named-vector leak, local=FALSE in two source() calls | 2026-11-13 | aee6c84 | [261113-hap-fix-three-test-suite-failures-code-syste](./quick/261113-hap-fix-three-test-suite-failures-code-syste/) |
| 261114-lv2 | export abvd_class and ever_abvd_plus in gantt_episodes_180.csv (R/142 32-col; broaden ABVD_PLUS; R/88 15bd 7 new checks; 4 new unit tests) | 2026-11-14 | 84c1a5e | [261114-lv2-export-abvd-class-and-ever-abvd-plus-in-](./quick/261114-lv2-export-abvd-class-and-ever-abvd-plus-in-/) |
| 261114-m8m | R/88 15bb [c2] and 15bc [c1] updated 30->32 columns; R/142 Section 4C4 adds per-abvd_class and ever_abvd_plus patient counts (fmt_sup) | 2026-11-14 | 54eaa27 | [261114-m8m-r-88-30-32-col-fixes-and-r-142-pre201b-q](./quick/261114-m8m-r-88-30-32-col-fixes-and-r-142-pre201b-q/) |
| 261114-mch | Phase 201 fix: date-level BV+AVD / Nivo+AVD relabel in R/142 (admin-date window ±7d); ABVD_CONCURRENT_WINDOW_DAYS config constant; R/88 15bd BV+AVD/Nivo+AVD value set, [d5]/[d6], PRE201B cols 1-26 regression | 2026-11-14 | d4e80b6 | [261114-mch-phase-201-fix-detect-bv-avd-and-nivo-avd](./quick/261114-mch-phase-201-fix-detect-bv-avd-and-nivo-avd/) |
| 261114-mpi | Remove RUN_PRE201B_REGRESSION block from R/142 (stopifnot always fails: 32-col output vs 30-col guard); rely on PRE201 26-col baseline | 2026-11-14 | 0716960 | [261114-mpi-r142-remove-pre201b-regression-block-use](./quick/261114-mpi-r142-remove-pre201b-regression-block-use/) |
| 261114-15bd | Remove stale [PRE201B] cols-1-26 check from R/88 15bd (file absent skip + live block); R/142 PRE201 regression covers it | 2026-11-14 | cbb152b | R/88_smoke_test_comprehensive.R |

## Session Continuity

| 261111-hrc | fix(183): recode payer 'Missing'/'Unknown'/'' to NA before MICE; replace full loggedEvents print with table(dep,out); D-196 decision in KEY; RERUN-AND-REISSUE updated | 2026-11-11 | 4b2579e | inline |
| 261114-sir | Phase 205 revision: episode-level label fallback, regimen dictionary, recognized-only LOT, first-line, 204 reconciliation (INCOMPLETE: PENDING HIPERGATOR run) | 2026-11-14 | (see git log) | [261114-sir-phase-205-revision-label-mapping-regimen](./quick/261114-sir-phase-205-revision-label-mapping-regimen/) |
| 261114-uzz | W-RAD R/207, W-NOTX R/208, W-COMBO assign_lot cross-type merge (205 candidate only); PENDING HIPERGATOR probe + runs | 2026-11-14 | (see git log) | [261114-uzz-v3-14-w-rad-w-notx-w-combo](./quick/261114-uzz-v3-14-w-rad-w-notx-w-combo/) |

## Phase 196-A Complete

Phase 196-A (Delivered-Output Fixes + Rerun) — **COMPLETE 2026-11-11**: all fixes committed (1afc456, 61c355a, 4b2579e and earlier); full pipeline rerun PASS (log: output/logs/phase196_rerun_20261111_0907.log); R/183 MICE final run complete (90.1 min, D-01 pooled OR 0.846 [0.727–0.986] years 2+); outputs re-issued to Amy/Erin. Phase B backlog recorded in 196-SUMMARY.md.

## Session Continuity

Phase 197 — **COMPLETE 2026-11-12** (commit 7d76eed). All HiPerGator verification steps PASS:

- Step 5 `check_cohort_fingerprint.R`: PASS — 8,770 rows, 8,770 IDs, md5 4cee245c…
- Step 6 `mice_convergence_diagnostic.R`: PASS — 11 imputed vars extracted; all continuous/binary vars converge within maxit=20; D-197-12 resolved: keep maxit=20, no rerun.
- Step 7 `dep_map.R` v6: PASS — gate 15/15; resolve_input() 100% resolved (n=14); zero critical run-order or duplicate-writer findings.

**Open items carried forward (not blocking closure):**

- D-197-10: UCI facility ZIP — 29,158 UCI encounters blank FACILITY_LOCATION; 211 patients; awaiting Amy/Erin.
- D-197-11: override CSV implementation in R/183 — gates on D-197-10.
- 48 patients NA main_source: data quality gap, unconfirmed cause.
- chemo_rxnorm SME scope (oral MTX 2.5 mg, gemcitabine, carboplatin, etoposide, bendamustine): awaiting SME.
- Phase C backlog: unchanged.

**Phase 198 scaffold:** `198-CONTEXT.md` created; gates on chemo_rxnorm SME confirmation.
- Phase 216 (v3.16): plan 216-01 incomplete. Full R/216 run done 2026-12-09 (gantt 9,179; rule A 9,331; new cohort 9,179; statuses Confirmed 6, Differs 9, Not implemented 5, AM ambiguous 5, Blocked 1, Pending 1). Close-out edits local (rule A date-profile line, AM-R05 text, probe 216 resolved ever_avd/death rds, combos columns). PENDING HIPERGATOR: rerun R/216 to see the `rule A check:` and `R02` lines (steps in 216-01-SUMMARY.md). Phases 217 and 218 do not depend on it.
- Phase 217 (v3.16): plan 217-01 incomplete (PENDING HIPERGATOR). Probe 217_tr_histology_schema_20261209 present. Code done locally: reference/tr_histology_categories.csv, utils_tr_histology.R, R/217, config/utils_cancer lists (cohort lists unchanged; TR flags use category_new, adds 9657), probe privacy fix + tests. R/217 run and R/88 check pending; steps in 217-01-SUMMARY.md. Decision open: TR-NHL-only rule (R/212) now sees the new HL list.
- Phase 218 (v3.16): plans 218-01 and 218-02 incomplete. Helpers, config switch AGE_MASK_OPTION, tests, and Part 2 audit script (TR masks, AGE-06, D-AGE-1 a vs b) done locally. PENDING HIPERGATOR: run R/218 (steps in 218-02-SUMMARY.md). D-AGE-1 CLOSED 2026-12-10 (numeric-90 rule; AGE_MASK_OPTION removed): callers R/14, 29, 52, 53, 109, 142, 183, 184 now use age_from_dob(); registry_vs_demog_age sheet added to R/218; rerun is a Phase 220 step (see 218-01-SUMMARY.md). Fix plan 218-03 (TR2/TR3 BDATE birth year read as day count; helpers, tests, R/218 Part 2 done locally, 218-03-SUMMARY.md): PENDING HIPERGATOR rerun of R/218; ingest fix is a follow-up.
- Phase 218.1 (v3.16, inserted after 218): plan 218.1-01 incomplete (PENDING HIPERGATOR). R/218_1_dob_discrepancy_table.R, utils_dob_discrepancy.R, tests, R/88 Section 15bj, AM insertion done locally. Reproduces the Phase 218 conflict flag (11) or stops. Run steps and assumptions to confirm in 218.1-01-SUMMARY.md.
- Phase 219.3 (v3.16, inserted after 219.2, before 220): plan 219.3-01 incomplete (PENDING HIPERGATOR). Decision D05 (GG 2026-12-11): ignore the death date when the last treatment encounter is 14+ days after it (inclusive), manual rule over the 30-day any-activity code rule. Working assumptions, GG to confirm: treatment = five types in treatment_episode_detail_180.rds; ignore = death_date_resolved NA (existing outcome); no treatment date = death kept. Config DEATH_RULE_BASIS/GRACE_DAYS/INCLUSIVE; old rule = any_activity, 30, FALSE. Code: utils_death.R, callers R/142, R/52, R/147, R/166, R/219_3 report, R/88 block, tests, AM insertion. Run on HiPerGator: R/219_3, R/88 (steps in 219.3-01-SUMMARY.md). Phase 220 not started.
- Phase 219.5 Plan 01 COMPLETE 2026-12-17: config foundation — DRUG_OWN_LABELS_SWITCH (env R2195_OWN_LABELS, default on), BRENTUXIMAB_LABEL/NIVOLUMAB_LABEL/PEMBROLIZUMAB_LABEL constants, TREATMENT_TYPES + DEATH_RULE_TREATMENT_TYPES + TREATMENT_TYPE_COLORS conditionally extended, 219.5-INVENTORY.md written (ADD-NEW-TYPE x2, CLASS-MAP x23, WORKBOOK-SHEET x1). R/00_config.R parses cleanly. Next: Plan 219.5-02 (code-to-type map relabeling, R/88 guard updates). Decisions D06 (GG 2026-12-10), refinement 2026-12-16: brentuximab, nivolumab and pembrolizumab each get their own treatment-type label; `ever_nivolumab` and `ever_pembrolizumab` added to gantt_episodes_180 after `ever_brentuximab`. Config `DRUG_OWN_LABELS_SWITCH` (env `R2195_OWN_LABELS`, default on). Working assumptions GG to confirm in 219.5-CONTEXT.md. Discovery correction: J9042 and J9299 are absent from the code-to-type map at ~lines 2298–2352; their type currently comes via DRUG_NAME_ALIASES and/or TREATMENT_CODES$immunotherapy_hcpcs — plan 219.5-01 must trace the exact path before editing. Phase 220 not started.
- Phase 219.4 (v3.16, inserted after 219.3, before 220): plan 219.4-01 incomplete (PENDING HIPERGATOR). Decision D10 = A (GG 2026-12-11): 5-digit ADI fallback = population-weighted average. Config ADI_ZIP5_FALLBACK_METHOD (pop_whole_wmean default; median reproduces old) and ADI_ZIP5_LOW_COVERAGE_RULE (median default). Code: R/118_1 build, utils_adi_weighted, R/116 lookup (new columns adi_natrank_zip5, adi_zip5_source; adi_natrank_zip5_median unchanged), R/219_4 report, R/223 check, R/88 block, tests, AM insertion. R/183 still reads the median (decision for GG). Run on HiPerGator: R/118_1, R/116, R/219_4, R/88 (steps in 219.4-01-SUMMARY.md). Phase 220 not started.
- Phase 219.2 (v3.16, inserted after 219, before 220): plan 219.2-01 incomplete (PENDING HIPERGATOR). Decisions D03 (remove all methotrexate/rituximab patients without a corresponding diagnosis; brentuximab does not exempt), D14 (diagnosis must be listed for the drug received), D16 (no tumor-registry exemption), GG 2026-12-10/11. Working assumption, GG to confirm: both drugs received -> kept only if every received drug has its own listed diagnosis (`MTX_RTX_BOTH_DRUGS_RULE = each`; `any` reported alongside). Code: utils_mtx_rtx_exclusion.R, config constants, R/47 + R/219 wiring, DX-03 guard now permits two reasons, R/219_2 report, R/88 checks, 8 test blocks, AM insertion. Run order on HiPerGator: R/219, R/219_2, R/88 (steps in 219.2-01-SUMMARY.md). Phase 220 not started. AMENDED 2026-12-18 (am_R): D03 is now flag only; R2192_EXCLUSION defaults to OFF, so the cohort is unchanged and the rule only flags; D16 has no effect while off.
- Phase 219 (v3.16): plan 219-01 incomplete. Helper utils_hl_dx_date.R, config switch HL_DX_DATE_RULE (TR_NHL_DECISION removed 2026-12-10: Final.Decision NHL = counted as NHL, excluded; rerun in Phase 220), R/47 and R/02 wiring, R/219 report, R/88 checks, tests (59) done locally. PENDING HIPERGATOR: run R/219 (steps in 219-01-SUMMARY.md). Downstream rerun is Phase 220.

- Phase 221 (v3.16): plan 221-01 complete locally. Proposed AM updates docx, team questions, R/39 + R/88 + SCRIPT_INDEX registration, REFERENCE_MANUAL regenerated. Placeholders (EMM Final.Decision counts, range-code proposals, neither mapping, AM-R04 cohort counts) need HiPerGator output; see 221-01-SUMMARY.md.

## v3.17 Status (2026-12-11)

Milestone v3.17 (Decision support: insurance tiers and ADI fallback, D07 to D10) created headless from `.planning/prompts/MILESTONE_decision_support_d07_d10.md`. Brief phases A-C = roadmap phases 222-224 (highest existing phase was 221; inserted 218.1, 219.2, 219.3 not renumbered). No phase planned or executed. v3.16 requirements archived to milestones/v3.16-REQUIREMENTS.md (v3.16 remains active). Assumptions (headless run): next version = v3.17; REQUIREMENTS.md replaced per the v3.16 convention; ROADMAP hand-edited (no gsd-tools parse attempted); requirement IDs kept verbatim, so DOC-01/02 repeat v3.16 IDs in a different milestone.

- Phase 222 (insurance scenarios D07-D09): plan 222-01 INCOMPLETE. Code, tests, R/88 checks and SCRIPT_INDEX done locally (2026-12-11); waiting on the HiPerGator run of `R/222_insurance_decision_scenarios.R` (S0 reproduction and decision-sheet numbers). Steps in `.planning/phases/222-insurance-scenarios-d07-d09/222-01-SUMMARY.md`.
