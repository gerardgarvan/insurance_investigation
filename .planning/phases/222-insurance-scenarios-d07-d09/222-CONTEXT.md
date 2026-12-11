# Phase 222: Insurance scenarios (D07, D08, D09) - Context

**Milestone:** v3.17. **Brief:** `.planning/prompts/MILESTONE_decision_support_d07_d10.md` (brief phase A).
**Goal:** Inventory, hierarchy position, scenarios S0-S4, effect on analysed anchors, and decision sheets for self-pay, Other government and Tricare.
**Requirements:** INS-01..INS-05
**Depends on:** Nothing

## Assumptions (headless run)
- Created with the milestone; not yet planned. Planning must read the relevant schema probes in `.planning/schemas/` first and stop with the exact `probe_inputs()` call if one is missing.
- Read-only decision support: no change to PAYER_MAPPING, TIER_MAPPING, AMC_PAYER_LOOKUP, ADI lookups or delivered outputs.
- Real runs happen on HiPerGator (interactive R, `module load R/4.5`); local work is parse checks and unit tests on fixtures.
