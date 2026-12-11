# ds_B: ADI 5-digit fallback comparison for D10 (decision support, read-only)

You are working headless in the insurance_investigation repo on branch `am-conformance`. Read `am_D_cohort_rules.md` in the repo root and apply its headless rules section unchanged: stay on the branch; commit by explicit path only; do not push; do not merge; do not run the pipeline chain; no patient-level data, IDs or dates in git, logs, schema files or your summary; 1 to 10 prints as `<11` with complementary suppression and totals of 11 or more always print; you have no access to real data, so GG runs the script on HiPerGator.

Implement Phase B of the decision-support milestone: requirements ADI-01 to ADI-05 in `.planning/prompts/MILESTONE_decision_support_d07_d10.md`. Read that brief in full first.

## How

1. Discovery, written into the phase PLAN before any code: the ADI assignment tiers and their order (`R/utils/utils_address.R`, R/116 and the SES index scripts around R/118); where the 5-digit fallback takes the unweighted median and from which reference file; where the population-weighted ZIP5 ADI file is (config entries and earlier phase SUMMARY files from the August work); which ADI categories or cut-points the analyses actually use, and in which scripts. If the weighted file or its method cannot be established from the repo, stop after the PLAN and report exactly what is missing (ADI-02).
2. Script `R/<phase>_adi_zip5_fallback_comparison.R`, interactive, read-only. It reuses the pipeline's own assignment so the current method reproduces the delivered encounter ADI values; it checks that and stops if not. The alternative is computed by swapping only the 5-digit fallback lookup. No default changes.
3. Output `output/<phase>_adi_zip5_fallback_comparison_<date>.xlsx`: KEY first (including the weighted file's path, vintage, weight definition and missing-value handling); sheets for reach by assignment tier (ADI-01), ZIP-level comparison (ADI-03), encounter and patient effect with from-to category tables (ADI-04), and a decision sheet named `D10` (ADI-05). UF colours #0021A5 and #FA4616, Arial, suppression applied. Print the D10 decision sheet and the reach table to the console.
4. Unit tests with synthetic ZIPs: a ZIP5 where median and weighted average agree; one where they differ across a category boundary; one present in only one of the two lookups; an encounter with a 9-digit ZIP (must be unaffected). R/88 section per DOC-02.
5. Phase SUMMARY, SCRIPT_INDEX entry. Do not register the script in R/39.

Commit by explicit path (do not push). Final summary: files changed; the assignment-tier order as you found it; what you established about the weighted file; the ADI categories the analyses use; exact HiPerGator steps for GG and the console blocks to paste back; assumptions GG should confirm.
