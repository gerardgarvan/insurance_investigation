# Task: plan and execute brief Phase F (Analytic Manual write-back and registration)

Requirements DOC-01..DOC-04. Draft the proposed AM insertions as a docx in `docs/`, organized by AM section, appending and dating entries and deleting nothing. Use counts only from committed, suppressed run outputs; where a HiPerGator result is not yet in the repo, leave a clearly marked placeholder and list it in the SUMMARY. Regenerate `docs/REFERENCE_MANUAL.md` via R/89 if it runs locally; register new scripts in R/39, R/88 and `R/SCRIPT_INDEX.md`.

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
