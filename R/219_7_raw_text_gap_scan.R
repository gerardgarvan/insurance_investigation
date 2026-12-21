# ==============================================================================
# 219_7_raw_text_gap_scan.R -- Phase 219.7 task 2: raw / free-text columns against their coded counterparts, every table
# ==============================================================================
# READ-ONLY. Schema-driven: the table and column list comes from the DuckDB catalogue, not from a hard-coded table list.
# No pipeline CSV/RDS is written, no config constant, code list or switch is changed. Brief: am_T.
# Plan: .planning/phases/219.7-raw-text-gap-audit/219.7-01-PLAN.md
#
# Step 1 pair each raw column with its coded counterpart (RAW_X with X; X_DESCRIPTION / _DESC / _TEXT with X; the explicit
#        map EXPLICIT_PAIRS below, used only when both columns exist). Raw columns left unpaired go on their own sheet.
# Step 2 per pair: rows, usable coded value, raw text present, gap rows (raw present and code not usable), patients with a gap,
#        by partner, over cohort patients and over all patients; conflict screen where both are present.
# Step 3 does the pipeline read the coded column / the raw column (text search of R/, excluding the report scripts).
# Step 4 pairs with gap rows for 11+ cohort patients where the pipeline reads the coded column and not the raw one:
#        the 50 most frequent raw values per partner (values carried by 11+ patients only). VALUE_EXCLUDE_RX columns: counts only.
#
# Inputs (pinned; paths and pinned TRUE/FALSE recorded on the KEY sheet; stop if missing)
#   R2197_GANTT_CSV  default output/gantt_episodes_180.csv   cohort = distinct patient_id (.planning/schemas/216_am_audit_schema_20261209.md)
#   R2197_DUCKDB     default CONFIG$cache$duckdb_path        read-only; every table and column is read from the catalogue at run time
#   R2197_CONFLICT_ALL  optional "1": also run the conflict screen over all patients (slower)
#
# Outputs
#   output/219_7_raw_text_gap_scan_<RUN_DATE>.xlsx   KEY first; counts 1-10 -> "<11"; no IDs, dates or ZIPs
#
# Run interactively on HiPerGator (fresh session):
#   module load R/4.5; R --no-save
#   source("R/219_7_raw_text_gap_scan.R", local = new.env(parent = globalenv()))
# ==============================================================================

suppressPackageStartupMessages({ library(dplyr); library(glue); library(tibble) })
source("R/00_config.R")
message("=== R/219.7: raw text gap scan (read-only) ===")
RUN_DATE <- Sys.getenv("RUN_DATE", format(Sys.Date(), "%Y%m%d"))
T0 <- Sys.time()
tick <- function(what) message(glue("[219.7] {what}: elapsed {round(as.numeric(difftime(Sys.time(), T0, units = 'secs')))} s"))
pin <- function(env, default) { v <- Sys.getenv(env, ""); list(env = env, path = if (nzchar(v)) v else default, pinned = nzchar(v)) }
p_gantt <- pin("R2197_GANTT_CSV", here::here("output", "gantt_episodes_180.csv"))
p_db    <- pin("R2197_DUCKDB", CONFIG$cache$duckdb_path)
CONFLICT_ALL <- identical(Sys.getenv("R2197_CONFLICT_ALL", ""), "1")
for (p in list(p_gantt, p_db)) {
  message(glue("[219.7] pin {p$env}: {p$path} (pinned = {p$pinned})"))
  if (!file.exists(p$path)) stop("[R219.7] input missing (", p$env, "): ", p$path)
}

# ---- explicit pair map (printed on the KEY sheet) -----------------------------------------------------------------------------
# Used only when both columns exist in the table at run time. Pairs that line up by name (RAW_X with X) need no entry.
EXPLICIT_PAIRS <- tibble::tribble(
  ~table,         ~raw,                       ~coded,                ~note,
  "MED_ADMIN",    "RAW_MEDADMIN_MED_NAME",    "MEDADMIN_CODE",       "raw medication name against the code (type MEDADMIN_TYPE)",
  "PRESCRIBING",  "RAW_RX_MED_NAME",          "RXNORM_CUI",          "raw medication name against the RxNorm code",
  "DISPENSING",   "RAW_DISPENSE_MED_NAME",    "NDC",                 "raw dispensed medication name against the NDC",
  "ENCOUNTER",    "RAW_PAYER_NAME_PRIMARY",   "PAYER_TYPE_PRIMARY",  "raw payer name against the payer type",
  "ENCOUNTER",    "RAW_PAYER_NAME_SECONDARY", "PAYER_TYPE_SECONDARY","raw payer name against the payer type",
  "ENCOUNTER",    "RAW_PAYER_ID_PRIMARY",     "PAYER_TYPE_PRIMARY",  "raw payer identifier against the payer type (counts only: identifier)",
  "ENCOUNTER",    "RAW_PAYER_ID_SECONDARY",   "PAYER_TYPE_SECONDARY","raw payer identifier against the payer type (counts only: identifier)",
  "LAB_RESULT_CM","RAW_LAB_NAME",             "LAB_LOINC",           "raw lab name against LOINC",
  "LAB_RESULT_CM","RAW_LAB_CODE",             "LAB_LOINC",           "raw lab code against LOINC",
  "LAB_RESULT_CM","RAW_RESULT",               "RESULT_NUM",          "raw result against the numeric result (counts only: result)",
  "TUMOR_REGISTRY1","HISTOLOGICAL_TYPE_DESCRIPTION", "HISTOLOGICAL_TYPE", "histology text against the histology code",
  "TUMOR_REGISTRY2","HISTOLOGICAL_TYPE_DESCRIPTION", "HISTOLOGICAL_TYPE", "histology text against the histology code",
  "TUMOR_REGISTRY3","HISTOLOGICAL_TYPE_DESCRIPTION", "HISTOLOGICAL_TYPE", "histology text against the histology code")
# Type column and the types the project recognises (R/26 get_chemo_hits and the PX / DX branches; R/01 CONDITION_TYPE note)
TYPE_MAP <- tibble::tribble(
  ~table,       ~coded,          ~type,            ~recognised,
  "MED_ADMIN",  "MEDADMIN_CODE", "MEDADMIN_TYPE",  "RX,ND",
  "PROCEDURES", "PX",            "PX_TYPE",        "CH,09,10,RE",
  "DIAGNOSIS",  "DX",            "DX_TYPE",        "09,10",
  "CONDITION",  "CONDITION",     "CONDITION_TYPE", "09,10")
# Pairs that must be covered by name (brief am_T): table pattern, topic. Coverage is reported on the QC sheet.
MUST_COVER <- tibble::tribble(
  ~topic,                                          ~table_rx,        ~raw,                      ~coded,
  "PRESCRIBING raw medication name vs RxNorm",     "^PRESCRIBING$",  "RAW_RX_MED_NAME",         "RXNORM_CUI",
  "DISPENSING raw fields vs NDC (raw NDC)",        "^DISPENSING$",   "RAW_NDC",                 "NDC",
  "DISPENSING raw fields vs NDC (raw name)",       "^DISPENSING$",   "RAW_DISPENSE_MED_NAME",   "NDC",
  "PROCEDURES raw text vs PX",                     "^PROCEDURES$",   "RAW_PX",                  "PX",
  "PROCEDURES raw type vs PX_TYPE",                "^PROCEDURES$",   "RAW_PX_TYPE",             "PX_TYPE",
  "DIAGNOSIS raw text vs DX",                      "^DIAGNOSIS$",    "RAW_DX",                  "DX",
  "DIAGNOSIS raw type vs DX_TYPE",                 "^DIAGNOSIS$",    "RAW_DX_TYPE",             "DX_TYPE",
  "CONDITION raw text vs CONDITION",               "^CONDITION$",    "RAW_CONDITION",           "CONDITION",
  "CONDITION raw type vs CONDITION_TYPE",          "^CONDITION$",    "RAW_CONDITION_TYPE",      "CONDITION_TYPE",
  "ENCOUNTER raw payer name vs payer type",        "^ENCOUNTER$",    "RAW_PAYER_NAME_PRIMARY",  "PAYER_TYPE_PRIMARY",
  "ENCOUNTER raw encounter type vs ENC_TYPE",      "^ENCOUNTER$",    "RAW_ENC_TYPE",            "ENC_TYPE",
  "LAB_RESULT_CM raw lab name vs LOINC",           "^LAB_RESULT",    "RAW_LAB_NAME",            "LAB_LOINC",
  "DEMOGRAPHIC raw sex vs SEX",                    "^DEMOGRAPHIC$",  "RAW_SEX",                 "SEX",
  "DEMOGRAPHIC raw race vs RACE",                  "^DEMOGRAPHIC$",  "RAW_RACE",                "RACE",
  "DEMOGRAPHIC raw Hispanic vs HISPANIC",          "^DEMOGRAPHIC$",  "RAW_HISPANIC",            "HISPANIC")
TABLE_TOPICS <- c(PRESCRIBING = "^PRESCRIBING$", DISPENSING = "^DISPENSING$", PROCEDURES = "^PROCEDURES$", DIAGNOSIS = "^DIAGNOSIS$",
                  CONDITION = "^CONDITION$", ENCOUNTER = "^ENCOUNTER$", LAB_RESULT_CM = "^LAB_RESULT", DEMOGRAPHIC = "^DEMOGRAPHIC$", DEATH = "^DEATH$")
# files whose text does not count as "the pipeline reads this column" (reports, smoke test, one-off tools)
SCAN_EXCLUDE_RX <- "(^|/)(219_[0-9]+_|88_smoke|tools/)"
CONFLICT_RAW_MIN <- 50L        # a code with this many distinct raw texts is the diluent pattern, generalised

# ---- cohort and catalogue; one read-only connection, opened and closed in one block ---------------------------------------------------
gantt <- vroom::vroom(p_gantt$path, delim = ",", col_types = vroom::cols(.default = "c"), show_col_types = FALSE)
if (!"patient_id" %in% names(gantt)) stop("[R219.7] gantt_episodes_180.csv lacks column patient_id. Available: ", paste(names(gantt), collapse = ", "))
cohort_ids <- unique(gantt$patient_id)
message(glue("[219.7] cohort (gantt_episodes_180): {length(cohort_ids)} distinct patient_id"))

q <- function(sql) DBI::dbGetQuery(pcornet_con, sql)
qi <- function(x) paste0("\"", x, "\"")
n_vals <- function(n) paste0(formatC(as.numeric(n), format = "d", big.mark = ","), " values")
pair_sql <- function(tb, raw, coded, type, recog, has_id, has_src) {
  rp <- rg_sql_raw_present(raw); cu <- rg_sql_code_usable(coded, type, recog)
  pid  <- if (has_id) "CAST(t.\"ID\" AS VARCHAR)" else "CAST(NULL AS VARCHAR)"
  part <- if (has_src) "COALESCE(NULLIF(TRIM(CAST(t.\"SOURCE\" AS VARCHAR)), ''), '(blank)')" else "'(no SOURCE column)'"
  join <- if (has_id) "LEFT JOIN u2197_cohort c ON c.ID = CAST(t.\"ID\" AS VARCHAR)" else ""
  coh  <- if (has_id) "CASE WHEN c.ID IS NOT NULL THEN 1 ELSE 0 END" else "0"
  list(inner = glue("SELECT {pid} AS pid, {part} AS p, CASE WHEN {rp} THEN 1 ELSE 0 END AS rp, CASE WHEN {cu} THEN 1 ELSE 0 END AS cu, ",
                    "{coh} AS coh FROM {qi(tb)} t {join}"),
       raw_present = rp, code_usable = cu)
}

cat_df <- NULL; res <- list(); conf <- list(); topv <- list(); unp_counts <- list()
table_elapsed <- list()
open_pcornet_con(db_path = p_db$path)
tryCatch({
  duckdb::duckdb_register(pcornet_con, "u2197_cohort", tibble(ID = cohort_ids))
  cat_df <- q("SELECT table_catalog, table_name, column_name FROM information_schema.columns WHERE table_schema = 'main' ORDER BY table_name, ordinal_position")
  cat_df <- cat_df[!cat_df$table_catalog %in% c("temp", "system") & cat_df$table_name != "TUMOR_REGISTRY_ALL" &
                     !grepl("^u2197_", cat_df$table_name), , drop = FALSE]
  cols <- data.frame(table = cat_df$table_name, column = toupper(cat_df$column_name), actual = cat_df$column_name, stringsAsFactors = FALSE)
  message(glue("[219.7] catalogue: {length(unique(cols$table))} tables, {nrow(cols)} columns"))
  pr <- rg_pair_columns(transmute(cols, table, column), as.data.frame(EXPLICIT_PAIRS), as.data.frame(TYPE_MAP))
  pairs <- pr$pairs; unpaired <- pr$unpaired
  message(glue("[219.7] pairs: {nrow(pairs)}; raw columns left unpaired: {nrow(unpaired)}"))
  act <- function(tb, col) { a <- cols$actual[cols$table == tb & cols$column == col]; if (length(a)) a[1] else NA_character_ }
  tabs <- unique(pairs$table)
  for (tb in unique(c(pairs$table, unpaired$table))) {
    t1 <- Sys.time()
    has_id <- "ID" %in% cols$column[cols$table == tb]; has_src <- "SOURCE" %in% cols$column[cols$table == tb]
    idc <- if (has_id) act(tb, "ID") else NA
    for (k in which(pairs$table == tb)) {
      rw <- act(tb, pairs$raw[k]); cd <- act(tb, pairs$coded[k]); ty <- if (is.na(pairs$type[k])) NA_character_ else act(tb, pairs$type[k])
      rc <- if (is.na(pairs$recognised[k])) NULL else strsplit(pairs$recognised[k], ",")[[1]]
      sp <- pair_sql(tb, rw, cd, ty, rc, has_id, has_src)
      gap <- "CASE WHEN rp = 1 AND cu = 0 THEN 1 ELSE 0 END"
      agg <- function(suffix, flt) {
        f <- if (nzchar(flt)) paste0(" FILTER (WHERE ", flt, ")") else ""
        glue("COUNT(*){f} AS rows_{suffix}, SUM(cu){f} AS usable_{suffix}, SUM(rp){f} AS raw_{suffix}, SUM({gap}){f} AS gap_{suffix}, ",
             "COUNT(DISTINCT pid){f} AS pat_{suffix}, COUNT(DISTINCT CASE WHEN {gap} = 1 THEN pid END){f} AS gappat_{suffix}")
      }
      r <- q(glue("SELECT GROUPING(p) AS g, p AS partner, {agg('all', '')}, {agg('coh', 'coh = 1')} FROM ({sp$inner}) x ",
                  "GROUP BY GROUPING SETS ((), (p))"))
      r$table <- tb; r$raw <- pairs$raw[k]; r$coded <- pairs$coded[k]
      res[[length(res) + 1L]] <- r
      # conflict screen: rows where raw text is present and the code is usable
      for (scope in c("cohort", if (CONFLICT_ALL) "all patients")) {
        if (!rg_value_listing_allowed(pairs$raw[k])) next      # result and identifier class columns are counted, not screened
        if (scope == "cohort" && !has_id) next
        j <- if (scope == "cohort") glue("JOIN u2197_cohort c ON c.ID = CAST(t.\"ID\" AS VARCHAR)") else ""
        base <- glue("SELECT NULLIF(TRIM(CAST(t.{qi(rw)} AS VARCHAR)), '') AS r, NULLIF(TRIM(CAST(t.{qi(cd)} AS VARCHAR)), '') AS c ",
                     "FROM {qi(tb)} t {j} WHERE {sp$raw_present} AND {sp$code_usable}")
        a <- q(glue("SELECT COUNT(*) AS codes, SUM(n) AS rows_both, SUM(CASE WHEN nr >= {CONFLICT_RAW_MIN} THEN n ELSE 0 END) AS rows_heavy, ",
                    "SUM(CASE WHEN nr >= {CONFLICT_RAW_MIN} THEN 1 ELSE 0 END) AS codes_heavy, MAX(nr) AS max_raw, MEDIAN(nr) AS med_raw ",
                    "FROM (SELECT c, COUNT(*) AS n, COUNT(DISTINCT r) AS nr FROM ({base}) y GROUP BY c) z"))
        b <- q(glue("SELECT COUNT(*) AS raws, SUM(CASE WHEN nc > 1 THEN 1 ELSE 0 END) AS raws_multi, MAX(nc) AS max_codes ",
                    "FROM (SELECT r, COUNT(DISTINCT c) AS nc FROM ({base}) y GROUP BY r) z"))
        conf[[length(conf) + 1L]] <- cbind(table = tb, raw = pairs$raw[k], coded = pairs$coded[k], scope = scope, a, b, stringsAsFactors = FALSE)
      }
    }
    # raw columns left unpaired: counts only (never values)
    for (cn in unpaired$raw[unpaired$table == tb]) {
      rw <- act(tb, cn); rp <- rg_sql_raw_present(rw)
      join <- if (has_id) "LEFT JOIN u2197_cohort c ON c.ID = CAST(t.\"ID\" AS VARCHAR)" else ""
      pid <- if (has_id) "CAST(t.\"ID\" AS VARCHAR)" else "CAST(NULL AS VARCHAR)"
      cohf <- if (has_id) "c.ID IS NOT NULL" else "FALSE"
      u <- q(glue("SELECT COUNT(*) AS rows_all, COUNT(*) FILTER (WHERE {rp}) AS present_all, ",
                  "COUNT(*) FILTER (WHERE {cohf} AND {rp}) AS present_coh, COUNT(DISTINCT {pid}) FILTER (WHERE {cohf} AND {rp}) AS patients_coh ",
                  "FROM {qi(tb)} t {join}"))
      unp_counts[[length(unp_counts) + 1L]] <- cbind(table = tb, raw = cn, u, stringsAsFactors = FALSE)
    }
    table_elapsed[[tb]] <- as.numeric(difftime(Sys.time(), t1, units = "secs"))
    message(glue("[219.7] table {tb}: {sum(pairs$table == tb)} pair(s), {sum(unpaired$table == tb)} unpaired; {round(table_elapsed[[tb]])} s"))
  }
  tick("step 2 pair measures and conflict screens")
  RES <- bind_rows(res)
  # step 3 happens in R (below) before step 4 needs its result, so the value queries run after it inside the same connection
  # ---- step 3: does the pipeline read the column? ---------------------------------------------------------------------------------
  rfiles <- list.files("R", pattern = "[.]R$", recursive = TRUE, full.names = FALSE)
  rfiles <- rfiles[!grepl(SCAN_EXCLUDE_RX, rfiles)]
  lines <- unlist(lapply(rfiles, function(f) sub("#.*$", "", readLines(file.path("R", f), warn = FALSE, encoding = "UTF-8"))), use.names = FALSE)
  owner <- rep(rfiles, vapply(rfiles, function(f) length(readLines(file.path("R", f), warn = FALSE, encoding = "UTF-8")), integer(1)))
  stopifnot("[R219.7] line and owner vectors must align" = length(lines) == length(owner))
  reads <- function(col) {
    hit <- grepl(paste0("(^|[^A-Za-z0-9_])", col, "($|[^A-Za-z0-9_])"), lines, perl = TRUE)
    f <- unique(owner[hit]); list(yes = length(f) > 0L, files = paste(head(f, 3), collapse = "; "), n_files = length(f))
  }
  ucols <- unique(c(pairs$coded, pairs$raw)); rd <- setNames(lapply(ucols, reads), ucols)
  tick(glue("step 3 text search of {length(rfiles)} R files"))

  # ---- step 4 ----------------------------------------------------------------------------------------------------------------------------
  tot <- RES[RES$g == 1, ]
  for (k in seq_len(nrow(pairs))) {
    tb <- pairs$table[k]; rwn <- pairs$raw[k]; cdn <- pairs$coded[k]
    tt <- tot[tot$table == tb & tot$raw == rwn & tot$coded == cdn, ]
    if (!nrow(tt) || is.na(tt$gappat_coh) || tt$gappat_coh < 11) next
    if (!(rd[[cdn]]$yes && !rd[[rwn]]$yes)) next
    if (!rg_value_listing_allowed(rwn)) next
    has_id <- "ID" %in% cols$column[cols$table == tb]; has_src <- "SOURCE" %in% cols$column[cols$table == tb]
    if (!has_id) next
    rw <- act(tb, rwn); cd <- act(tb, cdn); ty <- if (is.na(pairs$type[k])) NA_character_ else act(tb, pairs$type[k])
    rc <- if (is.na(pairs$recognised[k])) NULL else strsplit(pairs$recognised[k], ",")[[1]]
    sp <- pair_sql(tb, rw, cd, ty, rc, has_id, has_src)
    part_expr <- if (has_src) "COALESCE(NULLIF(TRIM(CAST(t.\"SOURCE\" AS VARCHAR)), ''), '(blank)')" else "'(no SOURCE column)'"
    # values are filtered in the database: only values carried by 11+ patients ever reach R
    vq <- glue("SELECT p AS partner, v AS value, n AS rows, np AS patients FROM (",
               "SELECT p, v, COUNT(*) AS n, COUNT(DISTINCT pid) AS np, ROW_NUMBER() OVER (PARTITION BY p ORDER BY COUNT(*) DESC) AS rn FROM (",
               "SELECT {part_expr} AS p, ",
               "CAST(t.\"ID\" AS VARCHAR) AS pid, NULLIF(TRIM(CAST(t.{qi(rw)} AS VARCHAR)), '') AS v ",
               "FROM {qi(tb)} t JOIN u2197_cohort c ON c.ID = CAST(t.\"ID\" AS VARCHAR) ",
               "WHERE {sp$raw_present} AND NOT {sp$code_usable}) y GROUP BY p, v HAVING COUNT(DISTINCT pid) >= 11) w WHERE rn <= 50")
    vv <- q(vq)
    if (nrow(vv)) topv[[length(topv) + 1L]] <- cbind(table = tb, raw = rwn, coded = cdn, vv, stringsAsFactors = FALSE)
  }
  tick("step 4 top raw values")
}, finally = {
  try(duckdb::duckdb_unregister(pcornet_con, "u2197_cohort"), silent = TRUE)
  close_pcornet_con()
})
tick("database section closed")

# ---- sheets ------------------------------------------------------------------------------------------------------------------------------
rd_files <- function(col) rd[[col]]$files
tot <- RES[RES$g == 1, ]
A <- pairs |>
  left_join(select(tot, table, raw, coded, rows_all, usable_all, raw_all, gap_all, pat_all, gappat_all,
                   rows_coh, usable_coh, raw_coh, gap_coh, pat_coh, gappat_coh), by = c("table", "raw", "coded"))
stopifnot("[R219.7] one total row per pair expected" = nrow(A) == nrow(pairs))
A$reads_coded <- vapply(A$coded, function(cn) rd[[cn]]$yes, logical(1))
A$reads_raw   <- vapply(A$raw,   function(cn) rd[[cn]]$yes, logical(1))
A$coded_files <- vapply(A$coded, rd_files, character(1)); A$raw_files <- vapply(A$raw, rd_files, character(1))
A$depends <- A$reads_coded
gp <- ifelse(is.na(A$gappat_coh), 0, A$gappat_coh)
A$priority <- ifelse(A$depends & gp >= 11, ifelse(A$reads_raw, "pipeline reads both: check", "HIGH: reads coded, not raw"),
              ifelse(A$depends, "pipeline reads coded; fewer than 11 cohort patients with a gap",
                     "LOW: pipeline does not read the coded column"))
A <- A[order(-A$depends, -ifelse(is.na(A$gappat_coh), -1, A$gappat_coh), -ifelse(is.na(A$gap_coh), -1, A$gap_coh)), ]
yn <- function(v) ifelse(v, "yes", "no")
sheet_A <- tibble(
  table = A$table, `raw column` = A$raw, `coded column` = A$coded, `type column` = ifelse(is.na(A$type), "", A$type),
  `recognised types` = ifelse(is.na(A$recognised), "", A$recognised), `paired by` = A$how,
  `rows (all patients)` = supp_cell(A$rows_all), `rows (cohort)` = supp_cell(A$rows_coh),
  `coded value usable (cohort)` = rg_pct(A$usable_coh, A$rows_coh), `raw text present (cohort)` = rg_pct(A$raw_coh, A$rows_coh),
  `gap rows (cohort)` = supp_cell(A$gap_coh), `patients with a gap row (cohort)` = supp_cell(A$gappat_coh),
  `gap rows (all patients)` = supp_cell(A$gap_all), `patients with a gap row (all patients)` = supp_cell(A$gappat_all),
  `pipeline reads the coded column` = ifelse(A$reads_coded, paste0("yes (", A$coded_files, ")"), "no"),
  `pipeline reads the raw column` = ifelse(A$reads_raw, paste0("yes (", A$raw_files, ")"), "no"),
  priority = A$priority,
  `value listing` = ifelse(rg_value_listing_allowed(A$raw), "values may be listed (11+ patients)",
                           "counts only (result, note, name, address or identifier class)"))

# B: by partner (gap rows partition the total: complementary suppression across partners within a pair)
P <- RES[RES$g == 0, ]
sheet_B <- P |> transmute(table, rawc = raw, codedc = coded, partner, rows_coh, gap_coh, rows_all, gap_all, gappat_coh, gappat_all) |>
  arrange(table, rawc, codedc, partner)
sheet_B$.k <- paste(sheet_B$table, sheet_B$rawc, sheet_B$codedc)
for (cc in c("rows_coh", "gap_coh", "rows_all", "gap_all")) sheet_B[[paste0(cc, "_d")]] <- NA_character_
for (kk in unique(sheet_B$.k)) {
  ix <- which(sheet_B$.k == kk)
  for (cc in c("rows_coh", "gap_coh", "rows_all", "gap_all")) {
    v <- sheet_B[[cc]][ix]; v[is.na(v)] <- 0
    sheet_B[[paste0(cc, "_d")]][ix] <- suppress_cells_complementary(v)
  }
}
sheet_B <- sheet_B |> transmute(table, `raw column` = rawc, `coded column` = codedc, partner,
  `rows (cohort)` = rows_coh_d, `gap rows (cohort)` = gap_coh_d, `patients with a gap row (cohort)` = supp_cell(gappat_coh),
  `rows (all patients)` = rows_all_d, `gap rows (all patients)` = gap_all_d, `patients with a gap row (all patients)` = supp_cell(gappat_all))

# C: conflict screen
CF <- if (length(conf)) bind_rows(conf) else NULL
sheet_C <- if (!is.null(CF)) {
  tibble(table = CF$table, `raw column` = CF$raw, `coded column` = CF$coded, scope = CF$scope,
         `rows with raw text and a usable code` = supp_cell(CF$rows_both),
         `distinct codes` = n_vals(CF$codes), `codes with 50+ distinct raw texts` = n_vals(CF$codes_heavy),
         `share of rows held by those codes` = rg_pct(CF$rows_heavy, CF$rows_both),
         `most raw texts for one code` = n_vals(CF$max_raw), `median raw texts per code` = sprintf("%.1f", CF$med_raw),
         `distinct raw texts` = n_vals(CF$raws), `raw texts with 2+ codes` = n_vals(CF$raws_multi),
         `most codes for one raw text` = n_vals(CF$max_codes)) |> arrange(table, `raw column`, scope)
} else tibble(note = "no pair qualified for the conflict screen")

# D: top raw values
TV <- if (length(topv)) bind_rows(topv) else NULL
sheet_D <- if (!is.null(TV)) {
  tibble(table = TV$table, `raw column` = TV$raw, `coded column` = TV$coded, partner = TV$partner,
         value = TV$value, rows = supp_cell(TV$rows), patients = supp_cell(TV$patients)) |>
    arrange(table, `raw column`, partner, desc(as.numeric(gsub(",", "", rows))))
} else tibble(note = "no pair has gap rows for 11 or more cohort patients where the pipeline reads the coded column and not the raw one")

# E: unpaired raw columns (counts only; no values)
UC <- if (length(unp_counts)) bind_rows(unp_counts) else NULL
sheet_E <- if (!is.null(UC)) {
  stopifnot("[R219.7] unpaired count must not exceed rows" = all(UC$present_all <= UC$rows_all))
  tibble(table = UC$table, `raw column` = UC$raw, `rows (all patients)` = supp_cell(UC$rows_all),
         `rows with text (all patients)` = supp_cell(UC$present_all), `rows with text (cohort)` = supp_cell(UC$present_coh),
         `patients with text (cohort)` = supp_cell(UC$patients_coh),
         `pipeline reads the column` = vapply(UC$raw, function(cn)
           if (any(grepl(paste0("(^|[^A-Za-z0-9_])", cn, "($|[^A-Za-z0-9_])"), lines, perl = TRUE))) "yes" else "no", character(1)),
         `value listing` = "counts only (never listed on this sheet)") |> arrange(table, `raw column`)
} else tibble(note = "every raw column was paired; none is left unpaired")

# ---- QC ------------------------------------------------------------------------------------------------------------------------------------------------
qc <- list(); add_qc <- function(check, result, detail = "") qc[[length(qc) + 1L]] <<- tibble(check = check, result = result, detail = as.character(detail))
ok_all <- all(A$gap_all <= A$raw_all & A$gap_all <= A$rows_all & A$usable_all <= A$rows_all, na.rm = TRUE) &&
  all(A$gap_coh <= A$gap_all & A$rows_coh <= A$rows_all, na.rm = TRUE)
add_qc("gap rows never exceed raw-present or total rows; cohort never exceeds all patients (every pair)", if (ok_all) "pass" else "FAIL")
add_qc("partner rows sum to the total rows (every pair, all patients)",
       if (all(vapply(seq_len(nrow(pairs)), function(i) {
         t <- RES[RES$table == pairs$table[i] & RES$raw == pairs$raw[i] & RES$coded == pairs$coded[i], ]
         sum(t$rows_all[t$g == 0]) == t$rows_all[t$g == 1] }, logical(1)))) "pass" else "FAIL")
add_qc("catalogue tables scanned", "info", glue("{length(unique(cols$table))} tables, {nrow(pairs)} pairs, {nrow(unpaired)} unpaired raw columns"))
em_missing <- EXPLICIT_PAIRS[!paste(EXPLICIT_PAIRS$table, EXPLICIT_PAIRS$raw, EXPLICIT_PAIRS$coded) %in% paste(pairs$table, pairs$raw, pairs$coded), ]
add_qc("explicit map entries not found in this database (not an error: the map is used only when both columns exist)", "info",
       if (nrow(em_missing)) paste(paste(em_missing$table, em_missing$raw), collapse = "; ") else "none")
cov <- bind_rows(lapply(seq_len(nrow(MUST_COVER)), function(i) {
  tbs <- unique(cols$table[grepl(MUST_COVER$table_rx[i], cols$table)])
  if (!length(tbs)) return(tibble(topic = MUST_COVER$topic[i], status = "table not in this database", tables = ""))
  hit <- any(pairs$table %in% tbs & pairs$raw == MUST_COVER$raw[i] & pairs$coded == MUST_COVER$coded[i])
  have_raw <- any(cols$table %in% tbs & cols$column == MUST_COVER$raw[i])
  tibble(topic = MUST_COVER$topic[i],
         status = if (hit) "pair measured" else if (have_raw) "raw column present, not paired (see sheet E)" else "column not in this table",
         tables = paste(tbs, collapse = ", "))
}))
tcov <- bind_rows(lapply(names(TABLE_TOPICS), function(nm) {
  tbs <- unique(cols$table[grepl(TABLE_TOPICS[[nm]], cols$table)])
  if (!length(tbs)) return(tibble(table = nm, `in this database` = "no", `raw columns` = "", `pairs measured` = "", `unpaired raw columns` = ""))
  tibble(table = nm, `in this database` = paste(tbs, collapse = ", "),
         `raw columns` = paste(unique(c(pairs$raw[pairs$table %in% tbs], unpaired$raw[unpaired$table %in% tbs])), collapse = ", "),
         `pairs measured` = paste0(sum(pairs$table %in% tbs), " pairs"), `unpaired raw columns` = paste0(sum(unpaired$table %in% tbs), " columns"))
}))
qc_df <- bind_rows(qc); stopifnot("[R219.7] a QC invariant failed" = !any(qc_df$result == "FAIL"))
sheet_QC <- list(`Checks` = qc_df, `Named coverage required by the brief` = cov, `Coverage by table (brief names)` = tcov,
                 `Elapsed seconds per table` = tibble(table = names(table_elapsed), `elapsed (s)` = paste0(round(unlist(table_elapsed)), " s")))

# ---- KEY --------------------------------------------------------------------------------------------------------------------------------------------
key <- tibble(
  item = c("script", "run date", "purpose", "pin: gantt episodes csv (cohort)", "pin: DuckDB", "cohort and tables", "explicit pair map",
           "pairing rules", "type columns and recognised types", "usable coded value", "raw text present", "gap row", "conflict screen",
           "pipeline reads (step 3)", "value listing exclusion rule (step 4)", "priority", "partner column", "suppression",
           "temporary view", "local-run note", "colours"),
  value = c("R/219_7_raw_text_gap_scan.R (helpers R/utils/utils_raw_text_gap.R)", RUN_DATE,
            "Phase 219.7 task 2. Read-only scan of raw / free-text columns against their coded counterparts in every table of the catalogue. No pipeline behaviour is changed.",
            glue("{p_gantt$path}; pinned = {p_gantt$pinned}"), glue("{p_db$path}; pinned = {p_db$pinned}; opened read-only"),
            glue("distinct patient_id in the pinned gantt_episodes_180.csv ({length(cohort_ids)} patients); tables and columns read from information_schema.columns (main schema, no hard-coded table list)"),
            paste(paste0(EXPLICIT_PAIRS$table, ": ", EXPLICIT_PAIRS$raw, " -> ", EXPLICIT_PAIRS$coded, " (", EXPLICIT_PAIRS$note, ")"), collapse = " || "),
            "raw column = name starts with RAW_ or ends with _DESCRIPTION, _DESC or _TEXT. RAW_X pairs with X; X_DESCRIPTION / X_DESC / X_TEXT pair with X; else the explicit map; else the column is listed on sheet E",
            paste(paste0(TYPE_MAP$table, ": ", TYPE_MAP$coded, " with ", TYPE_MAP$type, " in {", TYPE_MAP$recognised, "}"), collapse = " || "),
            "not empty, not NI / UN / OT and, where a type column exists, of a recognised type (the sets above come from the type tests in R/26 and R/01)",
            "not empty and not NI / UN / OT",
            "raw text present and the coded value not usable",
            glue("cohort scope only unless R2197_CONFLICT_ALL=1 (this run: {if (CONFLICT_ALL) 'cohort and all patients' else 'cohort'}); rows where both raw text and a usable code are present: distinct raw texts per code, distinct codes per raw text, share of rows held by codes with {CONFLICT_RAW_MIN}+ distinct raw texts (the diluent pattern generalised). A screen, not an error. Result and identifier class columns are not screened"),
            glue("word-boundary text match of the column name in R/**/*.R after removing # comments; files excluded: {SCAN_EXCLUDE_RX}. Short names (DX, PX, SEX, CONDITION) can match unrelated words: 'yes' means the name occurs, not proof of a read"),
            glue("values are never listed from columns whose name matches: {RG_EXCLUDE_RX}. Those columns are counted only. Listed values are filtered in the database to those carried by 11+ patients, 50 per partner"),
            "HIGH = pipeline reads the coded column, not the raw one, and 11+ cohort patients have a gap row. LOW = the pipeline does not read the coded column",
            "SOURCE where the table has it; '(no SOURCE column)' otherwise",
            "counts 1-10 print <11; gap rows by partner use complementary suppression within a pair (a hidden cell also hides the smallest other positive cell, printed 'suppressed'); percentages only when numerator, denominator and their difference are 11+; 'distinct codes / raw texts' are counts of values, not of patients or events",
            "TUMOR_REGISTRY_ALL (temporary view over TUMOR_REGISTRY1-3) is skipped to avoid double counting; the three base tables are scanned",
            "a local run on the test fixtures only exercises the code path; local numbers mean nothing",
            "UF blue #0021A5 headers, orange #FA4616 KEY header, Arial"))
stopifnot("[R219.7] KEY item and value lengths differ" = length(key$item) == length(key$value))

sheets <- list(KEY = key, A_pairs = sheet_A, B_by_partner = sheet_B, C_conflict_screen = sheet_C, D_top_raw_values = sheet_D,
               E_unpaired_raw_columns = sheet_E, QC = sheet_QC)
disp <- unlist(lapply(sheets[-1], function(s) if (is.data.frame(s)) list(s) else s), recursive = FALSE)
disp <- lapply(disp, function(d) d[setdiff(names(d), "elapsed (s)")])
stopifnot("[R219.7] a numeric count of 1-10 reached an aggregate sheet" = !any(vapply(disp, rg_has_small_cell, logical(1))))
out_xlsx <- here::here("output", glue("219_7_raw_text_gap_scan_{RUN_DATE}.xlsx"))
rg_write_workbook(sheets, out_xlsx, tag = "[R219.7]")
message(glue("[219.7] workbook written: output/{basename(out_xlsx)} (sheets: {paste(names(sheets), collapse = ', ')})"))
tick("workbook written")

# ---- console: ten highest-ranked pairs (suppressed) ----------------------------------------------------------------------------------------
cat("[219.7] --- ten highest-ranked pairs (pipeline depends on the coded column, by cohort patients with a gap) ---\n")
print(as.data.frame(head(sheet_A[, c("table", "raw column", "coded column", "patients with a gap row (cohort)", "gap rows (cohort)", "priority")], 10)), row.names = FALSE)
message("[219.7] RAW TEXT GAP SCAN COMPLETE")
