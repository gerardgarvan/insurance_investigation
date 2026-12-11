# Phase 224: Decision summary and checks - Context

**Milestone:** v3.17. **Brief:** `.planning/prompts/MILESTONE_decision_support_d07_d10.md` (brief phase C).
**Goal:** Two-page summary with count placeholders and R/88 checks for both scripts. May be folded into 222/223 if small.
**Requirements:** DOC-01, DOC-02
**Depends on:** Phases 222 and 223

## Assumptions (headless run)
- Created with the milestone; not yet planned. Planning must read the relevant schema probes in `.planning/schemas/` first and stop with the exact `probe_inputs()` call if one is missing.
- Read-only decision support: no change to PAYER_MAPPING, TIER_MAPPING, AMC_PAYER_LOOKUP, ADI lookups or delivered outputs.
- Real runs happen on HiPerGator (interactive R, `module load R/4.5`); local work is parse checks and unit tests on fixtures.
