# ==============================================================================
# Script:  218_dob_age_masking_audit.R
# Phase:   218 (AGE-01..06) -- READ-ONLY audit of DOB source and >89 masking
# Purpose: Part 1: DEMOGRAPHIC.BIRTH_DATE masked n (expect 215, AGE-03).
#          Part 2: TR DOB / age mask counts per table, tr_neither age_at_dx counts (AGE-01),
#          before/after age at diagnosis table (AGE-06), D-AGE-1 option a vs b patient count.
# Inputs:  DuckDB DEMOGRAPHIC (ID, BIRTH_DATE) -- probe .planning/schemas/184_schema_20261016.md.
#          DuckDB TUMOR_REGISTRY1/2/3 -- probe .planning/schemas/218_tr_age_schema_20261209.md.
#          R218_COHORT_RDS  default output/confirmed_hl_cohort.rds (ID, first_hl_dx_date; probe 203 s.1)
#          R218_GANTT_CSV   default output/gantt_episodes_180.csv (patient_id, treatment_type,
#                           age_at_episode; probe 203 s.2)
#          R218_TR_NEITHER_CSV default /blue/erin.mobley-hl.bcu/tumor_registry_review/tr_neither_hl_nhl_dx.csv
#                           (ID, age_at_dx, source_table; probe 217)
# Output:  output/internal/age_masking_audit_<date>.xlsx (KEY leftmost; counts only, 1-10 "<11").
# Run:     module load R/4.5; R --no-save
#          source("R/218_dob_age_masking_audit.R", local = new.env(parent = globalenv()))
# ==============================================================================

suppressPackageStartupMessages({ library(dplyr); library(glue); library(openxlsx) })
RUN_DATE <- format(Sys.Date(), "%Y%m%d")

# Constants from the probes.
C_ID <- "ID"; C_BIRTH <- "BIRTH_DATE"

message("--- Phase 218 Part 1: DEMOGRAPHIC masked birth dates ---")
open_pcornet_con()
demog <- DBI::dbGetQuery(pcornet_con, glue(
  "SELECT COUNT(DISTINCT {C_ID}) AS n_all, ",
  "COUNT(DISTINCT CASE WHEN YEAR({C_BIRTH}) = {AGE_MASK_YEAR} THEN {C_ID} END) AS n_masked, ",
  "COUNT(DISTINCT CASE WHEN {C_BIRTH} IS NULL THEN {C_ID} END) AS n_null FROM DEMOGRAPHIC"))
close_pcornet_con()
message(glue("  DEMOGRAPHIC patients {age_fmt_n(demog$n_all)}; dob_masked {age_fmt_n(demog$n_masked)} (AM: 215); BIRTH_DATE NA {age_fmt_n(demog$n_null)}"))
if (isTRUE(demog$n_masked == 215)) message("  n=215 reproduced") else message("  n=215 NOT reproduced: report both numbers")

key <- data.frame(Field = c("Phase", "Run date", "DOB source (AGE-02)", "D-AGE-1 option in use (config)",
                            "D-AGE-1 status", "Suppression"),
                  Value = c("218 (AGE-01..06)", RUN_DATE, "DEMOGRAPHIC.BIRTH_DATE", AGE_MASK_OPTION,
                            "OPEN: team decision; counts for both options reported in sheet DAGE1_a_vs_b",
                            "counts 1-10 shown as <11"))
sheets <- list(KEY = key,
               dob_masked = data.frame(measure = c("DEMOGRAPHIC patients", "dob_masked", "BIRTH_DATE missing"),
                                       n = age_fmt_n(c(demog$n_all, demog$n_masked, demog$n_null))))

# ---- Part 2 (patient-level pulls stay in R memory; only counts are written) ----
message("--- Phase 218 Part 2: TR masks, AGE-06, D-AGE-1 ---")
pin <- function(env_var, default_rel) {
  v <- Sys.getenv(env_var, "")
  p <- if (nzchar(v)) v else here::here(default_rel)
  if (!file.exists(p)) stop("[R218] input missing: ", p)
  list(path = p, pinned = nzchar(v))
}
pin_cohort <- pin("R218_COHORT_RDS", file.path("output", "confirmed_hl_cohort.rds"))
pin_gantt  <- pin("R218_GANTT_CSV", file.path("output", "gantt_episodes_180.csv"))
neither_default <- "/blue/erin.mobley-hl.bcu/tumor_registry_review/tr_neither_hl_nhl_dx.csv"
pin_neither <- list(path = Sys.getenv("R218_TR_NEITHER_CSV", neither_default),
                    pinned = nzchar(Sys.getenv("R218_TR_NEITHER_CSV", "")))
if (!file.exists(pin_neither$path)) stop("[R218] input missing: ", pin_neither$path)

# Column constants per table (probe 218_tr_age_schema_20261209.md; dx date per R/203 TR_DX_DATE_COLS).
TR_SPECS <- list(
  TUMOR_REGISTRY1 = list(dob = "DATE_OF_BIRTH", age = "AGE_AT_DIAGNOSIS", dx = "DATE_OF_DIAGNOSIS",
                         dob_ok = "DATE_OF_BIRTH_VALID", age_ok = "AGE_AT_DIAGNOSIS_VALID"),
  TUMOR_REGISTRY2 = list(dob = "BDATE", age = "DXAGE", dx = "DXDATE",
                         dob_ok = "BDATE_VALID", age_ok = "DXAGE_VALID"),
  TUMOR_REGISTRY3 = list(dob = "BDATE", age = "DXAGE", dx = "DXDATE",
                         dob_ok = "BDATE_VALID", age_ok = "DXAGE_VALID"))

# One helper per query: open, query, close (shared connection rule).
pull <- function(sql) { open_pcornet_con(); on.exit(close_pcornet_con()); DBI::dbGetQuery(pcornet_con, sql) }
naive_age <- function(dob, dx) {   # raw DOB, no masking: what an unmasked calculation gives
  ok <- !is.na(dob) & !is.na(dx); out <- rep(NA_real_, length(dob))
  lt <- as.POSIXlt(dob[ok]); lx <- as.POSIXlt(dx[ok])
  out[ok] <- lx$year - lt$year - ((lx$mon < lt$mon) | (lx$mon == lt$mon & lx$mday < lt$mday)); out
}
nid <- function(id, flag) dplyr::n_distinct(id[flag %in% TRUE])

# DEMOGRAPHIC birth dates (AGE-02): used for the TR2/TR3 BDATE year check and for the cohort ages.
dem <- pull(glue("SELECT {C_ID} AS ID, {C_BIRTH} AS dob FROM DEMOGRAPHIC"))
dem <- dem[!duplicated(dem$ID), ]
dem$dem_year <- age_dob_year(dem$dob)
dem$dem_unmasked <- !is.na(dem$dem_year) & dem$dem_year != AGE_MASK_YEAR

# TR2/TR3 BDATE is a birth YEAR ingested as a spreadsheet day count (R/utils/utils_dates.R:114-119).
# It is never used as a date: age_tr_birth_year() recovers the year; registry age comes from DXAGE.
TR_BDATE_TABLES <- c("TUMOR_REGISTRY2", "TUMOR_REGISTRY3")
tr_rows <- list(); dob_recs <- list(); tr_cnt <- list(); bd_cnt <- list(); age_sources <- character(0)
for (tb in names(TR_SPECS)) {
  s <- TR_SPECS[[tb]]
  is_bd <- tb %in% TR_BDATE_TABLES
  age_sources[tb] <- if (is_bd) s$age else s$dob   # column any registry age in this loop derives from
  age_assert_no_tr_bdate_age(tb, if (is_bd) s$age else "DATE_OF_BIRTH")
  d <- pull(glue("SELECT ID, {s$dob} AS dob, {s$age} AS age, {s$dx} AS dx, ",
                 "{s$dob_ok} AS dob_ok, {s$age_ok} AS age_ok FROM {tb}"))
  if (is_bd) {
    # BDATE as a Date is meaningless (year 1905 for all rows); recover the birth year, no age from it.
    d$naive <- NA_real_
    over <- rep(FALSE, nrow(d))
    d <- merge(d, dem[, c("ID", "dem_year", "dem_unmasked")], by = "ID", all.x = TRUE, sort = FALSE)
    by <- age_tr_birth_year(d$dob)
    d$masked <- by$birth_year_masked
    band <- age_tr_year_band(by$birth_year, as.Date(d$dx))
    cmp  <- d$dem_unmasked %in% TRUE & !is.na(by$birth_year)
    bd_cnt[[tb]] <- data.frame(
      table = tb, rows = nrow(d),
      rows_year_of_stored_date_1905 = sum(as.integer(format(as.Date(d$dob), "%Y")) == 1905, na.rm = TRUE),
      rows_stored_date_other_year = sum(as.integer(format(as.Date(d$dob), "%Y")) != 1905, na.rm = TRUE),
      rows_bdate_na = sum(is.na(d$dob)),
      rows_recovered_year_1900_masked = sum(by$birth_year_masked),
      rows_recovered_year_valid = sum(!is.na(by$birth_year)),
      rows_with_unmasked_demographic_dob = sum(d$dem_unmasked %in% TRUE),
      rows_recovered_equals_demographic_year = sum(cmp & by$birth_year == d$dem_year),
      rows_recovered_differs_from_demographic_year = sum(cmp & by$birth_year != d$dem_year),
      patients_over89_year_certain = nid(d$ID, band$over89_certain),
      patients_over89_year_possible = nid(d$ID, band$over89_possible),
      patients_dxage_200 = nid(d$ID, d$age == AGE_TR_CODE_OVER89),
      patients_dxage_999 = nid(d$ID, d$age == AGE_TR_CODE_MISSING))
  } else {
    d$masked <- age_dob_masked(d$dob)
    d$naive  <- naive_age(as.Date(d$dob), as.Date(d$dx))
    over     <- !is.na(d$naive) & d$naive > 89
  }
  tr_cnt[[tb]] <- data.frame(
    table = tb, dob_col = s$dob, age_col = s$age,
    rows = nrow(d), patients = dplyr::n_distinct(d$ID),
    dob_masked_1900 = nid(d$ID, d$masked), dob_na = nid(d$ID, is.na(d$dob)),
    dob_valid_false = nid(d$ID, d$dob_ok == FALSE),
    age_200 = nid(d$ID, d$age == AGE_TR_CODE_OVER89), age_999 = nid(d$ID, d$age == AGE_TR_CODE_MISSING),
    age_na = nid(d$ID, is.na(d$age)), age_valid_false = nid(d$ID, d$age_ok == FALSE),
    age_other_over89 = nid(d$ID, d$age > 89 & !d$age %in% c(AGE_TR_CODE_OVER89, AGE_TR_CODE_MISSING)),
    age_negative = nid(d$ID, d$age < 0),
    age_implausible_gt120 = nid(d$ID, d$age > AGE_TR_MAX_PLAUSIBLE & !d$age %in% c(AGE_TR_CODE_OVER89, AGE_TR_CODE_MISSING)),
    dob_age_over89 = if (is_bd) NA_integer_ else nid(d$ID, over),
    dob_age_over89_and_masked = if (is_bd) NA_integer_ else nid(d$ID, over & d$masked),
    dob_age_over89_unmasked = if (is_bd) NA_integer_ else nid(d$ID, over & !d$masked))
  tr_rows[[tb]] <- d[, c("ID", "age", "dx")]
  # Proposed rule (pending team confirmation): registry vs DEMOGRAPHIC birth-year conflict; TR3 skipped.
  dob_recs[[tb]] <- age_tr_demo_dob_records(d$ID, rep(tb, nrow(d)), d$dob, dem$ID, dem$dob)
  if (is_bd) {
    b <- bd_cnt[[tb]]
    message(glue("  {tb} BDATE day-count test: rows {age_fmt_n(b$rows)}; stored-date year 1905 {age_fmt_n(b$rows_year_of_stored_date_1905)}; ",
                 "masked years (recovered 1900) {age_fmt_n(b$rows_recovered_year_1900_masked)}; ",
                 "recovered year = DEMOGRAPHIC year {age_fmt_n(b$rows_recovered_equals_demographic_year)} of ",
                 "{age_fmt_n(b$rows_with_unmasked_demographic_dob)} with unmasked DEMOGRAPHIC DOB; ",
                 "differs {age_fmt_n(b$rows_recovered_differs_from_demographic_year)}"))
    message(glue("  {tb} corrected >89: year-level certain {age_fmt_n(b$patients_over89_year_certain)}, ",
                 "possible {age_fmt_n(b$patients_over89_year_possible)}; DXAGE 200 {age_fmt_n(b$patients_dxage_200)}; ",
                 "DXAGE 999 {age_fmt_n(b$patients_dxage_999)}"))
    message(glue("  {tb} same problem as TR2 (stored year 1905 on every non-NA row, recovered year matches DEMOGRAPHIC)? ",
                 "{if (b$rows_stored_date_other_year == 0 && b$rows_year_of_stored_date_1905 > 0) 'stored-date test: YES' else 'stored-date test: NO'}"))
  } else {
    message(glue("  {tb}: patients {age_fmt_n(tr_cnt[[tb]]$patients)}; masked DOB {age_fmt_n(tr_cnt[[tb]]$dob_masked_1900)}; ",
                 "age 200 {age_fmt_n(tr_cnt[[tb]]$age_200)}; age 999 {age_fmt_n(tr_cnt[[tb]]$age_999)}; ",
                 "DOB-derived age >89 {age_fmt_n(tr_cnt[[tb]]$dob_age_over89)} (masked DOB {age_fmt_n(tr_cnt[[tb]]$dob_age_over89_and_masked)})"))
  }
}
# tr_demo_dob_conflict: registry birth year vs DEMOGRAPHIC birth year differs by more than one year.
dob_rec <- do.call(rbind, dob_recs)
conf_cnt <- age_tr_demo_dob_conflict_counts(dob_rec)
conf_out <- conf_cnt[, c("table", "records_compared_display", "records_conflict_display", "patients_conflict_display")]
names(conf_out) <- c("table", "records_compared", "records_conflict", "patients_flagged")
conf_out <- rbind(conf_out, data.frame(table = "TUMOR_REGISTRY3", records_compared = "skipped",
                                       records_conflict = "skipped", patients_flagged = "skipped"))
for (i in seq_len(nrow(conf_cnt)))
  message(glue("  tr_demo_dob_conflict {conf_cnt$table[i]}: compared {conf_cnt$records_compared_display[i]}; ",
               "conflict {conf_cnt$records_conflict_display[i]}; patients {conf_cnt$patients_conflict_display[i]}"))
sheets$tr_demo_dob_conflict <- conf_out
# Assertion (AGE-01 fix): no registry age anywhere in this script comes from TR2/TR3 BDATE.
for (tb in names(age_sources)) age_assert_no_tr_bdate_age(tb, age_sources[[tb]])
message("  assertion passed: no age computed from TR2/TR3 BDATE as a date (registry age = DXAGE, 200 / 999 rules)")
bd_counts <- dplyr::bind_rows(bd_cnt); bd_cols <- setdiff(names(bd_counts), "table")
bd_out <- bd_counts; bd_out[bd_cols] <- lapply(bd_counts[bd_cols], age_fmt_n)
tr_counts <- dplyr::bind_rows(tr_cnt)
num_cols <- setdiff(names(tr_counts), c("table", "dob_col", "age_col"))
tr_counts_out <- tr_counts; tr_counts_out[num_cols] <- lapply(tr_counts[num_cols], age_fmt_n)

# AGE-01: tr_neither file age_at_dx (character column): counts only.
nf <- utils::read.csv(pin_neither$path, colClasses = "character", check.names = FALSE)
if (!all(c("ID", "age_at_dx", "source_table") %in% names(nf))) stop("[R218] tr_neither file lacks ID / age_at_dx / source_table")
nv <- suppressWarnings(as.numeric(nf$age_at_dx))
nf_cnt <- c("rows", "age_numeric", "age_non_numeric", "age_200", "age_999", "age_over89_other")
nf_tab <- do.call(rbind, lapply(c(sort(unique(nf$source_table)), "ALL"), function(st) {
  k <- if (st == "ALL") rep(TRUE, nrow(nf)) else nf$source_table == st
  data.frame(source_table = st, rows = sum(k), age_numeric = sum(k & !is.na(nv)),
             age_non_numeric = sum(k & is.na(nv)), age_200 = sum(k & nv %in% 200),
             age_999 = sum(k & nv %in% 999),
             age_over89_other = sum(k & nv > 89 & !nv %in% c(200, 999), na.rm = TRUE))
}))
nf_out <- nf_tab; nf_out[nf_cnt] <- lapply(nf_tab[nf_cnt], age_fmt_n)
nf_all <- nf_tab[nf_tab$source_table == "ALL", ]
message(glue("  tr_neither age_at_dx: rows {age_fmt_n(nf_all$rows)}; 200 {age_fmt_n(nf_all$age_200)}; ",
             "other >89 {age_fmt_n(nf_all$age_over89_other)}; non-numeric {age_fmt_n(nf_all$age_non_numeric)}"))

# Cohort-level AGE-06 and D-AGE-1. dob = DEMOGRAPHIC.BIRTH_DATE (AGE-02); dx = first_hl_dx_date.
cohort <- readRDS(pin_cohort$path)
if (!all(c("ID", "first_hl_dx_date") %in% names(cohort))) stop("[R218] cohort lacks ID / first_hl_dx_date")
cohort <- as.data.frame(cohort)[, c("ID", "first_hl_dx_date")]
# TR age per patient: row with earliest TR dx date (raw value; helper cleans 200 / 999).
tr_all <- dplyr::bind_rows(tr_rows)
tr_all <- tr_all[order(tr_all$ID, is.na(tr_all$dx), tr_all$dx), ]
tr_pat <- tr_all[!duplicated(tr_all$ID), c("ID", "age")]
co <- merge(merge(cohort, dem, by = "ID", all.x = TRUE), tr_pat, by = "ID", all.x = TRUE)
message(glue("  cohort {age_fmt_n(nrow(co))} patients; with TR age row {age_fmt_n(sum(!is.na(co$age)))}"))
a <- age_derive_dx(co$dob, co$first_hl_dx_date, co$age, option = "a")
b <- age_derive_dx(co$dob, co$first_hl_dx_date, co$age, option = "b")
age_assert_no_numeric_over89(a$age_at_dx); age_assert_no_numeric_over89(b$age_at_dx)
co$naive <- naive_age(as.Date(co$dob), as.Date(co$first_hl_dx_date))

g <- utils::read.csv(pin_gantt$path, colClasses = "character", check.names = FALSE)
if (!all(c("patient_id", "treatment_type", "age_at_episode") %in% names(g))) stop("[R218] gantt lacks patient_id / treatment_type / age_at_episode")
g_age <- suppressWarnings(as.numeric(g$age_at_episode[g$treatment_type == "HL Diagnosis"]))
age06 <- rbind(
  age_summary_row("before: gantt_episodes_180 age_at_episode (HL Diagnosis rows)", g_age),
  age_summary_row("before: raw DEMOGRAPHIC DOB at first_hl_dx_date (no mask handling)", co$naive),
  age_summary_row("after: option a (D-AGE-1 default)", a$age_at_dx, a$age_over89),
  age_summary_row("after: option b", b$age_at_dx, b$age_over89))
age06$n_masked_dob <- age_fmt_n(c(NA, sum(a$dob_masked), sum(a$dob_masked), sum(b$dob_masked)))
message("  AGE-06 before/after:")
for (i in seq_len(nrow(age06)))
  message(glue("    {age06$version[i]}: max {age06$max_numeric_age[i]}; n>89 {age06$n_over_89[i]}; n missing {age06$n_missing[i]}"))

diffr <- age_option_diff(co$dob, co$first_hl_dx_date, co$age)
message(glue("  D-AGE-1: option a vs b differ for {age_fmt_n(diffr$n_differ)} of {age_fmt_n(diffr$n_patients)} patients ",
             "(masked DOB {age_fmt_n(diffr$n_masked)})"))
dage <- data.frame(measure = c("cohort patients", "dob_masked patients", "patients whose age category differs, option a vs b"),
                   n = age_fmt_n(c(diffr$n_patients, diffr$n_masked, diffr$n_differ)))
src_tab <- function(x, lab) { t <- table(x$age_source); data.frame(option = lab, age_source = names(t), n = age_fmt_n(as.integer(t))) }
cat_tab <- function(x, lab) { t <- table(x$age_cat); data.frame(option = lab, age_cat = names(t), n = age_fmt_n(as.integer(t))) }

sheets$tr_masks             <- tr_counts_out
sheets$tr_bdate_daycount    <- bd_out
sheets$tr_neither_age_at_dx <- nf_out
sheets$AGE06_before_after   <- age06
sheets$DAGE1_a_vs_b         <- dage
sheets$age_source           <- rbind(src_tab(a, "a"), src_tab(b, "b"))
sheets$age_category         <- rbind(cat_tab(a, "a"), cat_tab(b, "b"))
sheets$AGE01_notes <- data.frame(note = c(
  "Code: no cohort script reads TR DATE_OF_BIRTH / BDATE for age; R/14 age_at_dx uses DEMOGRAPHIC.BIRTH_DATE (218-CONTEXT.md).",
  "tr_neither_hl_nhl_dx.csv has age_at_dx as a character column and no script in R/ builds that file (probe 217); counts of 200 / 999 / >89 are in sheet tr_neither_age_at_dx.",
  "TR DOB mask counts per table: sheet tr_masks (TR1 DATE_OF_BIRTH real date; TR2/TR3 BDATE are not read as dates).",
  "AGE-01 RESOLVED, two causes of implausible ages: (1) the 1900 mask in DEMOGRAPHIC.BIRTH_DATE (207 cohort patients, raw maximum age 124); (2) TUMOR_REGISTRY2.BDATE is a birth year ingested as a spreadsheet day count (stored as year 1905), so DOB-derived TR2 ages (348 of 353 patients above 89, none masked) were an artifact.",
  "TR2/TR3 BDATE: birth year = days since 1899-12-30 (sheet tr_bdate_daycount); recovered 1900 = mask. Registry age uses DXAGE (200 = >89, 999 = missing). Ingest line: R/utils/utils_dates.R:114-119, called from R/01_load_pcornet.R:517-521; ingest unchanged (follow-up: store integer BIRTH_YEAR).",
  "PROPOSED RULE (pending team confirmation): tr_demo_dob_conflict = a TR1 (DATE_OF_BIRTH year) or TR2 (BDATE recovered year) birth year more than one year from the unmasked DEMOGRAPHIC birth year; TR3 and masked years skipped. Counts in sheet tr_demo_dob_conflict. R/219 reports how many confirmed HL dates change when flagged patients use the first HL diagnosis-code date (HL_DX_DOB_CONFLICT_SWITCH).",
  "Registry age cleaning: a negative registry age, and an age above 120 other than 200 and 999, is treated as missing (columns age_negative, age_implausible_gt120 in tr_masks).",
  "Limitation: for patients with a masked birth date and no valid registry age, 'above 89 at diagnosis' is an assumption, because the mask is based on age at report creation, not age at diagnosis."))
sheets$KEY <- rbind(sheets$KEY, data.frame(
  Field = c("cohort_rds", "cohort_rds pinned", "gantt_csv", "gantt_csv pinned",
            "tr_neither_csv", "tr_neither_csv pinned", "TR probe", "TR age per patient"),
  Value = c(pin_cohort$path, pin_cohort$pinned, pin_gantt$path, pin_gantt$pinned,
            pin_neither$path, pin_neither$pinned, "218_tr_age_schema_20261209.md",
            "row with earliest TR dx date")))
sheets <- sheets[c("KEY", setdiff(names(sheets), "KEY"))]

dir.create("output/internal", showWarnings = FALSE, recursive = TRUE)
out <- file.path("output/internal", glue("age_masking_audit_{RUN_DATE}.xlsx"))
wb <- createWorkbook()
hs <- createStyle(fgFill = "#0021A5", fontColour = "#FFFFFF", textDecoration = "bold")
for (nm in names(sheets)) { addWorksheet(wb, nm); writeData(wb, nm, sheets[[nm]], headerStyle = hs) }
saveWorkbook(wb, out, overwrite = TRUE)
message(glue("  wrote {out} ({length(sheets)} sheets)"))
