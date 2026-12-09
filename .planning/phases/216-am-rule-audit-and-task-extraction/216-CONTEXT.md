# Phase 216: AM Rule Audit and Task Extraction (brief Phase A) - CONTEXT

## Goal
- Read-only audit: every AM rule mapped to implementing code with a status; every AM-stated count reproduced; every GG task listed. No pipeline behavior changes.
- Requirements: AUDIT-01..04. Brief: `.planning/prompts/MILESTONE_am_conformance_tr_dx.md`. AM: `AnalyticManual_2026.11.24.docx` (read as text only).

## Inputs and probes (Task 0)
- Gantt, old-cohort rds, TR flags rds: `.planning/schemas/203_schema_inputs_20261114.md` (sections 1, 2, 4).
- DEMOGRAPHIC.BIRTH_DATE: `.planning/schemas/184_schema_20261016.md`.
- Not in any probe: `ever_avd` (taken from `ABVD_IMPACT_COLS`, `R/utils/utils_abvd_impact.R:10-14`), `validated_death_dates.rds` columns (as read by `R/142:376-381`), chemo-combos workbook columns. The script checks the first two at run time and stops printing available names; the combos workbook is not read (probe needed).
- Earlier verdicts reused for static statuses: `.planning/phases/191-verify-existing-entries/AM-VERDICTS.md` (S4-INS-03, S4-DX-03, S4-DTH-03, S4-DIST-03..06, ADI rows).

## Findings that shape the work
- AM-R04: `immune_flag` = (rituximab OR methotrexate) AND narrow dx list (`R/utils/utils_doi.R` build_immune_flags), i.e. MTX/RTX WITH a qualifying dx. The AM's 543 is MTX/RTX WITHOUT a corresponding dx; no Gantt column holds that. The script derives it from raw exposure (`get_drug_exposure_ids`) under a broad (`has_autoimmune_dx`) and a narrow (`immune_flag`) dx definition.
- AM-R05: probe 203 shows the Gantt has 8,420 patients (7,696 old cohort + 558 + 166). 8,420 is likely the Gantt count, not the cohort. v3.15 cohort = 9,179.
- AM-R06: `R/47:188-235` takes the earlier of the DIAGNOSIS HL date and the earliest TR `DATE_OF_DIAGNOSIS` of any TR record.
- AM-R17: code uses a 30-day grace on last activity, not 14 days on the last treatment encounter.
- AM-R01: cohort rule matches; `R/49:128-135` still applies a 7-day HL span to the cancer-summary V2 population.

## Decisions (team-owned, not made here)
- KP-1..KP-6 and D-AGE-1 per REQUIREMENTS.md. This phase reports counts only.

## Assumptions (headless run)
1. Phase number 216 (ROADMAP already lists it; directory existed). No gsd-tools parse attempted.
2. Rules found beyond AM-R01..R19 added as AM-R02b, R03b, R20-R25 (blank index date / window, 710 question, no-treatment sensitivity, rad onc subgroup, front matter, DOB mask).
3. Statuses from code reading are provisional. Count-dependent ones (R03, R05, R21, R25) read "Pending HiPerGator" until the script runs there; the script then sets R03, R05, R25 by comparing with the AM value.
4. Workbook keeps exactly four sheets. Stated-count comparisons appear as `COUNT-Cnn` rows in `am_ambiguities` and in `rule_matrix.code_count`.
5. "30" is not in the AM text; it comes from team notes item 4.5 (brief). "215" comes from DatasetCoverPage (brief). Both are labelled as such in the workbook.
6. AM-R17 gap basis = last recorded activity (`get_last_activity`) via `resolve_death_date()` output `post_death_activity_days`, because the code uses that basis. "Last treatment encounter" would need Gantt dates (no probe).
7. GSD slash commands and skills not invoked (headless); the phase files were written by hand.
