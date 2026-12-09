# Phase 217 CONTEXT: TR histology classification (brief Phase B)

Brief: `.planning/prompts/MILESTONE_am_conformance_tr_dx.md` (Phase B, TR-01..TR-06).

## Current state (from code)
- HL list: `ICD_CODES$hl_histology`, `R/00_config.R` ~497-500 (13 codes; no 9656, 9657, 9658, 9660, 9666).
- NHL list: `ICD_CODES$nhl_histology`, `R/00_config.R` ~538 onward; marked UNVERIFIED (D-201-03).
- Flags: `build_tr_lymphoma_flags()` in `R/utils/utils_cancer.R` 240+ (`tr_hl_dx`, `tr_nhl_dx`; NA = not in TR). Matching uses first 4 digits of the code, so `96573` -> `9657`, not in the HL list.
- Reusable: `describe_histology()` (`R/utils/utils_cancer.R` 579), `R/215_tr_histology_descriptions.R` (writes `output/tr_histology_code_descriptions.csv`, covers all codes in TUMOR_REGISTRY_ALL).

## Blocker
- No schema probe for `tr_both` or `sitetype` in `.planning/schemas/` (only `202_schema_tr_treatment_cols_20261114.md`). Per CLAUDE.md, no column names may be guessed. Classification code is not written.

## Decisions fixed by the brief
- 96573 -> HL. Range 9650-9667 and all codes in the three TR tables checked against `sitetype`.
- Lists move to one reference CSV (proposed `reference/tr_histology_categories.csv`; columns set after the probe).
- No cohort decision for the 129 neither-HL-nor-NHL patients.

## Assumptions (headless run)
- Phase is planned and stopped at Task 0; the probe is the HiPerGator step.
- Paths of the staged `tr_both` and `sitetype` files are unknown locally; the probe call uses placeholders to fill in.
- 215's output is reused for descriptions only after its coverage is checked against the probe.
- The NHL list stays as-is until `sitetype` review; any NHL change is reported as a count, not a decision (D-201-03).
