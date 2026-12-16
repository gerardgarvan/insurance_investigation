# Requirements - v3.17 Decision support: insurance tiers and ADI fallback (D07 to D10)

v3.16 requirements archived at `.planning/milestones/v3.16-REQUIREMENTS.md` (v3.16 still active; its DOC-01..04 are distinct from the DOC-01..02 below).
Source brief: `.planning/prompts/MILESTONE_decision_support_d07_d10.md` (requirement IDs kept verbatim).

**Phase mapping (brief -> roadmap):** A = 222, B = 223, C = 224.

Decision support only. Read-only: scenarios computed in memory; no default, mapping, lookup or delivered output changes.

## Active Requirements

### INS - Insurance tier scenarios, D07/D08/D09 (Phase 222)
- [ ] **INS-01**: Inventory of every raw payer code touched by D07/D08/D09 (code 81; all Other-government codes; all military/DoD codes incl. 31x): code, lookup description, current tier, encounters, patient-days, patients; overall and by data-partner SOURCE.
- [ ] **INS-02**: From the code, state where each affected tier ranks in the same-day hierarchy and whether remapping is before or after the same-day choice; count patient-days with 2+ tiers on one day involving an affected tier.
- [ ] **INS-03**: Scenarios S0 current; S1 D07 only; S2 D08 only; S3 D09 only (all military codes to Private; 31x-only variant if different); S4 all three. Versus S0: patient-days changed, patients with any changed day, from-to tier table.
- [ ] **INS-04**: Per scenario, with S0 alongside: (a) tier distribution at each existing anchor (HL diagnosis, first treatment, modal/"ever"; discovered and listed); (b) patients with 1+ insurance change and distribution of number of changes (existing change definition); (c) number of distinct tiers in output tables.
- [ ] **INS-05**: Decision sheets D07, D08, D09: 3-4 headline numbers and one plain sentence per option.

### ADI - ADI 5-digit fallback, D10 (Phase 223)
- [ ] **ADI-01**: Share of encounters and patients by ADI assignment tier today (9-digit, imputed 9-digit steps, 5-digit fallback, missing); fallback share = ceiling on D10 effect.
- [ ] **ADI-02**: Locate the population-weighted ZIP5 ADI file (built August, HiPerGator) via config and earlier SUMMARY files; record path, vintage, weight definition, missing handling on KEY. If not found or undocumented: stop and say so; do not rebuild.
- [ ] **ADI-03**: For every ZIP5 used by the fallback: unweighted median vs weighted average (national percentile); difference distribution (mean, median, p5, p25, p75, p95, share with abs diff >=5 and >=10), correlation, ZIP5s with only one value.
- [ ] **ADI-04**: Fallback encounters and patients: change in ADI value and in the ADI category the analyses use (cut-points discovered); from-to table; patients whose category at HL diagnosis changes; cohort ADI distribution under each method.
- [ ] **ADI-05**: Decision sheet D10: reach, typical change size, patients whose category changes, one plain sentence per option.

### DOC - Summary and checks (Phase 224; may fold into 222/223 if small)
- [ ] **DOC-01**: Two-page markdown summary with the four decision sheets as tables and count placeholders filled by the scripts in a generated copy on HiPerGator; measured neutral language; no recommendation unless no patient changes category under either option (then say so).
- [ ] **DOC-02**: R/88 checks for both scripts (structure; reproduction of S0 and of current ADI; no 1-10 value in a shared workbook), skipping cleanly when outputs are absent.

## Principles (apply to all phases)
- Reuse pipeline functions so "current" reproduces delivered numbers exactly; each script checks and stops on failure.
- Cohort = current confirmed HL cohort file; cohort N on every KEY sheet.
- 1-10 shown `<11` with complementary suppression; totals >= 11 print. No IDs or dates leave HiPerGator. KEY sheet first; UF colours #0021A5 / #FA4616; Arial.
- Read schema probes before touching inputs; stop and write the `probe_inputs()` call if one is missing.

## Out of Scope
- Implementing any option; changing defaults; rerunning the chain; rebuilding the weighted ZIP5 ADI file; D11 (decided: extra ADI imputation steps kept).
- Pushing to remote; any HiPerGator access from the local machine.

## Traceability
| Requirement | Phase |
|-------------|-------|
| INS-01 .. INS-05 | 222 |
| ADI-01 .. ADI-05 | 223 |
| DOC-01, DOC-02 | 224 |

---

## v3.16 Phase 219.5 — Brentuximab, nivolumab and pembrolizumab labels and flags (INSERTED)

Source brief: `.planning/phases/219.5-drug-labels-brentuximab-nivolumab-pembrolizumab/219.5-DRUG-LABELS-BRIEF.md`.

### CFG — Config constants, type lists and switch (Plan 219.5-01)
- [ ] **LBL-01**: New constants in `R/00_config.R`: label strings for the three drugs, code sets per drug (HCPCS, RxNorm, name patterns), `DRUG_OWN_LABELS_SWITCH` (env `R2195_OWN_LABELS`, default on). `stopifnot`: the three code sets are disjoint and each is a subset of the current immunotherapy code lists.
- [ ] **LBL-03**: `TREATMENT_TYPES`, `GANTT_TREATMENT_TYPES`, `TREATMENT_TYPE_COLORS` and `DEATH_RULE_TREATMENT_TYPES` include the three new types. Colours distinct from the existing nine.

### FLAG — Classification, flags and Gantt columns (Plan 219.5-02)
- [ ] **LBL-02**: Treatment classification assigns the new type to rows whose triggering code or resolved drug name belongs to one of the three drugs, in every source table (PROCEDURES, PRESCRIBING, MED_ADMIN, DISPENSING). Applied where treatment type is first assigned, so episodes are built on the new types.
- [ ] **LBL-04**: `IMMUNE_DRUG_DEFS` gains `Nivolumab` and `Pembrolizumab` entries; its `stopifnot` is updated. `build_immune_flags()` returns `ever_nivolumab` and `ever_pembrolizumab`.
- [ ] **LBL-05**: R/142 writes the two new columns to `gantt_episodes_180.csv` after `ever_brentuximab`. Column count and order documented in the schema file; R/206 and any reader that selects columns by position is checked.
- [ ] **LBL-06**: BV+AVD and Nivo+AVD detection, `abvd_episode`, `avd_episode`, `ever_abvd`, `ever_avd` give the same values before and after the relabel. Any difference stops the run with the patient count.

### REPORT — Before/after report and documentation (Plan 219.5-03)
- [ ] **LBL-07**: Before/after report `R/219_5_drug_label_report.R` (read-only): rows, episodes and patients by treatment type old vs new; crosswalk table old type → new type; counts for the three `ever_*` flags; death dates whose resolved value changes; episodes that split. Counts 1–10 shown as `<11`. Checks the report must pass: new-type rows + remaining Immunotherapy = prior Immunotherapy; `ever_brentuximab` unchanged; `R2195_OWN_LABELS=off` outputs equal pre-phase outputs.
- [ ] **LBL-08**: R/88 block for Phase 219.5, tests for helpers, `R/SCRIPT_INDEX.md`, ROADMAP and STATE entries, and a dated Analytic Manual insertion for the "Brentux and Nivolumab" domain (relapse bucket recorded as deferred).

### Traceability (Phase 219.5)
| Requirement | Plan |
|-------------|------|
| LBL-01, LBL-03 | 219.5-01 |
| LBL-02, LBL-04, LBL-05, LBL-06 | 219.5-02 |
| LBL-07, LBL-08 | 219.5-03 |
