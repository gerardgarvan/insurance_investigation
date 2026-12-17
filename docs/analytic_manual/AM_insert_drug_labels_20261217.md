# Proposed Analytic Manual insertion: Section 4, domain "Brentux and Nivolumab" (dated 2026-12-17)

Insertion only. No existing Analytic Manual text is deleted or replaced. Counts marked [N] are placeholders for GG to fill from `R/219_5_drug_label_report.R`.

## Treatment-type labels as implemented (Phase 219.5; decision D06, GG 2026-12-10, refined 2026-12-16)

- Brentuximab vedotin, nivolumab and pembrolizumab each have their own treatment-type label in the Gantt output: `Brentuximab Vedotin`, `Nivolumab`, `Pembrolizumab`.
- Prior to Phase 219.5, encounters for all three drugs carried the label `Immunotherapy`. After Phase 219.5, those encounters are relabelled. Remaining immunotherapy encounters (atezolizumab, cemiplimab, durvalumab, mogamulizumab, ipilimumab, and their RxNorm equivalents) keep the `Immunotherapy` label.
- The relabelling is applied at the code-to-type map level in `R/00_config.R` via RxNorm CUI and HCPCS code entries. The classification path is conditional on the config switch (see below).
- Brentuximab vedotin is no longer grouped under `Immunotherapy`. Encounters that previously carried `Immunotherapy` and were driven by brentuximab vedotin codes now carry `Brentuximab Vedotin`.
- All three new types are included in `DEATH_RULE_TREATMENT_TYPES`, so they count as treatment encounters for the death-date rule (D05).
- Regimen logic (`ABVD_EXCLUDING_DRUGS`) matches on drug names, not treatment types, and is unaffected by the relabel.

## Patient-level flags (Phase 219.5; decision D06)

- `ever_nivolumab`: TRUE for any patient with at least one nivolumab administration in the entire record (Gantt drug names or raw PROCEDURES/PRESCRIBING/MED_ADMIN/DISPENSING search). Added to `gantt_episodes_180.csv` as column 35.
- `ever_pembrolizumab`: TRUE for any patient with at least one pembrolizumab administration in the entire record. Added to `gantt_episodes_180.csv` as column 36.
- `ever_brentuximab` (column 34, Phase 199) is unchanged; its patient count is verified to be identical before and after the relabelling.
- Flags do not alter cohort membership and do not interact with the methotrexate/rituximab exclusion (D03).

## Config switch

- `DRUG_OWN_LABELS_SWITCH` (env `R2195_OWN_LABELS`, default on). When set to `off`, all three drugs revert to `Immunotherapy` in the type lists, reproducing the pre-Phase-219.5 output.
- The switch is verified programmatically: sourcing `R/00_config.R` with `R2195_OWN_LABELS=off` causes `Brentuximab Vedotin` and `Nivolumab` to be absent from `TREATMENT_TYPES`.

## Deferred

- The "immunotherapy bucket for relapse" variable described in the Analytic Manual (nivolumab or pembrolizumab administered after first-line treatment ends) is not built in this phase. Needs a team definition of relapse.

## Counts (from the HiPerGator run of R/219_5_drug_label_report.R)

- Treatment-type crosswalk rows in current gantt: [N]
- `ever_brentuximab` TRUE patients: [N] (must match pre-phase value)
- `ever_nivolumab` TRUE patients: [N]
- `ever_pembrolizumab` TRUE patients: [N]
- Immunotherapy accounting: prior Immunotherapy rows [N] = new Immunotherapy [N] + new Brentuximab Vedotin/Nivolumab/Pembrolizumab rows [N]

## Open team questions (do not block this phase)

1. How is relapse defined for the relapse immunotherapy variable: by timing after first-line treatment ends, or as any nivolumab or pembrolizumab outside a nivolumab + AVD episode?
2. Should rows for the other immunotherapy drugs (atezolizumab, cemiplimab, durvalumab, mogamulizumab, ipilimumab) keep the `Immunotherapy` label (current working assumption: yes)?

Script: `R/219_5_drug_label_report.R` (GSD Phase 219.5, Plan 03). Switch: `R2195_OWN_LABELS`.
