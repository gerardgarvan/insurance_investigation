# ==============================================================================
# Script:  218_1_dob_discrepancy_table.R
# Phase:   218.1 (v3.16) -- DOB discrepancy and negative-age table (Analytic Manual, Domain: Date of Birth)
# Purpose: How many date-of-birth discrepancies exist between sources, and which patients have a
#          negative age at diagnosis? Lists those patients with every DOB source and every diagnosis date.
#          READ-ONLY: no cohort membership, no 7-day confirmation logic, no age rule is changed.
# Reuses:  utils_age_masking.R (age_dob_*, age_tr_birth_year, age_tr_demo_dob_records, age_fmt_n,
#          age_suppress_block), utils_hl_dx_date.R (hl_dx_tr_records, resolve_hl_dx_date,
#          hl_dx_load_decisions), utils_dob_discrepancy.R (new, pure helpers; unit tests).
# Inputs:  DuckDB DEMOGRAPHIC (ID, BIRTH_DATE); TUMOR_REGISTRY1 (DATE_OF_BIRTH, AGE_AT_DIAGNOSIS,
#          DATE_OF_DIAGNOSIS, HISTOLOGICAL_TYPE); TUMOR_REGISTRY2/3 (BDATE, DXAGE, DXDATE, MORPH)
#          -- probe .planning/schemas/218_tr_age_schema_20261209.md.
#          DuckDB DIAGNOSIS (ID, DX, DX_DATE, ADMIT_DATE) -- same constants as R/219 (probe 212 file is not in
#          .planning/schemas/; this script stops with the available names if a column is missing).
#          R2181_COHORT_RDS default output/confirmed_hl_cohort.rds (ID; pinned like R/218).
#          EMM workbook via hl_dx_load_decisions() (R219_TR_BOTH_EMM / TR_BOTH_EMM_PATH).
# Output:  output/internal/dob_discrepancy_table_<date>.xlsx   (PATIENT-LEVEL; stays on /blue)
#          output/218_1_dob_discrepancy_summary_<date>.xlsx    (counts only; 1-10 -> "<11")
# Run:     module load R/4.5; R --no-save
#          source("R/218_1_dob_discrepancy_table.R", local = new.env(parent = globalenv()))
# ==============================================================================

suppressPackageStartupMessages({ library(dplyr); library(glue); library(openxlsx) })
source("R/00_config.R")
message("=== R/218.1: DOB discrepancy and negative-age table ===")
RUN_DATE <- Sys.getenv("RUN_DATE", format(Sys.Date(), "%Y%m%d"))

# ---- constants (probe 218_tr_age_schema_20261209.md; DIAGNOSIS names as in R/219) -----------------
C_ID <- "ID"; C_BIRTH <- "BIRTH_DATE"
C_DX <- "DX"; C_DXDATE <- "DX_DATE"; C_ADMIT <- "ADMIT_DATE"
TR_SPEC <- list(
  TUMOR_REGISTRY1 = list(dob = "DATE_OF_BIRTH", age = "AGE_AT_DIAGNOSIS", dx = "DATE_OF_DIAGNOSIS", hist = "HISTOLOGICAL_TYPE"),
  TUMOR_REGISTRY2 = list(dob = "BDATE", age = "DXAGE", dx = "DXDATE", hist = "MORPH"),
  TUMOR_REGISTRY3 = list(dob = "BDATE", age = "DXAGE", dx = "DXDATE", hist = "MORPH"))
EXPECTED_P218_CONFLICT <- Sys.getenv("R2181_EXPECTED_CONFLICT", "11")   # Phase 218 run 2026-12-10; "skip" disables
TR3_MODE <- Sys.getenv("R2181_TR3_MODE", "auto")                         # auto | year | date (see utils_dob_discrepancy.R)
stopifnot(TR3_MODE %in% c("auto", "year", "date"))

pin <- function(env_var, default_rel) {
  v <- Sys.getenv(env_var, "")
  p <- if (nzchar(v)) v else here::here(default_rel)
  if (!file.exists(p)) stop("[R218.1] input missing (", env_var, "): ", p)
  list(path = p, pinned = nzchar(v))
}
pin_cohort <- pin("R2181_COHORT_RDS", file.path("output", "confirmed_hl_cohort.rds"))

# One helper per query: open, query, close (shared connection rule). Column check first.
# force(sql) first: building the SQL can call has_source(), which opens and closes the shared connection.
pull <- function(sql) { force(sql); open_pcornet_con(); on.exit(close_pcornet_con()); DBI::dbGetQuery(pcornet_con, sql) }
need_cols <- function(tbl, cols) {
  open_pcornet_con(); on.exit(close_pcornet_con())
  have <- DBI::dbListFields(pcornet_con, tbl)
  miss <- setdiff(cols, have)
  if (length(miss)) stop("[R218.1] ", tbl, " lacks column(s): ", paste(miss, collapse = ", "),
                         ". Available: ", paste(have, collapse = ", "),
                         ". Run probe_inputs() for this table and update the constants.")
  invisible(TRUE)
}

# ---- 1. pulls (patient-level data stays in memory; only the internal workbook holds it) ------------
need_cols("DEMOGRAPHIC", c(C_ID, C_BIRTH))
need_cols("DIAGNOSIS", c(C_ID, C_DX, C_DXDATE, C_ADMIT))
for (tb in names(TR_SPEC)) need_cols(tb, c("ID", unlist(TR_SPEC[[tb]])))
# SOURCE (data partner) is shown in the probes for DEMOGRAPHIC (184) and TR1/TR2/TR3 (218); still checked at run time.
has_source <- function(tb) {
  open_pcornet_con(); on.exit(close_pcornet_con())
  ok <- "SOURCE" %in% DBI::dbListFields(pcornet_con, tb)
  if (!ok) message("  note: ", tb, " has no SOURCE column; source set to NA for its DOB_long rows")
  ok
}
src_sel <- function(tb) if (has_source(tb)) ", SOURCE AS src" else ""
dem <- pull(glue("SELECT {C_ID} AS ID, {C_BIRTH} AS dob{src_sel('DEMOGRAPHIC')} FROM DEMOGRAPHIC"))
dem$ID <- as.character(dem$ID); dem <- dem[!duplicated(dem$ID), ]
tr <- lapply(names(TR_SPEC), function(tb) {
  s <- TR_SPEC[[tb]]
  d <- pull(glue("SELECT ID, {s$dob} AS dob, {s$age} AS reg_age, {s$dx} AS dx_date, {s$hist} AS hist{src_sel(tb)} FROM {tb}"))
  d$ID <- as.character(d$ID); d$table <- tb; d
})
names(tr) <- names(TR_SPEC)
dx_hl <- pull(glue(
  "SELECT {C_ID} AS ID, {C_DXDATE} AS dx_date, {C_ADMIT} AS admit_date FROM DIAGNOSIS ",
  "WHERE REPLACE(UPPER({C_DX}), '.', '') LIKE 'C81%' OR REPLACE(UPPER({C_DX}), '.', '') LIKE '201%'"))
message(glue("  pulled: DEMOGRAPHIC {age_fmt_n(nrow(dem))} patients; TR rows ",
             "{paste(names(tr), vapply(tr, function(d) age_fmt_n(nrow(d)), character(1)), sep = '=', collapse = '; ')}; ",
             "HL-code rows {age_fmt_n(nrow(dx_hl))}"))

cohort <- readRDS(pin_cohort$path)
if (!"ID" %in% names(cohort)) stop("[R218.1] cohort rds lacks ID")
cohort_ids <- unique(as.character(cohort$ID))

# ---- 2. DOB entries and pairs -----------------------------------------------------------------------
# one entries table per source, each in its native type (Date from DuckDB)
ent <- list(
  dobd_entries(data.frame(ID = dem$ID, dob_source = DOBD_SRC_DEM, value = dem$dob, stringsAsFactors = FALSE), TR3_MODE),
  dobd_entries(data.frame(ID = tr$TUMOR_REGISTRY1$ID, dob_source = DOBD_SRC_TR1, value = tr$TUMOR_REGISTRY1$dob, stringsAsFactors = FALSE), TR3_MODE),
  dobd_entries(data.frame(ID = tr$TUMOR_REGISTRY2$ID, dob_source = DOBD_SRC_TR2, value = tr$TUMOR_REGISTRY2$dob, stringsAsFactors = FALSE), TR3_MODE),
  dobd_entries(data.frame(ID = tr$TUMOR_REGISTRY3$ID, dob_source = DOBD_SRC_TR3, value = tr$TUMOR_REGISTRY3$dob, stringsAsFactors = FALSE), TR3_MODE))
entries <- do.call(rbind, ent)
tr3_e <- entries[entries$dob_source == DOBD_SRC_TR3, ]
message(glue("  TR3 BDATE ({TR3_MODE}): year-only {age_fmt_n(sum(tr3_e$value_type == 'year only'))}; ",
             "full date {age_fmt_n(sum(tr3_e$value_type == 'full date'))}; masked {age_fmt_n(sum(tr3_e$value_type == 'masked'))} ",
             "(confirm the split: year-only expected when the stored date year is {DOBD_STORED_YEAR_DAYCOUNT})"))
pairs <- dobd_pairs(entries)
flags <- dobd_patient_flags(pairs)

# Reproduce the Phase 218 conflict flag with its own helper (reuse, not re-derivation) and compare.
conf_rec <- rbind(
  age_tr_demo_dob_records(tr$TUMOR_REGISTRY1$ID, tr$TUMOR_REGISTRY1$table, tr$TUMOR_REGISTRY1$dob, dem$ID, dem$dob),
  age_tr_demo_dob_records(tr$TUMOR_REGISTRY2$ID, tr$TUMOR_REGISTRY2$table, tr$TUMOR_REGISTRY2$dob, dem$ID, dem$dob))
conf_ids <- age_tr_demo_dob_conflict_ids(conf_rec)
mine_ids <- flags$ID[flags$p218_conflict]
if (!setequal(conf_ids, mine_ids))
  stop("[R218.1] birth-year conflict does not reproduce Phase 218: this script flags ", length(mine_ids),
       " patients (DEMOGRAPHIC vs TR1/TR2, gap > ", AGE_DOB_CONFLICT_YEARS, " year), age_tr_demo_dob_records() flags ",
       length(conf_ids), ". Check dobd_entries() against the Phase 218 logic.")
if (!identical(tolower(EXPECTED_P218_CONFLICT), "skip") && length(conf_ids) != as.integer(EXPECTED_P218_CONFLICT))
  stop("[R218.1] Phase 218 conflict count is ", length(conf_ids), ", expected ", EXPECTED_P218_CONFLICT,
       " (2026-12-10 run). Data changed? Set R2181_EXPECTED_CONFLICT to the new number or 'skip' and report it.")
message(glue("  Phase 218 conflict flag reproduced: {age_fmt_n(length(conf_ids))} patients (DEMOGRAPHIC vs TR1/TR2, gap > {AGE_DOB_CONFLICT_YEARS} year)"))

# ---- 3. diagnosis dates -----------------------------------------------------------------------------
rec <- do.call(rbind, lapply(names(tr), function(tb) {
  # TR1 reads HISTOLOGICAL_TYPE + DATE_OF_DIAGNOSIS; TR2/TR3 read MORPH + DXDATE (hl_dx_tr_records contract)
  d <- tr[[tb]]
  inp <- if (tb == "TUMOR_REGISTRY1") data.frame(ID = d$ID, HISTOLOGICAL_TYPE = as.character(d$hist),
                                                 DATE_OF_DIAGNOSIS = as.Date(d$dx_date), stringsAsFactors = FALSE)
         else data.frame(ID = d$ID, MORPH = as.character(d$hist), DXDATE = as.Date(d$dx_date), stringsAsFactors = FALSE)
  r <- hl_dx_tr_records(inp, sentinel_cutoff = SENTINEL_CUTOFF)
  r$table <- tb; r
}))
rec$is_hl <- rec$hist4 %in% ICD_CODES$tr_hl_histology
dx_hl$ID <- as.character(dx_hl$ID)
dx_hl$dx_key <- dplyr::coalesce(as.Date(dx_hl$dx_date), as.Date(dx_hl$admit_date))
dx_dates <- dx_hl |> filter(!is.na(ID), !is.na(dx_key), dx_key >= SENTINEL_CUTOFF) |>
  group_by(ID) |> summarise(first_dx_date_diagnosis = min(dx_key), .groups = "drop")
decisions <- hl_dx_load_decisions()
res <- resolve_hl_dx_date(dx_dates, rec[, c("ID", "hist4", "date_legacy", "date_tr", "date_basis")],
                          ICD_CODES$tr_hl_histology, decisions = decisions, rule = "new",
                          dob_conflict_ids = conf_ids, dob_conflict_switch = HL_DX_DOB_CONFLICT_SWITCH)

all_ids <- sort(unique(c(entries$ID, dem$ID, rec$ID, dx_dates$ID, res$ID)))
tr_hl_min  <- dobd_min_by_id(rec$ID[rec$is_hl], rec$date_tr[rec$is_hl], rec$table[rec$is_hl], all_ids)
tr_any_min <- dobd_min_by_id(rec$ID, rec$date_tr, rec$table, all_ids)
code_min   <- dobd_min_by_id(dx_dates$ID, dx_dates$first_dx_date_diagnosis, "DIAGNOSIS", all_ids)
conf       <- res[match(all_ids, res$ID), ]
dx_wide <- data.frame(ID = all_ids,
                      tr_hl_record_date = tr_hl_min$date, tr_hl_record_table = tr_hl_min$label,
                      tr_earliest_any_date = tr_any_min$date, tr_earliest_any_table = tr_any_min$label,
                      first_hl_code_date = code_min$date,
                      confirmed_hl_date = as.Date(conf$first_hl_dx_date), confirmed_hl_source = conf$first_hl_dx_source,
                      confirmed_hl_path = conf$hl_dx_date_path, stringsAsFactors = FALSE)

# DxDate_long: every TR record (with table, HL flag), the first HL-code date and the confirmed date
dx_long <- rbind(
  data.frame(ID = rec$ID, dx_source = rec$table, dx_date = rec$date_tr, is_hl_record = rec$is_hl, stringsAsFactors = FALSE),
  data.frame(ID = dx_dates$ID, dx_source = "DIAGNOSIS first HL code", dx_date = dx_dates$first_dx_date_diagnosis,
             is_hl_record = TRUE, stringsAsFactors = FALSE),
  data.frame(ID = res$ID[!is.na(res$first_hl_dx_date)],
             dx_source = paste0("Confirmed HL date (", res$hl_dx_date_path[!is.na(res$first_hl_dx_date)], ")"),
             dx_date = res$first_hl_dx_date[!is.na(res$first_hl_dx_date)], is_hl_record = TRUE, stringsAsFactors = FALSE))
dx_long <- dx_long[!is.na(dx_long$dx_date), ]
dx_long <- dx_long[!duplicated(dx_long), ]

# ---- 4. negative ages ---------------------------------------------------------------------------------
dx_kinds <- rbind(
  data.frame(ID = all_ids, dx_kind = DOBD_DX_KINDS[1], dx_source = tr_hl_min$label, dx_date = tr_hl_min$date),
  data.frame(ID = all_ids, dx_kind = DOBD_DX_KINDS[2], dx_source = tr_any_min$label, dx_date = tr_any_min$date),
  data.frame(ID = all_ids, dx_kind = DOBD_DX_KINDS[3], dx_source = code_min$label, dx_date = code_min$date),
  data.frame(ID = all_ids, dx_kind = DOBD_DX_KINDS[4], dx_source = dx_wide$confirmed_hl_path, dx_date = dx_wide$confirmed_hl_date))
dx_kinds$dx_source[is.na(dx_kinds$dx_source) | dx_kinds$dx_source == ""] <- "none"
reg_age <- do.call(rbind, lapply(tr, function(d) data.frame(ID = d$ID, table = d$table, age = d$reg_age, stringsAsFactors = FALSE)))
neg <- dobd_negative_rows(entries, dx_kinds, reg_age)
message(glue("  negative-age rows {age_fmt_n(nrow(neg))}; patients {age_fmt_n(length(unique(neg$ID)))}"))

# ---- 5. wide table ---------------------------------------------------------------------------------------
disc <- flags$birth_year_diff | flags$dob_diff_any
disc_ids <- flags$ID[disc]
listed_ids <- sort(unique(c(disc_ids, neg$ID)))
w_ids <- listed_ids
dob_col <- function(src) {
  e <- entries[entries$dob_source == src, ]
  dobd_paste_by_id(e$ID, e$value_chr, w_ids)
}
age_txt <- function(e, ref_by_id) {   # age at confirmed HL date per entry, uncapped completed years / year gap
  ref <- ref_by_id[match(e$ID, names(ref_by_id))]
  ref <- as.Date(ref, origin = "1970-01-01")
  a <- ifelse(e$value_type == "full date", age_completed_years(e$dob_date, ref),
       ifelse(e$value_type == "year only", as.integer(format(ref, "%Y")) - e$dob_year, NA_real_))
  ifelse(is.na(a), NA_character_, ifelse(e$value_type == "year only", paste0(a, " (year diff)"), as.character(a)))
}
ref_conf <- stats::setNames(as.numeric(dx_wide$confirmed_hl_date), dx_wide$ID)
ent_age <- entries
ent_age$age_chr <- age_txt(entries, ref_conf)
ent_age$age_chr[entries$value_type == "masked" & entries$dob_source == DOBD_SRC_DEM &
                  !is.na(ref_conf[match(entries$ID, names(ref_conf))])] <- "90 (masked; 90 or older)"
age_col <- function(src) { e <- ent_age[ent_age$dob_source == src, ]; dobd_paste_by_id(e$ID, e$age_chr, w_ids) }
reg_col <- function(tb) {
  d <- reg_age[reg_age$table == tb & !is.na(reg_age$age) & reg_age$age != AGE_TR_CODE_MISSING, ]
  dobd_paste_by_id(d$ID, d$age, w_ids)
}
neg_pair <- function(ids) {
  x <- neg[neg$reason == "diagnosis date before birth date", ]
  s <- paste0(x$dob_source, " ", x$dob_value, " > ", x$dx_kind, " (", x$dx_source, ") ", x$dx_date)
  dobd_paste_by_id(x$ID, s, ids)
}
neg_reg <- function(ids) { x <- neg[neg$reason != "diagnosis date before birth date", ]
  dobd_paste_by_id(x$ID, paste0(x$dx_source, " registry age < 0"), ids) }
dxw <- dx_wide[match(w_ids, dx_wide$ID), ]
fl <- flags[match(w_ids, flags$ID), ]
lgl <- function(x) !is.na(x) & x
fmt_d <- function(d) ifelse(is.na(d), "", format(as.Date(d), "%Y-%m-%d"))
dem_masked <- entries$ID[entries$dob_source == DOBD_SRC_DEM & entries$value_type == "masked"]
tr_masked <- dobd_paste_by_id(entries$ID[entries$dob_source %in% DOBD_TR_SOURCES & entries$value_type == "masked"],
                              entries$dob_source[entries$dob_source %in% DOBD_TR_SOURCES & entries$value_type == "masked"], w_ids)
trm <- entries[entries$dob_source %in% DOBD_TR_SOURCES & entries$value_type != "masked", ]
trm_n <- table(paste(trm$ID, trm$dob_source)); trm_multi <- unique(sub(" .*$", "", names(trm_n)[trm_n > 1L]))
neg_ids <- unique(neg$ID)
wide <- data.frame(
  ID = w_ids, in_cohort = w_ids %in% cohort_ids,
  dob_DEMOGRAPHIC = dob_col(DOBD_SRC_DEM), dob_TUMOR_REGISTRY1 = dob_col(DOBD_SRC_TR1),
  dob_TUMOR_REGISTRY2_year_only = dob_col(DOBD_SRC_TR2), dob_TUMOR_REGISTRY3 = dob_col(DOBD_SRC_TR3),
  dob_masked_1900 = w_ids %in% dem_masked, tr_masked_sources = tr_masked, tr_dob_multiple = w_ids %in% trm_multi,
  dob_discrepancy = w_ids %in% disc_ids,
  dob_diff_any = lgl(fl$dob_diff_any), birth_year_diff = lgl(fl$birth_year_diff), birth_year_diff_gt1 = lgl(fl$birth_year_diff_gt1),
  p218_conflict = w_ids %in% conf_ids,
  largest_birth_year_diff = fl$max_year_diff, largest_diff_source_pair = ifelse(is.na(fl$max_diff_pair), "", fl$max_diff_pair),
  tr_hl_record_date = fmt_d(dxw$tr_hl_record_date), tr_hl_record_table = dxw$tr_hl_record_table,
  tr_earliest_any_date = fmt_d(dxw$tr_earliest_any_date), tr_earliest_any_table = dxw$tr_earliest_any_table,
  first_hl_code_date = fmt_d(dxw$first_hl_code_date),
  confirmed_hl_date = fmt_d(dxw$confirmed_hl_date), confirmed_hl_source = ifelse(is.na(dxw$confirmed_hl_source), "", dxw$confirmed_hl_source),
  confirmed_hl_path = ifelse(is.na(dxw$confirmed_hl_path), "", dxw$confirmed_hl_path),
  registry_age_TR1 = reg_col("TUMOR_REGISTRY1"), registry_age_TR2 = reg_col("TUMOR_REGISTRY2"), registry_age_TR3 = reg_col("TUMOR_REGISTRY3"),
  age_at_confirmed_DEMOGRAPHIC = age_col(DOBD_SRC_DEM), age_at_confirmed_TR1 = age_col(DOBD_SRC_TR1),
  age_at_confirmed_TR2 = age_col(DOBD_SRC_TR2), age_at_confirmed_TR3 = age_col(DOBD_SRC_TR3),
  negative_age = w_ids %in% neg_ids,
  negative_age_pairs = paste0(neg_pair(w_ids), ifelse(neg_pair(w_ids) != "" & neg_reg(w_ids) != "", "; ", ""), neg_reg(w_ids)),
  stringsAsFactors = FALSE)
message(glue("  Patients_wide rows {age_fmt_n(nrow(wide))}"))

# DOB_long: one row per distinct (ID, dob_source, source, dob_value); source = SOURCE of the record the value came from
raw_src <- function(d, ds) data.frame(ID = d$ID, dob_source = ds, value = d$dob,
                                      source = if ("src" %in% names(d)) d$src else NA_character_, stringsAsFactors = FALSE)
long_all <- dobd_long_with_source(rbind(
  raw_src(dem, DOBD_SRC_DEM), raw_src(tr$TUMOR_REGISTRY1, DOBD_SRC_TR1),
  raw_src(tr$TUMOR_REGISTRY2, DOBD_SRC_TR2), raw_src(tr$TUMOR_REGISTRY3, DOBD_SRC_TR3)), TR3_MODE)
dob_long <- long_all[long_all$ID %in% w_ids, ]
dobd_check_long_rows(dob_long, entries[entries$ID %in% w_ids, ])
dob_src_tbl <- dobd_source_counts(dob_long)
dx_long_out <- dx_long[dx_long$ID %in% w_ids, ]; dx_long_out$dx_date <- format(as.Date(dx_long_out$dx_date), "%Y-%m-%d")

# Negative_age_rows (GG request 2026-12-11): every row behind negative_age. One row per registry record whose
# recorded age is below zero (with that record's SOURCE, diagnosis date and histology, and the age the DEMOGRAPHIC
# birth date gives at that record's diagnosis date), plus one row per DOB x diagnosis-date pair where the
# diagnosis date is before the birth date.
num <- function(x) suppressWarnings(as.numeric(as.character(x)))
src_const <- c(TUMOR_REGISTRY1 = DOBD_SRC_TR1, TUMOR_REGISTRY2 = DOBD_SRC_TR2, TUMOR_REGISTRY3 = DOBD_SRC_TR3)
neg_reg_rows <- do.call(rbind, lapply(names(tr), function(tb) {
  d <- tr[[tb]]
  d <- d[!is.na(num(d$reg_age)) & num(d$reg_age) < 0, , drop = FALSE]
  if (!nrow(d)) return(NULL)
  e    <- entries[entries$dob_source == src_const[[tb]], ]
  u    <- unique(d$ID)
  bval <- dobd_paste_by_id(e$ID, e$value_chr, u)[match(d$ID, u)]
  ddob <- as.Date(dem$dob[match(d$ID, dem$ID)])
  dmask <- !is.na(ddob) & format(ddob, "%Y") == "1900"
  rdx  <- as.Date(d$dx_date)
  ok   <- !dmask & !is.na(ddob) & !is.na(rdx)
  age_dem <- rep(NA_real_, nrow(d))
  if (any(ok)) age_dem[ok] <- age_completed_years(ddob[ok], rdx[ok])
  data.frame(
    ID = d$ID, in_cohort = d$ID %in% cohort_ids, reason = "registry-recorded age below zero",
    registry_table = tb, source = if ("src" %in% names(d)) as.character(d$src) else NA_character_,
    registry_recorded_age = num(d$reg_age), registry_birth_value = bval,
    record_dx_date = fmt_d(rdx), record_histology = as.character(d$hist),
    record_is_hl = substr(gsub("[^0-9]", "", as.character(d$hist)), 1, 4) %in% ICD_CODES$tr_hl_histology,
    dob_DEMOGRAPHIC = ifelse(dmask, "masked (1900)", fmt_d(ddob)),
    age_from_DEMOGRAPHIC_at_record_dx = age_dem,
    dob_source = NA_character_, dob_value = NA_character_, dx_kind = NA_character_,
    dx_source = NA_character_, dx_date = NA_character_, stringsAsFactors = FALSE)
}))
neg_x <- neg[neg$reason == "diagnosis date before birth date", , drop = FALSE]
neg_date_rows <- NULL
if (nrow(neg_x)) {
  neg_date_rows <- data.frame(
    ID = neg_x$ID, in_cohort = neg_x$ID %in% cohort_ids, reason = as.character(neg_x$reason),
    registry_table = NA_character_, source = NA_character_, registry_recorded_age = NA_real_,
    registry_birth_value = NA_character_, record_dx_date = NA_character_, record_histology = NA_character_,
    record_is_hl = NA, dob_DEMOGRAPHIC = NA_character_, age_from_DEMOGRAPHIC_at_record_dx = NA_real_,
    dob_source = as.character(neg_x$dob_source), dob_value = as.character(neg_x$dob_value),
    dx_kind = as.character(neg_x$dx_kind), dx_source = as.character(neg_x$dx_source),
    dx_date = as.character(neg_x$dx_date), stringsAsFactors = FALSE)
}
neg_rows <- rbind(neg_reg_rows, neg_date_rows)
if (is.null(neg_rows)) {
  neg_rows <- data.frame(note = "No negative ages found in this run.", stringsAsFactors = FALSE)
} else {
  neg_rows <- neg_rows[order(neg_rows$ID, neg_rows$registry_table, neg_rows$record_dx_date), ]
  if (!all(neg_rows$ID %in% neg_ids))
    stop("[R218.1] Negative_age_rows lists a patient who is not flagged negative_age; check dobd_negative_rows()")
  # the five pair columns only apply to "diagnosis date before birth date" rows; drop them when there are none
  if (is.null(neg_date_rows))
    neg_rows <- neg_rows[, setdiff(names(neg_rows), c("dob_source", "dob_value", "dx_kind", "dx_source", "dx_date")), drop = FALSE]
}

# ---- 6. aggregates ----------------------------------------------------------------------------------------
agg <- dobd_aggregate(entries, pairs, flags, neg, all_ids, cohort_ids)
for (nm in names(agg)) {
  message(glue("--- {nm} (All patients | Cohort) ---"))
  t <- agg[[nm]]; cn <- setdiff(names(t), "row")
  for (i in seq_len(nrow(t))) message("  ", t$row[i], ": ", paste(unlist(t[i, cn]), collapse = " | "))
}
# Check (also in R/88): a masked DEMOGRAPHIC value never produces a flag
pair_txt <- paste(wide$largest_diff_source_pair, wide$negative_age_pairs)
if (any(wide$dob_masked_1900 & grepl(DOBD_SRC_DEM, pair_txt, fixed = TRUE)))
  stop("[R218.1] a masked DEMOGRAPHIC birth date appears in a discrepancy or negative-age pair")
message("  check passed: no masked 1900 DEMOGRAPHIC value in any discrepancy or negative-age pair")

# ---- 7. workbooks -----------------------------------------------------------------------------------------
git_commit <- tryCatch(trimws(system2("git", c("rev-parse", "--short", "HEAD"), stdout = TRUE, stderr = FALSE)), error = function(e) "unknown")
hs <- createStyle(fgFill = "#0021A5", fontColour = "#FFFFFF", textDecoration = "bold", fontName = "Arial",
                  border = "bottom", borderColour = "#FA4616", borderStyle = "thick")
write_wb <- function(sheets, path) {
  wb <- createWorkbook(); modifyBaseFont(wb, fontName = "Arial", fontSize = 10)
  for (nm in names(sheets)) {
    addWorksheet(wb, nm); writeData(wb, nm, sheets[[nm]], headerStyle = hs)
    setColWidths(wb, nm, cols = seq_along(sheets[[nm]]), widths = if (nm == "KEY") c(34, 120)[seq_along(sheets[[nm]])] else "auto")
    freezePane(wb, nm, firstRow = TRUE)
  }
  saveWorkbook(wb, path, overwrite = TRUE)
}
defs <- data.frame(Field = c(
  "dob_discrepancy", "dob_diff_any", "birth_year_diff", "birth_year_diff_gt1", "p218 reproduction",
  "p218_conflict", "negative_age", "DOB sources", "TR2 BDATE", "TR3 BDATE", "tr_dob_multiple", "Masked 1900",
  "Diagnosis dates", "Confirmed HL date", "Registry-recorded age", "Age at confirmed HL date",
  "TR vs TR pairs", "Cohort"),
  Value = c(
    "Any two unmasked DOB sources disagree: dob_diff_any OR birth_year_diff.",
    "Two full dates differ (both sources give a full date).",
    "Birth years differ at all (year of the full date, or the birth year of a year-only source).",
    "Birth years differ by more than one year. The DEMOGRAPHIC vs TR1/TR2 subset reproduces the Phase 218 conflict flag (stop if not).",
    paste0("Phase 218 flag (age_tr_demo_dob_records, DEMOGRAPHIC vs TR1/TR2, gap above ", AGE_DOB_CONFLICT_YEARS, " year) flags ", age_fmt_n(length(conf_ids)), " patients; this script reproduces it exactly."),
    "TRUE for the Phase 218 flag tr_demo_dob_conflict (DEMOGRAPHIC vs TR1/TR2, gap above 1 year). Listed patients only; the full count is in the console and the aggregate workbook.",
    "Any diagnosis date (TR HL record, TR earliest any record, first HL code, confirmed HL date) before any unmasked DOB (by year when the DOB is year-only), or a registry-recorded age below zero. negative_age_pairs names the DOB source and the diagnosis-date source.",
    "DEMOGRAPHIC.BIRTH_DATE; TUMOR_REGISTRY1.DATE_OF_BIRTH; TUMOR_REGISTRY2.BDATE; TUMOR_REGISTRY3.BDATE.",
    "A birth year that the ingest read as a day count (Phase 218-03); recovered with age_tr_birth_year(). Year only, no full date exists.",
    paste0("Mode '", TR3_MODE, "': stored year ", DOBD_STORED_YEAR_DAYCOUNT, " = birth year as day count (year only); any other stored year = real date. Confirm from the first run."),
    "TRUE when a patient has more than one distinct unmasked birth value in one registry table (all values kept: semicolon-separated in Patients_wide, one row each in DOB_long).",
    "A 1900 birth date is a mask, not a discrepancy and gives no negative age (dob_masked_1900 for DEMOGRAPHIC; tr_masked_sources for registry values).",
    "Sentinel dates before 1910-01-01 are treated as missing (SENTINEL_CUTOFF). TR HL record = HL histology per Phase 217 classification (ICD_CODES$tr_hl_histology).",
    "resolve_hl_dx_date() current default rule (HL_DX_DATE_RULE new, EMM decisions, HL_DX_DOB_CONFLICT_SWITCH); path in confirmed_hl_path.",
    "AGE_AT_DIAGNOSIS (TR1), DXAGE (TR2/TR3). 999 = missing (not shown); 200 shown as recorded.",
    "Completed years from each DOB source at the confirmed HL date, uncapped so negative values show; year-only sources show the year gap. A masked DEMOGRAPHIC date shows 90 (90 or older).",
    "A pair of two different values from two registry tables, or two different values within one registry table.",
    "ID in the pinned cohort rds (in_cohort)."), stringsAsFactors = FALSE)
run_info <- data.frame(Field = c("Phase", "Run date", "Git commit", "Cohort rds", "Cohort rds pinned", "EMM workbook",
                                 "HL_DX_DOB_CONFLICT_SWITCH", "TR3 mode", "Probe"),
                       Value = c("218.1 (v3.16)", RUN_DATE, git_commit, pin_cohort$path, as.character(pin_cohort$pinned),
                                 as.character(get0("TR_BOTH_EMM_PATH", ifnotfound = "unset")),
                                 as.character(HL_DX_DOB_CONFLICT_SWITCH), TR3_MODE, "218_tr_age_schema_20261209.md"),
                       stringsAsFactors = FALSE)

dir.create("output/internal", showWarnings = FALSE, recursive = TRUE)
out_int <- file.path("output", "internal", glue("dob_discrepancy_table_{RUN_DATE}.xlsx"))
key_int <- rbind(
  data.frame(Field = c("WARNING", "Sheets", "DOB_long columns"), Value = c(
    "PATIENT-LEVEL file (IDs, birth dates, diagnosis dates). It must stay on /blue. Never copy it out of HiPerGator or into git.",
    "KEY; Patients_wide (one row per listed patient); DOB_long (ID, dob_source, source, dob_value, value_type); DxDate_long (ID, dx_source, dx_date, is_hl_record); Negative_age_rows (one row per registry record with a recorded age below zero, with that record's SOURCE, diagnosis date, histology and the age the DEMOGRAPHIC birth date gives on that date; plus one row per birth-date and diagnosis-date pair where the diagnosis is before the birth).",
    "DOB_long: dob_source = table the birth value was read from (DEMOGRAPHIC, TUMOR_REGISTRY1/2/3). source = data-partner SOURCE column on the same row of that table (blank or missing = NA). One row per distinct (ID, dob_source, source, dob_value); the same value under two SOURCE values is two rows. Sorted by ID, dob_source (DEMOGRAPHIC, TUMOR_REGISTRY1, TUMOR_REGISTRY2, TUMOR_REGISTRY3), source, dob_value."),
    stringsAsFactors = FALSE),
  run_info, defs)
write_wb(list(KEY = key_int, Patients_wide = wide, DOB_long = dob_long, DxDate_long = dx_long_out,
              Negative_age_rows = neg_rows), out_int)
message(glue("Negative_age_rows rows {age_fmt_n(nrow(neg_rows))}"))
message(glue("DOB_long rows {age_fmt_n(nrow(dob_long))}"))
message("DOB_long rows by dob_source x source (1-10 shown as <11):")
for (i in seq_len(nrow(dob_src_tbl))) message("  ", dob_src_tbl$dob_source[i], " | ", dob_src_tbl$source[i], " | ", dob_src_tbl$rows[i])
message(glue("  wrote {out_int} (5 sheets; patient-level, keep on /blue)"))

out_agg <- file.path("output", glue("218_1_dob_discrepancy_summary_{RUN_DATE}.xlsx"))
key_agg <- rbind(
  data.frame(Field = c("Contents", "Suppression", "Sheets"), Value = c(
    "Aggregate counts only (distinct patients). No IDs, dates or values per patient.",
    "Counts 1-10 shown as <11; totals of 11 or more always print; when exactly one cell of a block that adds up to a printed total is hidden, the smallest other cell prints 'suppressed'.",
    "sources (patients per DOB source); pairs (discrepancies by source pair and level); year_diff_distribution (largest birth-year difference per patient, with the source giving the earlier year); negative_ages (by DOB source and diagnosis-date source, and overlap with a discrepancy); listed (patients in the patient-level table); dob_long_by_source (DOB_long rows by dob_source x source, suppressed). Each count for All patients and Cohort."),
    stringsAsFactors = FALSE),
  run_info, defs)
agg$dob_long_by_source <- dob_src_tbl
write_wb(c(list(KEY = key_agg), agg), out_agg)
message(glue("  wrote {out_agg} ({length(agg) + 1} sheets; counts only)"))
message("=== R/218.1 done ===")
