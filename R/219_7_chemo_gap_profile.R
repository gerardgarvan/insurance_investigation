# ==============================================================================
# 219_7_chemo_gap_profile.R -- Phase 219.7 task 1: profile of name-identified MED_ADMIN rows (the chemotherapy gap)
# ==============================================================================
# READ-ONLY. No pipeline CSV/RDS is written, no config constant, code list, drug name list, alias or switch is changed.
# Population: MED_ADMIN rows of cohort patients whose RAW_MEDADMIN_MED_NAME resolves to a treatment drug (the 219.6
# matcher: ua_resolve_names over the pipeline's own vocabulary). Three groups (219.6 definitions):
#   G1 name only, no code (code empty, or type not handled)
#   G2 name with a code for something else (type handled, code not in the lists; or code in the lists for another drug)
#   G3 name and matching code (comparison group)
# Plan: .planning/phases/219.7-raw-text-gap-audit/219.7-01-PLAN.md   Brief: am_T
#
# Inputs (pinned; path and pinned TRUE/FALSE are recorded on the KEY sheet; stop if missing)
#   R2197_GANTT_CSV      default output/gantt_episodes_180.csv       cohort = distinct patient_id (column per
#                        .planning/schemas/216_am_audit_schema_20261209.md and R/142 EPISODES_SCHEMA)
#   R2197_DUCKDB         default CONFIG$cache$duckdb_path            read-only (set only for the local fixture run)
#   R2197_UNCODED_XLSX   default output/219_6_uncoded_admin_20261218.xlsx   219.6 workbook; QC reads sheet
#                        B_by_treatment_type, column "uncoded rows" by exact label. "none" skips the reference check.
#   R2197_REF_UNCODED_PATIENTS   optional: the 219.6 patient count with an uncoded row (the workbook does not hold it)
#   MED_ADMIN / PRESCRIBING / DISPENSING / PROCEDURES / DIAGNOSIS / ENCOUNTER columns are resolved at run time against
#   the live tables (no probe on file for them); a missing required column stops with its name.
#
# Outputs
#   output/219_7_chemo_gap_profile_<RUN_DATE>.xlsx      KEY first; counts 1-10 -> "<11"; no IDs, dates or ZIPs
#   output/internal/chemo_gap_rows_<RUN_DATE>.csv       G1 and G2 rows, patient level (git-ignored)
#   output/internal/chemo_gap_unrecognised_names_<RUN_DATE>.csv   all unrecognised names incl. rare ones (free text)
#
# Run interactively on HiPerGator (fresh session):
#   module load R/4.5; R --no-save
#   source("R/219_7_chemo_gap_profile.R", local = new.env(parent = globalenv()))
# ==============================================================================

suppressPackageStartupMessages({ library(dplyr); library(glue); library(tibble) })
source("R/00_config.R")
message("=== R/219.7: chemotherapy gap profile (read-only) ===")
RUN_DATE <- Sys.getenv("RUN_DATE", format(Sys.Date(), "%Y%m%d"))
T0 <- Sys.time()
tick <- function(what) message(glue("[219.7] {what}: elapsed {round(as.numeric(difftime(Sys.time(), T0, units = 'secs')))} s"))

pin <- function(env, default) { v <- Sys.getenv(env, ""); list(env = env, path = if (nzchar(v)) v else default, pinned = nzchar(v)) }
p_gantt <- pin("R2197_GANTT_CSV",    here::here("output", "gantt_episodes_180.csv"))
p_db    <- pin("R2197_DUCKDB",       CONFIG$cache$duckdb_path)
p_ref   <- pin("R2197_UNCODED_XLSX", here::here("output", "219_6_uncoded_admin_20261218.xlsx"))
ref_skip <- identical(p_ref$path, "none")
REF_PATIENTS <- suppressWarnings(as.numeric(Sys.getenv("R2197_REF_UNCODED_PATIENTS", "")))
for (p in list(p_gantt, p_db, p_ref)) {
  message(glue("[219.7] pin {p$env}: {p$path} (pinned = {p$pinned})"))
  if (!(identical(p$env, "R2197_UNCODED_XLSX") && ref_skip) && !file.exists(p$path)) stop("[R219.7] input missing (", p$env, "): ", p$path)
}

# ---- names used (constants) ----------------------------------------------------------------------------------------------
MA_REQ <- c("ID", "SOURCE", "MEDADMIN_TYPE", "MEDADMIN_CODE", "MEDADMIN_START_DATE", "RAW_MEDADMIN_MED_NAME",
            "ENCOUNTERID", "PRESCRIBINGID")
MA_OPT <- c(dose = "MEDADMIN_DOSE_ADMIN", unit = "MEDADMIN_DOSE_ADMIN_UNIT", start_time = "MEDADMIN_START_TIME",
            stop_date = "MEDADMIN_STOP_DATE", stop_time = "MEDADMIN_STOP_TIME")
MA_PROVIDER_RX <- "PROVIDERID"                       # matched against the live MED_ADMIN column list
RX_NAME_COLS <- c("RAW_RX_MED_NAME", "RX_MED_NAME"); RX_DATE_COLS <- c("RX_ORDER_DATE", "RX_START_DATE")
DI_NAME_COLS <- c("RAW_DISPENSE_MED_NAME", "DISPENSE_MED_NAME"); DI_DATE_COLS <- c("DISPENSE_DATE")
PX_DATE_COLS <- c("PX_DATE", "ADMIT_DATE"); DX_DATE_COLS <- c("DX_DATE", "ADMIT_DATE")
G_COLS <- "patient_id"
# project lists used for the PROCEDURES / DIAGNOSIS links (no chemotherapy-administration CPT list exists in the project)
PX_LIST_CODES  <- unique(c(TREATMENT_CODES$chemo_hcpcs, TREATMENT_CODES$immunotherapy_hcpcs, TREATMENT_CODES$chemo_icd9))
PX_LIST_PREFIX <- TREATMENT_CODES$chemo_icd10pcs_prefixes
DX_LIST_CODES  <- unique(c(TREATMENT_CODES$chemo_dx_icd10, TREATMENT_CODES$chemo_dx_icd9,
                           TREATMENT_CODES$immunotherapy_dx_icd10, TREATMENT_CODES$immunotherapy_dx_icd9))
DX_LIST_NODOT  <- gsub(".", "", DX_LIST_CODES, fixed = TRUE)
SCOPES <- c("All treatment types", "Chemotherapy only")
GRP <- names(RG_GROUPS)
need_cols <- function(have, need, what) {
  miss <- setdiff(need, have)
  if (length(miss)) stop("[R219.7] ", what, " lacks column(s): ", paste(miss, collapse = ", "),
                         ". Available: ", paste(have, collapse = ", "))
}
as_day <- function(x) as.Date(substr(as.character(x), 1, 10))
sq <- function(v) paste0("'", gsub("'", "''", v), "'", collapse = ",")
npat <- function(x) dplyr::n_distinct(x)

# ---- Section 1: cohort -----------------------------------------------------------------------------------------------------
gantt <- vroom::vroom(p_gantt$path, delim = ",", col_types = vroom::cols(.default = "c"), show_col_types = FALSE)
need_cols(names(gantt), G_COLS, "gantt_episodes_180.csv")
cohort_ids <- unique(gantt$patient_id)
message(glue("[219.7] cohort (gantt_episodes_180): {length(cohort_ids)} distinct patient_id"))

type_map <- ua_drug_type_map()
vocab    <- ua_name_vocab(type_map)
rxnorm_set <- unique(c(TREATMENT_CODES$chemo_rxnorm,
                       setdiff(TREATMENT_CODES$immunotherapy_rxnorm,
                               names(QUESTIONABLE_IMMUNO_CODES)[QUESTIONABLE_IMMUNO_CODES == "questionable-vitamin"])))
xwalk <- load_ndc_crosswalk()
message(glue("[219.7] drug type map: {nrow(type_map)} drugs; name vocabulary: {nrow(vocab)} terms; listed RxNorm CUIs: ",
             "{length(rxnorm_set)}; NDC crosswalk: {length(xwalk)}"))

# ---- Section 2: one read-only connection; every join through a registered table (never an IN list of patient IDs) -----------
ma <- NULL; ma_fields <- character(0); unrec <- NULL; code_pat <- NULL
enc <- rx <- di <- px <- dx <- NULL; link_note <- character(0)
cols_of <- function(tbl) tryCatch(DBI::dbListFields(pcornet_con, tbl), error = function(e) character(0))
pick <- function(have, cands) { x <- cands[toupper(cands) %in% toupper(have)]; if (length(x)) have[match(toupper(x[1]), toupper(have))] else NA_character_ }
q <- function(sql) DBI::dbGetQuery(pcornet_con, sql)
id_sql <- function(col = "ID") paste0("CAST(t.\"", col, "\" AS VARCHAR)")
nm_sql <- function(col) paste0("LOWER(TRIM(CAST(t.\"", col, "\" AS VARCHAR)))")

open_pcornet_con(db_path = p_db$path)
tryCatch({
  duckdb::duckdb_register(pcornet_con, "u2197_cohort", tibble(ID = cohort_ids))
  ma_fields <- cols_of("MED_ADMIN")
  if (!length(ma_fields)) stop("[R219.7] DuckDB has no MED_ADMIN table (", p_db$path, ")")
  need_cols(toupper(ma_fields), MA_REQ, "DuckDB table MED_ADMIN")
  f <- setNames(ma_fields, toupper(ma_fields))
  C_ID <- f[["ID"]]; C_SRC <- f[["SOURCE"]]; C_TYPE <- f[["MEDADMIN_TYPE"]]; C_CODE <- f[["MEDADMIN_CODE"]]
  C_NAME <- f[["RAW_MEDADMIN_MED_NAME"]]
  C_ENC <- f[["ENCOUNTERID"]]; C_RX <- f[["PRESCRIBINGID"]]
  coh_join <- glue("JOIN u2197_cohort c ON c.ID = {id_sql(C_ID)}")

  # step 1: distinct names and distinct (type, code) pairs for the cohort; resolve in R; register small lookup tables
  names_df <- q(glue("SELECT DISTINCT {nm_sql(C_NAME)} AS nm FROM MED_ADMIN t {coh_join} WHERE NULLIF({nm_sql(C_NAME)}, '') IS NOT NULL"))
  canon <- ua_resolve_names(names_df$nm, vocab, type_map)
  names_df$resolved <- !is.na(canon)
  duckdb::duckdb_register(pcornet_con, "u2197_names", names_df)
  pairs_df <- q(glue("SELECT DISTINCT COALESCE(UPPER(TRIM(CAST(t.\"{C_TYPE}\" AS VARCHAR))), '') AS ct, ",
                     "COALESCE(TRIM(CAST(t.\"{C_CODE}\" AS VARCHAR)), '') AS cd FROM MED_ADMIN t {coh_join}"))
  pairs_df$status <- ua_code_status(pairs_df$ct, pairs_df$cd, rxnorm_set, xwalk)
  pairs_df$usable <- pairs_df$status == UA_STATUS_LEVELS[1]
  duckdb::duckdb_register(pcornet_con, "u2197_codes", pairs_df[, c("ct", "cd", "usable")])
  message(glue("[219.7] distinct cohort names: {nrow(names_df)} ({sum(names_df$resolved)} name a treatment drug); ",
               "distinct type x code pairs: {nrow(pairs_df)}"))
  tick("step 1 names and codes")
  code_join <- glue("JOIN u2197_codes k ON k.ct = COALESCE(UPPER(TRIM(CAST(t.\"{C_TYPE}\" AS VARCHAR))), '') ",
                    "AND k.cd = COALESCE(TRIM(CAST(t.\"{C_CODE}\" AS VARCHAR)), '')")

  # step 2: full MED_ADMIN rows for the name-identified population
  ma <- q(glue("SELECT t.* FROM MED_ADMIN t {coh_join} ",
               "JOIN u2197_names n ON n.nm = {nm_sql(C_NAME)} WHERE n.resolved"))
  names(ma) <- toupper(names(ma))
  tick(glue("step 2 name-identified MED_ADMIN rows ({nrow(ma)})"))

  # step 3: names that match no treatment drug, on rows without a usable code (sheet G)
  unrec <- q(glue("SELECT n.nm AS nm, COUNT(*) AS n_rows, COUNT(DISTINCT {id_sql(C_ID)}) AS n_pat ",
                  "FROM MED_ADMIN t {coh_join} JOIN u2197_names n ON n.nm = {nm_sql(C_NAME)} {code_join} ",
                  "WHERE NOT n.resolved AND NOT k.usable GROUP BY n.nm"))
  # step 4: patients with a usable treatment code in MED_ADMIN (sheet H)
  code_pat <- q(glue("SELECT DISTINCT {id_sql(C_ID)} AS ID, k.ct AS ct, k.cd AS cd FROM MED_ADMIN t {coh_join} {code_join} WHERE k.usable"))
  tick("steps 3-4 unrecognised names, coded patients")

  # step 5: link tables, each restricted in the database to what the G rows need
  # (the MED_ADMIN rows are classified first, in R, because the keys table needs the group)
  code_status_ma <- ua_code_status(ma$MEDADMIN_TYPE, ma$MEDADMIN_CODE, rxnorm_set, xwalk)
  tmp_canon <- ua_resolve_names(ma$RAW_MEDADMIN_MED_NAME, vocab, type_map)
  tmp_cd <- rg_code_drug(ma$MEDADMIN_TYPE, ma$MEDADMIN_CODE, MEDICATION_LOOKUP, xwalk)
  grp_tmp <- rg_classify_group(code_status_ma, tmp_canon, tmp_cd)$group
  keys <- tibble(ID = as.character(ma$ID), ENCOUNTERID = as.character(ma$ENCOUNTERID), PRESCRIBINGID = as.character(ma$PRESCRIBINGID))[grp_tmp %in% c("G1", "G2", "G3"), ]
  duckdb::duckdb_register(pcornet_con, "u2197_enc_keys", distinct(filter(keys, !is.na(ENCOUNTERID), nzchar(ENCOUNTERID)), ID, ENCOUNTERID))
  duckdb::duckdb_register(pcornet_con, "u2197_rx_keys",  distinct(filter(keys, !is.na(PRESCRIBINGID), nzchar(PRESCRIBINGID)), ID, PRESCRIBINGID))

  ef <- cols_of("ENCOUNTER")
  if (all(c("ID", "ENCOUNTERID", "ENC_TYPE") %in% toupper(ef))) {
    g <- function(n) ef[match(n, toupper(ef))]
    enc <- q(glue("SELECT CAST(t.\"{g('ID')}\" AS VARCHAR) AS ID, CAST(t.\"{g('ENCOUNTERID')}\" AS VARCHAR) AS ENCOUNTERID, ",
                  "CAST(t.\"{g('ENC_TYPE')}\" AS VARCHAR) AS ENC_TYPE FROM ENCOUNTER t ",
                  "JOIN u2197_enc_keys k ON k.ID = CAST(t.\"{g('ID')}\" AS VARCHAR) AND k.ENCOUNTERID = CAST(t.\"{g('ENCOUNTERID')}\" AS VARCHAR)"))
  } else link_note <- c(link_note, "ENCOUNTER: table or columns ID, ENCOUNTERID, ENC_TYPE not available")

  resolve_names_of <- function(tbl, name_col, reg) {
    d <- q(glue("SELECT DISTINCT {nm_sql(name_col)} AS nm FROM {tbl} t {coh_join_for(tbl)} WHERE NULLIF({nm_sql(name_col)}, '') IS NOT NULL"))
    cn <- ua_resolve_names(d$nm, vocab, type_map); d$resolved <- !is.na(cn)
    duckdb::duckdb_register(pcornet_con, reg, d); invisible(d)
  }
  coh_join_for <- function(tbl) "JOIN u2197_cohort c ON c.ID = CAST(t.\"ID\" AS VARCHAR)"

  rf <- cols_of("PRESCRIBING"); rx_name <- pick(rf, RX_NAME_COLS); rx_date <- pick(rf, RX_DATE_COLS)
  if (all(c("ID", "RXNORM_CUI") %in% toupper(rf)) && !is.na(rx_name)) {
    resolve_names_of("PRESCRIBING", rx_name, "u2197_rxnames")
    pid <- if ("PRESCRIBINGID" %in% toupper(rf)) paste0("CAST(t.\"", rf[match("PRESCRIBINGID", toupper(rf))], "\" AS VARCHAR)") else "CAST(NULL AS VARCHAR)"
    kj  <- if ("PRESCRIBINGID" %in% toupper(rf)) glue("LEFT JOIN u2197_rx_keys k ON k.ID = CAST(t.\"ID\" AS VARCHAR) AND k.PRESCRIBINGID = {pid}") else "LEFT JOIN u2197_rx_keys k ON FALSE"
    dsel <- if (!is.na(rx_date)) glue("TRY_CAST(t.\"{rx_date}\" AS DATE)") else "CAST(NULL AS DATE)"
    rx <- q(glue("SELECT CAST(t.\"ID\" AS VARCHAR) AS ID, {pid} AS PRESCRIBINGID, {dsel} AS d, CAST(t.\"RXNORM_CUI\" AS VARCHAR) AS cui, ",
                 "{nm_sql(rx_name)} AS nm FROM PRESCRIBING t JOIN u2197_cohort c ON c.ID = CAST(t.\"ID\" AS VARCHAR) ",
                 "LEFT JOIN u2197_rxnames n ON n.nm = {nm_sql(rx_name)} {kj} ",
                 "WHERE k.ID IS NOT NULL OR n.resolved OR CAST(t.\"RXNORM_CUI\" AS VARCHAR) IN ({sq(rxnorm_set)})"))
  } else link_note <- c(link_note, "PRESCRIBING: table or ID / RXNORM_CUI / name column not available")

  df_ <- cols_of("DISPENSING"); di_name <- pick(df_, DI_NAME_COLS); di_date <- pick(df_, DI_DATE_COLS)
  if (all(c("ID", "NDC") %in% toupper(df_)) && !is.na(di_name)) {
    resolve_names_of("DISPENSING", di_name, "u2197_dinames")
    ndc_d <- q("SELECT DISTINCT TRIM(CAST(t.\"NDC\" AS VARCHAR)) AS ndc FROM DISPENSING t JOIN u2197_cohort c ON c.ID = CAST(t.\"ID\" AS VARCHAR) WHERE t.\"NDC\" IS NOT NULL")
    cui <- unname(xwalk[normalize_ndc(ndc_d$ndc)]); ndc_d$ok <- !is.na(cui) & cui %in% rxnorm_set
    duckdb::duckdb_register(pcornet_con, "u2197_ndc", ndc_d)
    dsel <- if (!is.na(di_date)) glue("TRY_CAST(t.\"{di_date}\" AS DATE)") else "CAST(NULL AS DATE)"
    di <- q(glue("SELECT CAST(t.\"ID\" AS VARCHAR) AS ID, {dsel} AS d, TRIM(CAST(t.\"NDC\" AS VARCHAR)) AS ndc, {nm_sql(di_name)} AS nm ",
                 "FROM DISPENSING t JOIN u2197_cohort c ON c.ID = CAST(t.\"ID\" AS VARCHAR) ",
                 "LEFT JOIN u2197_dinames n ON n.nm = {nm_sql(di_name)} LEFT JOIN u2197_ndc z ON z.ndc = TRIM(CAST(t.\"NDC\" AS VARCHAR)) ",
                 "WHERE n.resolved OR z.ok"))
  } else link_note <- c(link_note, "DISPENSING: table or ID / NDC / name column not available")

  pf <- cols_of("PROCEDURES"); px_date <- pick(pf, PX_DATE_COLS)
  if (all(c("ID", "PX") %in% toupper(pf)) && !is.na(px_date)) {
    pre <- paste0("UPPER(TRIM(CAST(t.\"PX\" AS VARCHAR))) LIKE '", PX_LIST_PREFIX, "%'", collapse = " OR ")
    px <- q(glue("SELECT CAST(t.\"ID\" AS VARCHAR) AS ID, TRY_CAST(t.\"{px_date}\" AS DATE) AS d, UPPER(TRIM(CAST(t.\"PX\" AS VARCHAR))) AS px ",
                 "FROM PROCEDURES t JOIN u2197_cohort c ON c.ID = CAST(t.\"ID\" AS VARCHAR) ",
                 "WHERE UPPER(TRIM(CAST(t.\"PX\" AS VARCHAR))) IN ({sq(toupper(PX_LIST_CODES))}) OR {pre}"))
  } else link_note <- c(link_note, "PROCEDURES: table or ID / PX / date column not available")

  gf <- cols_of("DIAGNOSIS"); dx_date <- pick(gf, DX_DATE_COLS)
  if (all(c("ID", "DX") %in% toupper(gf)) && !is.na(dx_date)) {
    dx <- q(glue("SELECT CAST(t.\"ID\" AS VARCHAR) AS ID, TRY_CAST(t.\"{dx_date}\" AS DATE) AS d FROM DIAGNOSIS t ",
                 "JOIN u2197_cohort c ON c.ID = CAST(t.\"ID\" AS VARCHAR) ",
                 "WHERE REPLACE(UPPER(TRIM(CAST(t.\"DX\" AS VARCHAR))), '.', '') IN ({sq(DX_LIST_NODOT)})"))
  } else link_note <- c(link_note, "DIAGNOSIS: table or ID / DX / date column not available")
}, finally = {
  for (tb in c("u2197_cohort", "u2197_names", "u2197_codes", "u2197_enc_keys", "u2197_rx_keys", "u2197_rxnames", "u2197_dinames", "u2197_ndc"))
    try(duckdb::duckdb_unregister(pcornet_con, tb), silent = TRUE)
  close_pcornet_con()
})
tick("database section closed")
for (ln in link_note) message("[219.7] NOTE ", ln)
message(glue("[219.7] MED_ADMIN name-identified rows: {nrow(ma)} ({npat(ma$ID)} patients); link rows: ENCOUNTER ",
             "{if (is.null(enc)) 'n/a' else nrow(enc)}, PRESCRIBING {if (is.null(rx)) 'n/a' else nrow(rx)}, DISPENSING ",
             "{if (is.null(di)) 'n/a' else nrow(di)}, PROCEDURES {if (is.null(px)) 'n/a' else nrow(px)}, DIAGNOSIS ",
             "{if (is.null(dx)) 'n/a' else nrow(dx)}"))

# ---- Section 3: classify rows --------------------------------------------------------------------------------------------
fN <- setNames(names(ma), names(ma))
ma$nm <- tolower(trimws(as.character(ma$RAW_MEDADMIN_MED_NAME)))
ma$canonical <- ua_resolve_names(ma$nm, vocab, type_map)
ma$status <- ua_code_status(ma$MEDADMIN_TYPE, ma$MEDADMIN_CODE, rxnorm_set, xwalk)
ma$code_drug <- rg_code_drug(ma$MEDADMIN_TYPE, ma$MEDADMIN_CODE, MEDICATION_LOOKUP, xwalk)
cls <- rg_classify_group(ma$status, ma$canonical, ma$code_drug)
ma$group <- cls$group; ma$g2_basis <- cls$g2_basis
ma <- left_join(ma, type_map[, c("canonical", "treatment_type")], by = "canonical")
ma$partner <- ifelse(is.na(ma$SOURCE) | !nzchar(trimws(ma$SOURCE)), "(blank)", trimws(ma$SOURCE))
ma$date <- as_day(ma$MEDADMIN_START_DATE)
ma$year <- ifelse(is.na(ma$date), "(no date)", format(ma$date, "%Y"))
ma$dd_key <- ifelse(is.na(ma$date), NA_character_, paste(ma$ID, ma$canonical, as.integer(ma$date), sep = "|"))
ma$ID <- as.character(ma$ID)
stopifnot("[R219.7] every name-identified row needs a treatment type" = !anyNA(ma$treatment_type))
stopifnot("[R219.7] groups must be G1, G2 or G3" = all(ma$group %in% GRP))
scoped <- list(`All treatment types` = ma, `Chemotherapy only` = filter(ma, treatment_type == "Chemotherapy"))
message(glue("[219.7] groups (rows): ", paste(sprintf("%s %d", GRP, as.integer(table(factor(ma$group, GRP)))), collapse = "; ")))

# ---- Section 4: row-level link features (sheet F) --------------------------------------------------------------------------
day_hit <- function(ids, dates, set_ids, set_dates, w) {
  if (!length(set_ids)) return(rep(FALSE, length(ids)))
  ok <- !is.na(set_dates); keys <- paste(set_ids[ok], as.integer(set_dates[ok]))
  Reduce(`|`, lapply(seq.int(-w, w), function(o) paste(ids, as.integer(dates) + o) %in% keys)) & !is.na(dates)
}
drug_day_hit <- function(ids, drugs, dates, set, w) {
  if (is.null(set) || !nrow(set)) return(rep(FALSE, length(ids)))
  s <- set[!is.na(set$d) & !is.na(set$drug), , drop = FALSE]
  keys <- paste(s$ID, s$drug, as.integer(s$d))
  Reduce(`|`, lapply(seq.int(-w, w), function(o) paste(ids, drugs, as.integer(dates) + o) %in% keys)) & !is.na(dates)
}
rx_drug <- NULL
if (!is.null(rx)) {
  cn <- canonicalize_drug_name(ifelse(rx$cui %in% names(MEDICATION_LOOKUP), unname(MEDICATION_LOOKUP[rx$cui]), NA_character_))
  rx$code_ok <- !is.na(rx$cui) & rx$cui %in% rxnorm_set
  rx$code_drug <- ifelse(rx$code_ok, cn, NA_character_)
  rx$name_drug <- ua_resolve_names(rx$nm, vocab, type_map)
  rx_drug <- bind_rows(transmute(rx, ID, d, drug = code_drug), transmute(rx, ID, d, drug = name_drug)) |> filter(!is.na(drug)) |> distinct()
}
di_drug <- NULL
if (!is.null(di)) {
  cui <- unname(xwalk[normalize_ndc(di$ndc)])
  di$code_ok <- !is.na(cui) & cui %in% rxnorm_set
  di$code_drug <- ifelse(di$code_ok, canonicalize_drug_name(ifelse(cui %in% names(MEDICATION_LOOKUP), unname(MEDICATION_LOOKUP[cui]), NA_character_)), NA_character_)
  di$name_drug <- ua_resolve_names(di$nm, vocab, type_map)
  di_drug <- bind_rows(transmute(di, ID, d, drug = code_drug), transmute(di, ID, d, drug = name_drug)) |> filter(!is.na(drug)) |> distinct()
}
prov_col <- grep(MA_PROVIDER_RX, names(ma), value = TRUE)[1]
ma$f_enc_present  <- !is.na(ma$ENCOUNTERID) & nzchar(trimws(ma$ENCOUNTERID))
enc_key <- if (!is.null(enc)) paste(enc$ID, enc$ENCOUNTERID) else character(0)
ma$f_enc_resolves <- ma$f_enc_present & paste(ma$ID, ma$ENCOUNTERID) %in% enc_key
ma$enc_type <- ifelse(!ma$f_enc_present, "(no encounter ID)",
               ifelse(!ma$f_enc_resolves, "(ID not found in ENCOUNTER)",
                      { et <- enc$ENC_TYPE[match(paste(ma$ID, ma$ENCOUNTERID), enc_key)]; ifelse(is.na(et) | !nzchar(trimws(et)), "(blank)", toupper(trimws(et))) }))
ma$f_rx_present <- !is.na(ma$PRESCRIBINGID) & nzchar(trimws(ma$PRESCRIBINGID))
rx_idx <- if (!is.null(rx)) match(paste(ma$ID, ma$PRESCRIBINGID), paste(rx$ID, rx$PRESCRIBINGID)) else rep(NA_integer_, nrow(ma))
ma$f_rx_resolves  <- ma$f_rx_present & !is.na(rx_idx)
ma$f_rx_code_ok   <- ma$f_rx_resolves & !is.na(rx_idx) & ifelse(is.na(rx_idx), FALSE, rx$code_ok[pmax(rx_idx, 1L)])
ma$f_rx_same_drug <- ma$f_rx_code_ok & !is.na(rx_idx) & ifelse(is.na(rx_idx), FALSE, !is.na(rx$code_drug[pmax(rx_idx, 1L)]) & rx$code_drug[pmax(rx_idx, 1L)] == ma$canonical)
ma$f_rx_same_drug[is.na(ma$f_rx_same_drug)] <- FALSE; ma$f_rx_code_ok[is.na(ma$f_rx_code_ok)] <- FALSE
ma$f_provider <- if (!is.na(prov_col)) !is.na(ma[[prov_col]]) & nzchar(trimws(as.character(ma[[prov_col]]))) else NA
for (w in 0:1) {
  sfx <- if (w == 0) "0" else "1"
  ma[[paste0("f_px_", sfx)]] <- if (!is.null(px)) day_hit(ma$ID, ma$date, px$ID, px$d, w) else NA
  ma[[paste0("f_dx_", sfx)]] <- if (!is.null(dx)) day_hit(ma$ID, ma$date, dx$ID, dx$d, w) else NA
  ma[[paste0("f_rxn_", sfx)]] <- if (!is.null(rx_drug)) drug_day_hit(ma$ID, ma$canonical, ma$date, rx_drug, w) else NA
  ma[[paste0("f_dis_", sfx)]] <- if (!is.null(di_drug)) drug_day_hit(ma$ID, ma$canonical, ma$date, di_drug, w) else NA
}
LINKS <- c(`encounter ID present` = "f_enc_present", `encounter ID resolves to an ENCOUNTER row` = "f_enc_resolves",
           `prescribing ID present` = "f_rx_present", `prescribing ID resolves to a PRESCRIBING row` = "f_rx_resolves",
           `  linked order has a usable drug code` = "f_rx_code_ok", `  linked order code is for the same drug as the name` = "f_rx_same_drug",
           `provider ID present` = "f_provider",
           `procedure with a chemotherapy code (J-code or listed code), same day` = "f_px_0",
           `procedure with a chemotherapy code, +/- 1 day` = "f_px_1",
           `diagnosis Z51.11 / Z51.12 / V58.11 / V58.12, same day` = "f_dx_0", `diagnosis Z51.11 / Z51.12 / V58.11 / V58.12, +/- 1 day` = "f_dx_1",
           `PRESCRIBING row for the same drug, same day` = "f_rxn_0", `PRESCRIBING row for the same drug, +/- 1 day` = "f_rxn_1",
           `DISPENSING row for the same drug, same day` = "f_dis_0", `DISPENSING row for the same drug, +/- 1 day` = "f_dis_1")
link_cols <- c("f_enc_resolves", "f_rx_resolves", "f_provider", "f_px_1", "f_dx_1", "f_rxn_1", "f_dis_1")
ma$f_standalone <- !Reduce(`|`, lapply(link_cols, function(cn) { v <- ma[[cn]]; v[is.na(v)] <- FALSE; v }))
LINKS <- c(LINKS, `none of the above (row stands alone)` = "f_standalone")
tick("link features")

# ---- Display helpers for group tables ------------------------------------------------------------------------------------
gcol <- function(measure) paste(GRP, measure)
grp_tab <- function(df, by = character(0), measures = c("rows", "patients", "dose-dates")) {
  long <- df |> group_by(across(all_of(c(by, "group")))) |>
    summarise(rows = dplyr::n(), patients = npat(ID), `dose-dates` = npat(dd_key[!is.na(dd_key)]), .groups = "drop")
  if (!length(by)) long$all <- "all rows"
  key <- if (length(by)) by else "all"
  out <- distinct(long[, key, drop = FALSE])
  for (m in measures) for (g in GRP) {
    v <- long[long$group == g, c(key, m), drop = FALSE]; names(v)[ncol(v)] <- paste(g, m)
    out <- left_join(out, v, by = key)
  }
  num <- setdiff(names(out), key); out[num] <- lapply(out[num], function(x) ifelse(is.na(x), 0, x))
  if (!length(by)) names(out)[1] <- "population"
  rg_supp_blocks(out, lapply(measures, gcol))
}
value_by_group <- function(df, col, mask = TRUE, drop_label = "(values carried by fewer than 11 patients)") {
  v <- trimws(as.character(df[[col]])); v[is.na(v) | !nzchar(v)] <- "(blank)"
  d <- tibble(value = v, group = df$group, ID = df$ID)
  carried <- d |> group_by(value) |> summarise(p = npat(ID), .groups = "drop")
  if (mask) d$value <- ifelse(d$value %in% carried$value[carried$p >= 11L] | d$value == "(blank)", d$value, drop_label)
  w <- d |> count(value, group) |> tidyr::pivot_wider(names_from = group, values_from = n, values_fill = 0L)
  for (g in GRP) if (!g %in% names(w)) w[[g]] <- 0L
  w <- w[, c("value", GRP)]
  names(w) <- c("value", gcol("rows"))
  w <- arrange(w, desc(.data[[gcol("rows")[1]]] + .data[[gcol("rows")[2]]] + .data[[gcol("rows")[3]]]))
  rg_supp_blocks(w, list(gcol("rows")))
}
grp_n <- function(df) vapply(GRP, function(g) sum(df$group == g), numeric(1))

# ---- Sheet A: groups ---------------------------------------------------------------------------------------------------------
sheet_A <- list()
for (sc in SCOPES) {
  d <- scoped[[sc]]
  sheet_A[[paste0("Overall: ", sc)]] <- grp_tab(d)
  if (sc == SCOPES[1]) sheet_A[["By treatment type (all treatment types)"]] <- grp_tab(d, "treatment_type") |> rename(`treatment type` = treatment_type)
  sheet_A[[paste0("By partner: ", sc)]]  <- grp_tab(d, "partner") |> arrange(partner)
  sheet_A[[paste0("By calendar year of administration: ", sc)]] <- grp_tab(d, "year") |> arrange(year)
}

# ---- Sheet B: column profile -------------------------------------------------------------------------------------------------
filled <- function(x) !is.na(x) & nzchar(trimws(as.character(x)))
prof_cols <- intersect(toupper(ma_fields), names(ma))
B_rows <- lapply(prof_cols, function(cn) {
  r <- tibble(column = cn, `distinct values (name-identified rows)` =
             if (rg_value_listing_allowed(cn) && !grepl("ID$", cn)) paste0(npat(ma[[cn]]), " values") else "(identifier or free-text class: not shown)")
  mx <- numeric(0)
  for (sc in SCOPES) {
    d <- scoped[[sc]]
    for (g in GRP) {
      dg <- d[d$group == g, , drop = FALSE]; n <- nrow(dg); nf <- sum(filled(dg[[cn]]))
      r[[paste0("% filled ", g, " (", if (sc == SCOPES[1]) "all" else "chemo", ")")]] <- rg_pct(nf, n)
      if (n >= 11) mx <- c(mx, 100 * nf / n)
    }
  }
  # materially different = 10 percentage points or more between two groups within a scope
  per_scope <- split(mx, rep(seq_along(SCOPES), each = length(GRP))[seq_along(mx)])
  diff_flag <- {
    all_d <- scoped[[1]]
    p <- vapply(GRP, function(g) { dg <- all_d[all_d$group == g, ]; if (nrow(dg) >= 11) 100 * mean(filled(dg[[cn]])) else NA_real_ }, numeric(1))
    ch <- scoped[[2]]
    p2 <- vapply(GRP, function(g) { dg <- ch[ch$group == g, ]; if (nrow(dg) >= 11) 100 * mean(filled(dg[[cn]])) else NA_real_ }, numeric(1))
    rng <- function(z) if (sum(!is.na(z)) >= 2) diff(range(z, na.rm = TRUE)) else NA_real_
    mxr <- max(c(rng(p), rng(p2)), na.rm = TRUE)
    if (is.infinite(mxr)) "not assessable (group under 11 rows)" else if (mxr >= 10) "yes" else "no"
  }
  r[["differs materially between groups (10+ points)"]] <- diff_flag
  r
})
sheet_B <- bind_rows(B_rows)
b2_cols <- Filter(function(cn) npat(ma[[cn]]) <= 30 && !grepl("(^|_)ID$|ID$|DATE|TIME", cn) && cn != "RAW_MEDADMIN_MED_NAME" &&
                    rg_value_listing_allowed(cn) && cn %in% prof_cols, prof_cols)
B2 <- list()
for (sc in SCOPES) for (cn in b2_cols) {
  d <- scoped[[sc]]; if (!nrow(d)) next
  B2[[length(B2) + 1L]] <- cbind(scope = sc, column = cn, value_by_group(d, cn), stringsAsFactors = FALSE)
}
sheet_B2 <- if (length(B2)) bind_rows(B2) else tibble(note = "no MED_ADMIN column has 30 or fewer distinct values")

# ---- Sheet C: codes on G2 rows ---------------------------------------------------------------------------------------------------
c_desc <- function(type, code) {
  key <- code; nd <- type == "ND" & nzchar(code)
  if (any(nd) && length(xwalk)) key[nd] <- unname(xwalk[normalize_ndc(code[nd])])
  nm <- unname(MEDICATION_LOOKUP[key]); nm[is.na(key) | !type %in% c("RX", "ND")] <- NA; ifelse(is.na(nm), "", nm)
}
sheet_C <- list()
for (sc in SCOPES) {
  g2 <- filter(scoped[[sc]], group == "G2") |>
    mutate(ctype = ifelse(is.na(MEDADMIN_TYPE) | !nzchar(trimws(MEDADMIN_TYPE)), "(blank)", toupper(trimws(MEDADMIN_TYPE))),
           ccode = trimws(ifelse(is.na(MEDADMIN_CODE), "", as.character(MEDADMIN_CODE))))
  if (!nrow(g2)) { sheet_C[[paste0("G2 type x code pairs: ", sc)]] <- tibble(note = "no G2 rows"); next }
  allc <- g2 |> group_by(ctype, ccode) |> summarise(drugs = npat(canonical), .groups = "drop")
  top <- g2 |> group_by(`MEDADMIN_TYPE` = ctype, `MEDADMIN_CODE` = ccode) |>
    summarise(rows = dplyr::n(), patients = npat(ID), .groups = "drop") |> arrange(desc(rows)) |> head(50)
  top <- left_join(top, allc, by = c("MEDADMIN_TYPE" = "ctype", "MEDADMIN_CODE" = "ccode"))
  top$description <- c_desc(top$MEDADMIN_TYPE, top$MEDADMIN_CODE)
  top$`description source` <- ifelse(nzchar(top$description), "MEDICATION_LOOKUP in R/00_config.R (ND via the NDC crosswalk)", "")
  top$`named drugs on rows with this code` <- paste0(top$drugs, " drugs")
  top$`carrier pattern (3 or more named drugs)` <- ifelse(top$drugs >= 3L, "yes", "")
  top <- rg_supp_cols(top, c("rows", "patients"))
  sheet_C[[paste0("G2 type x code pairs, top 50 by rows: ", sc)]] <-
    top[, c("MEDADMIN_TYPE", "MEDADMIN_CODE", "description", "description source", "rows", "patients",
            "named drugs on rows with this code", "carrier pattern (3 or more named drugs)")]
}

# ---- Sheet D: what the name text carries ---------------------------------------------------------------------------------------
alias_keys <- tolower(trimws(names(DRUG_NAME_ALIASES)))
brand_terms <- alias_keys[alias_keys != tolower(trimws(unname(DRUG_NAME_ALIASES)))]
all_names <- distinct(ma, nm, canonical)
multi <- ua_resolve_all_names(all_names$nm, vocab, type_map)
multi_n <- tapply(multi$canonical, multi$raw, function(x) length(unique(x)))
ma$multi_n <- as.integer(multi_n[ma$nm]); ma$multi_n[is.na(ma$multi_n)] <- 1L
tf <- rg_text_flags(ma$nm, brand_terms, ma$multi_n)
FEAT <- names(tf)
ma <- bind_cols(ma, setNames(tf, paste0("tx_", FEAT)))
scoped <- list(`All treatment types` = ma, `Chemotherapy only` = filter(ma, treatment_type == "Chemotherapy"))
feat_table <- function(d, cols, labels, by = NULL) {
  lv <- if (is.null(by)) "all" else sort(unique(d[[by]]))
  out <- list()
  for (l in lv) {
    dd <- if (is.null(by)) d else d[d[[by]] == l, , drop = FALSE]
    den <- grp_n(dd)
    for (k in seq_along(cols)) {
      r <- tibble(feature = labels[k])
      if (!is.null(by)) r[[by]] <- l
      for (g in GRP) {
        v <- dd[[cols[k]]][dd$group == g]; n <- sum(v, na.rm = TRUE)
        rest <- den[[g]] - n                                  # rows without the feature; 1-10 must not be derivable from the group total
        r[[paste(g, "rows")]] <- if (all(is.na(v)) && length(v)) "n/a" else if (rest >= 1 && rest <= 10) SUPP_WORD else supp_cell(n)
        r[[paste(g, "%")]]    <- if (all(is.na(v)) && length(v)) "n/a" else rg_pct(n, den[[g]])
      }
      out[[length(out) + 1L]] <- r
    }
  }
  b <- bind_rows(out); if (!is.null(by)) b <- b[, c(by, setdiff(names(b), by))]; b
}
sheet_D <- list()
for (sc in SCOPES) {
  d <- scoped[[sc]]
  sheet_D[[paste0("Share of rows whose name text contains: ", sc)]] <- feat_table(d, paste0("tx_", FEAT), FEAT)
  tops <- d |> group_by(group, nm, drug = canonical, `treatment type` = treatment_type) |>
    summarise(rows = dplyr::n(), patients = npat(ID), .groups = "drop") |> filter(patients >= 11L) |>
    group_by(group) |> slice_max(rows, n = 100, with_ties = FALSE) |> ungroup() |> arrange(group, desc(rows)) |>
    transmute(group = RG_GROUPS[group], `raw name (lower-cased, trimmed)` = nm, drug, `treatment type`, rows = supp_cell(rows), patients = supp_cell(patients))
  sheet_D[[paste0("Most frequent raw name strings per group (only strings carried by 11+ patients; top 100 per group): ", sc)]] <-
    if (nrow(tops)) tops else tibble(note = "no raw name string is carried by 11 or more patients in this scope")
}

# ---- Sheet E: dose and times ---------------------------------------------------------------------------------------------------------
dose_c <- if (MA_OPT[["dose"]] %in% names(ma)) MA_OPT[["dose"]] else NA_character_
sheet_E <- list()
if (!is.na(dose_c)) {
  v <- suppressWarnings(as.numeric(ma[[dose_c]]))
  ma$dose_class <- ifelse(!filled(ma[[dose_c]]), "missing", ifelse(is.na(v), "not numeric", ifelse(v == 0, "zero", ifelse(v > 0, "positive", "negative"))))
} else ma$dose_class <- NA_character_
scoped <- list(`All treatment types` = ma, `Chemotherapy only` = filter(ma, treatment_type == "Chemotherapy"))
for (sc in SCOPES) {
  d <- scoped[[sc]]
  if (!is.na(dose_c)) {
    sheet_E[[paste0("Administered dose (", dose_c, ") by group: ", sc)]] <- value_by_group(mutate(d, dose = dose_class), "dose", mask = FALSE) |> rename(`dose value` = value)
    parts <- lapply(sort(unique(d$partner)), function(p) {
      x <- value_by_group(mutate(filter(d, partner == p), dose = dose_class), "dose", mask = FALSE); cbind(partner = p, x, stringsAsFactors = FALSE) })
    sheet_E[[paste0("Administered dose by partner and group: ", sc)]] <- bind_rows(parts) |> rename(`dose value` = value)
  } else sheet_E[["Administered-dose field"]] <- tibble(note = paste0(MA_OPT[["dose"]], " is not a column of MED_ADMIN in this database"))
  if (MA_OPT[["unit"]] %in% names(d)) sheet_E[[paste0("Dose unit (", MA_OPT[["unit"]], ") by group: ", sc)]] <- value_by_group(d, MA_OPT[["unit"]]) |> rename(`dose unit` = value)
  tm <- lapply(c(start_time = "start time", stop_date = "stop date", stop_time = "stop time"), function(x) x)
  rows <- list()
  for (k in names(tm)) {
    cn <- MA_OPT[[k]]
    r <- tibble(field = if (cn %in% names(d)) cn else paste0(cn, " (column not in MED_ADMIN)"))
    for (g in GRP) { dg <- d[d$group == g, ]; r[[paste(g, "% filled")]] <- if (cn %in% names(d)) rg_pct(sum(filled(dg[[cn]])), nrow(dg)) else "n/a" }
    rows[[k]] <- r
  }
  sheet_E[[paste0("Start time, stop date and stop time present: ", sc)]] <- bind_rows(rows)
}

# ---- Sheet F: links ------------------------------------------------------------------------------------------------------------------
sheet_F <- list()
for (sc in SCOPES) {
  d <- scoped[[sc]]
  sheet_F[[paste0("Links by group: ", sc)]] <- feat_table(d, unname(LINKS), names(LINKS))
  sheet_F[[paste0("Links by partner and group: ", sc)]] <- feat_table(d, unname(LINKS), names(LINKS), by = "partner")
  et <- lapply(c("all", sort(unique(d$partner))), function(p) {
    dd <- if (p == "all") d else filter(d, partner == p)
    if (!nrow(dd)) return(NULL)
    cbind(partner = p, value_by_group(dd, "enc_type", mask = FALSE), stringsAsFactors = FALSE) })
  sheet_F[[paste0("Type of the encounter the row resolves to, by group (partner = all, then each partner): ", sc)]] <- bind_rows(et) |> rename(`encounter type` = value)
}
sheet_F[["Link definitions and limits"]] <- tibble(note = c(
  "procedure list = TREATMENT_CODES chemo_hcpcs, immunotherapy_hcpcs, chemo_icd9 (exact PX) and chemo_icd10pcs_prefixes (PX prefix); PX_TYPE is not required",
  "the project has no chemotherapy-administration CPT list (96401-96549); none was invented, so administration CPT codes are not counted",
  "diagnosis list = TREATMENT_CODES chemo_dx_icd10 / chemo_dx_icd9 / immunotherapy_dx_icd10 / immunotherapy_dx_icd9, dots ignored",
  "same drug = same canonical drug (PRESCRIBING / DISPENSING: by the row's code through MEDICATION_LOOKUP, or by its name through the same matcher)",
  "standalone = none of: encounter resolves, prescribing resolves, provider ID present, procedure +/- 1 day, diagnosis +/- 1 day, PRESCRIBING or DISPENSING same drug +/- 1 day",
  link_note))

# ---- Sheet G: unrecognised names ---------------------------------------------------------------------------------------------------
unrec$nm <- as.character(unrec$nm)
nm_fix <- rg_near_miss(unrec$nm, vocab)
unrec <- bind_cols(unrec, nm_fix)
unrec$ending_screen <- rg_ending_screen(unrec$nm)
unrec$category <- ifelse(!is.na(unrec$near_drug), "near miss of a listed drug name",
                  ifelse(unrec$ending_screen, "antineoplastic word ending (screen)", "remaining"))
dir.create(here::here("output", "internal"), recursive = TRUE, showWarnings = FALSE)
int_names <- here::here("output", "internal", glue("chemo_gap_unrecognised_names_{RUN_DATE}.csv"))
readr::write_csv(arrange(unrec, category, desc(n_pat)), int_names)
CATS <- c("near miss of a listed drug name", "antineoplastic word ending (screen)", "remaining")
g_summary <- tibble(category = CATS,
                    `distinct names` = vapply(CATS, function(k) sum(unrec$category == k), numeric(1)),
                    `names carried by 11+ patients` = vapply(CATS, function(k) sum(unrec$category == k & unrec$n_pat >= 11), numeric(1)),
                    `rows (all names in the category)` = vapply(CATS, function(k) sum(unrec$n_rows[unrec$category == k]), numeric(1))) |>
  rg_supp_cols(c("distinct names", "names carried by 11+ patients", "rows (all names in the category)"))
view <- function(k, n) {
  x <- unrec[unrec$category == k & unrec$n_pat >= 11L, , drop = FALSE]
  x <- head(x[order(-x$n_rows), ], n)
  tibble(`raw name (lower-cased, trimmed)` = x$nm, rows = supp_cell(x$n_rows), patients = supp_cell(x$n_pat),
         `nearest listed drug` = x$near_drug, `why` = x$near_how)
}
sheet_G <- list(
  `Summary (screen for human review, not a classification)` = g_summary,
  `Near misses of listed drug names (edit distance 2 or less, or listed term with a different separator); names carried by 11+ patients` = view(CATS[1], 500),
  `Antineoplastic word endings not already matched (screen for human review, not a classification); names carried by 11+ patients` = view(CATS[2], 500),
  `200 most frequent remaining names (names carried by 11+ patients)` = view(CATS[3], 200))
for (i in seq_along(sheet_G)[-1]) if (!nrow(sheet_G[[i]])) sheet_G[[i]] <- tibble(note = "no name in this category is carried by 11 or more patients")

# ---- Sheet H: remaining gap per drug ------------------------------------------------------------------------------------------------
ev <- list()
ev[[1]] <- transmute(filter(code_pat, TRUE), ID, drug = rg_code_drug(ct, cd, MEDICATION_LOOKUP, xwalk), via = "code")
ev[[2]] <- transmute(ma, ID, drug = canonical, via = "name")
if (!is.null(rx)) { ev[[3]] <- transmute(filter(rx, !is.na(code_drug)), ID, drug = code_drug, via = "code"); ev[[4]] <- transmute(filter(rx, !is.na(name_drug)), ID, drug = name_drug, via = "name") }
if (!is.null(di)) { ev[[5]] <- transmute(filter(di, !is.na(code_drug)), ID, drug = code_drug, via = "code"); ev[[6]] <- transmute(filter(di, !is.na(name_drug)), ID, drug = name_drug, via = "name") }
if (!is.null(px)) { pxd <- canonicalize_drug_name(ifelse(px$px %in% names(MEDICATION_LOOKUP), unname(MEDICATION_LOOKUP[px$px]), NA_character_))
                    ev[[7]] <- transmute(tibble(ID = px$ID, drug = pxd), ID, drug, via = "code") |> filter(!is.na(drug)) }
evd <- bind_rows(ev) |> filter(!is.na(drug), drug %in% type_map$canonical) |> distinct()
H <- evd |> group_by(drug) |> summarise(any = npat(ID), by_code = npat(ID[via == "code"]), by_name = npat(ID[via == "name"]),
                                          both = npat(intersect(ID[via == "code"], ID[via == "name"])),
                                          .groups = "drop") |>
  mutate(name_only = by_name - both, code_only = by_code - both) |> filter(any >= 11) |> arrange(desc(any))
Hs <- H |> transmute(drug, `treatment type` = type_map$treatment_type[match(drug, type_map$canonical)],
                     `patients with the drug in any source` = supp_cell(any))
part <- as.matrix(H[, c("code_only", "both", "name_only")])
partS <- if (nrow(H)) suppress_table_complementary(part) else part
Hs[["code only"]] <- partS[, 1]; Hs[["code and name"]] <- partS[, 2]; Hs[["name only"]] <- partS[, 3]
hid_c <- partS[, 1] %in% c("<11", SUPP_WORD) | partS[, 2] %in% c("<11", SUPP_WORD)
hid_n <- partS[, 3] %in% c("<11", SUPP_WORD) | partS[, 2] %in% c("<11", SUPP_WORD)
Hs[["by code (any source)"]]  <- ifelse(hid_c, SUPP_WORD, supp_cell(H$by_code))
Hs[["by name (any source)"]]  <- ifelse(hid_n, SUPP_WORD, supp_cell(H$by_name))
Hs <- Hs[, c("drug", "treatment type", "patients with the drug in any source", "by code (any source)", "by name (any source)",
             "code only", "code and name", "name only")]
sheet_H <- list(`Drugs with 11+ patients (sources: MED_ADMIN, PRESCRIBING, DISPENSING; PROCEDURES J-code by code)` =
                  if (nrow(Hs)) Hs else tibble(note = "no drug has 11 or more patients"))
tick("sheets built")

# ---- internal row file ------------------------------------------------------------------------------------------------------------------
int_rows <- here::here("output", "internal", glue("chemo_gap_rows_{RUN_DATE}.csv"))
internal <- ma |> filter(group %in% c("G1", "G2")) |>
  select(any_of(c("ID", names(ma)[names(ma) %in% toupper(ma_fields)])), group, g2_basis, canonical, treatment_type, partner, date,
         status, code_drug, enc_type, starts_with("f_"), starts_with("tx_"), dose_class)
readr::write_csv(internal, int_rows)
ign <- suppressWarnings(system2("git", c("-C", shQuote(here::here()), "check-ignore", "-q", file.path("output", "internal", basename(int_rows))),
                                stdout = FALSE, stderr = FALSE))
internal_ignored <- identical(as.integer(ign), 0L)
message(glue("[219.7] internal rows written: output/internal/{basename(int_rows)} ({nrow(internal)} rows); git-ignored: {internal_ignored}"))

# ---- QC --------------------------------------------------------------------------------------------------------------------------------------
qc <- list()
add_qc <- function(check, expected, observed, ok, show = TRUE) {
  f <- function(v) if (!show) "(checked in script)" else if (length(v) == 1L && is.na(v)) "n/a" else if (is.numeric(v) && length(v) == 1L) supp_cell(v) else as.character(v)
  qc[[length(qc) + 1L]] <<- tibble(check = check, expected = f(expected), observed = f(observed), result = ok)
}
add_qc("partner column SOURCE present in MED_ADMIN", "TRUE", "SOURCE" %in% toupper(ma_fields), "SOURCE" %in% toupper(ma_fields))
add_qc("groups G1 + G2 + G3 = name-identified rows", nrow(ma), sum(table(ma$group)), nrow(ma) == sum(table(ma$group)), show = FALSE)
add_qc("every row has exactly one group and one treatment type", "TRUE", TRUE, !anyNA(ma$group) && !anyNA(ma$treatment_type), show = FALSE)
unc219 <- sum(ma$status != UA_STATUS_LEVELS[1])
g12_code_not_in_lists <- sum(ma$group == "G1") + sum(ma$group == "G2" & ma$g2_basis == "code not in the lists")
add_qc("G1 + G2 (code not in the lists) = rows the 219.6 sizing calls uncoded (status other than usable code)", unc219, g12_code_not_in_lists,
       unc219 == g12_code_not_in_lists, show = FALSE)
ref_rows <- NA_real_; ref_note <- "reference check skipped (R2197_UNCODED_XLSX = none)"
if (!ref_skip) {
  sh <- "B_by_treatment_type"; lab <- "uncoded rows"
  b <- openxlsx::read.xlsx(p_ref$path, sheet = sh, colNames = TRUE)
  names(b) <- trimws(gsub(".", " ", names(b), fixed = TRUE))      # read.xlsx turns spaces in headers into dots
  b <- b[!grepl("^total", tolower(trimws(as.character(b[[1]])))), , drop = FALSE]   # a total row must not be summed twice
  if (!lab %in% names(b)) stop("[R219.7] ", p_ref$path, " sheet ", sh, " has no column '", lab, "'. Available: ", paste(names(b), collapse = " | "))
  vals <- suppressWarnings(as.numeric(gsub(",", "", as.character(b[[lab]]))))
  n_hidden <- sum(is.na(vals) & grepl("<11", as.character(b[[lab]])))
  ref_rows <- sum(vals, na.rm = TRUE)
  ref_note <- glue("219.6 workbook {basename(p_ref$path)}, sheet {sh}, column '{lab}' summed ({n_hidden} hidden cell(s) of 1-10 counted as 0)")
}
cur_all <- g12_code_not_in_lists
ok_ref <- if (is.na(ref_rows) || cur_all != ref_rows) NA else TRUE      # a difference is reported (DIFFERS), never a stop
add_qc("G1 + G2 (code not in the lists) rows reproduce the 219.6 uncoded row count", ref_rows, cur_all, ok_ref, show = TRUE)
if (!is.na(REF_PATIENTS)) {
  pu <- npat(ma$ID[ma$group == "G1" | (ma$group == "G2" & ma$g2_basis == "code not in the lists")])
  add_qc("patients with a G1 or G2 (code not in the lists) row reproduce the 219.6 count (R2197_REF_UNCODED_PATIENTS)", REF_PATIENTS, pu, if (pu == REF_PATIENTS) TRUE else NA, show = TRUE)
}
add_qc("G2 rows whose code is in the lists but for another drug (not in the 219.6 uncoded count)", "info", sum(ma$group == "G2" & ma$g2_basis == "code in the lists, for another drug"), TRUE)
add_qc("name-identified rows with no start date (no dose-date, no calendar year)", "info", sum(is.na(ma$date)), TRUE)
add_qc("name-identified rows whose name resolves to more than one treatment drug", "info", sum(ma$multi_n >= 2L), TRUE)
add_qc("internal row file is git-ignored", "TRUE", internal_ignored, internal_ignored)
add_qc("sheet A partner rows add up to the overall rows (all treatment types)", "TRUE", TRUE,
       sum(table(ma$partner)) == nrow(ma), show = FALSE)
qc_df <- bind_rows(qc)
qc_df$result <- ifelse(is.na(qc_df$result),
                       "DIFFERS or not checked: " , ifelse(qc_df$result, "pass", "FAIL"))
qc_df$result[qc_df$result == "DIFFERS or not checked: "] <- as.character(
  if (ref_skip) glue("not checked. {ref_note}.")
  else glue("DIFFERS. {ref_note}. The cohort file, the data extract or the matcher may differ from the 219.6 run; the difference is reported, not forced."))
stopifnot("[R219.7] a QC invariant failed" = !any(qc_df$result == "FAIL"))

# ---- KEY ------------------------------------------------------------------------------------------------------------------------------------
key <- tibble(
  item = c("script", "run date", "purpose", "pin: gantt episodes csv (cohort)", "pin: DuckDB", "pin: 219.6 workbook (QC reference)",
           "cohort", "name-identified row", "G1", "G2", "G3", "chemotherapy alone", "treatment type of a drug",
           "text feature regular expressions (lower-cased name, POSIX extended)", "brand name feature", "more than one treatment drug",
           "filled (sheet B)", "materially different (sheet B)", "carrier pattern (sheet C)", "description source (sheet C)",
           "link definitions (sheet F)", "unrecognised names (sheet G)", "ending screen patterns (sheet G)", "sheet H",
           "suppression", "internal files", "local-run note", "colours"),
  value = c("R/219_7_chemo_gap_profile.R (helpers R/utils/utils_raw_text_gap.R, R/utils/utils_uncoded_admin.R)", RUN_DATE,
            "Phase 219.7 task 1. Read-only profile of MED_ADMIN rows that name a treatment drug. No pipeline behaviour, switch, list or file is changed.",
            glue("{p_gantt$path}; pinned = {p_gantt$pinned}"), glue("{p_db$path}; pinned = {p_db$pinned}; opened read-only"),
            glue("{p_ref$path}; pinned = {p_ref$pinned}"),
            glue("distinct patient_id in the pinned gantt_episodes_180.csv ({length(cohort_ids)} patients)"),
            "MED_ADMIN row for a cohort patient whose RAW_MEDADMIN_MED_NAME resolves to a treatment drug by the 219.6 matcher (ua_resolve_names: exact canonicalize_drug_name, then contained-term match over the pipeline's own vocabulary, start-of-word boundary, terms of 5+ characters)",
            "no code at all, or a code present with a MEDADMIN_TYPE other than RX / ND (219.6 status 'no code at all' and 'code present, type not handled')",
            "type RX / ND and the code is not in the chemotherapy / immunotherapy RxNorm lists (the diluent pattern), or the code is in the lists but MEDICATION_LOOKUP gives a different drug than the name",
            "usable code (type RX in the lists, or ND mapped through the NDC crosswalk to a listed CUI) whose drug equals the named drug, or whose drug the lookup does not know",
            "treatment type 'Chemotherapy' (the own-label immunotherapy types are in 'All treatment types' only)",
            "DRUG_GROUPINGS type of the codes whose MEDICATION_LOOKUP name is the drug (219.6 ua_drug_type_map)",
            paste(paste0(names(RG_TEXT_FEATURES), ": ", RG_TEXT_FEATURES), collapse = " || "),
            "name contains an alias key of DRUG_NAME_ALIASES that is not the canonical generic name (4+ characters). Aliases include brand names and abbreviations",
            "ua_resolve_all_names() returns two or more different drugs for the name (a term inside a longer matched term is dropped)",
            "not NA and not an empty string",
            "10 percentage points or more between two groups (groups of 11+ rows only), in either scope; assessed on unsuppressed values",
            "a code that appears with three or more different named drugs (diluent or carrier mark)",
            "MEDICATION_LOOKUP in R/00_config.R. No other reference file is read, so codes missing from it have a blank description",
            "see the 'Link definitions and limits' block on sheet F",
            "distinct lower-cased trimmed names in MED_ADMIN for cohort patients that match no treatment drug and whose row has no usable treatment code. Workbook: names carried by 11+ patients only. All names including rare ones: output/internal/ (free text)",
            paste(RG_ONCOLOGY_ENDINGS, collapse = ", "),
            "patients per drug by code (MED_ADMIN usable code, PRESCRIBING RXNORM_CUI in the lists, DISPENSING NDC via the crosswalk, PROCEDURES J-code via MEDICATION_LOOKUP) and by name (MED_ADMIN, PRESCRIBING, DISPENSING). Partition cells 1-10 print <11 with complementary suppression; a total that would reveal a hidden cell prints 'suppressed'",
            "counts 1-10 print <11; complementary suppression inside group tables (a row or column with one hidden cell also hides its smallest other positive cell, printed 'suppressed'); percentages only when numerator, denominator and their difference are 11 or more; no totals are printed beside suppressed cells",
            glue("{basename(int_rows)} (G1 and G2 rows) and {basename(int_names)} under output/internal/ (git-ignored)"),
            "a local run on the test fixtures only exercises the code path; local numbers mean nothing",
            "UF blue #0021A5 headers, orange #FA4616 KEY header, Arial"))
stopifnot("[R219.7] KEY item and value lengths differ" = length(key$item) == length(key$value))

# ---- workbook and checks -------------------------------------------------------------------------------------------------------------------
sheets <- list(KEY = key, A_groups = sheet_A, B_column_profile = sheet_B, B2_values = sheet_B2, C_codes_on_row = sheet_C,
               D_name_text = sheet_D, E_dose = sheet_E, F_links = sheet_F, G_unrecognised_names = sheet_G,
               H_remaining_gap = sheet_H, QC = qc_df)
disp <- unlist(lapply(sheets[-1], function(s) if (is.data.frame(s)) list(s) else s), recursive = FALSE)
small <- vapply(disp, rg_has_small_cell, logical(1))
stopifnot("[R219.7] a numeric count of 1-10 reached an aggregate sheet" = !any(small))
out_xlsx <- here::here("output", glue("219_7_chemo_gap_profile_{RUN_DATE}.xlsx"))
rg_write_workbook(sheets, out_xlsx, tag = "[R219.7]")
message(glue("[219.7] workbook written: output/{basename(out_xlsx)} (sheets: {paste(names(sheets), collapse = ', ')})"))
tick("workbook written")

# ---- console headline lines (suppressed) -----------------------------------------------------------------------------------------------------
cat("[219.7] --- sheet A: overall by group (all treatment types) ---\n")
print(as.data.frame(sheet_A[[1]]), row.names = FALSE)
cat("[219.7] --- sheet F: links by group (all treatment types) ---\n")
print(as.data.frame(sheet_F[[1]]), row.names = FALSE)
cat("[219.7] --- sheet G: unrecognised names summary ---\n")
print(as.data.frame(sheet_G[[1]]), row.names = FALSE)
cat("[219.7] --- QC (result column) ---\n")
print(as.data.frame(qc_df[, c("check", "observed", "result")]), row.names = FALSE)
message("[219.7] CHEMO GAP PROFILE COMPLETE")
