# Schema probe: 216_am_audit (2026-12-09 13:20)
Names, types and counts only. Counts 1-10 shown as <11. No patient-level values.

## output/gantt_episodes_180.csv
rows: 23,563 | columns: 34
- `patient_id` <character> NA=0 (identifier/sensitive: values not shown)
- `treatment_type` <character> NA=0 levels(7): HL Diagnosis=9,179; Chemotherapy=7,970; Immunotherapy=3,120; Radiation=1,421; Death=1,030; SCT=751; Proton Therapy=92
- `episode_number` <character> NA=0 levels(22): 1=18,496; 2=2,399; 3=1,064; 4=584; 5=338; 6=205; 7=128; 8=95; 9=66; 10=45; 11=31; 12=27; 13=21; 14=18; 15=13; 16=<11; 17=<11; 18=<11; 19=<11; 20=<11; 21=<11; 22=<11
- `episode_start` <character> NA=0 distinct=4,406 (not listed)
- `episode_stop` <character> NA=0 distinct=4,447 (not listed)
- `episode_length_days` <character> NA=0 distinct=180 (not listed)
- `distinct_dates_in_episode` <character> NA=0 distinct=64 (not listed)
- `triggering_codes` <character> NA=0 distinct=3,809 (not listed)
- `drug_names` <character> NA=0 (identifier/sensitive: values not shown)
- `triggering_code_descriptions` <character> NA=0 distinct=2,061 (not listed)
- `cancer_category` <character> NA=0 distinct=50 (not listed)
- `is_hodgkin` <character> NA=0 levels(2): TRUE=15,904; FALSE=7,659
- `drug_group` <character> NA=0 levels(6): =15,035; Chemotherapy=4,192; Immunotherapy=2,618; Radiation=875; SCT=751; Proton Therapy=92
- `code_type` <character> NA=0 distinct=100 (not listed)
- `source_table` <character> NA=0 levels(16): =10,235; DIAGNOSIS;PROCEDURES=3,274; PROCEDURES=2,756; DIAGNOSIS=2,748; PRESCRIBING=1,618; DIAGNOSIS;PRESCRIBING=855; DIAGNOSIS;PRESCRIBING;PROCEDURES=782; ENCOUNTER;PROCEDURES=394; PRESCRIBING;PROCEDURES=321; DIAGNOSIS;ENCOUNTER;PRESCRIBING;PROCEDURES=239; DIAGNOSIS;ENCOUNTER;PROCEDURES=151; ENCOUNTER;PRESCRIBING;PROCEDURES=65; ENCOUNTER=48; DIAGNOSIS;ENCOUNTER=46; ENCOUNTER;PRESCRIBING=19; DIAGNOSIS;ENCOUNTER;PRESCRIBING=12
- `sct_cross_use_flag` <character> NA=0 levels(3): =23,318; questionable-vitamin=233; questionable-CAR-T vs immunotherapy=12
- `episode_dx_codes` <character> NA=0 distinct=7,496 (not listed)
- `episode_dx_categories` <character> NA=0 distinct=1,399 (not listed)
- `episode_dx_7day_confirmed` <character> NA=0 distinct=893 (not listed)
- `age_at_episode` <character> NA=0 distinct=90 (not listed)
- `has_autoimmune_dx` <character> NA=0 levels(2): FALSE=22,044; TRUE=1,519
- `first_autoimmune_dx_date` <character> NA=0 distinct=434 (not listed)
- `autoimmune_dx_code_system` <character> NA=0 levels(4): =22,044; ICD-10=973; Both=342; ICD-9=204
- `immune_flag` <character> NA=0 levels(2): FALSE=23,005; TRUE=558
- `ever_brentuximab` <character> NA=0 levels(2): FALSE=18,054; TRUE=5,509
- `immune_flag_dx` <character> NA=0 levels(4): =23,005; Rheumatoid Arthritis=548; GPA=<11; Pemphigus Vulgaris=<11
- `ever_abvd` <character> NA=0 levels(2): FALSE=19,426; TRUE=4,137
- `abvd_episode` <character> NA=0 levels(2): FALSE=22,315; TRUE=1,248
- `tr_hl_dx` <character> NA=0 levels(3): =20,863; TRUE=2,218; FALSE=482
- `tr_nhl_dx` <character> NA=0 levels(3): =20,863; FALSE=2,640; TRUE=60
- `abvd_class` <character> NA=0 levels(21): =18,423; Unrecognized systemic=1,163; ABVD=1,120; Salvage=627; Rituximab_mono=441; BV+AVD=246; AVD=244; Non-lymphoma / supportive=208; ABVD_PLUS=166; Bendamustine mono=165; ABVD/AVD partial=145; R-CHOP=130; CHOP=129; BEACOPP=104; Conditioning (BEAM)=89; BR=55; CHOEP=52; Nivo+AVD=42; BV mono=<11; PD-1 mono=<11; BV_consolidation=<11
- `ever_abvd_plus` <character> NA=0 levels(2): FALSE=22,734; TRUE=829
- `avd_episode` <character> NA=0 levels(2): FALSE=22,993; TRUE=570
- `ever_avd` <character> NA=0 levels(2): FALSE=21,482; TRUE=2,081

## /blue/erin.mobley-hl.bcu/clean/rds/outputs/validated_death_dates.rds
rows: 1,344 | columns: 5
distinct ID: 1,344
- `ID` <character> NA=0 (identifier/sensitive: values not shown)
- `DEATH_DATE` <Date> NA=47 range=[2012-02-01, 2025-03-29]
- `DEATH_SOURCE` <character> NA=0 levels(4): DR=568; L=539; D=214; NI=23
- `death_valid` <logical> NA=0 levels(2): TRUE=1,297; FALSE=47
- `post_death_activity` <logical> NA=47 levels(2): FALSE=1,042; TRUE=255

## /blue/erin.mobley-hl.bcu/chemo_combos_6mo_amc090826-smc.xlsx
sheets (in order): Just Chemo | Chemo and Cancer Dx
### sheet `Just Chemo`: 498 rows; columns: `Drug.Names` | `Definitely.HL` | `Initial` | `Relapse` | `Definitely.NHL` | `Look.for.additional.Diagnoses` | `Notes`
### sheet `Chemo and Cancer Dx`: 5143 rows; columns: `patient_id` | `episode_number` | `drug_names` | `episode_dx_categories` | `Definitely.HL` | `Definitely.NHL` | `Initial` | `Relapse` | `Notes` | `HL.and.NHL`

