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
