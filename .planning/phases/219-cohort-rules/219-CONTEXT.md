# Phase 219 CONTEXT: Cohort Rules (DX-01..DX-05)

## Inputs read
- Brief `.planning/prompts/MILESTONE_am_conformance_tr_dx.md` (Phase D); `am_D_cohort_rules.md`; 216-01, 217-01, 218-01 SUMMARY.
- Probes: `.planning/schemas/217_tr_histology_schema_20261209.md` (TR1 `HISTOLOGICAL_TYPE`, `DATE_OF_DIAGNOSIS`; TR2/3 `MORPH`, `BEHAV`, `DXDATE`; EMM sheet `tr_both_hl_nhl_dx`, `ID`, `Final.Decision`), `216_am_audit_schema_20261209.md` (gantt `patient_id`, `treatment_type`).
- Facts from HiPerGator 2026-12-09 (from the task, not re-derived): every one of 9,331 DEMOGRAPHIC patients has >= 2 HL diagnosis dates (rule A met by all); cohort 9,179 = 9,331 - 152 TR NHL-only; TR crosstab after 9657: HL only 712, neither 127, both 11, NHL only 152.

## Findings
- Places that derive a first HL date:
  - `R/47` Section 5: earlier of DIAGNOSIS HL date and earliest TR `DATE_OF_DIAGNOSIS` of ANY record (AM-R06 deviation). TR1 column only: TR2/3 `DXDATE` ignored. Writes `confirmed_hl_cohort.rds`.
  - `R/02` first_dx block: third variant, TR date preferred over DIAGNOSIS date.
  - `R/14` Section 4 joins `first_dx` (from R/02). `R/142` 4C and `R/52` build "HL Diagnosis" Gantt rows from the cohort rds `first_hl_dx_date`. R/53, R/203, R/31, R/32, R/48, R/49, R/75, R/93 read the rds.
  - `R/34`: min DX_DATE of HL/NHL codes, diagnostic overlap check (left unchanged). `R/11`, `R/111`: other diagnosis sets (not an HL date).
- Cohort membership code (R/47 Section 4, `apply_cohort_rule_v315`) is untouched; only the optional NHL-decision switch removes patients.

## Decisions (documented defaults)
- `HL_DX_DATE_RULE` default `new`; `old` reproduces the previous R/47 rule. `TR_NHL_DECISION` default `include`; `exclude` available. The team has not decided the NHL question.
- See SUMMARY, Assumptions (headless run).
