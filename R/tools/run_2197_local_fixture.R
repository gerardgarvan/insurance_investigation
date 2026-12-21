# ==============================================================================
# run_2197_local_fixture.R -- Phase 219.7: run the two read-only scripts on SYNTHETIC data (local machine only)
# ==============================================================================
# Builds a temporary DuckDB and a temporary cohort file from synthetic rows (no study data), points the scripts at them
# through their pins (R2197_DUCKDB, R2197_GANTT_CSV) and sources them. Local numbers mean nothing; this only exercises the
# code path. Reports and internal files go to output/ and output/internal/ (git-ignored).
#   Rscript R/tools/run_2197_local_fixture.R            (from the repo root, R 4.5)
# ==============================================================================
Sys.setenv(R_TESTING_ENV = "local")
suppressPackageStartupMessages({ library(DBI); library(dplyr) })
tmp <- file.path(tempdir(), "r2197_fixture"); dir.create(tmp, recursive = TRUE, showWarnings = FALSE)
n <- 30L; ids <- sprintf("P%03d", seq_len(n)); other <- sprintf("X%03d", seq_len(5))
partner <- rep(c("AAA", "BBB", "CCC"), length.out = n)
d0 <- as.Date("2021-03-01")

ma <- bind_rows(
  tibble(ID = ids, name = "Doxorubicin 50 mg IVPB", type = "UN", code = NA, grp = "g1"),
  tibble(ID = ids, name = "Bleomycin 15 units in sodium chloride 0.9% 100 mL", type = "RX", code = "313002", grp = "g2"),
  tibble(ID = ids, name = "Doxorubicin", type = "RX", code = "3639", grp = "g3"),
  tibble(ID = ids[1:15], name = "Zorbotinib 100 mg tablet", type = "UN", code = NA, grp = "u"),
  tibble(ID = ids[1:15], name = "Cyclo-phosphamide 500 mg", type = "UN", code = NA, grp = "u"),
  tibble(ID = ids[1:15], name = "Vinblastin 10 mg", type = "UN", code = "", grp = "u"),
  tibble(ID = ids, name = "Sodium chloride 0.9% bag", type = "RX", code = "313002", grp = "n")) |>
  mutate(MEDADMINID = sprintf("MA%05d", row_number()), ENCOUNTERID = ifelse(grp %in% c("g1", "g2"), paste0("E", ID), NA),
         PRESCRIBINGID = ifelse(grp == "g2", paste0("R", ID), NA),
         MEDADMIN_PROVIDERID = ifelse(row_number() %% 2 == 0, "PRV1", NA),
         MEDADMIN_START_DATE = as.character(d0 + (match(ID, ids) %% 20) + ifelse(grp == "g3", 400, 0)),
         MEDADMIN_START_TIME = ifelse(grp == "g3", "09:00:00", NA), MEDADMIN_STOP_DATE = ifelse(grp == "g3", MEDADMIN_START_DATE, NA),
         MEDADMIN_STOP_TIME = NA_character_,
         MEDADMIN_DOSE_ADMIN = ifelse(grp == "g3", 50, ifelse(grp == "g1", 0, NA)), MEDADMIN_DOSE_ADMIN_UNIT = ifelse(grp == "g3", "mg", NA),
         MEDADMIN_ROUTE = "IV", MEDADMIN_TYPE = type, MEDADMIN_CODE = code, RAW_MEDADMIN_MED_NAME = name,
         SOURCE = partner[match(ID, ids)]) |>
  select(MEDADMINID, ID, ENCOUNTERID, PRESCRIBINGID, MEDADMIN_PROVIDERID, MEDADMIN_START_DATE, MEDADMIN_START_TIME,
         MEDADMIN_STOP_DATE, MEDADMIN_STOP_TIME, MEDADMIN_TYPE, MEDADMIN_CODE, MEDADMIN_DOSE_ADMIN, MEDADMIN_DOSE_ADMIN_UNIT,
         MEDADMIN_ROUTE, RAW_MEDADMIN_MED_NAME, SOURCE)
ma <- bind_rows(ma, tibble(MEDADMINID = "MAX1", ID = other[1], MEDADMIN_TYPE = "RX", MEDADMIN_CODE = "3639",
                           RAW_MEDADMIN_MED_NAME = "Doxorubicin", SOURCE = "AAA", MEDADMIN_START_DATE = "2021-01-01"))   # not in the cohort

enc <- tibble(ENCOUNTERID = paste0("E", ids[1:20]), ID = ids[1:20], ADMIT_DATE = as.character(d0), ENC_TYPE = rep(c("AV", "IP"), 10),
              PAYER_TYPE_PRIMARY = rep(c("5", "NI", "1", "UN"), 5), RAW_PAYER_NAME_PRIMARY = rep(c("MEDICAID FL", "SELF PAY", "AETNA", "AETNA"), 5),
              RAW_PAYER_ID_PRIMARY = "123", RAW_ENC_TYPE = rep(c("Office", "Inpatient"), 10), SOURCE = partner[1:20])
rx <- tibble(PRESCRIBINGID = paste0("R", ids), ID = ids, RX_ORDER_DATE = as.character(d0), RXNORM_CUI = rep(c("3639", NA), length.out = n),
             RAW_RX_MED_NAME = rep(c("Bleomycin 15 unit vial", "Doxorubicin"), length.out = n), SOURCE = partner)
dis <- tibble(ID = ids, DISPENSE_DATE = as.character(d0), NDC = "00069306030", RAW_NDC = "69306-0301-1", RAW_DISPENSE_MED_NAME = "Doxorubicin 10mg", SOURCE = partner)
px <- tibble(ID = ids, ADMIT_DATE = as.character(d0), PX_DATE = as.character(d0 + (seq_len(n) %% 20)), PX = rep(c("J9000", "96413", "99.25"), length.out = n),
             PX_TYPE = rep(c("CH", "OT", "09"), length.out = n), RAW_PX = rep(c("DOXORUBICIN INJ", "CHEMO IV INFUSION", "INJECTION OF CHEMOTHERAPEUTIC"), length.out = n),
             RAW_PX_TYPE = "CPT", SOURCE = partner)
dx <- tibble(ID = ids, ADMIT_DATE = as.character(d0), DX = rep(c("Z51.11", "C81.90"), length.out = n), DX_TYPE = rep(c("10", "OT"), length.out = n),
             RAW_DX = rep(c("Chemo encounter", "Hodgkin"), length.out = n), RAW_DX_TYPE = "ICD10", SOURCE = partner)
lab <- tibble(ID = ids, LAB_LOINC = rep(c("718-7", NA), length.out = n), RAW_LAB_NAME = rep(c("HGB", "HEMOGLOBIN"), length.out = n),
              RESULT_NUM = 1, RAW_RESULT = "1.0", SOURCE = partner)
dem <- tibble(ID = ids, SEX = rep(c("F", "NI"), length.out = n), RAW_SEX = rep(c("Female", "Female"), length.out = n), SOURCE = partner)
tr <- tibble(ID = ids, HISTOLOGICAL_TYPE = rep(c("96503", NA), length.out = n), HISTOLOGICAL_TYPE_DESCRIPTION = rep(c("HL NOS", "HL NOS"), length.out = n), SOURCE = partner)
db <- file.path(tmp, "fx.duckdb")
con <- dbConnect(duckdb::duckdb(), dbdir = db)
for (nm in c("ma", "enc", "rx", "dis", "px", "dx", "lab", "dem", "tr")) {
  tb <- c(ma = "MED_ADMIN", enc = "ENCOUNTER", rx = "PRESCRIBING", dis = "DISPENSING", px = "PROCEDURES", dx = "DIAGNOSIS",
          lab = "LAB_RESULT_CM", dem = "DEMOGRAPHIC", tr = "TUMOR_REGISTRY1")[[nm]]
  dbWriteTable(con, tb, get(nm))
}
dbExecute(con, "CREATE TABLE TUMOR_REGISTRY2 AS SELECT * FROM TUMOR_REGISTRY1 WHERE 1 = 0")
dbExecute(con, "CREATE TABLE TUMOR_REGISTRY3 AS SELECT * FROM TUMOR_REGISTRY1 WHERE 1 = 0")
dbDisconnect(con, shutdown = TRUE)
gantt <- file.path(tmp, "gantt_fixture.csv"); utils::write.csv(data.frame(patient_id = ids), gantt, row.names = FALSE)
Sys.setenv(R2197_DUCKDB = db, R2197_GANTT_CSV = gantt, R2197_UNCODED_XLSX = "none", RUN_DATE = "FIXTURE")
which <- commandArgs(trailingOnly = TRUE)
if (!length(which)) which <- c("chemo", "scan")
if ("chemo" %in% which) source("R/219_7_chemo_gap_profile.R", local = new.env(parent = globalenv()))
if ("scan"  %in% which) source("R/219_7_raw_text_gap_scan.R", local = new.env(parent = globalenv()))
