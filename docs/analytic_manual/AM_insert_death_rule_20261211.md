# Proposed Analytic Manual insertion: Domain: Death, death-date rule (dated 2026-12-11)

Insertion only. No existing Analytic Manual text is deleted or replaced. Counts are placeholders for GG to fill from `R/219_3_death_rule_report.R`.

## Rule as implemented (Phase 219.3; decision D05)
- The manual rule is used: "If death date is 14 days prior to last treatment encounter, ignore death." The earlier code rule (death not plausible when any recorded activity is more than 30 days after it) is no longer the default.
- **Treatment encounter:** any treatment date in the treatment episode detail (chemotherapy, immunotherapy, radiation, proton therapy, stem cell transplant), the same dates the Gantt is built from. Death and HL-diagnosis rows are not treatment. (Working assumption, GG to confirm.)
- **14 days, inclusive:** the death is ignored when the last treatment encounter is 14 or more days after the death date; exactly 14 days counts.
- **Ignore death:** the patient is treated as not known dead for follow-up and censoring (resolved death date empty), as under the earlier rule.
- A patient with a death record and no treatment date keeps the death. With several death records, the death is ignored only if each record meets the rule.
- Cause of death is not used. Any activity after death (visits, labs) remains reported as descriptive information and no longer decides validity.
- Switches: `R2193_DEATH_BASIS` (`last_treatment` | `any_activity`), `R2193_DEATH_GRACE` (14), `R2193_DEATH_INCLUSIVE` (TRUE). The earlier rule is `any_activity`, 30, FALSE.

## Counts (from the HiPerGator run)
- Cohort patients with a death record: [N].
- Death ignored: last treatment encounter, 14 or more days [N]; any recorded activity, 14 or more days [N]; last treatment encounter, more than 30 days [N]; any recorded activity, more than 30 days [N].
- Status change from the earlier rule to this rule: ignored then, kept now [N]; kept then, ignored now [N].
- Deaths kept under this rule with non-treatment activity more than 30 days after death: [N].

Script: `R/219_3_death_rule_report.R` (GSD Phase 219.3).
