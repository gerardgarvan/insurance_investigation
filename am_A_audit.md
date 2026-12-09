# Task: plan and execute brief Phase A (AM rule audit and task extraction)

1. Write CONTEXT and PLAN for the phase.
2. Build the static part of the audit now, from the code: for every rule AM-R01..AM-R19, find the implementing script and line range and assign a provisional status. Add any AM rule not in the inventory.
3. Write one read-only R script that reproduces every AM count (8,420; 543; 76; 14; 16; 710; 129; 30; 215) and the TR HL x TR NHL crosstab, then writes `am_conformance_<date>.xlsx` with sheets KEY, rule_matrix, gg_tasks, am_ambiguities. Statuses that depend on a count stay "Pending HiPerGator" until the script runs there.
4. For AM-R04, AM-R05 and AM-R17, the script reports the count under each reading described in the brief.
5. Make no changes to pipeline behavior in this phase.

## Headless run rules (insurance_investigation)

- You are running non-interactively. Never ask questions or wait for answers. Take documented defaults and record every assumption in the phase SUMMARY under "Assumptions (headless run)".
- This is a Windows machine. Real data lives on HiPerGator. Never try to reach HiPerGator, /blue, or real data. Local work uses tests/fixtures only.
- The milestone brief is `.planning/prompts/MILESTONE_am_conformance_tr_dx.md`. Read it first. It is the source of requirements, IDs, and open decisions.
- Read `CLAUDE.md` and follow it. Patient key is `ID`, not `PATID`. Counts of 1-10 are written as `<11`. No patient-level values in anything committed or under `.planning/`.
- Before writing code that touches an input, read its schema probe in `.planning/schemas/`. If the probe is missing, do not guess column names: stop that task, and write the exact `probe_inputs()` call needed into the SUMMARY.
- Workbooks: `KEY` sheet leftmost, UF colors (#0021A5, #FA4616).
- Do not decide anything the brief lists as a team decision. Build what the brief says to build and report counts for each option.
- If the ROADMAP cannot be parsed by gsd-tools, hand-add the phase files using the next free phase number, as was done for Phases 194 and 214.
- Parse-check every R file you touch and run the unit tests you add. Stop after three failed fix attempts.
- Commit by explicit path on the current branch. Do not push. Do not start work outside the phase named below.
- End every phase SUMMARY with a "HiPerGator steps" section: exact R console commands (interactive R, `module load R/4.5`, `source(f, local = new.env(parent = globalenv()))`, never sbatch) and what to check in the output.
