# ds_A: insurance tier scenarios for D07, D08, D09 (decision support, read-only)

You are working headless in the insurance_investigation repo on branch `am-conformance`. Read `am_D_cohort_rules.md` in the repo root and apply its headless rules section unchanged: stay on the branch; commit by explicit path only; do not push; do not merge; do not run the pipeline chain; no patient-level data, IDs or dates in git, logs, schema files or your summary; 1 to 10 prints as `<11` with complementary suppression and totals of 11 or more always print; you have no access to real data, so GG runs the script on HiPerGator.

Implement Phase A of the decision-support milestone: requirements INS-01 to INS-05 in `.planning/prompts/MILESTONE_decision_support_d07_d10.md`. Read that brief in full first; it defines the scenarios and outputs.

## How

1. Discovery, written into the phase PLAN before any code: how payer codes become tiers (R/02_harmonize_payer.R, `R/utils/utils_payer.R`, `classify_payer_tier()`, `AMC_PAYER_LOOKUP`, `PAYER_MAPPING`, `TIER_MAPPING`); where the same-day hierarchy is applied and in what order; which patient-level payer anchors and which insurance-change definition the project already produces (name the scripts and output columns); the schema files that show the payer columns and SOURCE. Answer INS-02 from the code in plain words.
2. The scenario mechanism: the tier assignment must accept an alternative mapping as an argument. If the existing functions read the mapping from globals, add an optional argument that defaults to the current global, so behaviour is unchanged for every existing caller, and cover that with a unit test. Do not edit the mapping constants.
3. Script `R/<phase>_insurance_decision_scenarios.R`, interactive, read-only. It must first reproduce the current delivered tier counts (S0) from the existing output it corresponds to and stop with a clear message if they differ. Military codes for S3 are taken from what INS-01 finds in the data and the lookup, not from a hard-coded list; print the list used.
4. Output `output/<phase>_insurance_decision_scenarios_<date>.xlsx`: KEY first; sheets for the inventory (INS-01), hierarchy note (INS-02), scenario from-to tables (INS-03), analysed-quantity comparison (INS-04), and one decision sheet each named `D07`, `D08`, `D09` (INS-05). UF colours #0021A5 and #FA4616, Arial, suppression applied. Print the three decision sheets to the console as well so GG can paste them back.
5. Unit tests with synthetic payer records: code 81 alone; code 81 and a private code on the same day; an Other-government code alone and with Medicaid on the same day; 311 and a non-311 military code; a patient whose only change over time is self-pay to uninsured (an insurance change under S0 that disappears under S1). R/88 section per DOC-02.
6. Phase SUMMARY, SCRIPT_INDEX entry. Do not register the script in R/39.

Commit by explicit path (do not push). Final summary: files changed; your INS-02 answer; the anchors and change definition you found; exact HiPerGator steps for GG and the console blocks to paste back; every assumption GG should confirm on the first run.
