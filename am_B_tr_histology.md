# Task: plan and execute brief Phase B (tumor registry histology classification)

Requirements TR-01..TR-06. Inputs are the `tr_both` and `sitetype` files. If their schema probes are not in `.planning/schemas/`, write CONTEXT and PLAN, write the probe calls into the SUMMARY, and stop without writing classification code.

If the probes are present: move the HL and NHL histology lists to a single reference file, classify `96573` as HL, check the whole 9650-9667 range and every code present in the three TR tables against `sitetype`, and write the script that outputs the code-level table, the mapped-diagnosis frequency table for the neither-HL-nor-NHL patients, and the before/after `tr_hl_dx` x `tr_nhl_dx` crosstab. Reuse `describe_histology()` and the November histology-description outputs where they apply. Add unit tests with in-test vectors.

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
