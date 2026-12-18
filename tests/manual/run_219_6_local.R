# Local code-path run of R/219_6_uncoded_admin_sizing.R against SYNTHETIC tables (numbers mean nothing).
# Run from the repo root:  Rscript tests/manual/run_219_6_local.R
Sys.setenv(R_TESTING_ENV = "local", RUN_DATE = "19990101")
suppressMessages(source("R/00_config.R"))
dbp <- CONFIG$cache$duckdb_path
dir.create(dirname(dbp), recursive = TRUE, showWarnings = FALSE)
con <- DBI::dbConnect(duckdb::duckdb(), dbdir = dbp)
ids <- sprintf("P%03d", 1:30)
ma <- data.frame(
  MEDADMINID = 1:60, ID = rep(ids, 2),
  MEDADMIN_CODE = c(rep(NA, 30), rep("1147327", 30)),
  MEDADMIN_TYPE = c(rep("UN", 30), rep("RX", 30)),
  MEDADMIN_START_DATE = as.character(as.Date("2020-01-01") + (1:60) * 3),
  MEDADMIN_DOSE_ADMIN = c(rep(50, 20), rep(0, 5), rep(NA, 35)),
  MEDADMIN_ADMIN_STATUS = rep(c("COMPLETED", "NOT GIVEN"), 30),
  RAW_MEDADMIN_MED_NAME = c(rep("BRENTUXIMAB VEDOTIN 50 MG INJ", 12), rep("OPDIVO 100 MG", 10), rep("ondansetron 4 mg", 8),
                            rep("Doxorubicin HCl", 30)),
  SOURCE = rep(c("UMI", "TMC", "AMS"), 20), stringsAsFactors = FALSE)
DBI::dbWriteTable(con, "MED_ADMIN", ma)
DBI::dbWriteTable(con, "PRESCRIBING", data.frame(ID = ids[1:5], RXNORM_CUI = c(NA, "1", "2", "3", "4"),
                  RAW_RX_MED_NAME = "Keytruda 100 mg", SOURCE = "AMS"))
DBI::dbWriteTable(con, "DISPENSING", data.frame(ID = ids[1:3], NDC = c("11111111111", NA, "22222222222"),
                  RAW_DISPENSE_MED_NAME = "Adcetris", SOURCE = "UMI"))
DBI::dbWriteTable(con, "PROCEDURES", data.frame(ID = "P001", PX = "J9042"))
for (t in paste0("TUMOR_REGISTRY", 1:3)) DBI::dbWriteTable(con, t, data.frame(ID = "P001"))
DBI::dbDisconnect(con, shutdown = TRUE)

td <- tempfile("r2196_"); dir.create(td)
g <- data.frame(patient_id = c(ids, "P999"), treatment_type = "Chemotherapy",
                drug_names = c(rep("Doxorubicin", 5), rep("Brentuximab Vedotin", 3), rep("", 22), ""),
                ever_brentuximab = c(rep("TRUE", 20), rep("FALSE", 11)),
                ever_nivolumab = c(rep("TRUE", 12), rep("FALSE", 19)),
                ever_pembrolizumab = "FALSE")
d <- data.frame(patient_id = c("P001", "P002", "P004"), treatment_type = c("Chemotherapy", "Chemotherapy", "Brentuximab Vedotin"),
                treatment_date = c("2020-01-04", "2020-01-07", "2020-01-13"),
                drug_name = c("Doxorubicin", "Doxorubicin", "Brentuximab Vedotin"))
write.csv(g, file.path(td, "g.csv"), row.names = FALSE); write.csv(d, file.path(td, "d.csv"), row.names = FALSE)
Sys.setenv(R2196_GANTT_CSV = file.path(td, "g.csv"), R2196_DETAIL_CSV = file.path(td, "d.csv"))
source("R/219_6_uncoded_admin_sizing.R", local = new.env(parent = globalenv()))
f <- here::here("output", "219_6_uncoded_admin_19990101.xlsx")
print(openxlsx::getSheetNames(f))
file.remove(f, here::here("output", "internal", "uncoded_admin_patients_19990101.csv"))
