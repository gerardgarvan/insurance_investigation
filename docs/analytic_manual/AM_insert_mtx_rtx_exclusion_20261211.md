# Proposed Analytic Manual insertion: Section 2.1 exclusion, methotrexate / rituximab (dated 2026-12-11)

> **Superseded in part (2026-12-18, am_R):** decision D03 is now option C, flag only, remove none. The exclusion below is switched off by default (`R2192_EXCLUSION`); the patients it identifies are flagged, not removed, and the cohort is unchanged. The text below describes the behaviour with the switch on. D16 has no effect while the switch is off.

Insertion only. No existing Analytic Manual text is deleted or replaced; superseded sentences are marked by decision ID and stay in place. Counts are placeholders for GG to fill from `R/219_2_mtx_rtx_exclusion_report.R`.

## Exclusion as implemented (Phase 219.2; decisions D03, D14, D16)
- Patients who received methotrexate or rituximab, at any time in their record, and have no autoimmune diagnosis listed for the drug received are removed from the HL cohort.
- The diagnosis is also taken from the entire record. No time window is applied.
- "Corresponding" diagnosis (D14), by drug:
  - Rituximab: rheumatoid arthritis, granulomatosis with polyangiitis (GPA), microscopic polyangiitis (MPA), pemphigus vulgaris.
  - Methotrexate: rheumatoid arthritis, polyarticular juvenile idiopathic arthritis, psoriasis.
  - A diagnosis listed only for the other drug does not count.
- Patients who received both drugs: kept only if each drug has its own listed diagnosis (working assumption, GG to confirm; the alternative keeps a patient with at least one matched drug). Counts under both rules are in the report.
- The exclusion is the last cohort step, after the two-HL-diagnosis rule, the tumor-registry additions and removals, and the Final.Decision NHL step.

## Superseded and caveated text
- Inclusion item 3 (patients who received brentuximab are kept despite methotrexate/rituximab without a corresponding diagnosis): **superseded by D03.** Brentuximab does not exempt a patient.
- "Patients with a tumor-registry HL diagnosis are always included" (2026-11-17): **caveat D16.** They are still removed when this exclusion applies. The cohort guard therefore permits two reasons to exclude a registry HL patient: Final.Decision NHL, and this exclusion.
- The exclusion does not change `immune_flag`, `immune_flag_dx`, `has_autoimmune_dx` or `ever_brentuximab`; removed patients leave the cohort and, at the next rerun, the cohort-only Gantt.

## Counts (from the HiPerGator run)
- Cohort before: [N]. Patients removed: [N] (rule `each`) / [N] (rule `any`). Cohort after: [N].
- Removed by drug, rule `each`: rituximab only [N]; methotrexate only [N]; both [N]. Rule `any`: [N]; [N]; [N].
- Of those removed: ever brentuximab [N]; ever ABVD [N]; ever AVD [N]; tumor-registry HL [N]; tumor-registry HL only [N].
- Comparison on the same cohort: exposed with no diagnosis on the broad list [N]; on the narrow list [N].
- Exposed patients whose only listed diagnosis belongs to the other drug: [N].

Script: `R/219_2_mtx_rtx_exclusion_report.R` (GSD Phase 219.2). Switch: `R2192_EXCLUSION`; rule: `R2192_BOTH_RULE`.
