# Milestone brief: Analytic Manual conformance + tumor registry diagnosis and age rules

**Repo:** `insurance_investigation` (Mailhot & Mobley HL project)
**Source documents:** team meeting notes received 2026-12-09; `AnalyticManual_2026.11.24.docx` (AM)
**Version / phase numbers:** use the next milestone version and the next free phase numbers in `.planning/ROADMAP.md`. Phases are labelled A–F here; map them in order.
**Suggested save path:** `.planning/prompts/MILESTONE_am_conformance_tr_dx.md`, then `/gsd:new-milestone @.planning/prompts/MILESTONE_am_conformance_tr_dx.md`

---

## Goal

1. Confirm, rule by rule, that every rule the team has established in the Analytic Manual is what the code does, and extract every open task the AM assigns to GG.
2. Correct tumor registry (TR) HL/NHL classification so that no patient with a TR HL diagnosis is excluded.
3. Fix the date-of-birth source and apply the >89 age masking rules consistently.
4. Write all of the above back into the Analytic Manual.

GG = Gerard (owner of this milestone). AC = Amy, SC = Sharon.

## Priority order

Phase A is GG's first priority per the team notes. Phases B and C do not depend on A and can run alongside it. D depends on B. E depends on B–D. F is last.

| Phase | Name | Depends on | Team item |
|---|---|---|---|
| A | AM rule audit and task extraction | none | 1 |
| B | TR histology classification (HL / NHL / other) | none | 4.1, 4.2, 4.3 |
| C | DOB source and >89 age masking | none | 4.6 |
| D | Cohort rules: confirmed HL dx date; chemo-path guard | B | 5.1, 6 |
| E | Rerun chain and hand-off files for AC | B, C, D | 3, 4.4, 4.5 (support) |
| F | Analytic Manual write-back and registration | A–E | 4.6.5, 4.7 |

---

## Phase A: AM rule audit and task extraction

**Deliverable:** `output/internal/am_conformance_<date>.xlsx` with sheets `KEY` (leftmost), `rule_matrix`, `gg_tasks`, `am_ambiguities`. UF colors (#0021A5, #FA4616) on headers. Counts of 1–10 shown as `<11`.

**Method:** read-only. For each rule below, locate the implementing script, quote the line range, and where a count is stated in the AM, reproduce it on HiPerGator. No code changes in this phase; mismatches become rows in `gg_tasks` and are fixed in later phases or a follow-up milestone.

**Status vocabulary:** `Confirmed`, `Differs` (state how), `Not implemented`, `AM ambiguous`, `Blocked` (state by what).

**`rule_matrix` columns:** rule_id, AM section/domain, AM text (verbatim), status, script, line range, evidence (count or test), AM count, code count, action, owner.

### Rule inventory (seed rows; add any rule found that is not listed)

| ID | AM location | Rule to confirm |
|---|---|---|
| AM-R01 | §2.1 Inclusion | HL diagnosis on two visits with two different dates; the 7-day gap is struck through and must not be in code |
| AM-R02 | §2.1 Inclusion | Chemo paths per `chemo_combos_6mo_amc090826-smc.xlsx` column B: (1) HL plan without MTX/rituximab; (2) HL plan with MTX/rituximab and matching autoimmune dx; (3) HL plan with MTX/rituximab, no autoimmune dx, and brentuximab |
| AM-R03 | §2.1 Exclusion | Tumor registry checked first: include TR HL, exclude TR NHL (unless TR HL also present) |
| AM-R04 | §2.1 Exclusion | MTX or rituximab without a corresponding autoimmune dx (AM: 543; of those 76 ever brentuximab, 14 ABVD, 16 AVD) |
| AM-R05 | §2.1 header | Cohort total stated as 8,420; reproduce or report the current total and the difference |
| AM-R06 | §4 Cancer Diagnosis Date | TR diagnosis date is the default and must be the HL diagnosis date; otherwise first date with an HL diagnosis code |
| AM-R07 | §4 One health care system | Binary all-care-at-one-system variable exists; Medicaid subset and single-source sensitivity analyses are listed as unresolved |
| AM-R08 | §4 Brentux and Nivolumab | Current labels for brentuximab, nivolumab, pembrolizumab; AM asks for own labels and brentuximab out of the immunotherapy bucket |
| AM-R09 | §4 Episodes | Episodes are 180 days after first treatment, by treatment type (chemo, immunotherapy, SCT, proton, radiation) |
| AM-R10 | §4 Source | Patient counts use unique ID across sources; LNK only in demographic table |
| AM-R11 | §4 Cancer Diagnosis | Non-HL/NHL cancers count only with two encounters of the same cancer type at least 7 days apart |
| AM-R12 | §4 Insurance | Same-day harmonization hierarchy: Medicaid (incl. codes 93 and 14, or FLM source) > Medicare > Private (incl. Tricare) > Other > Self-pay/Uninsured as Uninsured > missing. AM flags "Gerard to confirm code matches this" |
| AM-R13 | §4 ADI | Three ZIP rules: extrapolate ZIP9 to matching ZIP5 encounter; no ZIP takes temporally closest ZIP9 or population-weighted ZIP5 ADI; non-matching ZIP5 uses population-weighted ZIP5 ADI |
| AM-R14 | §4 Treatment Window | End of initial treatment (five cases) and end of relapse treatment (SCT and second-line cases), each + 1 year |
| AM-R15 | §4 Initial vs. relapse | Regimen change with a break of 90+ days is relapse; under 90 days is refractory |
| AM-R16 | §4 Initial vs. relapse | Any-ABVD and any-AVD flags at patient and episode level (AM sentence is incomplete; propose final wording in Phase F) |
| AM-R17 | §4 Death | Death date 14 days before last treatment encounter is ignored; cause of death not used; NHL cause of death never excludes |
| AM-R18 | §4 Survivorship | Per-modality patient-level counts; annual and biannual rates; 100-mile x modality interaction; any-anthracycline binary and time since last anthracycline |
| AM-R19 | §4 Distance | `zipcodeR` distance on ZIP5 (ZIP5 taken from ZIP9); temporally closest ZIP when missing; 100-mile binary (AM flags "Confirm with Gerard"); distance vs. CBC after first year still open |

### Known points to resolve in the audit (do not decide; record and route to the team)

- **AM-R04 conflicts with AM-R02 path 3 and with the code.** The exclusion says "Remove all of these" (543), while inclusion path 3 keeps those with brentuximab (76). The 2026-11-12 team decision in code is that `immune_flag` marks these patients and does not filter them. State which of the three the cohort code currently does and the count under each reading.
- **AM-R02 is partly blocked** by the 29 new chemo combination codes awaiting SC (AC emailed 12/1, follow-up 12/8). Audit against the current combos file and mark the 29 as `Blocked`.
- **AM-R05:** v3.15 produced a cohort of 9,179. The AM says 8,420. Show the waterfall that links them, or report that it does not reconcile.
- **AM-R17:** "14 days prior" does not say whether it means at least 14 days or any gap up to 14 days. Report what the code does.
- **AM-R03 text:** "129 F/F" and "11 T/F" appear in the AM without labelled axes. Reproduce the TR HL x TR NHL crosstab so the AM text can be made explicit.
- **Front matter:** "Date last updated" reads 9/3/2026 in a file dated 2026.11.24.

### Requirements

- AUDIT-01 `rule_matrix` has one row per rule above with script and line evidence.
- AUDIT-02 Every count stated in the AM (8,420; 543; 76; 14; 16; 710; 129; 30; 215) has a reproduced code count beside it.
- AUDIT-03 `gg_tasks` lists every AM item assigned to Gerard or highlighted as unfinished, with status and target phase.
- AUDIT-04 `am_ambiguities` lists AM wording that cannot be mapped to a single code behavior, with the options and counts under each.

---

## Phase B: Tumor registry histology classification

**Inputs:** `tr_both` and `sitetype` files from Quant Analysis > Tumor Registry (team share). These must be staged to HiPerGator first; run `probe_inputs()` on both and read the schema probe before writing any code. Do not guess column names.

### Requirements

- TR-01 Histology/behavior code `96573` is classified as HL.
- TR-02 Review every histology code present in the three TR tables against the `sitetype` file and update the HL and NHL category lists. Output a code-level table: code, sitetype description, old category, new category, n patients (`<11` suppressed).
- TR-03 Check the full Hodgkin histology range (9650–9667) for other codes currently uncategorized. `9657` is not in the current ICD-O-3 Hodgkin list, which is the likely reason `96573` was missed; older-edition codes such as 9658 and 9660–9662 may have the same problem. Confirm against `sitetype`.
- TR-04 For the 129 patients in the TR with neither HL nor NHL: map each diagnosis using `sitetype` and produce (a) a frequency table of mapped diagnosis categories and (b) a patient-level file (internal only) for group discussion. No cohort decision is made in this phase.
- TR-05 Recompute `tr_hl_dx` / `tr_nhl_dx` (TRUE / FALSE / NA when not in the TR) and report the HL x NHL crosstab before and after. Control totals before the change: 710 HL without NHL, 129 neither.
- TR-06 Category lists live in one place (config or a reference CSV), not inline in scripts. Reuse the histology-description phase output from November if it already covers all registry codes.

---

## Phase C: DOB source and >89 age masking

**Background from DatasetCoverPage:**

| Table | DOB masking | Age-at-diagnosis masking |
|---|---|---|
| TUMOR_REGISTRY1_MAILHOT_V1 | DATE_OF_BIRTH = 01JAN1900 if age >89 at report creation | AGE_AT_DIAGNOSIS = 200 if >89 |
| TUMOR_REGISTRY2_MAILHOT_V1 | DATE_OF_BIRTH = 1900 if age >89 at report creation | AGE_AT_DIAGNOSIS = 200 if >89 |
| TUMOR_REGISTRY3_MAILHOT_V1 | DATE_OF_BIRTH = 01JAN1900 if age >89 at report creation | AGE_AT_DIAGNOSIS = 200 if >89, except missing age (999) |
| DEMOGRAPHIC_MAILHOT_V1 | BIRTH_DATE = 01JAN1900 if age >89 at report creation (n=215) | n/a |

**Working hypothesis to test first:** the patients who appear to be 114 at diagnosis are an artifact of computing age from a masked 1900 birth date, not real ages.

### Requirements

- AGE-01 Identify which table and column the DOB in the TR analysis file came from; document it.
- AGE-02 Use `DEMOGRAPHIC.BIRTH_DATE` as the single DOB source for all derived ages.
- AGE-03 Add `dob_masked` (TRUE when the DOB is the 1900 mask in the table used). Handle the TR2 format ("1900", which may be a year rather than a full date) explicitly. Reproduce n=215 for DEMOGRAPHIC.
- AGE-04 Treat `AGE_AT_DIAGNOSIS` = 200 as ">89" and 999 (TR3) as missing. Neither value is ever used as a number.
- AGE-05 Create a categorical age variable with a ">89" level; no numeric age is computed from a masked DOB anywhere in the pipeline. Add an assertion that no derived age exceeds 89 as a number.
- AGE-06 Before/after table of age at diagnosis (max, n >89, n missing), `<11` suppressed.

### Decision needed from the team (record; do not decide)

- **D-AGE-1:** DOB is masked on age at *report creation*, while `AGE_AT_DIAGNOSIS` is masked on age at *diagnosis*. A patient diagnosed at 60 who is now 92 has a masked DOB but a valid TR age at diagnosis. Options: (a) use the valid TR `AGE_AT_DIAGNOSIS` when present and assign ">89" only when it is 200 or when no valid age exists; (b) assign ">89" to everyone with a masked DOB. Report the count of patients affected by the difference. Build (a) behind a config switch with (b) available, pending the decision.

---

## Phase D: Cohort rules

### Requirements

- DX-01 If a patient has both HL and NHL in the TR, the HL diagnosis date is the confirmed HL diagnosis date (rule decided by the team).
- DX-02 The TR default diagnosis date is taken from the HL-histology record, never from the earliest TR record of any cancer (AM-R06). Report how many patients' diagnosis dates change.
- DX-03 Patients with a TR HL diagnosis (using Phase B categories) are never excluded. Add a cohort assertion and an R/88 test.
- DX-04 Chemo-path guard: confirm, with an assertion and a count, that patients with neither HL nor NHL in the TR and without HL by the diagnosis rule do not enter the cohort through chemo designation (team item 6).
- DX-05 Cohort waterfall old vs. new: gained by TR reclassification, lost, diagnosis dates changed; by site; `<11` suppressed.

---

## Phase E: Rerun chain and hand-off files for AC

AC owns the master ID list (item 3) and the two counts in items 4.4 and 4.5. This phase supplies the columns AC needs.

### Requirements

- CHAIN-01 Back up delivered outputs, then rerun the cohort-to-Gantt chain on HiPerGator (interactive R, `module load R/4.5`) and R/88. Pre-existing baseline failures stay baseline; any new failure blocks.
- HAND-01 Refreshed `gantt_episodes_180` with updated `tr_hl_dx`, `tr_nhl_dx`, confirmed HL dx date, and the age category.
- HAND-02 Add a patient-level flag for whether the patient meets the diagnosis-based inclusion rule without the TR force-include, so AC can answer item 4.4 (of the 710 with TR HL and no TR NHL, how many the criteria identify).
- HAND-03 Confirm `ever_abvd`, `ever_avd`, `ever_brentuximab`, and `tr_nhl_dx` are present together so AC can answer item 4.5 (of the 30 with ABVD/AVD and brentuximab, how many have NHL).
- HAND-04 Short cover note for AC listing what changed, with counts.

---

## Phase F: Analytic Manual write-back and registration

**Rule:** never delete AM entries; append and date every change.

### Requirements

- DOC-01 Proposed AM text (docx) for: §2.1 cohort definition (TR classification, HL date when both HL and NHL, chemo-path confirmation); §2.2 historical definition row; §3 decision log rows for every decision in this milestone; §4 new domains "Tumor registry diagnosis classification" and "Age and date of birth masking"; §4 corrections found in Phase A.
- DOC-02 Record the >89 rule and the DOB source in the AM (team item 4.6.5).
- DOC-03 Phase A outcomes for the three AM flags addressed to Gerard: insurance hierarchy (AM-R12), 100-mile cutoff (AM-R19), HL diagnosis date (AM-R06).
- DOC-04 Regenerate `docs/REFERENCE_MANUAL.md` (R/89); register new scripts in R/39, R/88, and `R/SCRIPT_INDEX.md`.

---

## Out of scope

- AC's items: master ID list, counts for 4.4 and 4.5.
- Filling in treatments for the 29 new chemo combination codes (SC). When they arrive, AM-R02 is re-audited in a follow-up phase.
- Deciding the cohort fate of the 129 patients, the AM-R04 conflict, or D-AGE-1. This milestone produces the counts; the team decides.
- Implementing AM "Unresolved" items that Phase A surfaces (for example the brentuximab/nivolumab relabel). They are logged in `gg_tasks` for the next milestone unless the team asks for them sooner.

## Standing project conventions

- Patient key is `ID`, not `PATID`.
- Counts of 1–10 are shown as `<11`; no patient-level values in anything committed or in `.planning/`.
- Workbooks: `KEY` sheet leftmost, UF colors.
- Read the schema probe before touching an input; stop and ask for a probe run instead of guessing names.
- Edit locally, sync to HiPerGator, run in interactive R (no sbatch).
- Commit planning files by explicit path; do not push.
