# ==============================================================================
# 219_6_uncoded_admin_sizing.R -- Phase 219.6 stage 1: size the uncoded administration records
# ==============================================================================
# READ-ONLY. Counts MED_ADMIN rows that name a treatment drug but that the episode builder cannot match by code
# (R/utils/utils_treatment.R get_chemo_hits), and what adding them would change. No pipeline CSV/RDS is written,
# no config constant is changed, no flag is changed. Stage 2 (the fix) is decided from these numbers.
# Finding (why the rows are missed): .planning/phases/219.6-uncoded-admin/219.6-FINDING.md
#
# Inputs (pinned; paths and pinned TRUE/FALSE are recorded on the KEY sheet; stop if missing)
#   R2196_GANTT_CSV   default output/gantt_episodes_180.csv   cohort = distinct patient_id; ever_* flags; drug_names
#   R2196_DETAIL_CSV  default output/gantt_detail_180.csv     what the pipeline already captures
#   DuckDB (read-only, one connection opened and closed in one block): MED_ADMIN, PRESCRIBING, DISPENSING
#   Column names: patient_id, treatment_type, drug_names, ever_brentuximab/nivolumab/pembrolizumab
#     (.planning/schemas/216_am_audit_schema_20261209.md; R/142 EPISODES_SCHEMA), detail: patient_id, treatment_type,
#     treatment_date, drug_name (R/142 DETAIL_SCHEMA, not probed). MED_ADMIN / PRESCRIBING / DISPENSING columns are
#     resolved at run time against the live table (no probe on file); a missing required column stops the script.
#
# Outputs
#   output/219_6_uncoded_admin_<RUN_DATE>.xlsx            KEY first; counts 1-10 -> "<11"; no IDs, dates or ZIPs
#   output/internal/uncoded_admin_patients_<RUN_DATE>.csv patient-level counts behind sheet D (git-ignored)
#
# Run interactively on HiPerGator (fresh session):
#   module load R/4.5; R --no-save
#   source("R/219_6_uncoded_admin_sizing.R", local = new.env(parent = globalenv()))
# ==============================================================================

suppressPackageStartupMessages({ library(dplyr); library(glue); library(tibble) })
source("R/00_config.R")
message("=== R/219.6: uncoded administration records, sizing (read-only) ===")
RUN_DATE <- Sys.getenv("RUN_DATE", format(Sys.Date(), "%Y%m%d"))

pin <- function(env, default) { v <- Sys.getenv(env, ""); list(env = env, path = if (nzchar(v)) v else default, pinned = nzchar(v)) }
p_gantt  <- pin("R2196_GANTT_CSV",  here::here("output", "gantt_episodes_180.csv"))
p_detail <- pin("R2196_DETAIL_CSV", here::here("output", "gantt_detail_180.csv"))
for (p in list(p_gantt, p_detail)) {
  message(glue("[219.6] pin {p$env}: {p$path} (pinned = {p$pinned})"))
  if (!file.exists(p$path)) stop("[R219.6] input missing (", p$env, "): ", p$path)
}

# ---- names used (constants; sources above) --------------------------------------------------------------------------
G_COLS   <- c("patient_id", "treatment_type", "drug_names", "ever_brentuximab", "ever_nivolumab", "ever_pembrolizumab")
D_COLS   <- c("patient_id", "treatment_type", "treatment_date", "drug_name")
MA_REQ   <- c("ID", "SOURCE", "MEDADMIN_TYPE", "MEDADMIN_CODE", "MEDADMIN_START_DATE", "RAW_MEDADMIN_MED_NAME")
MA_DOSE  <- c("MEDADMIN_DOSE_ADMIN")                      # resolved if present; absence is reported, not assumed
STATUS_RX <- "STATUS|ACTION|STATE|CANCEL|GIVEN|HELD|DISCONT"   # status-like column NAMES, matched against the live column list
RX_NAME_COLS <- c("RAW_RX_MED_NAME", "RX_MED_NAME")         # as get_drug_exposure_ids()
DI_NAME_COLS <- c("RAW_DISPENSE_MED_NAME", "DISPENSE_MED_NAME")
THREE <- c(BRENTUXIMAB_LABEL, NIVOLUMAB_LABEL, PEMBROLIZUMAB_LABEL)
FLAG_OF <- c(setNames("ever_brentuximab", BRENTUXIMAB_LABEL), setNames("ever_nivolumab", NIVOLUMAB_LABEL),
             setNames("ever_pembrolizumab", PEMBROLIZUMAB_LABEL))
BACKGROUND <- c(setNames(180L, BRENTUXIMAB_LABEL), setNames(86L, NIVOLUMAB_LABEL), setNames(46L, PEMBROLIZUMAB_LABEL))
TX_TYPES <- DEATH_RULE_TREATMENT_TYPES
need_cols <- function(have, need, what) {
  miss <- setdiff(need, have)
  if (length(miss)) stop("[R219.6] ", what, " lacks column(s): ", paste(miss, collapse = ", "),
                         ". Available: ", paste(have, collapse = ", "))
}
isT <- function(x) toupper(trimws(as.character(x))) %in% c("TRUE", "T", "1")
as_day <- function(x) as.Date(substr(as.character(x), 1, 10))

# ---- Section 1: cohort and what the pipeline already captures ------------------------------------------------------
gantt <- vroom::vroom(p_gantt$path, col_types = vroom::cols(.default = "c"), show_col_types = FALSE)
need_cols(names(gantt), G_COLS, "gantt_episodes_180.csv")
detail <- vroom::vroom(p_detail$path, col_types = vroom::cols(.default = "c"), show_col_types = FALSE)
need_cols(names(detail), D_COLS, "gantt_detail_180.csv")
cohort_ids <- unique(gantt$patient_id)
message(glue("[219.6] cohort (gantt_episodes_180): {length(cohort_ids)} distinct patient_id; detail rows {nrow(detail)}"))

cur_all <- detail |>
  filter(patient_id %in% cohort_ids, treatment_type %in% TX_TYPES) |>
  transmute(ID = patient_id, treatment_type, date = as_day(treatment_date),
            canonical = canonicalize_drug_name(trimws(drug_name))) |>
  filter(!is.na(date))
cur_det <- filter(cur_all, !is.na(canonical) & nzchar(canonical))          # rows that identify a drug
treated_ids <- unique(cur_all$ID)
message(glue("[219.6] treatment detail rows in cohort: {nrow(cur_all)} ({length(treated_ids)} patients); ",
             "with a drug name: {nrow(cur_det)}"))

# ---- Section 2: sheet E needs the raw-search sources of the three flags (get_drug_exposure_ids opens/closes its own
#      connection because none is open) ------------------------------------------------------------------------------
has_drug_row <- function(drug) {
  lab <- tolower(IMMUNE_DRUG_DEFS[[drug]]$names)
  dn  <- tolower(ifelse(is.na(gantt$drug_names), "", gantt$drug_names))
  in_dn <- Reduce(`|`, lapply(lab, function(w) grepl(paste0("(^|[^a-z])", w), dn)))
  in_tt <- gantt$treatment_type == drug
  unique(gantt$patient_id[in_dn | in_tt])
}
flag_pts <- lapply(setNames(THREE, THREE), function(d) unique(gantt$patient_id[isT(gantt[[FLAG_OF[[d]]]])]))
no_row   <- lapply(setNames(THREE, THREE), function(d) setdiff(flag_pts[[d]], has_drug_row(d)))
src_tbl  <- get_drug_exposure_ids(unique(unlist(no_row)), defs = IMMUNE_DRUG_DEFS[THREE])
message(glue("[219.6] flagged without a Gantt row: ",
             paste(sprintf("%s %d", THREE, lengths(no_row)), collapse = "; ")))

# ---- Section 3: one read-only connection: MED_ADMIN, PRESCRIBING, DISPENSING for the cohort (joined in the database
#      through a registered ID table, never an IN list) -------------------------------------------------------------
pull_table <- function(tbl, cols_req, cols_opt) {
  f <- DBI::dbListFields(pcornet_con, tbl)
  fu <- toupper(f)
  need_cols(fu, cols_req, paste0("DuckDB table ", tbl))
  use <- unique(c(cols_req, intersect(cols_opt, fu)))
  sel <- paste0("t.\"", f[match(use, fu)], "\" AS ", use, collapse = ", ")
  DBI::dbGetQuery(pcornet_con, paste0("SELECT ", sel, " FROM ", tbl, " t JOIN u219_6_cohort c ON c.ID = t.ID"))
}
pick_first <- function(have, cands) { x <- intersect(cands, toupper(have)); if (length(x)) x[1] else NA_character_ }
ma_fields <- character(0); ma <- NULL; rx <- NULL; di <- NULL; rx_name_col <- di_name_col <- NA_character_
rx_has_src <- di_has_src <- TRUE
open_pcornet_con()
tryCatch({
  duckdb::duckdb_register(pcornet_con, "u219_6_cohort", tibble(ID = cohort_ids))
  ma_fields <- toupper(DBI::dbListFields(pcornet_con, "MED_ADMIN"))
  status_cols <- grep(STATUS_RX, ma_fields, value = TRUE)
  dose_col <- pick_first(ma_fields, MA_DOSE)
  ma <- pull_table("MED_ADMIN", MA_REQ, c(dose_col, status_cols))
  {
    rxf <- tryCatch(toupper(DBI::dbListFields(pcornet_con, "PRESCRIBING")), error = function(e) character(0))
    if (length(rxf)) {
      rx_name_col <- pick_first(rxf, RX_NAME_COLS); rx_has_src <- "SOURCE" %in% rxf
      if ("ID" %in% rxf && "RXNORM_CUI" %in% rxf && !is.na(rx_name_col))
        rx <- pull_table("PRESCRIBING", c("ID", "RXNORM_CUI", rx_name_col), if (rx_has_src) "SOURCE" else character(0))
    }
    dif <- tryCatch(toupper(DBI::dbListFields(pcornet_con, "DISPENSING")), error = function(e) character(0))
    if (length(dif)) {
      di_name_col <- pick_first(dif, DI_NAME_COLS); di_has_src <- "SOURCE" %in% dif
      if ("ID" %in% dif && "NDC" %in% dif && !is.na(di_name_col))
        di <- pull_table("DISPENSING", c("ID", "NDC", di_name_col), if (di_has_src) "SOURCE" else character(0))
    }
  }
}, finally = {
  try(duckdb::duckdb_unregister(pcornet_con, "u219_6_cohort"), silent = TRUE)
  close_pcornet_con()
})
message(glue("[219.6] MED_ADMIN rows for cohort: {nrow(ma)}; PRESCRIBING: {if (is.null(rx)) 'n/a' else nrow(rx)}; ",
             "DISPENSING: {if (is.null(di)) 'n/a' else nrow(di)}"))
names(ma) <- toupper(names(ma))

# ---- Section 4: name-identified rows, code status ---------------------------------------------------------------------
type_map <- ua_drug_type_map()
vocab    <- ua_name_vocab(type_map)
rxnorm_set <- unique(c(TREATMENT_CODES$chemo_rxnorm,
                       setdiff(TREATMENT_CODES$immunotherapy_rxnorm,
                               names(QUESTIONABLE_IMMUNO_CODES)[QUESTIONABLE_IMMUNO_CODES == "questionable-vitamin"])))
xwalk <- load_ndc_crosswalk()
message(glue("[219.6] drug type map: {nrow(type_map)} drugs; name vocabulary: {nrow(vocab)} terms; ",
             "listed RxNorm CUIs: {length(rxnorm_set)}; NDC crosswalk: {length(xwalk)}"))

nm <- ma |>
  mutate(canonical = ua_resolve_names(RAW_MEDADMIN_MED_NAME, vocab, type_map),
         partner = ifelse(is.na(SOURCE) | !nzchar(trimws(SOURCE)), "(blank)", trimws(SOURCE)),
         date = as_day(MEDADMIN_START_DATE)) |>
  filter(!is.na(canonical)) |>
  left_join(type_map, by = "canonical") |>
  mutate(status = ua_code_status(MEDADMIN_TYPE, MEDADMIN_CODE, rxnorm_set, xwalk),
         type_label = ifelse(is.na(MEDADMIN_TYPE) | !nzchar(trimws(MEDADMIN_TYPE)), "(blank)", toupper(trimws(MEDADMIN_TYPE))))
unc <- filter(nm, status != "usable code")
message(glue("[219.6] name-identified MED_ADMIN rows: {nrow(nm)} ({n_distinct(nm$ID)} patients); ",
             "uncoded: {nrow(unc)} ({n_distinct(unc$ID)} patients)"))

# ---- Section 5: already captured / new dose-dates ----------------------------------------------------------------------
unc_dd <- unc |> filter(!is.na(date)) |>
  distinct(ID, partner, canonical, treatment_type, date)
chk0 <- ua_already_captured(unc_dd, cur_det, 0L)
chk1 <- ua_already_captured(unc_dd, cur_det, 1L)
unc_dd$new0 <- !chk0; unc_dd$new1 <- !chk1
unc <- unc |> left_join(select(unc_dd, ID, partner, canonical, date, new0, new1) |> distinct(ID, partner, canonical, date, .keep_all = TRUE),
                        by = c("ID", "partner", "canonical", "date"))
message(glue("[219.6] uncoded dose-dates (distinct patient x partner x drug x date): {nrow(unc_dd)}; ",
             "new (same day): {sum(unc_dd$new0)}; new (+/- 1 day): {sum(unc_dd$new1)}"))

# ---- display helpers --------------------------------------------------------------------------------------------------
disp1 <- function(df, cols) { for (c in cols) df[[c]] <- supp_cell(df[[c]]); df }
npat <- function(x) dplyr::n_distinct(x)

# ---- Sheet A: partner x code type x code status; unlisted codes ----------------------------------------------------
sheet_A1 <- nm |> count(partner, `MEDADMIN_TYPE (as stored)` = type_label, `code status` = status, name = "rows") |>
  left_join(nm |> group_by(partner, `MEDADMIN_TYPE (as stored)` = type_label, `code status` = status) |>
              summarise(patients = npat(ID), .groups = "drop"),
            by = c("partner", "MEDADMIN_TYPE (as stored)", "code status")) |>
  arrange(partner, `MEDADMIN_TYPE (as stored)`, `code status`) |> disp1(c("rows", "patients"))
unl <- unc |> filter(status %in% UA_STATUS_LEVELS[3:4]) |>
  mutate(code = trimws(MEDADMIN_CODE)) |>
  group_by(code, `MEDADMIN_TYPE (as stored)` = type_label, drug = canonical, `treatment type` = treatment_type) |>
  summarise(rows = dplyr::n(), patients = npat(ID), .groups = "drop") |>
  arrange(desc(rows)) |> head(300) |> disp1(c("rows", "patients"))
sheet_A <- list(`Name-identified MED_ADMIN rows by partner, code type and code status` = sheet_A1,
                `Codes on uncoded rows that are not in the lists (code values are not patient data; top 300 by rows; for stage 2)` = unl)

# ---- Sheet B: by treatment type ----------------------------------------------------------------------------------------
B <- unc |> group_by(`treatment type` = treatment_type) |>
  summarise(`uncoded rows` = dplyr::n(), `patients with an uncoded row` = npat(ID), .groups = "drop") |>
  left_join(unc_dd |> group_by(`treatment type` = treatment_type) |>
              summarise(`new dose-dates (same day)` = sum(new0), `patients with a new dose-date (same day)` = npat(ID[new0]),
                        `new dose-dates (+/- 1 day)` = sum(new1), `patients with a new dose-date (+/- 1 day)` = npat(ID[new1]),
                        .groups = "drop"), by = "treatment type") |>
  mutate(across(where(is.numeric), ~ tidyr::replace_na(.x, 0))) |> arrange(`treatment type`)
cB <- setdiff(names(B), "treatment type")
sheet_B <- disp1(B, cB)

# ---- Sheet C: by drug --------------------------------------------------------------------------------------------------
cur_pts_drug <- cur_det |> group_by(canonical) |> summarise(n = npat(ID), .groups = "drop")
C <- unc |> group_by(drug = canonical, `treatment type` = treatment_type) |>
  summarise(`patients with an uncoded row` = npat(ID), `uncoded rows` = dplyr::n(), .groups = "drop") |>
  left_join(unc_dd |> group_by(drug = canonical) |>
              summarise(`new dose-dates (same day)` = sum(new0),
                        `patients with a new dose-date (same day)` = npat(ID[new0]), .groups = "drop"), by = "drug") |>
  left_join(rename(cur_pts_drug, drug = canonical, `patients with the drug in the Gantt today` = n), by = "drug") |>
  mutate(across(where(is.numeric), ~ tidyr::replace_na(.x, 0)))
newpt_drug <- unc_dd |> filter(new0) |> anti_join(distinct(cur_det, ID, canonical), by = c("ID", "canonical")) |>
  group_by(drug = canonical) |> summarise(`patients who would be new for the drug` = npat(ID), .groups = "drop")
C <- left_join(C, newpt_drug, by = "drug") |> mutate(`patients who would be new for the drug` = tidyr::replace_na(`patients who would be new for the drug`, 0L))
pool <- C$`patients with an uncoded row` < 11L
pooled <- NULL
if (any(pool)) {
  pids <- unc$ID[unc$canonical %in% C$drug[pool]]
  pn <- unc_dd |> filter(canonical %in% C$drug[pool])
  pooled <- tibble(drug = as.character(glue("(pooled: {sum(pool)} drugs with fewer than 11 patients with an uncoded row)")),
                   `treatment type` = "(various)",
                   `patients with an uncoded row` = npat(pids),
                   `uncoded rows` = sum(C$`uncoded rows`[pool]),
                   `new dose-dates (same day)` = sum(pn$new0),
                   `patients with a new dose-date (same day)` = npat(pn$ID[pn$new0]),
                   `patients with the drug in the Gantt today` = npat(cur_det$ID[cur_det$canonical %in% C$drug[pool]]),
                   `patients who would be new for the drug` = npat(pn$ID[pn$new0 & !paste(pn$ID, pn$canonical) %in% paste(cur_det$ID, cur_det$canonical)]))
}
C <- C[!pool, , drop = FALSE] |> arrange(desc(`patients with an uncoded row`))
C$`ABVD component` <- ifelse(C$drug %in% ABVD_COMPONENTS, "yes", "")
C$`own-label drug` <- ifelse(C$drug %in% THREE, "yes", "")
if (!is.null(pooled)) { pooled$`ABVD component` <- ""; pooled$`own-label drug` <- ""; C <- bind_rows(C, pooled) }
cC <- c("patients with the drug in the Gantt today", "patients with an uncoded row", "patients who would be new for the drug",
        "new dose-dates (same day)", "uncoded rows", "patients with a new dose-date (same day)")
sheet_C <- disp1(C, cC)[, c("drug", "treatment type", "ABVD component", "own-label drug", cC)]

# ---- Sheet D: patient effect (overall and by partner; same day and +/- 1 day) ---------------------------------------
eff_rows <- function(new_dd, cur, label_def, label_grp) {
  e <- ua_patient_effect(new_dd, cur, cohort_ids)
  bandc <- function(x, b) sum(!is.na(x) & as.character(ua_shift_band(x)) == b, na.rm = TRUE)
  tibble(definition = label_def, group = label_grp,
         `patients with a new dose-date` = nrow(e),
         `currently no treatment rows (untreated -> treated)` = sum(e$currently_untreated),
         `currently treated, gain a new treatment type` = sum(e$gains_new_type),
         `currently treated, gain a new drug within an existing type` = sum(e$gains_new_drug_in_type),
         `currently treated, new dose-dates only for drugs already on file` =
           sum(!e$currently_untreated & !e$gains_new_type & !e$gains_new_drug_in_type),
         `first treatment date earlier: under 30 days` = bandc(e$first_earlier_days, "under 30 days"),
         `first treatment date earlier: 30 to 180 days` = bandc(e$first_earlier_days, "30 to 180 days"),
         `first treatment date earlier: over 180 days` = bandc(e$first_earlier_days, "over 180 days"),
         `last treatment date later: under 30 days` = bandc(e$last_later_days, "under 30 days"),
         `last treatment date later: 30 to 180 days` = bandc(e$last_later_days, "30 to 180 days"),
         `last treatment date later: over 180 days` = bandc(e$last_later_days, "over 180 days")) |> list(e)
}
cur_for_effect <- cur_all |> mutate(canonical = ifelse(is.na(canonical) | !nzchar(canonical), NA_character_, canonical))
D_list <- list(); e_main <- NULL
for (def in c("new0", "new1")) {
  lab <- if (def == "new0") "same day" else "+/- 1 day"
  nd_all <- unc_dd |> filter(.data[[def]]) |> distinct(ID, canonical, treatment_type, date)
  r <- eff_rows(nd_all, cur_for_effect, lab, "all partners")
  D_list[[length(D_list) + 1L]] <- r[[1]]; if (def == "new0") e_main <- r[[2]]
  for (pt in sort(unique(unc_dd$partner))) {
    nd_p <- unc_dd |> filter(partner == pt, .data[[def]]) |> distinct(ID, canonical, treatment_type, date)
    if (nrow(nd_p)) D_list[[length(D_list) + 1L]] <- eff_rows(nd_p, cur_for_effect, lab, paste0("partner ", pt))[[1]]
  }
}
D <- bind_rows(D_list)
cD <- setdiff(names(D), c("definition", "group"))
D_part <- c("currently no treatment rows (untreated -> treated)", "currently treated, gain a new treatment type",
            "currently treated, gain a new drug within an existing type",
            "currently treated, new dose-dates only for drugs already on file")
stopifnot("[R219.6] sheet D partition does not add up" =
            all(rowSums(D[, D_part]) == D$`patients with a new dose-date`))
sheet_D <- disp1(D, cD)
# the four groups partition the printed total: one hidden group also hides the smallest other group (per row)
for (i in seq_len(nrow(D))) sheet_D[i, D_part] <- as.list(suppress_cells_complementary(unlist(D[i, D_part])))

# ---- Sheet E: the three flagged drugs ----------------------------------------------------------------------------------
E_rows <- list()
for (d in THREE) {
  nr <- no_row[[d]]
  only_ma_name <- {
    s <- src_tbl |> filter(drug == d, ID %in% nr) |> group_by(ID) |> summarise(only = all(source == "MED_ADMIN name"), .groups = "drop")
    s$ID[s$only]
  }
  unc_d  <- unc |> filter(canonical == d, ID %in% nr)
  expl   <- unique(unc_d$ID)
  expl_n <- unique(unc_d$ID[!is.na(unc_d$new0) & unc_d$new0])
  remain <- setdiff(nr, expl)
  src_rem <- src_tbl |> filter(drug == d, ID %in% remain) |> group_by(source) |> summarise(n = npat(ID), .groups = "drop")
  E_rows[[d]] <- bind_rows(
    tibble(measure = c("flag TRUE (ever_ flag)", "flag TRUE and no Gantt row for the drug",
                       "  of those: found only via MED_ADMIN name", "  of those: explained by at least one uncoded MED_ADMIN row",
                       "  of those: explained by an uncoded row with a new dose-date (same day)", "  of those: remaining (no uncoded row)"),
           n = c(length(flag_pts[[d]]), length(nr), length(only_ma_name), length(expl), length(expl_n), length(remain))),
    tibble(measure = paste0("  remaining, flag found them in: ", src_rem$source), n = src_rem$n))
  E_rows[[d]]$drug <- d
}
E_long <- bind_rows(E_rows)
E_wide <- tidyr::pivot_wider(E_long, id_cols = measure, names_from = drug, values_from = n, values_fill = 0L)
E_wide <- E_wide[order(match(E_wide$measure, unique(E_long$measure))), c("measure", THREE)]
sheet_E <- disp1(as.data.frame(E_wide), THREE)
# explained + remaining partition "no Gantt row": one hidden part also hides the other (per drug)
i_ex <- match("  of those: explained by at least one uncoded MED_ADMIN row", E_wide$measure)
i_rm <- match("  of those: remaining (no uncoded row)", E_wide$measure)
for (d in THREE) sheet_E[c(i_ex, i_rm), d] <- suppress_cells_complementary(unlist(E_wide[c(i_ex, i_rm), d]))

# ---- Sheet F: dose field and status-like columns among uncoded rows -------------------------------------------------
F_blocks <- list()
F_blocks[["MED_ADMIN columns present in this extract (names only)"]] <- tibble(column = ma_fields)
dose_present <- !is.na(dose_col) && dose_col %in% names(ma)
if (dose_present) {
  v <- suppressWarnings(as.numeric(unc[[dose_col]]))
  cls <- ifelse(is.na(unc[[dose_col]]) | !nzchar(trimws(as.character(unc[[dose_col]]))), "missing",
                ifelse(is.na(v), "not numeric", ifelse(v == 0, "zero", ifelse(v > 0, "positive", "negative"))))
  F_blocks[[paste0("Uncoded rows by ", dose_col)]] <-
    disp1(as.data.frame(count(tibble(`dose value` = cls), `dose value`, name = "rows")), "rows")
} else {
  F_blocks[["Administered-dose field"]] <- tibble(note = paste0("none of ", paste(MA_DOSE, collapse = ", "), " exists in MED_ADMIN"))
}
if (length(status_cols)) {
  for (sc in status_cols) {
    vals <- trimws(as.character(unc[[sc]])); vals[is.na(vals) | !nzchar(vals)] <- "(blank)"
    tb <- count(tibble(value = vals), value, name = "rows") |> arrange(desc(rows))
    nlev <- nrow(tb)
    tb <- head(tb, 25)
    F_blocks[[paste0("Uncoded rows by ", sc, " (", nlev, " distinct values", if (nlev > 25) "; top 25 shown" else "", ")")]] <-
      disp1(as.data.frame(tb), "rows")
  }
} else {
  F_blocks[["Status-like columns"]] <- tibble(note = paste0("no MED_ADMIN column name matches ", STATUS_RX, "; not-given records cannot be identified from the table"))
}
sheet_F <- F_blocks

# ---- Sheet G: PRESCRIBING / DISPENSING name present, code unusable (information) -----------------------------------
g_one <- function(df, table, name_col, code_col, code_ok) {
  if (is.null(df)) return(tibble(table = table, partner = NA, `treatment type` = NA, `code status` = "table, name column or code column not available", rows = NA, patients = NA))
  names(df) <- toupper(names(df))
  df$canonical <- ua_resolve_names(df[[name_col]], vocab, type_map)
  df <- df[!is.na(df$canonical), , drop = FALSE]
  if (!nrow(df)) return(tibble(table = table, partner = NA, `treatment type` = NA, `code status` = "no name-identified rows", rows = 0L, patients = 0L))
  df$partner <- if ("SOURCE" %in% names(df)) ifelse(is.na(df$SOURCE) | !nzchar(trimws(df$SOURCE)), "(blank)", trimws(df$SOURCE)) else "(no SOURCE column)"
  cd <- trimws(ifelse(is.na(df[[code_col]]), "", as.character(df[[code_col]])))
  df$cs <- ifelse(!nzchar(cd), "no code at all", ifelse(code_ok(cd), "usable code", "code present, not in lists"))
  df <- left_join(df, type_map, by = "canonical")
  df |> filter(cs != "usable code") |> group_by(table = table, partner, `treatment type` = treatment_type, `code status` = cs) |>
    summarise(rows = dplyr::n(), patients = npat(ID), .groups = "drop")
}
sheet_G <- bind_rows(
  g_one(rx, "PRESCRIBING", rx_name_col, "RXNORM_CUI", function(cd) cd %in% rxnorm_set),
  g_one(di, "DISPENSING", di_name_col, "NDC",
        function(cd) { cui <- unname(xwalk[normalize_ndc(cd)]); !is.na(cui) & cui %in% rxnorm_set })) |>
  arrange(table, partner, `treatment type`) |> disp1(c("rows", "patients"))

# ---- internal patient list -----------------------------------------------------------------------------------------------
dir.create(here::here("output", "internal"), recursive = TRUE, showWarnings = FALSE)
int_csv <- here::here("output", "internal", glue("uncoded_admin_patients_{RUN_DATE}.csv"))
e1 <- ua_patient_effect(unc_dd |> filter(new1) |> distinct(ID, canonical, treatment_type, date), cur_for_effect, cohort_ids)
types_by_pt <- unc_dd |> filter(new0) |> group_by(ID) |>
  summarise(new_treatment_types = paste(sort(unique(treatment_type)), collapse = ";"), .groups = "drop")
internal <- unc |> group_by(ID) |> summarise(n_uncoded_rows = dplyr::n(), n_partners = npat(partner), .groups = "drop") |>
  left_join(select(e_main, ID, n_new_dose_dates, currently_untreated, gains_new_type, gains_new_drug_in_type,
                   first_earlier_days, last_later_days), by = "ID") |>
  left_join(select(e1, ID, n_new_dose_dates_pm1 = n_new_dose_dates), by = "ID") |>
  left_join(types_by_pt, by = "ID") |>
  mutate(n_new_dose_dates = tidyr::replace_na(n_new_dose_dates, 0L), n_new_dose_dates_pm1 = tidyr::replace_na(n_new_dose_dates_pm1, 0L))
stopifnot("internal list: one row per patient" = !anyDuplicated(internal$ID))
readr::write_csv(internal, int_csv)
ign <- suppressWarnings(system2("git", c("-C", shQuote(here::here()), "check-ignore", "-q",
                                         file.path("output", "internal", basename(int_csv))), stdout = FALSE, stderr = FALSE))
internal_ignored <- identical(as.integer(ign), 0L)
message(glue("[219.6] internal list written: output/internal/{basename(int_csv)} ({nrow(internal)} rows); git-ignored: {internal_ignored}"))

# ---- candidate_codes.csv (phase folder): codes on uncoded rows that are not in the lists, for GG's review ------------
# Not patient data (code values and counts only). Rows and patients 1-10 shown "<11". Nothing is added to any list here.
# likely diluent = the code appears with three or more different drugs (for example RxNorm 313002, sodium chloride).
cand_src <- unc |> filter(status %in% UA_STATUS_LEVELS[3:4]) |> mutate(code = trimws(MEDADMIN_CODE)) |> filter(nzchar(code))
cand_n_drugs <- cand_src |> group_by(code) |> summarise(n_drugs_for_code = n_distinct(canonical), .groups = "drop")
cand <- cand_src |>
  group_by(code, `code type` = type_label, drug = canonical) |>
  summarise(rows = dplyr::n(), patients = npat(ID), .groups = "drop") |>
  left_join(cand_n_drugs, by = "code") |>
  mutate(`likely diluent` = ifelse(n_drugs_for_code >= 3L, "yes", "")) |>
  arrange(desc(n_drugs_for_code >= 3L), code, desc(rows))
cand_out <- cand |> mutate(rows = supp_cell(rows), patients = supp_cell(patients)) |>
  select(code, `code type`, drug, rows, patients, `likely diluent`, `drugs seen with this code` = n_drugs_for_code)
cand_csv <- here::here(".planning", "phases", "219.6-uncoded-admin", "candidate_codes.csv")
dir.create(dirname(cand_csv), recursive = TRUE, showWarnings = FALSE)
readr::write_csv(cand_out, cand_csv)
message(glue("[219.6] candidate codes written: .planning/phases/219.6-uncoded-admin/candidate_codes.csv ",
             "({nrow(cand_out)} code x drug rows; {sum(cand_out$`likely diluent` == 'yes')} flagged likely diluent)"))

# ---- QC -------------------------------------------------------------------------------------------------------------------
qc <- list()
# observed / expected counts print through supp_cell; partition checks print no count (a total beside suppressed sheet cells could reveal them)
add_qc <- function(check, expected, observed, ok, show = FALSE) {
  f <- function(v) if (show && suppressWarnings(!is.na(as.numeric(v)))) supp_cell(as.numeric(v)) else if (show) as.character(v) else "(checked in script)"
  qc[[length(qc) + 1L]] <<- tibble(check = check, expected = f(expected), observed = f(observed), result = ok)
}
add_qc("partner column SOURCE present in MED_ADMIN", "TRUE", "SOURCE" %in% ma_fields, "SOURCE" %in% ma_fields, show = TRUE)
add_qc("code-status split adds up to name-identified rows", nrow(nm), sum(table(nm$status)), nrow(nm) == sum(table(nm$status)))
add_qc("uncoded rows = rows with status other than usable code", nrow(unc), sum(nm$status != "usable code"), nrow(unc) == sum(nm$status != "usable code"))
add_qc("sheet B rows sum to uncoded rows", nrow(unc), sum(B$`uncoded rows`), nrow(unc) == sum(B$`uncoded rows`))
add_qc("new dose-dates (+/- 1 day) never exceed new dose-dates (same day)", "TRUE", sum(unc_dd$new1) <= sum(unc_dd$new0), sum(unc_dd$new1) <= sum(unc_dd$new0))
add_qc("every new dose-date is a dose-date not on file for that patient and drug", "0 violations",
       sum(unc_dd$new0 & paste(unc_dd$ID, unc_dd$canonical, unc_dd$date) %in% paste(cur_det$ID, cur_det$canonical, cur_det$date)),
       !any(unc_dd$new0 & paste(unc_dd$ID, unc_dd$canonical, unc_dd$date) %in% paste(cur_det$ID, cur_det$canonical, cur_det$date)))
add_qc("internal list rows = patients with an uncoded row", n_distinct(unc$ID), nrow(internal), nrow(internal) == n_distinct(unc$ID))
add_qc("internal list is git-ignored", "TRUE", internal_ignored, internal_ignored)
add_qc("name-identified rows with no start date (cannot become a dose-date)", "info", sum(is.na(nm$date)), TRUE, show = TRUE)
add_qc("detail drug_name values containing a comma or semicolon (separator caveat for already-captured match)", "info",
       sum(grepl("[,;]", detail$drug_name), na.rm = TRUE), TRUE, show = TRUE)
add_qc("detail treatment rows with no drug name (kept for first/last date, not for drug match)", "info", nrow(cur_all) - nrow(cur_det), TRUE, show = TRUE)
for (d in THREE) {
  obs <- length(no_row[[d]])
  add_qc(glue("{d}: flagged patients with no Gantt row reproduce the Background table"), BACKGROUND[[d]], obs,
         if (obs == BACKGROUND[[d]]) TRUE else NA, show = TRUE)
}
qc_df <- bind_rows(qc)
qc_df$result <- ifelse(is.na(qc_df$result), "DIFFERS (see KEY: the Background table was counted on a different gantt/flag file or run date; difference is reported, not forced)",
                       ifelse(qc_df$result, "pass", "FAIL"))
stopifnot("[R219.6] a QC invariant failed" = !any(qc_df$result == "FAIL"))

# no displayed count of 1-10 anywhere in the aggregate workbook
display_sheets <- c(list(sheet_A1, unl, sheet_B, sheet_C, sheet_D, sheet_E, sheet_G, qc_df),
                      lapply(sheet_F, function(b) b[intersect("rows", names(b))]))   # F: count column only (labels may be numeric-looking codes)
bad_cell <- function(df) any(vapply(df, function(col) {
  if (is.numeric(col)) any(col >= 1 & col <= 10, na.rm = TRUE)
  else any(grepl("^\\s*([1-9]|10)\\s*$", as.character(col)))
}, logical(1)))
stopifnot("[R219.6] a numeric count of 1-10 reached an aggregate sheet" = !any(vapply(display_sheets, bad_cell, logical(1))))

# ---- KEY -----------------------------------------------------------------------------------------------------------------
key <- tibble(
  item = c("script", "run date", "stage", "pin: gantt episodes csv", "pin: gantt detail csv", "cohort",
           "name-identified row", "usable code", "uncoded row", "already captured", "new dose-date",
           "treatment type of a drug", "name matching", "status of the 1-10 rule", "partner column", "listed RxNorm / NDC crosswalk",
           "PRESCRIBING / DISPENSING", "sheet D definitions", "local-run note", "suppression", "colours"),
  value = c("R/219_6_uncoded_admin_sizing.R (helpers R/utils/utils_uncoded_admin.R)", RUN_DATE,
            "Phase 219.6 stage 1: sizing only. No pipeline behaviour, flag, code list or file is changed.",
            glue("{p_gantt$path}; pinned = {p_gantt$pinned}"), glue("{p_detail$path}; pinned = {p_detail$pinned}"),
            glue("distinct patient_id in the pinned gantt_episodes_180.csv ({length(cohort_ids)} patients)"),
            "MED_ADMIN row for a cohort patient whose RAW_MEDADMIN_MED_NAME resolves to a treatment drug: first by the pipeline's exact canonicalize_drug_name(), then by a contained-term match over the pipeline's own name vocabulary (DRUG_NAME_ALIASES keys and values, MEDICATION_LOOKUP values; terms of 5+ characters; start-of-word boundary), as get_drug_exposure_ids() does with LIKE. Supportive-care names (SUPPORTIVE_CARE_NAMES) and drugs with no treatment type are excluded.",
            "the row's MEDADMIN_TYPE / MEDADMIN_CODE pair is one get_chemo_hits() matches today: type RX with a code in the chemotherapy or immunotherapy RxNorm list (vitamin CUIs excluded, as R/26), or type ND whose NDC maps through the crosswalk to a listed CUI",
            "name-identified and no usable code. Split: no code at all; code present but type not RX or ND; code present, type RX or ND, code not in the lists",
            "same patient has a detail row (treatment types in config DEATH_RULE_TREATMENT_TYPES) for the same canonical drug on the same date; second version within +/- 1 day",
            "an uncoded row's distinct patient x drug x date that is not already captured (reported under both definitions)",
            "DRUG_GROUPINGS type of the codes whose MEDICATION_LOOKUP name is the drug (Chemotherapy or Immunotherapy); own label for brentuximab, nivolumab, pembrolizumab when DRUG_OWN_LABELS_SWITCH is on; a drug with no listed code takes Chemotherapy (the name-tier type in R/26)",
            "the existing name tier needs an exact alias match of the whole string; this script's contained-term match is broader by design, so its counts are an upper bound on what the existing tier could be made to find",
            "counts 1-10 shown <11. Complementary suppression where a printed total could reveal a hidden part: sheet D (the four patient groups add to 'patients with a new dose-date') and sheet E (explained + remaining = no Gantt row); a hidden group also hides the smallest other group, shown 'suppressed'. Other sheets print no totals of their parts. QC prints no counts beside partitions",
            "SOURCE (checked at run time; stops if absent)",
            glue("{length(rxnorm_set)} listed CUIs; NDC crosswalk {length(xwalk)} entries (0 = crosswalk file absent on this machine)"),
            "sheet G: name present and code unusable, for information only; no dose-date or already-captured analysis",
            "sheet D: a patient is 'untreated' when it has no detail row of a treatment type; 'new type' takes priority over 'new drug within an existing type' (the two do not overlap); date shifts compare the earliest / latest new dose-date with the current first / last treatment date of treated patients. By-partner rows use only that partner's new dose-dates (a patient can appear under several partners)",
            "local fixture runs only test the code path; local numbers mean nothing",
            "see above", "UF blue #0021A5 headers, orange #FA4616 KEY header, Arial"))
stopifnot("[R219.6] KEY item and value lengths differ" = length(key$item) == length(key$value))

# ---- workbook -------------------------------------------------------------------------------------------------------------
wb <- openxlsx::createWorkbook()
hdr  <- openxlsx::createStyle(fontName = "Arial", fontSize = 10, fontColour = "#FFFFFF", fgFill = "#0021A5", textDecoration = "bold")
acc  <- openxlsx::createStyle(fontName = "Arial", fontSize = 10, fontColour = "#FFFFFF", fgFill = "#FA4616", textDecoration = "bold")
ttl  <- openxlsx::createStyle(fontName = "Arial", fontSize = 10, textDecoration = "bold")
body <- openxlsx::createStyle(fontName = "Arial", fontSize = 10, wrapText = TRUE, valign = "top")
rows_written <- integer(0)     # per sheet: data rows written (checked below; a sheet with none is a writer bug)
write_sheet <- function(nm, x) {
  openxlsx::addWorksheet(wb, nm)
  # 219.6-02 fix: a plain data frame used to be wrapped in a list with an empty block name and then looked up by that
  # empty name, which returns NULL, so KEY, B, C, D, E, G and QC were written empty. Blocks are now taken by position.
  blocks <- if (is.data.frame(x)) list(x) else x
  bnames <- names(blocks); if (is.null(bnames)) bnames <- rep("", length(blocks))
  r <- 1L; wmax <- 1L; n_rows <- 0L
  for (i in seq_along(blocks)) {
    b <- bnames[i]
    df <- as.data.frame(blocks[[i]])
    if (!is.na(b) && nzchar(b)) { openxlsx::writeData(wb, nm, b, startRow = r); openxlsx::addStyle(wb, nm, ttl, rows = r, cols = 1); r <- r + 1L }
    openxlsx::writeData(wb, nm, df, startRow = r)
    openxlsx::addStyle(wb, nm, if (nm == "KEY") acc else hdr, rows = r, cols = seq_len(ncol(df)), gridExpand = TRUE)
    if (nrow(df)) openxlsx::addStyle(wb, nm, body, rows = (r + 1L):(r + nrow(df)), cols = seq_len(ncol(df)), gridExpand = TRUE)
    r <- r + nrow(df) + 3L; wmax <- max(wmax, ncol(df)); n_rows <- n_rows + nrow(df)
  }
  openxlsx::setColWidths(wb, nm, cols = seq_len(wmax), widths = c(70, rep(24, max(0, wmax - 1L)))[seq_len(wmax)])
  rows_written[[nm]] <<- n_rows
}
sheets <- list(KEY = key, A_rows_by_partner = sheet_A, B_by_treatment_type = sheet_B, C_by_drug = sheet_C,
               D_patient_effect = sheet_D, E_three_drugs = sheet_E, F_dose_field = sheet_F, G_other_tables = sheet_G, QC = qc_df)
for (sn in names(sheets)) write_sheet(sn, sheets[[sn]])
empty_sheets <- names(rows_written)[rows_written < 1L]
stopifnot("[R219.6] sheet(s) with no data rows before saving (writer bug): " = !length(empty_sheets))
dir.create(here::here("output"), showWarnings = FALSE)
out_xlsx <- here::here("output", glue("219_6_uncoded_admin_{RUN_DATE}.xlsx"))
openxlsx::saveWorkbook(wb, out_xlsx, overwrite = TRUE)
# read the saved file back: every sheet it lists must hold at least one row before it is reported as written
back <- vapply(names(sheets), function(sn) nrow(openxlsx::read.xlsx(out_xlsx, sheet = sn, colNames = FALSE, skipEmptyRows = FALSE)), integer(1))
if (any(back < 1L)) stop("[R219.6] saved workbook has empty sheet(s): ", paste(names(back)[back < 1L], collapse = ", "))
if (!identical(names(sheets)[1], "KEY") || !identical(openxlsx::getSheetNames(out_xlsx)[1], "KEY")) stop("[R219.6] KEY is not the leftmost sheet")
message(glue("[219.6] workbook written: output/{basename(out_xlsx)} (sheets: {paste(names(sheets), collapse = ', ')})"))

# ---- console headline lines (suppressed) ---------------------------------------------------------------------------------
cat("[219.6] --- sheet B: by treatment type ---\n")
print(as.data.frame(sheet_B), row.names = FALSE)
cat("[219.6] --- sheet D: patient effect (all partners) ---\n")
print(t(as.data.frame(sheet_D[sheet_D$group == "all partners", ])), quote = FALSE)
cat("[219.6] --- sheet E: three drugs ---\n")
print(as.data.frame(sheet_E), row.names = FALSE)
cat("[219.6] --- QC (result column) ---\n")
print(as.data.frame(qc_df[, c("check", "observed", "result")]), row.names = FALSE)
message("[219.6] SIZING COMPLETE")
