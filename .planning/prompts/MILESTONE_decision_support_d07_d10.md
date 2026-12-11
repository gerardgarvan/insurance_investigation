# Milestone brief: decision support for D07 to D10 (insurance tiers and ADI 5-digit fallback)

Requested by GG on 2026-12-11. Project: Mailhot & Mobley Hodgkin lymphoma study, repo `insurance_investigation`, branch `am-conformance`.

## Purpose

Four decisions in `HL_v3.16_decisions_and_answers.xlsx` are still open because the team cannot see what each option does to the data. This milestone produces the numbers that let the team choose. It is decision support only: nothing delivered changes, no default changes, no option is implemented.

| ID | Question | Current code | Alternative |
|---|---|---|---|
| D07 | Self-pay (payer code 81): own tier or merged with Uninsured? | Self-pay is its own tier | Merge into Uninsured (Analytic Manual) |
| D08 | "Other government" tier: keep or fold into Other? | Tier exists (8 tiers in code; manual lists 5 plus missing) | Fold into Other |
| D09 | Tricare: which codes count as Private? | Only code 311 maps to Private; other military codes go to Other government | Map additional military codes to Private |
| D10 | ADI when only a 5-digit ZIP is available | Unweighted median of the ZIP's ADI values | Population-weighted average (Analytic Manual) |

## Principles

- Read-only. Scenarios are computed in memory by passing an alternative mapping or lookup to the existing functions. `PAYER_MAPPING`, `TIER_MAPPING`, `AMC_PAYER_LOOKUP`, the ADI lookups and every delivered output keep their current values and files.
- Reuse the pipeline's own functions (payer harmonization and same-day hierarchy; ADI assignment tiers) so the "current" scenario reproduces delivered numbers exactly. Each script checks that reproduction and stops if it fails.
- Cohort: the current confirmed HL cohort file. State the cohort N used on every KEY sheet.
- Counts of 1 to 10 show as `<11` with complementary suppression; totals of 11 or more always print. No IDs or dates leave HiPerGator. Workbooks: KEY sheet first, UF colours #0021A5 and #FA4616, Arial, measured wording.
- One "decision sheet" per decision: a short table a non-programmer can read, saying what changes under each option and by how much.

## Requirements

### INS (D07, D08, D09)

- INS-01 Inventory. For each raw payer code that any of the three decisions touches (code 81; every code currently assigned to Other government; every military / Department of Defense code, 31x family and any other the lookup labels as military), list the code, its description from the existing lookup, its current tier, and the number of encounters, patient-days and patients, by data-partner SOURCE as well as overall.
- INS-02 Hierarchy position. State, from the code, where each affected tier ranks in the same-day hierarchy and whether remapping happens before or after the same-day choice. Report how many patient-days have two or more different tiers on the same day involving an affected tier, since only those can change through the hierarchy.
- INS-03 Scenarios. Compute tier assignment under: S0 current; S1 D07 alternative only; S2 D08 alternative only; S3 D09 alternative only (all military codes found in INS-01 to Private; also report a variant with the 31x family only if that differs); S4 all three alternatives together (the manual's scheme as written). For each scenario versus S0 report: patient-days whose tier changes; patients with any changed day; the from-to table of tiers.
- INS-04 Effect on what is analysed. For each scenario: (a) tier distribution of patients at the anchors the project already uses (payer at HL diagnosis, at first treatment, and overall modal or "ever" definitions, whichever exist; discover and list them); (b) number of patients with at least one insurance change and the distribution of number of changes, using the project's existing change definition; (c) number of distinct tiers in the output tables. Show S0 next to each scenario with the difference.
- INS-05 Decision sheets D07, D08, D09: for each, three or four headline numbers (patients affected, patients whose tier at diagnosis changes, change in the count of patients with an insurance change, tiers after the change) and one plain sentence per option.

### ADI (D10)

- ADI-01 Reach. Share of encounters and patients whose ADI comes from each assignment tier today (9-digit match, imputed 9-digit steps, 5-digit fallback, missing). The 5-digit fallback share is the ceiling on what D10 can change.
- ADI-02 Inputs. Locate the population-weighted ZIP5 ADI file referred to in the decisions workbook ("built in August", on HiPerGator) through the config and earlier phase SUMMARY files. Record its path, vintage, weight definition and missing-value handling on the KEY sheet. If it cannot be found or its method is not documented, stop and say so; do not rebuild it in this milestone.
- ADI-03 ZIP-level comparison. For every ZIP5 used by the fallback: unweighted median versus weighted average (national percentile); difference distribution (mean, median, 5th, 25th, 75th, 95th percentile, share with absolute difference of 5 or more and 10 or more points); correlation; number of ZIP5s with only one of the two values.
- ADI-04 Encounter and patient effect. For fallback encounters and for patients: change in ADI value, and change in the ADI category the analyses use (discover the cut-points actually used: quintile, tercile, or a threshold); from-to table of categories; patients whose category at HL diagnosis changes; overall ADI distribution in the cohort under each method.
- ADI-05 Decision sheet D10: reach, typical size of change, patients whose category changes, and one plain sentence per option.

### DOC

- DOC-01 A two-page summary (markdown) with the four decision sheets as tables and count placeholders the scripts fill in a generated copy on HiPerGator, written in measured, neutral language, with no recommendation unless the numbers show no patient changes category under either option (in which case say that plainly).
- DOC-02 R/88 checks for both scripts (structure; reproduction of S0 and of the current ADI; no 1 to 10 value in a shared workbook), skipping cleanly when outputs are absent.

## Phases

- Phase A: insurance scenarios (INS-01 to INS-05).
- Phase B: ADI fallback comparison (ADI-01 to ADI-05).
- Phase C: summary and checks (DOC-01, DOC-02). May be folded into A and B if small.

## Out of scope

Implementing any option; changing defaults; rerunning the chain; rebuilding the weighted ZIP5 ADI file; D11 (already decided: extra ADI imputation steps are kept).
