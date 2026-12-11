# Proposed Analytic Manual insertion: Domain: ADI, 5-digit fallback (dated 2026-12-11)

Insertion only. No existing Analytic Manual text is deleted or replaced. Counts are placeholders for GG to fill from `R/219_4_adi_fallback_report.R`.

## Three imputation tiers (kept; decision D11 unchanged)
- Tier 1: the encounter has a 9-digit ZIP; its ADI is used.
- Tier 2: a 5-digit ZIP that matches a 9-digit ZIP in another encounter takes that 9-digit ZIP (modal ZIP+4 of the 5-digit ZIP among the patient's data), then its ADI.
- Tier 3 (centroid): the centroid step exists in code but is not active in current outputs; no encounter uses it (its crosswalk file is not staged).
- Tier 4: only a 5-digit ZIP is available and no 9-digit ZIP can be assigned: ADI is taken at the 5-digit ZIP level (this insertion).

## 5-digit fallback: population-weighted average (decision D10 = A, GG 2026-12-11)
- When only a 5-digit ZIP is available, the ADI is the population-weighted average of the national ADI rank over the block groups that the 5-digit ZIP touches. This replaces the earlier unweighted median over ZIP+4 records.
- **Method:** each ZIP+4 record in the Neighborhood Atlas file links to a 2020 block group. For each 5-digit ZIP and block group, the block group's national rank is multiplied by the block group's total population (NHGIS 2020), summed, and divided by the total population of the block groups with a usable rank. Block groups with a suppression code (GQ, PH, GQ-PH, QDI), PO-box records (P), unique-entity ZIPs (U) or no rank are left out of numerator and denominator.
- **Coverage rule:** coverage = population of block groups with a usable rank divided by population of all linked block groups. Below 0.80 the weighted value is marked low coverage and the earlier unweighted ZIP5 median is kept for that ZIP (`ADI_ZIP5_LOW_COVERAGE_RULE = median`; the alternative sets the value to missing). The same applies where no weighted value exists. Each tier-4 encounter records which value it received (`adi_zip5_source`: weighted, median because of low coverage, median because no weighted value).
- **Vintage:** Neighborhood Atlas 2024 (v4.0.1) ZIP+4 linkage; NHGIS 2020 block-group population.
- **Summary value, not a percentile:** a weighted mean of percentile ranks is a summary value; it is not itself a percentile rank of any population.
- **Switches:** `R2194_ADI_METHOD` (`pop_whole_wmean` default, `pop_apport_wmean`, `addresses_wmean`, `median` = earlier behaviour), `R2194_ADI_LOWCOV` (`median` default, `na`). The 80% floor is `ADI_ZIP5_LOW_COVERAGE_FLOOR`.
- Working assumption (GG to confirm): population-weighted mean with each block group's whole population (`pop_whole`), as the manual wording reads; apportioned weights and address weights are built alongside and available by switch.

## Counts (GG to fill)
- Tier-4 encounters: [n] of [N] cohort encounters ([x]%); patients: [n]; distinct 5-digit ZIPs: [n].
- Tier-4 encounters receiving a weighted value: [n]; median kept for low coverage: [n]; median kept, no weighted value: [n].
- Change in ADI for tier-4 encounters (new minus old): mean [x], 5th to 95th percentile [x] to [x]; patients moving 5 or more points: [n].
- Cohort ADI before and after (mean, SD, quartiles): [x] / [x].
