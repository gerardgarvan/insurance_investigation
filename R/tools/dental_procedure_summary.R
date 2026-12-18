# ==============================================================================
# dental_procedure_summary.R
#
# Purpose:  Find dental procedures in PROCEDURES for the HL cohort and write a
#           summary workbook. Read-only against the database.
#
# Method:   Codes are matched with the 22 patterns from dental_procedure_codes.xlsx
#           (CDT D-codes, CPT 418xx and dental imaging, ICD-9 23.x / 24.x,
#           ICD-10-PCS teeth and gums, dental imaging, G0330). PX_TYPE is used so
#           that a pattern only matches codes of its own code system.
#
# Inputs:   DuckDB PROCEDURES; output/gantt_episodes_180.csv (cohort, HL diagnosis
#           date, first radiation date). Optional: data/reference/
#           dental_procedure_codes.xlsx (sheet "codes") for code descriptions.
# Outputs:  output/dental_procedure_summary_<date>.xlsx   (aggregate; 1-10 shown as <11)
#           output/internal/dental_procedures_<date>.csv  (row level; stays on /blue)
#
# Run:      module load R/4.5; fresh R session in the repo root, then
#           source("R/tools/dental_procedure_summary.R", local = new.env(parent = globalenv()))
# ==============================================================================

suppressPackageStartupMessages({ library(DBI); library(duckdb) })

DB_PATH   <- Sys.getenv("DENTAL_DB", "/blue/erin.mobley-hl.bcu/clean/duckdb/pcornet.duckdb")
GANTT_CSV <- Sys.getenv("DENTAL_GANTT_CSV", "output/gantt_episodes_180.csv")
CODES_XLSX <- Sys.getenv("DENTAL_CODES_XLSX", "data/reference/dental_procedure_codes.xlsx")
RUN_DATE  <- format(Sys.Date(), "%Y%m%d")
OUT_XLSX  <- file.path("output", paste0("dental_procedure_summary_", RUN_DATE, ".xlsx"))
OUT_CSV   <- file.path("output", "internal", paste0("dental_procedures_", RUN_DATE, ".csv"))
msg <- function(...) cat("[dental] ", ..., "\n", sep = "")
fmt <- function(n) format(n, big.mark = ",", trim = TRUE)

# ---- Suppression: 1-10 shown as <11 -----------------------------------------
# additive = TRUE: the column sums to a total shown elsewhere, so when exactly one
# cell is suppressed the next smallest non-zero cell is suppressed too.
sup <- function(n, additive = FALSE) {
  n <- as.integer(n); small <- !is.na(n) & n >= 1L & n <= 10L
  out <- ifelse(is.na(n), "", fmt(n)); out[small] <- "<11"
  if (additive && sum(small) == 1L) {
    cand <- which(!small & !is.na(n) & n > 0L)
    if (length(cand)) out[cand[which.min(n[cand])]] <- "suppressed"
  }
  out
}

# ---- Patterns (from dental_procedure_codes.xlsx, sheet "patterns") ----------
# system_rule: which PX_TYPE values a pattern may match.
#   "not_icd" = any PX_TYPE except 09 and 10 (CDT, CPT and HCPCS arrive as CH, C4, HC, OT ...)
P <- data.frame(stringsAsFactors = FALSE,
  pattern_id = sprintf("P%02d", 1:22),
  code_system = c(rep("CDT", 12), "CPT", "CPT", "ICD-9 procedure", "ICD-9 procedure",
                  rep("ICD-10-PCS", 5), "HCPCS"),
  system_rule = c(rep("not_icd", 14), "09", "09", rep("10", 5), "not_icd"),
  regex = c("^D0[1-9][0-9]{2}$", "^D1[0-9]{3}$", "^D2[0-9]{3}$", "^D3[0-9]{3}$", "^D4[0-9]{3}$",
            "^D5[0-8][0-9]{2}$", "^D59[0-9]{2}$", "^D6[01][0-9]{2}$", "^D6[2-9][0-9]{2}$",
            "^D7[0-9]{3}$", "^D8[0-9]{3}$", "^D9[0-9]{3}$",
            "^418[0-9]{2}$", "^703(00|10|20|50|55)$",
            "^23[0-9]{1,2}$", "^24[0-9]{1,2}$",
            "^0C[0-9A-HJ-NP-Z]W[0-9A-HJ-NP-Z]{3}$", "^0C[0-9A-HJ-NP-Z]X[0-9A-HJ-NP-Z]{3}$",
            "^0C[0-9A-HJ-NP-Z]5[0-9A-HJ-NP-Z]{3}$", "^0C[0-9A-HJ-NP-Z]6[0-9A-HJ-NP-Z]{3}$",
            "^BN0[GHJ]ZZZ$", "^G0330$"),
  category = c("Diagnostic", "Preventive", "Restorative", "Endodontics", "Periodontics",
               "Prosthodontics, removable", "Maxillofacial prosthetics", "Implant services",
               "Prosthodontics, fixed", "Oral and maxillofacial surgery", "Orthodontics",
               "Adjunctive general services",
               "Dentoalveolar structures (CPT)", "Dental imaging (CPT)",
               "Removal and restoration of teeth (ICD-9)",
               "Other operations on teeth, gums and alveoli (ICD-9)",
               "Upper tooth (ICD-10-PCS)", "Lower tooth (ICD-10-PCS)",
               "Upper gingiva (ICD-10-PCS)", "Lower gingiva (ICD-10-PCS)",
               "Dental imaging (ICD-10-PCS)", "Facility service for dental rehabilitation"),
  what = c("Exams, x-rays and other imaging, tests", "Cleanings, fluoride, sealants",
           "Fillings, inlays and onlays, crowns", "Pulp treatment and root canals",
           "Gum and supporting-tissue treatment", "Dentures, repairs and relines",
           "Facial and intraoral prostheses, radiation carriers and shields",
           "Implant placement and implant-supported prostheses", "Bridges",
           "Extractions, alveoloplasty, biopsies, drainage, jaw surgery", "Braces and other orthodontics",
           "Palliative care, anesthesia and sedation, consultations",
           "Procedures on the gums and tooth sockets", "X-rays of the teeth, cephalogram, panoramic x-ray",
           "Extraction, fillings, crowns, bridges, implants, root canal",
           "Gum and alveolar procedures, orthodontic operations",
           "Any operation on an upper tooth", "Any operation on a lower tooth",
           "Any operation on the upper gum", "Any operation on the lower gum",
           "Plain x-ray of one tooth, several teeth or all teeth",
           "Hospital or surgical-center charge for dental care under anesthesia"))
PCS_ROOT <- c("0" = "Alteration", "2" = "Change", "5" = "Destruction", "9" = "Drainage", "B" = "Excision",
              "C" = "Extirpation", "D" = "Extraction", "H" = "Insertion", "J" = "Inspection",
              "M" = "Reattachment", "N" = "Release", "P" = "Removal", "Q" = "Repair", "R" = "Replacement",
              "S" = "Reposition", "T" = "Resection", "U" = "Supplement", "W" = "Revision")

classify <- function(px, px_type) {
  out <- rep(NA_integer_, length(px))
  for (i in seq_len(nrow(P))) {
    ok_type <- switch(P$system_rule[i],
                      "09" = px_type == "09", "10" = px_type == "10",
                      !(px_type %in% c("09", "10")))
    hit <- is.na(out) & ok_type & grepl(P$regex[i], px)
    out[hit] <- i
  }
  out
}
parse_date <- function(x) {
  x <- trimws(as.character(x)); d <- as.Date(rep(NA_character_, length(x)))
  for (f in c("%Y-%m-%d", "%d%b%Y", "%m/%d/%Y", "%Y%m%d")) {
    todo <- is.na(d) & !is.na(x) & nzchar(x)
    if (!any(todo)) break
    d[todo] <- suppressWarnings(as.Date(substr(x[todo], 1, ifelse(f == "%Y-%m-%d", 10, 20)), format = f))
  }
  d[!is.na(d) & (d < as.Date("1950-01-01") | d > Sys.Date())] <- NA
  d
}

# ---- Cohort and anchor dates -------------------------------------------------
stopifnot("Gantt file not found" = file.exists(GANTT_CSV))
g <- read.csv(GANTT_CSV, colClasses = "character")
cohort <- unique(g$patient_id)
iso <- function(x) as.Date(substr(x, 1, 10), format = "%Y-%m-%d")
hl <- g[g$treatment_type == "HL Diagnosis" & !is.na(iso(g$episode_start)), ]
hl_dx <- tapply(as.numeric(iso(hl$episode_start)), hl$patient_id, min)
rad <- g[g$treatment_type %in% c("Radiation", "Proton Therapy") & !is.na(iso(g$episode_start)), ]
first_rad <- tapply(as.numeric(iso(rad$episode_start)), rad$patient_id, min)
msg("cohort: ", fmt(length(cohort)), " patients; with radiation or proton therapy: ", fmt(length(first_rad)))

# ---- Database ----------------------------------------------------------------
con <- dbConnect(duckdb::duckdb(), DB_PATH, read_only = TRUE)
# No on.exit() here: in a sourced script it fires as soon as the line finishes and closes the connection.
flds <- dbListFields(con, "PROCEDURES")
need <- c("ID", "PX", "PX_TYPE", "PX_DATE"); miss <- setdiff(need, flds)
if (length(miss)) stop("PROCEDURES is missing column(s): ", paste(miss, collapse = ", "),
                       ". Columns present: ", paste(flds, collapse = ", "))
partner_col <- intersect(c("SOURCE", "DATA_SOURCE", "SITE"), flds)[1]
partner_sql <- if (is.na(partner_col)) "'(not in table)'" else sprintf("COALESCE(CAST(p.%s AS VARCHAR), '(none)')", partner_col)
px_sql <- "upper(replace(replace(CAST(p.PX AS VARCHAR), '.', ''), ' ', ''))"
type_sql <- "COALESCE(upper(trim(CAST(p.PX_TYPE AS VARCHAR))), '')"
duckdb::duckdb_register(con, "dental_cohort", data.frame(ID = cohort), overwrite = TRUE)

codes_all <- dbGetQuery(con, sprintf(
  "SELECT %s AS px, %s AS px_type, COUNT(*) AS n_rows FROM PROCEDURES p JOIN dental_cohort c USING (ID)
   WHERE p.PX IS NOT NULL GROUP BY 1, 2", px_sql, type_sql))
msg("PROCEDURES (cohort): ", fmt(sum(codes_all$n_rows)), " rows; ", fmt(nrow(codes_all)), " distinct code x type")
codes_all$pat <- classify(codes_all$px, codes_all$px_type)
hits <- codes_all[!is.na(codes_all$pat), c("px", "px_type", "pat")]
msg("distinct dental codes found: ", fmt(nrow(hits)))

# CH-type codes that look like a dental code plus a two-character modifier (not counted; reported in QC)
with_mod <- codes_all[is.na(codes_all$pat) & !(codes_all$px_type %in% c("09", "10")) &
                        grepl("^(D[0-9]{4}|418[0-9]{2}|703(00|10|20|50|55))[A-Z0-9]{2}$", codes_all$px), ]
type_dist <- aggregate(n_rows ~ px_type, data = codes_all, FUN = sum)

partner_den <- dbGetQuery(con, sprintf(
  "SELECT %s AS partner, COUNT(DISTINCT p.ID) AS patients_with_any_procedure
   FROM PROCEDURES p JOIN dental_cohort c USING (ID) GROUP BY 1", partner_sql))

if (nrow(hits)) {
  duckdb::duckdb_register(con, "dental_hits", hits, overwrite = TRUE)
  d <- dbGetQuery(con, sprintf(
    "SELECT p.ID AS patient_id, h.px, h.px_type, h.pat, CAST(p.PX_DATE AS VARCHAR) AS px_date_raw, %s AS partner
     FROM PROCEDURES p JOIN dental_cohort c USING (ID)
     JOIN dental_hits h ON %s = h.px AND %s = h.px_type", partner_sql, px_sql, type_sql))
} else {
  d <- data.frame(patient_id = character(0), px = character(0), px_type = character(0), pat = integer(0),
                  px_date_raw = character(0), partner = character(0))
}
dbDisconnect(con, shutdown = TRUE)

d$px_date <- parse_date(d$px_date_raw)
d$category <- P$category[d$pat]; d$code_system <- P$code_system[d$pat]
d <- unique(d[, c("patient_id", "px", "px_type", "px_date", "partner", "category", "code_system", "pat")])
n_rows <- nrow(d); n_pat <- length(unique(d$patient_id))
msg("dental procedure records (distinct patient x code x date x partner): ", sup(n_rows),
    "; patients: ", sup(n_pat), " of ", fmt(length(cohort)),
    if (n_pat > 10) sprintf(" (%.1f%%)", 100 * n_pat / length(cohort)) else "")

# ---- Descriptions (optional file) -------------------------------------------
desc <- setNames(rep(NA_character_, 0), character(0))
if (file.exists(CODES_XLSX) && requireNamespace("openxlsx", quietly = TRUE)) {
  cx <- tryCatch(openxlsx::read.xlsx(CODES_XLSX, sheet = "codes"), error = function(e) NULL)
  if (!is.null(cx) && all(c("code", "description") %in% names(cx)))
    desc <- setNames(as.character(cx$description), toupper(gsub("[. ]", "", cx$code)))
}
describe <- function(px, pat) {
  out <- unname(desc[px])
  pcs <- is.na(out) & P$code_system[pat] == "ICD-10-PCS" & nchar(px) == 7 & substr(px, 1, 2) == "0C"
  root <- unname(PCS_ROOT[substr(px[pcs], 3, 3)]); root[is.na(root)] <- "Other operation"
  out[pcs] <- paste0(root, ": ", tolower(sub(" \\(ICD-10-PCS\\)", "", P$category[pat[pcs]])))
  out[is.na(out)] <- P$what[pat[is.na(out)]]
  out
}

# ---- Tables ------------------------------------------------------------------
cnt <- function(key) {
  if (!nrow(d)) return(data.frame(key = character(0), records = integer(0), patients = integer(0)))
  r <- aggregate(list(records = d$patient_id), by = list(key = key), FUN = length)
  p <- aggregate(list(patients = d$patient_id), by = list(key = key), FUN = function(x) length(unique(x)))
  merge(r, p, by = "key")
}
show <- function(t, first, additive = TRUE) {
  t <- t[order(-t$records), , drop = FALSE]
  out <- data.frame(t$key, sup(t$records, additive), sup(t$patients), stringsAsFactors = FALSE)
  names(out) <- c(first, "records", "patients"); out
}

A <- data.frame(measure = c("Cohort patients", "Patients with any dental procedure code",
                            "Share of cohort", "Dental procedure records",
                            "Distinct dental codes found", "Records with no usable date"),
                value = c(fmt(length(cohort)), sup(n_pat),
                          if (n_pat > 10) sprintf("%.1f%%", 100 * n_pat / length(cohort)) else "under 0.2%",
                          sup(n_rows), fmt(nrow(hits)), sup(sum(is.na(d$px_date)))), stringsAsFactors = FALSE)

t_sys <- show(cnt(d$code_system), "code system")
t_cat <- cnt(d$category)
t_cat$what <- P$what[match(t_cat$key, P$category)]; t_cat$system <- P$code_system[match(t_cat$key, P$category)]
t_cat <- t_cat[order(-t_cat$records), ]
B <- data.frame(category = t_cat$key, `code system` = t_cat$system, `what it covers` = t_cat$what,
                records = sup(t_cat$records, TRUE), patients = sup(t_cat$patients),
                check.names = FALSE, stringsAsFactors = FALSE)
none <- P[!P$category %in% t_cat$key, ]
B0 <- data.frame(category = none$category, `code system` = none$code_system, `what it covers` = none$what,
                 check.names = FALSE, stringsAsFactors = FALSE)

t_par <- cnt(d$partner)
t_par <- merge(partner_den, t_par, by.x = "partner", by.y = "key", all.x = TRUE)
t_par$records[is.na(t_par$records)] <- 0L; t_par$patients[is.na(t_par$patients)] <- 0L
t_par <- t_par[order(-t_par$patients, t_par$partner), ]
C <- data.frame(partner = t_par$partner,
                `cohort patients with any procedure record` = sup(t_par$patients_with_any_procedure),
                `patients with a dental procedure` = sup(t_par$patients),
                `share` = ifelse(t_par$patients > 10 & t_par$patients_with_any_procedure > 10,
                                 sprintf("%.1f%%", 100 * t_par$patients / t_par$patients_with_any_procedure), ""),
                `dental records` = sup(t_par$records, TRUE), check.names = FALSE, stringsAsFactors = FALSE)

t_code <- cnt(paste(d$px, d$px_type, d$pat, sep = "|"))
if (nrow(t_code)) {
  k <- do.call(rbind, strsplit(t_code$key, "|", fixed = TRUE))
  t_code$px <- k[, 1]; t_code$px_type <- k[, 2]; t_code$pat <- as.integer(k[, 3])
  big <- t_code[t_code$patients > 10, ]; small <- t_code[t_code$patients <= 10, ]
  big <- big[order(-big$patients), ]
  D <- data.frame(code = big$px, PX_TYPE = big$px_type, `code system` = P$code_system[big$pat],
                  category = P$category[big$pat], description = describe(big$px, big$pat),
                  records = fmt(big$records), patients = fmt(big$patients), check.names = FALSE, stringsAsFactors = FALSE)
  D <- rbind(D, data.frame(code = sprintf("%d other codes, each with fewer than 11 patients", nrow(small)),
                           PX_TYPE = "", `code system` = "", category = "", description = "",
                           records = sup(sum(small$records)), patients = "", check.names = FALSE, stringsAsFactors = FALSE))
} else D <- data.frame(note = "No dental procedure codes found")

dd <- d[!is.na(d$px_date), ]
if (nrow(dd)) {
  yr <- aggregate(list(records = dd$patient_id), by = list(key = format(dd$px_date, "%Y")), FUN = length)
  yp <- aggregate(list(patients = dd$patient_id), by = list(key = format(dd$px_date, "%Y")), FUN = function(x) length(unique(x)))
  t_year <- merge(yr, yp, by = "key"); t_year <- t_year[order(t_year$key), ]
  E <- data.frame(year = t_year$key, records = sup(t_year$records, TRUE), patients = sup(t_year$patients), stringsAsFactors = FALSE)
} else E <- data.frame(note = "No dated dental procedure records")

# Timing against the HL diagnosis date and the first radiation date (patient level)
timing <- function() {
  if (!nrow(dd)) return(data.frame(note = "No dated dental procedure records"))
  dx <- as.Date(as.numeric(hl_dx[dd$patient_id]), origin = "1970-01-01"); gap <- as.numeric(dd$px_date - dx)
  win <- cut(gap, c(-Inf, -366, -1, 365, Inf),
             labels = c("more than 1 year before HL diagnosis", "within 1 year before HL diagnosis",
                        "HL diagnosis date to 1 year after", "more than 1 year after HL diagnosis"))
  tp <- tapply(dd$patient_id, win, function(x) length(unique(x))); tr <- table(win)
  out <- data.frame(window = names(tr), records = sup(as.integer(tr), TRUE),
                    patients = sup(ifelse(is.na(tp), 0L, tp)), stringsAsFactors = FALSE)
  fr <- as.Date(as.numeric(first_rad[dd$patient_id]), origin = "1970-01-01"); rg <- as.numeric(fr - dd$px_date)
  pre90 <- unique(dd$patient_id[!is.na(rg) & rg >= 0 & rg <= 90])
  anyr <- unique(dd$patient_id[!is.na(fr)])
  rbind(out,
        data.frame(window = c("", "Patients with radiation or proton therapy",
                              "  of those, any dental procedure code at any time",
                              "  of those, a dental procedure in the 90 days before first radiation"),
                   records = "", patients = c("", fmt(length(first_rad)), sup(length(anyr)), sup(length(pre90))),
                   stringsAsFactors = FALSE))
}
Ft <- timing()

QC <- rbind(
  data.frame(item = "PROCEDURES rows for the cohort, by PX_TYPE", detail = "", value = "", stringsAsFactors = FALSE),
  data.frame(item = paste0("  PX_TYPE ", ifelse(type_dist$px_type == "", "(blank)", type_dist$px_type)), detail = "",
             value = sup(type_dist$n_rows), stringsAsFactors = FALSE),
  data.frame(item = "Codes that look like a dental code plus a two-character modifier",
             detail = "Not counted above. If this is large, the modifier form should be added.",
             value = paste0(fmt(nrow(with_mod)), " distinct codes; ", sup(sum(with_mod$n_rows)), " rows"), stringsAsFactors = FALSE),
  data.frame(item = "Partner column used", detail = "", value = ifelse(is.na(partner_col), "none found", partner_col), stringsAsFactors = FALSE),
  data.frame(item = "Code descriptions file", detail = CODES_XLSX,
             value = ifelse(length(desc) > 0, "used", "not found; category wording used instead"), stringsAsFactors = FALSE))

KEY <- data.frame(item = c("What this is", "Population", "How codes were found", "What it cannot show",
                           "Counts", "Records", "Sheets", "Run date", "Inputs"),
  detail = c("Dental procedure codes recorded in the PCORnet PROCEDURES table for the Hodgkin lymphoma cohort.",
             paste0("The ", fmt(length(cohort)), " cohort patients in ", GANTT_CSV, "."),
             "Pattern match on the procedure code within its own code system: CDT D-codes, CPT 41800-41899 and five dental imaging codes, ICD-9 procedure 23.x and 24.x, ICD-10-PCS teeth and gums and dental x-ray, and HCPCS G0330.",
             "Most dental care is billed by dental offices and does not reach hospital data systems. A patient with no dental code here may still have had dental care. Low counts mean low capture, not low use.",
             "Counts of 1 to 10 are shown as <11. Where one more cell could reveal such a count by subtraction, it shows 'suppressed'.",
             "A record is one patient, code, date and data partner. Exact duplicates are counted once.",
             "A_overview, B_by_category, C_by_partner, D_codes, E_by_year, F_timing, QC.",
             format(Sys.Date()), paste0("Database: ", DB_PATH, ". Cohort file: ", GANTT_CSV, ".")),
  stringsAsFactors = FALSE)

# ---- Write -------------------------------------------------------------------
dir.create(dirname(OUT_CSV), recursive = TRUE, showWarnings = FALSE)
internal <- d[order(d$patient_id, d$px_date), c("patient_id", "px_date", "px", "px_type", "code_system", "category", "partner")]
write.csv(internal, OUT_CSV, row.names = FALSE, na = "")
ign <- tryCatch(system2("git", c("check-ignore", "-q", OUT_CSV), stdout = FALSE, stderr = FALSE) == 0, error = function(e) NA)
msg("row-level file: ", OUT_CSV, " (", fmt(nrow(internal)), " rows); git-ignored: ", ign)
if (isFALSE(ign)) warning("[dental] ", OUT_CSV, " is NOT git-ignored. Do not commit it.")

stopifnot("package openxlsx is needed to write the workbook" = requireNamespace("openxlsx", quietly = TRUE))
wb <- openxlsx::createWorkbook()
hs <- openxlsx::createStyle(fontName = "Arial", fontColour = "#FFFFFF", fgFill = "#0021A5", textDecoration = "bold", wrapText = TRUE)
bs <- openxlsx::createStyle(fontName = "Arial", wrapText = TRUE, valign = "top")
add <- function(name, df, widths, extra = NULL) {
  stopifnot(nrow(df) >= 1)
  openxlsx::addWorksheet(wb, name)
  openxlsx::writeData(wb, name, df, headerStyle = hs)
  openxlsx::addStyle(wb, name, bs, rows = 2:(nrow(df) + 1), cols = seq_len(ncol(df)), gridExpand = TRUE)
  openxlsx::setColWidths(wb, name, cols = seq_len(ncol(df)), widths = rep_len(widths, ncol(df)))
  openxlsx::freezePane(wb, name, firstRow = TRUE)
  if (!is.null(extra) && nrow(extra)) {
    r0 <- nrow(df) + 4
    openxlsx::writeData(wb, name, "Categories searched with no records found", startRow = r0 - 1)
    openxlsx::writeData(wb, name, extra, startRow = r0, headerStyle = hs)
  }
}
add("KEY", KEY, c(26, 120))
add("A_overview", rbind(A, data.frame(measure = c("", "By code system"), value = ""),
                        setNames(data.frame(t_sys[[1]], paste0(t_sys$records, " records; ", t_sys$patients, " patients")), c("measure", "value"))),
    c(48, 40))
if (nrow(B)) add("B_by_category", B, c(44, 20, 60, 14, 14), extra = B0) else add("B_by_category", B0, c(44, 20, 60))
add("C_by_partner", C, c(16, 26, 22, 10, 16))
add("D_codes", D, c(14, 10, 20, 40, 70, 12, 12))
add("E_by_year", E, c(12, 14, 14))
add("F_timing", Ft, c(64, 14, 14))
add("QC", QC, c(62, 60, 40))
openxlsx::saveWorkbook(wb, OUT_XLSX, overwrite = TRUE)
msg("workbook: ", OUT_XLSX)

# ---- Console summary (safe to paste) ----------------------------------------
cat("\n[dental] --- overview ---\n"); print(A, row.names = FALSE)
if (nrow(B)) { cat("\n[dental] --- by category ---\n"); print(B[, c("category", "records", "patients")], row.names = FALSE) }
cat("\n[dental] --- by partner ---\n"); print(C, row.names = FALSE)
cat("\n[dental] --- timing ---\n"); print(Ft, row.names = FALSE)
cat("\n[dental] --- QC ---\n"); print(QC[, c("item", "value")], row.names = FALSE)
msg("DONE")
