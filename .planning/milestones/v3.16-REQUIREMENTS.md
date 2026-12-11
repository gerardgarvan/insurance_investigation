# Requirements - v3.16 Analytic Manual Conformance, Tumor Registry Diagnosis and Age Rules

v3.15 requirements archived at `.planning/milestones/v3.15-REQUIREMENTS.md`.
Source brief: `.planning/prompts/MILESTONE_am_conformance_tr_dx.md` (requirement IDs kept verbatim).

**Phase mapping (brief -> roadmap):** A = 216, B = 217, C = 218, D = 219, E = 220, F = 221.

## Active Requirements

### AUDIT - AM rule audit and task extraction (Phase 216)
- [ ] **AUDIT-01**: `rule_matrix` has one row per rule AM-R01..AM-R19 (plus any rule found that is not listed) with script and line evidence.
- [ ] **AUDIT-02**: Every count stated in the AM (8,420; 543; 76; 14; 16; 710; 129; 30; 215) has a reproduced code count beside it.
- [ ] **AUDIT-03**: `gg_tasks` lists every AM item assigned to Gerard or highlighted as unfinished, with status and target phase.
- [ ] **AUDIT-04**: `am_ambiguities` lists AM wording that cannot be mapped to a single code behavior, with options and counts under each.

### TR - Tumor registry histology classification (Phase 217)
- [ ] **TR-01**: Histology/behavior code `96573` is classified as HL.
- [ ] **TR-02**: Every histology code in the three TR tables reviewed against `sitetype`; HL and NHL lists updated; code-level table (code, sitetype description, old category, new category, n patients, `<11` suppressed).
- [ ] **TR-03**: Full Hodgkin histology range 9650-9667 checked for uncategorized codes (9657, 9658, 9660-9662 etc.) against `sitetype`.
- [ ] **TR-04**: For the 129 patients in the TR with neither HL nor NHL: frequency table of mapped diagnosis categories and an internal-only patient-level file. No cohort decision.
- [ ] **TR-05**: `tr_hl_dx` / `tr_nhl_dx` recomputed (TRUE / FALSE / NA when not in TR); HL x NHL crosstab before and after (control totals: 710 HL without NHL, 129 neither).
- [ ] **TR-06**: Category lists live in one place (config or reference CSV); reuse Phase 215 histology-description output if it covers all registry codes.

### AGE - DOB source and >89 masking (Phase 218)
- [ ] **AGE-01**: Identify and document which table/column supplied the DOB in the TR analysis file.
- [ ] **AGE-02**: `DEMOGRAPHIC.BIRTH_DATE` is the single DOB source for all derived ages.
- [ ] **AGE-03**: `dob_masked` added (TRUE when DOB is the 1900 mask); TR2 "1900" format handled explicitly; reproduce n=215 for DEMOGRAPHIC.
- [ ] **AGE-04**: `AGE_AT_DIAGNOSIS` = 200 read as 90 (90 or older); 999 (TR3) as missing (updated 2026-12-10 with D-AGE-1 closed).
- [ ] **AGE-05**: A masked DOB is stored as the number 90 (90 or older); derived and registry ages 90-120 capped at 90; assertion that no age exceeds 90. The categorical helper is kept, unused (updated 2026-12-10).
- [ ] **AGE-06**: Before/after table of age at diagnosis (max, n >89, n missing), `<11` suppressed.

### DX - Cohort rules (Phase 219)
- [ ] **DX-01**: Patient with HL and NHL in the TR: the HL diagnosis date is the confirmed HL diagnosis date (team rule). `Final.Decision` `NHL` = counted as NHL and excluded (analyst decision 2026-12-10).
- [ ] **DX-02**: TR default diagnosis date comes from the HL-histology record, never the earliest TR record of any cancer (AM-R06); report how many patients' dates change.
- [ ] **DX-03**: Patients with TR HL (Phase 217 categories) are never excluded; cohort assertion plus R/88 test.
- [ ] **DX-04**: Chemo-path guard: assertion and count that patients with neither HL nor NHL in the TR and without HL by the diagnosis rule do not enter the cohort through chemo designation.
- [ ] **DX-05**: Cohort waterfall old vs new: gained by TR reclassification, lost, diagnosis dates changed; by site; `<11` suppressed.

### CHAIN / HAND - Rerun and AC hand-off (Phase 220)
- [ ] **CHAIN-01**: Back up delivered outputs, rerun cohort-to-Gantt chain on HiPerGator and R/88; baseline failures stay baseline, any new failure blocks.
- [ ] **HAND-01**: Refreshed `gantt_episodes_180` with updated `tr_hl_dx`, `tr_nhl_dx`, confirmed HL dx date, and age category.
- [ ] **HAND-02**: Patient-level flag for meeting the diagnosis-based inclusion rule without the TR force-include (AC item 4.4).
- [ ] **HAND-03**: `ever_abvd`, `ever_avd`, `ever_brentuximab`, `tr_nhl_dx` present together (AC item 4.5).
- [ ] **HAND-04**: Short cover note for AC listing what changed, with counts.

### DOC - Analytic Manual write-back and registration (Phase 221)
Rule: never delete AM entries; append and date every change.
- [ ] **DOC-01**: Proposed AM text (docx) for 2.1 cohort definition, 2.2 historical definition row, 3 decision log rows, 4 new domains ("Tumor registry diagnosis classification", "Age and date of birth masking"), 4 corrections found in Phase 216.
- [ ] **DOC-02**: Record the >89 rule and DOB source in the AM (team item 4.6.5).
- [ ] **DOC-03**: Phase 216 outcomes for the three AM flags addressed to Gerard: insurance hierarchy (AM-R12), 100-mile cutoff (AM-R19), HL diagnosis date (AM-R06).
- [ ] **DOC-04**: Regenerate `docs/REFERENCE_MANUAL.md` (R/89); register new scripts in R/39, R/88, `R/SCRIPT_INDEX.md`.

## Open Decisions (recorded, NOT decided; team owns each)

- ~~**D-AGE-1**~~ **CLOSED 2026-12-10 (analyst decision)** (Phase 218): age comes from `DEMOGRAPHIC.BIRTH_DATE` only; a masked birth date is stored as the number 90 (90 or older); registry age 200 is read as 90 and 999 as missing; derived or registry ages 90-120 capped at 90; no categorical conversion now. The a/b switch `AGE_MASK_OPTION` is removed. 207 cohort patients carry 90. See `218-01-SUMMARY.md`.
- ~~**D-DX-NHL**~~ **CLOSED 2026-12-10 (analyst decision)** (Phases 217, 219): EMM `Final.Decision` `NHL` = counted as NHL. The patient is tumor registry NHL only (`tr_hl_dx` FALSE, `tr_nhl_dx` TRUE) and is excluded from the HL cohort by the existing rule (registry NHL without registry HL). `Both`: include, registry HL record date. `Include, but don't use TR diagnosis date`: include, first HL diagnosis-code date. Exclude is the only behaviour; the `TR_NHL_DECISION` switch was removed (R/219 reports the cohort before and after, and its before figure reproduces the earlier 9,179). Rerun in Phase 220. See `219-01-SUMMARY.md` (Addition 2026-12-10, NHL decision).
- **D-AGE-2 / DX-06** (Phases 218, 219; PROPOSED RULE, pending team confirmation, added 2026-12-10): registry age at diagnosis equals the DEMOGRAPHIC-derived age in 1,075 of 1,092 comparable records; the 10 differences above 5 years all have a registry birth year more than one year from the DEMOGRAPHIC birth year (7 TUMOR_REGISTRY1, 3 TUMOR_REGISTRY2). Proposed: flag `tr_demo_dob_conflict` and, for flagged patients, use the first HL diagnosis-code date instead of a registry date (config `HL_DX_DOB_CONFLICT_SWITCH`, default on; patient stays in the cohort). Also proposed: a negative registry age, or one above 120 other than 200 and 999, is missing. R/218 reports conflict counts by table; R/219 reports how many confirmed dates change.
- **KP-1** AM-R04 vs AM-R02 path 3 vs code (Phase 216): exclusion says "Remove all of these" (543); inclusion path 3 keeps those with brentuximab (76); the 2026-11-12 team decision in code is that `immune_flag` marks and does not filter. State what the cohort code does now and counts under each reading.
- **KP-2** AM-R02 partly blocked (Phase 216): 29 new chemo combination codes await SC (AC emailed 12/1, follow-up 12/8). Audit against the current combos file; mark the 29 `Blocked`.
- **KP-3** AM-R05 (Phase 216): v3.15 cohort is 9,179; AM says 8,420. Show the linking waterfall or report that it does not reconcile.
- **KP-4** AM-R17 (Phase 216): "14 days prior" is ambiguous (at least 14 days vs any gap up to 14 days). Report what the code does.
- **KP-5** AM-R03 text (Phase 216): "129 F/F" and "11 T/F" have no labelled axes. Reproduce the TR HL x TR NHL crosstab so the AM text can be made explicit.
- **KP-6** Front matter (Phase 216): "Date last updated" reads 9/3/2026 in a file dated 2026.11.24.
- Also team-owned: cohort fate of the 129 patients (TR-04); AM-R04 conflict resolution.

## Out of Scope
- AC's items: master ID list; counts for 4.4 and 4.5.
- Filling in treatments for the 29 new chemo combination codes (SC); AM-R02 re-audit follows in a later phase.
- Deciding the 129-patient fate or the AM-R04 conflict. This milestone produces counts only. (D-AGE-1 was decided by the analyst on 2026-12-10.)
- Implementing AM "Unresolved" items surfaced by Phase 216 (e.g. brentuximab/nivolumab relabel); logged in `gg_tasks` for the next milestone.
- Pushing to remote; any HiPerGator access from the local machine.

## Traceability
| Requirement | Phase |
|-------------|-------|
| AUDIT-01, AUDIT-02, AUDIT-03, AUDIT-04 | 216 |
| TR-01 .. TR-06 | 217 |
| AGE-01 .. AGE-06 | 218 |
| DX-01 .. DX-05 | 219 |
| CHAIN-01, HAND-01 .. HAND-04 | 220 |
| DOC-01 .. DOC-04 | 221 |
