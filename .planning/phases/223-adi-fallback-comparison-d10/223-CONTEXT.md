# Phase 223: ADI fallback comparison (D10) - Context

**Milestone:** v3.17. **Brief:** `.planning/prompts/MILESTONE_decision_support_d07_d10.md` (brief phase B).
**Goal:** Quantify reach and effect of replacing the unweighted-median 5-digit ADI fallback with the population-weighted average; decision sheet D10.
**Requirements:** ADI-01..ADI-05
**Depends on:** Nothing (ADI-02 may stop the phase if the weighted ZIP5 file or its method is undocumented)

## Assumptions (headless run)
- Created with the milestone; not yet planned. Planning must read the relevant schema probes in `.planning/schemas/` first and stop with the exact `probe_inputs()` call if one is missing.
- Read-only decision support: no change to PAYER_MAPPING, TIER_MAPPING, AMC_PAYER_LOOKUP, ADI lookups or delivered outputs.
- Real runs happen on HiPerGator (interactive R, `module load R/4.5`); local work is parse checks and unit tests on fixtures.
