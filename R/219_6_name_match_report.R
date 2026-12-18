# ==============================================================================
# 219_6_name_match_report.R -- Phase 219.6 stage 2: before / after report for "administered drugs identified by name"
# ==============================================================================
# READ-ONLY. Compares the pre-fix pipeline files with the post-fix files and counts the effect of
# MEDADMIN_NAME_MATCH_SWITCH (R/00_config.R). Writes one workbook and one internal patient list; no pipeline file,
# config constant or flag is changed. Plan: .planning/phases/219.6-uncoded-admin/219.6-02-PLAN.md
#
# Inputs (all pinned by env var; stop if a required one is missing; nothing is picked as "most recent")
#   R2196_PRE_GANTT_CSV      REQUIRED  gantt_episodes_180.csv before the fix (runner backup)
#   R2196_PRE_DETAIL_CSV     REQUIRED  gantt_detail_180.csv before the fix
#   R2196_PRE_STAGE2_RDS     REQUIRED  treatment_episodes_stage2.rds before the fix
#   R2196_POST_GANTT_CSV     default output/gantt_episodes_180.csv
#   R2196_POST_DETAIL_CSV    default output/gantt_detail_180.csv
#   R2196_POST_STAGE2_RDS    default <cache outputs>/treatment_episodes_stage2.rds
#   R2196_PRE_DEATH_STATUS_CSV / R2196_POST_DEATH_STATUS_CSV  optional: output/internal/death_rule_status_<date>.csv from
#                            R/219_3 before / after; the death-rule block is PENDING without both
#   DuckDB (read-only, one connection opened and closed in one block): MED_ADMIN, ENCOUNTER
# Column names used
#   gantt: patient_id, treatment_type, drug_names, ever_abvd, ever_brentuximab, ever_nivolumab, ever_pembrolizumab
#     (.planning/schemas/216_am_audit_schema_20261209.md; R/142 EPISODES_SCHEMA)
#   detail: patient_id, treatment_type, treatment_date, triggering_code, drug_name (R/142 DETAIL_SCHEMA, not probed)
#   stage2: patient_id, treatment_type, episode_start, regimen_label, line_of_therapy (R/28, R/205; not probed:
#     a block whose column is missing prints the available names and is skipped)
#   R/219_3 status csv: ID, has_death_record, ignored_last_trt_14 (written by R/219_3_death_rule_report.R)
#   MED_ADMIN / ENCOUNTER columns are resolved against the live table; a missing required column stops the script.
#
# Outputs
#   output/219_6_name_match_<RUN_DATE>.xlsx            KEY first; counts 1-10 "<11" with complementary suppression
#   output/internal/name_match_patients_<RUN_DATE>.csv patient-level (git-ignored)
#
# Run interactively on HiPerGator (fresh session), after the post-fix chain (R/tools/run_2196_hpg.R sets the pins):
#   module load R/4.5; R --no-save
#   source("R/219_6_name_match_report.R", local = new.env(parent = globalenv()))
# ==============================================================================

suppressPackageStartupMessages({ library(dplyr); library(glue); library(tibble) })
source("R/00_config.R")
message("=== R/219.6: name-match before / after report (read-only) ===")
RUN_DATE <- Sys.getenv("RUN_DATE", format(Sys.Date(), "%Y%m%d"))

# ---- pins -----------------------------------------------------------------------------------------------------------
pin <- function(env, default = NULL) {
  v <- Sys.getenv(env, "")
  list(env = env, path = if (nzchar(v)) v else default, pinned = nzchar(v), required = is.null(default))
}
pins <- list(
  pre_gantt  = pin("R2196_PRE_GANTT_CSV"),
  pre_detail = pin("R2196_PRE_DETAIL_CSV"),
  pre_stage2 = pin("R2196_PRE_STAGE2_RDS"),
  post_gantt  = pin("R2196_POST_GANTT_CSV",  here::here("output", "gantt_episodes_180.csv")),
  post_detail = pin("R2196_POST_DETAIL_CSV", here::here("output", "gantt_detail_180.csv")),
  post_stage2 = pin("R2196_POST_STAGE2_RDS", file.path(CONFIG$cache$outputs_dir, "treatment_episodes_stage2.rds")))
opt <- function(env) { v <- Sys.getenv(env, ""); list(env = env, path = if (nzchar(v) && file.exists(v)) v else NA_character_, pinned = nzchar(v)) }
pins$pre_death  <- opt("R2196_PRE_DEATH_STATUS_CSV")
pins$post_death <- opt("R2196_POST_DEATH_STATUS_CSV")
for (p in pins[1:6]) {
  message(glue("[219.6] pin {p$env}: {p$path %||% '(not set)'} (pinned = {p$pinned})"))
  if (is.null(p$path) || !file.exists(p$path)) stop("[R219.6] required input missing or not set: ", p$env)
}
for (pp in list(c("pre_gantt", "post_gantt"), c("pre_detail", "post_detail"), c("pre_stage2", "post_stage2")))
  if (identical(normalizePath(pins[[pp[1]]]$path), normalizePath(pins[[pp[2]]]$path)))
    stop("[R219.6] the pre-fix and post-fix pins point at the same file: ", pins[[pp[1]]]$path)

# ---- names used (constants; sources above) ---------------------------------------------------------------------------
G_COLS <- c("patient_id", "treatment_type", "drug_names", "ever_abvd", "ever_brentuximab", "ever_nivolumab", "ever_pembrolizumab")
D_COLS <- c("patient_id", "treatment_type", "treatment_date", "triggering_code", "drug_name")
S_COLS <- c("patient_id", "treatment_type", "episode_start", "regimen_label")
S_LOT  <- "line_of_therapy"
DEATH_COLS <- c("ID", "has_death_record", "ignored_last_trt_14")
THREE <- c(BRENTUXIMAB_LABEL, NIVOLUMAB_LABEL, PEMBROLIZUMAB_LABEL)
FLAG_OF <- c(setNames("ever_brentuximab", BRENTUXIMAB_LABEL), setNames("ever_nivolumab", NIVOLUMAB_LABEL),
             setNames("ever_pembrolizumab", PEMBROLIZUMAB_LABEL))
CALLED_OUT <- c("ABVD", "AVD", "ABVD/AVD partial", "BV+AVD", "Nivo+AVD", "Unrecognized systemic")   # labels in 216 schema abvd_class
ABVD_CLS <- c("ABVD", "AVD", "JCODE_ABVD")                                                            # as R/205 line 376
TX_TYPES <- DEATH_RULE_TREATMENT_TYPES
need_cols <- function(have, need, what) {
  miss <- setdiff(need, have)
  if (length(miss)) stop("[R219.6] ", what, " lacks column(s): ", paste(miss, collapse = ", "), ". Available: ", paste(have, collapse = ", "))
}
as_day <- function(x) as.Date(substr(as.character(x), 1, 10))
isT <- function(x) toupper(trimws(as.character(x))) %in% c("TRUE", "T", "1")

# ---- display helpers (small cells and complementary suppression) --------------------------------------------------------
# disp3: pre / post / added. added = post - pre, so a hidden small "added" next to a shown pre and post would be
# derivable: when added is 1-10 and pre is 11 or more, post prints "suppressed".
disp3 <- function(pre, post) {
  added <- post - pre
  d_pre <- supp_cell(pre); d_post <- supp_cell(post); d_add <- supp_cell(added)
  hide_post <- !is.na(added) & added >= 1 & added <= 10 & pre >= 11 & post >= 11
  d_post[hide_post] <- SUPP_WORD
  data.frame(pre = d_pre, post = d_post, added = d_add, stringsAsFactors = FALSE)
}
npat <- function(x) dplyr::n_distinct(x)

# ---- load ----------------------------------------------------------------------------------------------------------------
rd <- function(path) vroom::vroom(path, col_types = vroom::cols(.default = "c"), show_col_types = FALSE)
g0 <- rd(pins$pre_gantt$path);  g1 <- rd(pins$post_gantt$path)
d0 <- rd(pins$pre_detail$path); d1 <- rd(pins$post_detail$path)
for (x in list(list(g0, "pre gantt"), list(g1, "post gantt"))) need_cols(names(x[[1]]), G_COLS, x[[2]])
for (x in list(list(d0, "pre detail"), list(d1, "post detail"))) need_cols(names(x[[1]]), D_COLS, x[[2]])
s0 <- readRDS(pins$pre_stage2$path); s1 <- readRDS(pins$post_stage2$path)
cohort_ids <- unique(g0$patient_id)
stopifnot("[R219.6] pre and post Gantt hold different patient sets (cohort must not change)" = setequal(cohort_ids, unique(g1$patient_id)))
message(glue("[219.6] cohort {length(cohort_ids)} patients; detail rows pre {nrow(d0)}, post {nrow(d1)}; stage2 rows pre {nrow(s0)}, post {nrow(s1)}"))

prep_detail <- function(d) {
  d |> filter(patient_id %in% cohort_ids) |>
    mutate(date = as_day(treatment_date), key = paste(patient_id, treatment_type, as.character(as_day(treatment_date)), triggering_code, sep = "\r"))
}
d0 <- prep_detail(d0); d1 <- prep_detail(d1)
PSEUDO_TYPES <- c("Death", "HL Diagnosis")     # pseudo-rows; checked on their own, not as treatment types
# Task 3.5 (am_Q): Phase 204 name-tier rows of the three own-label drugs, typed Chemotherapy before, move to the drug's own
# label. A moved row is verified row for row (same patient, date and code; the own label after; gone from Chemotherapy) and
# is then a type move: not a loss and not an added row.
mv <- name_match_type_moves(d0, d1)
d1n <- d1[!mv$moved_post, , drop = FALSE]      # post-fix rows without the moved rows: used wherever "what the fix adds" is measured
message(glue("[219.6] type move (name-tier rows of the three own-label drugs, Chemotherapy -> own label): candidates {supp_cell(mv$candidates)}, ",
             "moved {supp_cell(mv$moved)}, not moved {supp_cell(mv$unmoved)}"))

# ---- DuckDB: MED_ADMIN rows (for rules 4-7 and partner) and ENCOUNTER SOURCE counts (patient partner) -----------------------
ma_fields <- NULL; ma <- NULL; enc <- NULL
open_pcornet_con()
tryCatch({
  duckdb::duckdb_register(pcornet_con, "u219_6r_cohort", tibble(ID = cohort_ids))
  f <- DBI::dbListFields(pcornet_con, "MED_ADMIN"); fu <- toupper(f); ma_fields <- fu
  need_cols(fu, c("ID", "SOURCE", "MEDADMIN_TYPE", "MEDADMIN_CODE", "MEDADMIN_START_DATE", "RAW_MEDADMIN_MED_NAME"), "DuckDB table MED_ADMIN")
  use <- unique(c("ID", "SOURCE", "MEDADMIN_TYPE", "MEDADMIN_CODE", "MEDADMIN_START_DATE", "RAW_MEDADMIN_MED_NAME", intersect("MEDADMIN_DOSE_ADMIN", fu)))
  sel <- paste0("t.\"", f[match(use, fu)], "\" AS ", use, collapse = ", ")
  ma <- DBI::dbGetQuery(pcornet_con, paste0("SELECT DISTINCT ", sel, " FROM MED_ADMIN t JOIN u219_6r_cohort c ON c.ID = t.ID"))
  ef <- toupper(DBI::dbListFields(pcornet_con, "ENCOUNTER"))
  need_cols(ef, c("ID", "SOURCE"), "DuckDB table ENCOUNTER")
  enc <- DBI::dbGetQuery(pcornet_con, "SELECT t.ID AS ID, t.SOURCE AS SOURCE, COUNT(*) AS n_enc_at_source FROM ENCOUNTER t JOIN u219_6r_cohort c ON c.ID = t.ID GROUP BY t.ID, t.SOURCE")
}, finally = {
  try(duckdb::duckdb_unregister(pcornet_con, "u219_6r_cohort"), silent = TRUE)
  close_pcornet_con()
})
names(ma) <- toupper(names(ma))
message(glue("[219.6] MED_ADMIN distinct rows for cohort: {nrow(ma)}; ENCOUNTER source counts: {nrow(enc)}"))
site <- assign_primary_source(cohort_ids, tibble(ID = character(0), primary_source = character(0)), enc)   # computed rule, D-212-06
partner_of <- setNames(site$site, site$ID)

# ---- Section 1: rules 4-7 recomputed with the production function (all types, both extractors together) ----------------------
type_map <- ua_drug_type_map(); vocab <- ua_name_vocab(type_map)
xwalk <- load_ndc_crosswalk()
rows_in <- tibble(ID = ma$ID, treatment_date = as_day(ma$MEDADMIN_START_DATE), MEDADMIN_TYPE = ma$MEDADMIN_TYPE,
                  MEDADMIN_CODE = ma$MEDADMIN_CODE, raw_name = ma$RAW_MEDADMIN_MED_NAME,
                  dose = if ("MEDADMIN_DOSE_ADMIN" %in% names(ma)) ma$MEDADMIN_DOSE_ADMIN else NA,
                  partner = ifelse(is.na(ma$SOURCE) | !nzchar(trimws(ma$SOURCE)), "(blank)", trimws(ma$SOURCE)))
nf <- medadmin_name_first_hits(rows_in, call_types = NULL, ndc_crosswalk = xwalk, vocab = vocab, type_map = type_map)
cn <- nf$counts
message(glue("[219.6] name-first (all types): name rows {supp_cell(cn$name_rows)}; multi-drug {supp_cell(cn$multi_drug_rows)}; ",
             "usable-code rows kept {supp_cell(cn$usable_code_rows)}; already on file {supp_cell(cn$already_on_file)}; ",
             "zero dose dropped {supp_cell(cn$zero_dose_dropped)}; added rows {supp_cell(cn$emitted_rows)}"))

# ---- Section 2: stopping checks (evaluated now, enforced after the workbook is written) ------------------------------------
# Every check carries its observed counts (suppressed) in `detail`, pass or fail; the console prints them too.
# Real treatment types are checked apart from the Death and HL Diagnosis pseudo-rows.
chk <- list()
add_chk <- function(check, ok, detail = "") chk[[length(chk) + 1L]] <<- tibble(check = check, result = if (isTRUE(ok)) "pass" else "FAIL", detail = detail)
print_chk <- function(df) for (i in seq_len(nrow(df)))
  message(sprintf("[219.6 QC] %s | %s%s", df$result[i], df$check[i], if (nzchar(df$detail[i])) paste0("
            observed: ", df$detail[i]) else ""))
# parts_txt: "total n; part n; part n". The total is not printed beside its parts when a part is 1-10 (it would reveal it).
parts_txt <- function(total, parts) {
  small <- vapply(parts, function(x) x >= 1 && x <= 10, logical(1))
  paste(c(paste0("total ", if (any(small)) SUPP_WORD else supp_cell(total)),
          paste0(names(parts), " ", vapply(parts, supp_cell, character(1)))), collapse = "; ")
}
by_type_txt <- function(types) {
  tb <- table(types)
  paste(names(tb), vapply(as.integer(tb), supp_cell, character(1)), collapse = ", ")
}
REAL0 <- !d0$treatment_type %in% PSEUDO_TYPES
REAL1 <- !d1$treatment_type %in% PSEUDO_TYPES

# real treatment rows and types
miss_idx <- which(REAL0 & !d0$key %in% d1$key & !mv$moved_pre)
add_chk("real treatment types: no pre-fix detail row is missing afterwards (type-moved rows excepted, verified below)",
        length(miss_idx) == 0L,
        paste0("pre-fix real rows ", supp_cell(sum(REAL0)), "; missing after: ", supp_cell(length(miss_idx)),
               " rows, ", supp_cell(npat(d0$patient_id[miss_idx])), " patients",
               if (length(miss_idx)) paste0("; by type: ", by_type_txt(d0$treatment_type[miss_idx])) else ""))
keep0 <- REAL0 & !mv$moved_pre
tt0 <- unique(paste(d0$patient_id[keep0], d0$treatment_type[keep0], sep = "\r"))
tt1 <- unique(paste(d1$patient_id[REAL1], d1$treatment_type[REAL1], sep = "\r"))
lost_pair <- tt0[!tt0 %in% tt1]
add_chk("real treatment types: no patient loses a treatment type (a type whose rows all moved to the drug's own label is a move)",
        length(lost_pair) == 0L,
        paste0("patient x type pairs before ", supp_cell(length(tt0)), "; lost: ", supp_cell(length(lost_pair)),
               if (length(lost_pair)) paste0("; by type: ", by_type_txt(sub("^.*\r", "", lost_pair))) else ""))

# Death pseudo-rows: a lost row must be a death the rule now ignores because the fix added a later treatment date
dl <- name_match_death_loss(d0, d1, TX_TYPES)
dth_note <- ""
if (!is.na(pins$post_death$path) && dl$lost_patients > 0L) {
  dd1x <- vroom::vroom(pins$post_death$path, col_types = vroom::cols(.default = "c"), show_col_types = FALSE)
  if (all(c("ID", "ignored_last_trt_14") %in% names(dd1x)))
    dth_note <- paste0("; of the patients with a lost Death row, ignored in the R/219_3 status file after the fix: ",
                       supp_cell(sum(unique(dl$rows$patient_id) %in% dd1x$ID[isT(dd1x$ignored_last_trt_14)])))
}
add_chk("Death rows: every Death row lost is a death the configured rule now ignores because the fix added a later treatment date",
        dl$unexplained == 0L,
        paste0("Death rows before ", supp_cell(sum(d0$treatment_type == "Death")), ", after ", supp_cell(sum(d1$treatment_type == "Death")),
               "; lost rows (", supp_cell(dl$lost_patients), " patients): ",
               parts_txt(dl$lost, c(`explained by the death rule` = dl$explained, `not explained` = dl$unexplained)),
               "; rule basis ", DEATH_RULE_BASIS, ", grace ", DEATH_RULE_GRACE_DAYS, " days", dth_note))
hl0 <- d0$key[d0$treatment_type == "HL Diagnosis"]; hl1 <- d1$key[d1$treatment_type == "HL Diagnosis"]
add_chk("HL Diagnosis rows are identical before and after", setequal(hl0, hl1) && length(hl0) == length(hl1),
        paste0("HL Diagnosis rows before ", supp_cell(length(hl0)), ", after ", supp_cell(length(hl1)),
               "; in one but not the other: ", supp_cell(length(setdiff(hl0, hl1)) + length(setdiff(hl1, hl0)))))

# the type move itself (both switches on)
if (DRUG_OWN_LABELS_SWITCH && MEDADMIN_NAME_MATCH_SWITCH) {
  add_chk("type move: every pre-fix Chemotherapy name-tier row of brentuximab, nivolumab or pembrolizumab carries the drug's own label afterwards",
          mv$unmoved == 0L,
          paste0("candidate rows ", supp_cell(mv$candidates), "; moved ", supp_cell(mv$moved), "; not moved ", supp_cell(mv$unmoved)))
  nm1 <- d1[startsWith(ifelse(is.na(d1$triggering_code), "", d1$triggering_code), "NAME:") & d1$treatment_type == "Chemotherapy", , drop = FALSE]
  n_left <- sum(!is.na(own_label_of_name_code(nm1$triggering_code)))
  add_chk("type move: after the fix no Chemotherapy row carries a NAME: code of one of the three own-label drugs",
          n_left == 0L, paste0("Chemotherapy rows with such a code after: ", supp_cell(n_left)))
}

added_key <- setdiff(d1n$key, d0$key)
added <- d1n[d1n$key %in% added_key, , drop = FALSE]
n_added_other <- sum(!startsWith(ifelse(is.na(added$triggering_code), "", added$triggering_code), "NAME:"))
add_chk("every added detail row is a MED_ADMIN name-identified row (triggering_code NAME:<drug>)",
        n_added_other == 0L,
        paste0("added rows ", supp_cell(nrow(added)), "; not NAME: ", supp_cell(n_added_other)))
old_name0 <- startsWith(ifelse(is.na(d0$triggering_code), "", d0$triggering_code), "NAME:")
old_missing <- sum(old_name0 & !d0$key %in% d1$key & !mv$moved_pre)
add_chk("rows of the existing name tier (NAME: before the fix) are all still captured (type-moved rows count as captured)",
        old_missing == 0L,
        paste0("NAME: rows before ", supp_cell(sum(old_name0)), "; not captured after: ", supp_cell(old_missing)))
if (DRUG_OWN_LABELS_SWITCH) {
  rel <- apply_own_drug_type(d1$treatment_type, d1$triggering_code)
  bad_rel <- sum(rel != d1$treatment_type, na.rm = TRUE)
  add_chk("own-label invariant: no detail row typed Immunotherapy carries a brentuximab / nivolumab / pembrolizumab code (code tier)",
          bad_rel == 0L, paste0("rows failing: ", supp_cell(bad_rel)))
  imm <- d1[d1$treatment_type %in% "Immunotherapy", , drop = FALSE]
  dn <- tolower(ifelse(is.na(imm$drug_name), "", imm$drug_name))
  bad_imm <- sum(grepl("brentuximab|nivolumab|opdivo|pembrolizumab|keytruda", dn))
  add_chk("own-label invariant: no Immunotherapy row names one of the three own-label drugs", bad_imm == 0L,
          paste0("Immunotherapy rows ", supp_cell(nrow(imm)), "; rows failing: ", supp_cell(bad_imm)))
  g1_dn <- tolower(ifelse(is.na(g1$drug_names), "", g1$drug_names))
  n_three <- (grepl("brentuximab", g1_dn)) + (grepl("nivolumab|opdivo", g1_dn)) + (grepl("pembrolizumab|keytruda", g1_dn))
  add_chk("no episode names more than one of the three own-label drugs", !any(n_three > 1L),
          paste0("episodes failing: ", supp_cell(sum(n_three > 1L))))
}
chk_df <- bind_rows(chk)
print_chk(chk_df)

# ---- Sheet A: detail rows and patients by treatment type, and by partner -------------------------------------------------------
cnt_type <- function(d, ty) tibble(treatment_type = ty,
                                   rows = vapply(ty, function(t) sum(d$treatment_type == t), numeric(1)),
                                   patients = vapply(ty, function(t) npat(d$patient_id[d$treatment_type == t]), numeric(1)))
all_types <- sort(unique(c(d0$treatment_type, d1$treatment_type)))
ct0 <- cnt_type(d0, all_types); ct1 <- cnt_type(d1, all_types)
A1 <- cbind(`treatment type` = all_types,
            setNames(disp3(ct0$rows, ct1$rows), c("rows before", "rows after", "rows added")),
            setNames(disp3(ct0$patients, ct1$patients), c("patients before", "patients after", "patients added")))
d0$partner <- unname(partner_of[d0$patient_id]); d1$partner <- unname(partner_of[d1$patient_id])
parts <- sort(unique(c(d0$partner, d1$partner)))
cnt_part <- function(d, p) c(rows = sum(d$partner == p & d$treatment_type %in% TX_TYPES), patients = npat(d$patient_id[d$partner == p & d$treatment_type %in% TX_TYPES]))
pp0 <- sapply(parts, function(p) cnt_part(d0, p)); pp1 <- sapply(parts, function(p) cnt_part(d1, p))
A2 <- cbind(`partner (most common ENCOUNTER SOURCE)` = parts,
            setNames(disp3(pp0["rows", ], pp1["rows", ]), c("treatment rows before", "treatment rows after", "treatment rows added")),
            setNames(disp3(pp0["patients", ], pp1["patients", ]), c("treatment patients before", "treatment patients after", "treatment patients added")))
nr <- nf$rows
A3 <- if (nrow(nr)) {
  nr |> group_by(partner, `treatment type` = treatment_type) |>
    summarise(`name-identified rows` = dplyr::n(), patients = npat(ID), .groups = "drop") |>
    mutate(`name-identified rows` = supp_cell(`name-identified rows`), patients = supp_cell(patients))
} else tibble(note = "no name-identified rows")
sheet_A <- list(`Detail rows and patients by treatment type (cohort, all types)` = A1,
                `Treatment rows and patients by partner (types in DEATH_RULE_TREATMENT_TYPES)` = A2,
                `Name-identified MED_ADMIN rows that the fix adds, by the row's own SOURCE (all types; before extractor routing)` = as.data.frame(A3))

# ---- Sheet B: patients per drug --------------------------------------------------------------------------------------------------
drug_pat <- function(d) {
  d |> filter(treatment_type %in% TX_TYPES, !is.na(drug_name), nzchar(trimws(drug_name))) |>
    tidyr::separate_rows(drug_name, sep = "[,;]") |>
    mutate(drug = canonicalize_drug_name(trimws(drug_name))) |> filter(nzchar(drug)) |>
    group_by(drug) |> summarise(n = npat(patient_id), .groups = "drop")
}
b0 <- drug_pat(d0); b1 <- drug_pat(d1)
B <- full_join(rename(b0, pre = n), rename(b1, post = n), by = "drug") |>
  mutate(pre = tidyr::replace_na(pre, 0L), post = tidyr::replace_na(post, 0L)) |>
  filter(pmax(pre, post) >= 11L) |> arrange(desc(post))
sheet_B <- cbind(drug = B$drug, setNames(disp3(B$pre, B$post), c("patients before", "patients after", "patients added")),
                 `ABVD component` = ifelse(B$drug %in% ABVD_COMPONENTS, "yes", ""),
                 `own-label drug` = ifelse(B$drug %in% THREE, "yes", ""))
miss_flag <- setdiff(c(ABVD_COMPONENTS, THREE), B$drug)
if (length(miss_flag)) sheet_B <- rbind(sheet_B, data.frame(drug = paste0(miss_flag, " (fewer than 11 patients before and after)"),
  `patients before` = "", `patients after` = "", `patients added` = "",
  `ABVD component` = ifelse(miss_flag %in% ABVD_COMPONENTS, "yes", ""), `own-label drug` = ifelse(miss_flag %in% THREE, "yes", ""),
  check.names = FALSE))

# ---- Sheet C: treated versus untreated, overall and by partner ------------------------------------------------------------------
tr0 <- unique(d0$patient_id[d0$treatment_type %in% TX_TYPES]); tr1 <- unique(d1$patient_id[d1$treatment_type %in% TX_TYPES])
moved_ids <- setdiff(tr1, tr0)
C_one <- function(ids, label) {
  a <- sum(tr0 %in% ids); b <- sum(tr1 %in% ids)
  data.frame(group = label, `patients in group` = supp_cell(length(ids)),
             setNames(disp3(a, b), c("treated before", "treated after", "untreated to treated")),
             check.names = FALSE, stringsAsFactors = FALSE)
}
C <- bind_rows(C_one(cohort_ids, "all partners"),
               lapply(sort(unique(partner_of)), function(p) C_one(names(partner_of)[partner_of == p], paste0("partner ", p))))
# new type / new drug for patients treated before
first_last <- function(d) d |> filter(treatment_type %in% TX_TYPES, !is.na(date)) |> group_by(patient_id) |>
  summarise(first = min(date), last = max(date), .groups = "drop")
fl0 <- first_last(d0); fl1 <- first_last(d1)
ty0 <- unique(paste(d0$patient_id[d0$treatment_type %in% TX_TYPES], d0$treatment_type[d0$treatment_type %in% TX_TYPES]))
ty1 <- d1n |> filter(treatment_type %in% TX_TYPES) |> distinct(patient_id, treatment_type)
gain_type_ids <- unique(ty1$patient_id[!paste(ty1$patient_id, ty1$treatment_type) %in% ty0 & ty1$patient_id %in% tr0])
dr_pairs <- function(d) { x <- d |> filter(treatment_type %in% TX_TYPES, !is.na(drug_name), nzchar(trimws(drug_name))) |>
    tidyr::separate_rows(drug_name, sep = "[,;]") |> mutate(drug = canonicalize_drug_name(trimws(drug_name))) |> distinct(patient_id, drug)
  paste(x$patient_id, x$drug) }
dp0 <- dr_pairs(d0); dp1 <- dr_pairs(d1)
gain_drug_ids <- setdiff(unique(sub(" .*$", "", setdiff(dp1, dp0))), c(moved_ids, gain_type_ids))
gain_drug_ids <- intersect(gain_drug_ids, tr0)
C2 <- data.frame(measure = c("patients treated before who gain a treatment type", "patients treated before who gain a drug within an existing type (and no new type)"),
                 patients = supp_cell(c(length(gain_type_ids), length(gain_drug_ids))), stringsAsFactors = FALSE)
sheet_C <- list(`Treated and untreated patients` = as.data.frame(C), `Patients treated before who gain something` = C2)

# ---- Sheet D: first and last treatment date shifts ----------------------------------------------------------------------------------
sh <- inner_join(rename(fl0, first0 = first, last0 = last), rename(fl1, first1 = first, last1 = last), by = "patient_id") |>
  mutate(first_earlier = as.integer(first0 - first1), last_later = as.integer(last1 - last0),
         first_later = as.integer(first1 - first0), last_earlier = as.integer(last0 - last1))
stopifnot("[R219.6] a first/last treatment date moved the wrong way (rows were removed?)" =
            !any(sh$first_later > 0L | sh$last_earlier > 0L, na.rm = TRUE))
band_tab <- function(x, label) {
  b <- ua_shift_band(ifelse(is.na(x) | x <= 0L, 0L, x))
  tb <- table(factor(b, levels = levels(b)))
  data.frame(measure = label, band = names(tb), patients = supp_cell(as.integer(tb)), stringsAsFactors = FALSE)
}
D <- bind_rows(band_tab(sh$first_earlier, "first treatment date earlier"), band_tab(sh$last_later, "last treatment date later"))
sheet_D <- list(`Shifts among patients treated both before and after (newly treated patients have no earlier date and are counted on sheet C)` = D)

# ---- Sheet E: regimen label transitions, ever_abvd, first_chemo_abvd ---------------------------------------------------------------------
sheet_E <- list()
if (all(S_COLS %in% names(s0)) && all(S_COLS %in% names(s1))) {
  e0 <- s0 |> filter(patient_id %in% cohort_ids) |> transmute(patient_id, treatment_type, start = as.character(as_day(episode_start)), pre = dplyr::coalesce(regimen_label, "(none)"))
  e1 <- s1 |> filter(patient_id %in% cohort_ids) |> transmute(patient_id, treatment_type, start = as.character(as_day(episode_start)), post = dplyr::coalesce(regimen_label, "(none)"))
  # an episode is matched on patient, type and start date; others print against "(no matching episode ...)"
  tr <- full_join(e0, e1, by = c("patient_id", "treatment_type", "start")) |>
    mutate(pre = dplyr::coalesce(pre, "(no matching episode before)"), post = dplyr::coalesce(post, "(no matching episode after)"))
  E1 <- tr |> filter(treatment_type %in% REGIMEN_SYSTEMIC_TYPES | pre != "(none)" | post != "(none)") |>
    count(`label before` = pre, `label after` = post, name = "episodes") |>
    mutate(changed = ifelse(`label before` != `label after`, "yes", ""),
           `called out` = ifelse(`label before` %in% CALLED_OUT | `label after` %in% CALLED_OUT, "yes", "")) |>
    arrange(desc(changed == "yes"), desc(episodes))
  E1$episodes <- supp_cell(E1$episodes)
  sheet_E[["Regimen label, episodes matched on patient, treatment type and start date (before x after)"]] <- as.data.frame(E1)
  pt_abvd <- function(s) s |> filter(patient_id %in% cohort_ids, treatment_type == "Chemotherapy") |>
    mutate(st = as_day(episode_start)) |> group_by(patient_id) |>
    summarise(first_chemo_abvd = dplyr::coalesce(regimen_label[which.min(st)], "") %in% ABVD_CLS, .groups = "drop")
  fc0 <- pt_abvd(s0); fc1 <- pt_abvd(s1)
  ev0 <- unique(g0$patient_id[isT(g0$ever_abvd)]); ev1 <- unique(g1$patient_id[isT(g1$ever_abvd)])
  f0 <- fc0$patient_id[fc0$first_chemo_abvd]; f1 <- fc1$patient_id[fc1$first_chemo_abvd]
  E2 <- rbind(
    data.frame(measure = "ever_abvd TRUE (patients)", disp3(length(ev0), length(ev1)), changed = supp_cell(length(setdiff(union(ev0, ev1), intersect(ev0, ev1))))),
    data.frame(measure = "first_chemo_abvd TRUE (patients; first Chemotherapy episode labelled ABVD, AVD or JCODE_ABVD, as R/205)",
               disp3(length(f0), length(f1)), changed = supp_cell(length(setdiff(union(f0, f1), intersect(f0, f1))))))
  names(E2) <- c("measure", "before", "after", "added", "patients whose value changed")
  sheet_E[["ever_abvd and first_chemo_abvd, before and after"]] <- E2
} else {
  sheet_E[["Regimen labels"]] <- data.frame(note = paste0("stage2 columns missing; available (post): ", paste(names(s1), collapse = ", ")))
}

# ---- Sheet F: line of therapy -----------------------------------------------------------------------------------------------------------------
if (S_LOT %in% names(s0) && S_LOT %in% names(s1) && "patient_id" %in% names(s0)) {
  lot <- function(s) { x <- s |> filter(patient_id %in% cohort_ids); table(ifelse(is.na(x[[S_LOT]]), "(none)", as.character(x[[S_LOT]]))) }
  l0 <- lot(s0); l1 <- lot(s1); lv <- union(names(l0), names(l1))
  lv <- lv[order(suppressWarnings(as.numeric(lv)), lv)]
  v0 <- as.numeric(l0[lv]); v0[is.na(v0)] <- 0; v1 <- as.numeric(l1[lv]); v1[is.na(v1)] <- 0
  sheet_F <- list(`Episodes by line_of_therapy (stage2)` = cbind(`line of therapy` = lv, setNames(disp3(v0, v1), c("episodes before", "episodes after", "episodes added"))))
} else {
  sheet_F <- list(`Line of therapy` = data.frame(note = paste0("column ", S_LOT, " not in stage2; available (post): ", paste(names(s1), collapse = ", "))))
}

# ---- Sheet G: death rule --------------------------------------------------------------------------------------------------------------------------
if (!is.na(pins$pre_death$path) && !is.na(pins$post_death$path)) {
  dd0 <- vroom::vroom(pins$pre_death$path, col_types = vroom::cols(.default = "c"), show_col_types = FALSE)
  dd1 <- vroom::vroom(pins$post_death$path, col_types = vroom::cols(.default = "c"), show_col_types = FALSE)
  need_cols(names(dd0), DEATH_COLS, "pre death status csv"); need_cols(names(dd1), DEATH_COLS, "post death status csv")
  i0 <- sum(isT(dd0$has_death_record) & isT(dd0$ignored_last_trt_14)); i1 <- sum(isT(dd1$has_death_record) & isT(dd1$ignored_last_trt_14))
  both <- inner_join(select(dd0, ID, a = ignored_last_trt_14), select(dd1, ID, b = ignored_last_trt_14), by = "ID")
  ch <- sum(isT(both$a) != isT(both$b))
  sheet_G <- list(`Deaths ignored under the last-treatment rule (14+ days)` =
    data.frame(measure = c("deaths ignored", "patients whose status changed"),
               rbind(disp3(i0, i1)[1, ], data.frame(pre = "", post = "", added = supp_cell(ch))), check.names = FALSE) |>
      setNames(c("measure", "before", "after", "added / changed")))
} else {
  sheet_G <- list(`Death rule` = data.frame(note = "PENDING: set R2196_PRE_DEATH_STATUS_CSV (the R/219_3 internal csv from the 219.5 run) and R2196_POST_DEATH_STATUS_CSV (from the rerun of R/219_3)"))
}

# ---- Sheet H: the three flags --------------------------------------------------------------------------------------------------------------------------
has_row <- function(g, drug) {
  lab <- tolower(IMMUNE_DRUG_DEFS[[drug]]$names)
  dn <- tolower(ifelse(is.na(g$drug_names), "", g$drug_names))
  in_dn <- Reduce(`|`, lapply(lab, function(w) grepl(paste0("(^|[^a-z])", w), dn)))
  unique(g$patient_id[in_dn | g$treatment_type == drug])
}
H <- bind_rows(lapply(THREE, function(dr) {
  fl <- function(g) unique(g$patient_id[isT(g[[FLAG_OF[[dr]]]])])
  r0 <- setdiff(fl(g0), has_row(g0, dr)); r1 <- setdiff(fl(g1), has_row(g1, dr))
  data.frame(drug = dr, `flag TRUE (patients)` = supp_cell(length(fl(g1))),
             `flagged, no Gantt row: before` = supp_cell(length(r0)), `flagged, no Gantt row: after` = supp_cell(length(r1)),
             check.names = FALSE, stringsAsFactors = FALSE)
}))
sheet_H <- list(`Raw-only patients (flag TRUE, no Gantt row for the drug)` = H)

# ---- Sheet I: rules 4, 5, 6 and the others (counts) ----------------------------------------------------------------------------------------------------------
I1 <- data.frame(rule = c("rows with a medication name and a start date", "rows whose name resolves to a treatment drug",
                          "rule 6: rows whose name resolves to more than one treatment drug (one detail row per drug)",
                          "rule 1/5: rows with a usable code (today's code result kept; no name row)",
                          "rule 7: name rows not added, patient + drug + date already on file from MED_ADMIN",
                          "rule 4: name rows left out, administered dose exactly zero",
                          "name-first rows added (all types, before extractor routing)"),
                 rows = supp_cell(c(cn$rows_with_name, cn$name_rows, cn$multi_drug_rows, cn$usable_code_rows,
                                    cn$already_on_file, cn$zero_dose_dropped, cn$emitted_rows)), stringsAsFactors = FALSE)
I2 <- if (nrow(cn$disagree)) {
  cn$disagree |> mutate(rows = supp_cell(rows)) |> head(40) |> rename(`drug the code names` = code_drug, `drug the name resolves to` = name_drug)
} else data.frame(note = "no row with a usable code naming a different treatment drug")
d_added_by_type <- added |> count(`treatment type` = treatment_type, name = "detail rows added") |> mutate(`detail rows added` = supp_cell(`detail rows added`))
sheet_I <- list(`Rule counts (recomputed from MED_ADMIN with the production function)` = I1,
                `Rule 5: name and code name different treatment drugs, by pair (top 40)` = as.data.frame(I2),
                `Detail rows added in the Gantt detail file, by treatment type` = as.data.frame(d_added_by_type))

# ---- Sheet J: patients whose first chemotherapy episode was ABVD before the fix and is not after (am_Q Task 2) -------------------------
# Measured on the Gantt (episode_number, episode_start, episode_stop, abvd_class, drug_names), the same fields R/205 uses.
# What produces the R/205 figures (read from R/205_lot_output.R lines 262-300 and 372-405):
#  * R/205 matches a baseline and a current episode on (patient_id, treatment_type, episode_number, episode_start). A drug captured
#    earlier can put a new episode before an ABVD episode (its episode_number goes up by one) or move the ABVD episode's start
#    date; the key then matches nothing. The unmatched baseline episode keeps class_205 = NA and, because the drug set printed
#    is read from the current file by the same key, drug set "(none)": the row prints as "ABVD -> (blank)" with set "(none)".
#  * first_chemo_abvd in R/205 takes the class of the earliest-starting chemotherapy row of the merged table. When a new earlier
#    episode (or an episode with a moved start) is the earliest row, that row's class is not ABVD, AVD or JCODE_ABVD, so the
#    patient leaves first_chemo_abvd. When an added drug turns ABVD into ABVD_PLUS the class also leaves the list. ever_abvd is
#    a drug-component flag, so it rises as drugs are captured while first_chemo_abvd falls.
# The sheet counts which of these happens on the real pins.
J_COLS <- c("patient_id", "treatment_type", "episode_number", "episode_start", "episode_stop", "abvd_class", "drug_names")
sheet_J <- list()
supp_split <- function(n) {     # one-way split: when exactly one cell is 1-10 the smallest shown cell is hidden too
  d <- supp_cell(n); small <- n >= 1 & n <= 10
  if (sum(small) == 1L) { cand <- which(!small & n > 0); if (length(cand)) d[cand[which.min(n[cand])]] <- SUPP_WORD }
  d
}
if (all(J_COLS %in% names(g0)) && all(J_COLS %in% names(g1))) {
  chemo_eps <- function(g) g |> filter(treatment_type == "Chemotherapy") |>
    transmute(patient_id, num = suppressWarnings(as.integer(episode_number)), start = as_day(episode_start), stop = as_day(episode_stop),
              cls = ifelse(is.na(abvd_class) | !nzchar(abvd_class), "(blank)", abvd_class), drugs = drug_names)
  c0 <- chemo_eps(g0); c1 <- chemo_eps(g1)
  first_ep <- function(x) x |> filter(!is.na(start)) |> arrange(patient_id, start, num) |> distinct(patient_id, .keep_all = TRUE)
  tok <- function(x) { t <- trimws(unlist(strsplit(ifelse(is.na(x), "", x), "[,;]"))); t <- t[nzchar(t)]; unique(canonicalize_drug_name(t)) }
  f0 <- first_ep(c0) |> filter(cls %in% ABVD_CLS)
  f1 <- first_ep(c1)
  jj <- inner_join(f0, f1, by = "patient_id", suffix = c("0", "1")) |> filter(!cls1 %in% ABVD_CLS)
  n_first0 <- nrow(f0)
  jj$moved <- ifelse(jj$start1 != jj$start0, "first episode starts earlier", "same start date")
  jj$added <- unname(Map(function(a, b) setdiff(tok(b), tok(a)), jj$drugs0, jj$drugs1))
  jj$n_added <- lengths(jj$added)
  J1 <- as.data.frame(count(jj, `regimen label now` = cls1, `first episode start` = moved, name = "patients"))
  J1 <- rbind(data.frame(`regimen label now` = "all patients", `first episode start` = "", patients = supp_cell(nrow(jj)), check.names = FALSE),
              transform(J1, patients = supp_split(patients)))
  # which added drug: one row per (patient, drug); a patient with two added drugs is in two rows (no total printed)
  jd <- tibble(patient_id = rep(jj$patient_id, jj$n_added), drug = as.character(unlist(jj$added) %||% character(0))) |> distinct()
  dcnt <- count(jd, drug, name = "patients") |> arrange(desc(patients))
  big <- dcnt |> filter(patients >= 11L)
  rest_ids <- unique(jd$patient_id[!jd$drug %in% big$drug])
  J2 <- data.frame(`added drug (in the first episode now, not before)` = c(big$drug, "all other added drugs pooled (each fewer than 11 patients)", "no drug added (same drug set)"),
                   `patients (a patient with two added drugs appears twice)` = c(vapply(big$patients, supp_cell, character(1)), supp_cell(length(rest_ids)), supp_cell(sum(jj$n_added == 0L))),
                   check.names = FALSE, stringsAsFactors = FALSE)
  # pre-fix ABVD-family episodes: overlapped by a post-fix episode of the same patient? and does R/205's key still match?
  a0 <- c0 |> filter(cls %in% ABVD_CLS)
  ov <- function(i) { p <- c1[c1$patient_id == a0$patient_id[i], , drop = FALSE]; any(p$start <= a0$stop[i] & p$stop >= a0$start[i], na.rm = TRUE) }
  has_ov <- vapply(seq_len(nrow(a0)), ov, logical(1))
  k4 <- function(x) paste(x$patient_id, x$num, as.character(x$start), sep = "\r")
  key_ok <- k4(a0) %in% k4(c1)
  same_start <- paste(a0$patient_id, as.character(a0$start), sep = "\r") %in% paste(c1$patient_id, as.character(c1$start), sep = "\r")
  reason <- ifelse(key_ok, "R/205 key matches (patient, episode_number, start)",
            ifelse(same_start, "same start date, different episode_number (an earlier episode was added)",
            ifelse(has_ov, "overlapping episode with a different start date (start moved)", "no overlapping episode after the fix")))
  J3a <- data.frame(measure = c("pre-fix ABVD, AVD or JCODE_ABVD chemotherapy episodes", "of these, with no post-fix episode of the same patient overlapping their dates (expected 0)"),
                    episodes = supp_cell(c(nrow(a0), sum(!has_ov))), stringsAsFactors = FALSE)
  if (any(!has_ov)) {
    nov <- a0[!has_ov, , drop = FALSE]
    rs <- ifelse(!nov$patient_id %in% c1$patient_id, "patient has no chemotherapy episode after the fix", "chemotherapy episodes exist after the fix, none overlapping")
    tb <- table(rs)
    J3a <- rbind(J3a, data.frame(measure = paste0("  not overlapped: ", names(tb)), episodes = supp_split(as.integer(tb)), stringsAsFactors = FALSE))
  }
  tr_ <- table(factor(reason, levels = c("R/205 key matches (patient, episode_number, start)", "same start date, different episode_number (an earlier episode was added)",
                                          "overlapping episode with a different start date (start moved)", "no overlapping episode after the fix")))
  J3b <- data.frame(`pre-fix ABVD-family episode: does R/205's matching key still find it after the fix?` = names(tr_), episodes = supp_split(as.integer(tr_)),
                    check.names = FALSE, stringsAsFactors = FALSE)
  # patients whose first chemotherapy episode left the ABVD family, and the same count for R/205's own measure
  J0 <- data.frame(measure = c("patients whose first chemotherapy episode was ABVD, AVD or JCODE_ABVD before the fix",
                               "of these, first episode is not ABVD, AVD or JCODE_ABVD after the fix"),
                   patients = supp_split(c(n_first0, nrow(jj)))[1:2], stringsAsFactors = FALSE)
  sheet_J <- list(`First chemotherapy episode ABVD before the fix (Gantt abvd_class), counts` = J0,
                  `Not ABVD after: regimen label now by whether the first episode's start date moved` = J1,
                  `Not ABVD after: which drug was added to the first episode (top drugs, 11 or more patients; the rest pooled)` = J2,
                  `Pre-fix ABVD-family episodes: overlap with a post-fix episode` = J3a,
                  `Pre-fix ABVD-family episodes: R/205 matching key (why "ABVD -> (blank)" with drug set "(none)" appears)` = J3b)
} else {
  sheet_J <- list(`First-chemo ABVD` = data.frame(note = paste0("Gantt columns missing; available (post): ", paste(names(g1), collapse = ", "))))
}

# ---- internal patient list ----------------------------------------------------------------------------------------------------------------------------------------
dir.create(here::here("output", "internal"), recursive = TRUE, showWarnings = FALSE)
int_csv <- here::here("output", "internal", glue("name_match_patients_{RUN_DATE}.csv"))
internal <- tibble(ID = cohort_ids) |>
  mutate(partner = unname(partner_of[ID]), treated_before = ID %in% tr0, treated_after = ID %in% tr1,
         moved_to_treated = ID %in% moved_ids, gained_type = ID %in% gain_type_ids, gained_drug_in_type = ID %in% gain_drug_ids,
         n_detail_rows_added = as.integer(table(factor(added$patient_id, levels = cohort_ids)))) |>
  left_join(select(sh, ID = patient_id, first_earlier_days = first_earlier, last_later_days = last_later), by = "ID")
stopifnot("[R219.6] internal list: one row per patient" = !anyDuplicated(internal$ID))
readr::write_csv(internal, int_csv)
ign <- suppressWarnings(system2("git", c("-C", shQuote(here::here()), "check-ignore", "-q", file.path("output", "internal", basename(int_csv))),
                                stdout = FALSE, stderr = FALSE))
internal_ignored <- identical(as.integer(ign), 0L)
message(glue("[219.6] internal list written: output/internal/{basename(int_csv)} ({nrow(internal)} rows); git-ignored: {internal_ignored}"))
add_chk("internal list is git-ignored", internal_ignored, paste0("patients in the internal list: ", supp_cell(nrow(internal))))
add_chk("moved to treated = treated after minus treated before (nobody leaves)", length(moved_ids) == length(tr1) - length(tr0),
        paste0("treated before ", supp_cell(length(tr0)), "; treated after ", supp_cell(length(tr1)), "; untreated to treated ", supp_cell(length(moved_ids))))
chk_df <- bind_rows(chk)

# ---- no displayed count of 1-10 anywhere in the aggregate workbook -----------------------------------------------------------------------------------------------
as_blocks <- function(x) if (is.data.frame(x)) list(x) else x
display <- c(as_blocks(sheet_A), as_blocks(sheet_B), as_blocks(sheet_C), as_blocks(sheet_D), as_blocks(sheet_E),
             as_blocks(sheet_F), as_blocks(sheet_G), as_blocks(sheet_H), as_blocks(sheet_I), as_blocks(sheet_J))
bad_cell <- function(df) any(vapply(as.data.frame(df), function(col) {
  if (is.numeric(col)) any(col >= 1 & col <= 10, na.rm = TRUE) else any(grepl("^\\s*([1-9]|10)\\s*$", as.character(col)))
}, logical(1)))
stopifnot("[R219.6] a numeric count of 1-10 reached an aggregate sheet" = !any(vapply(display, bad_cell, logical(1))))

# ---- KEY --------------------------------------------------------------------------------------------------------------------------------------------------------------------
pin_line <- function(p) glue("{p$path}; pinned = {p$pinned}")
key <- tibble(
  item = c("script", "run date", "stage", "pin: pre-fix gantt", "pin: pre-fix detail", "pin: pre-fix stage2", "pin: post-fix gantt",
           "pin: post-fix detail", "pin: post-fix stage2", "pin: pre-fix death status", "pin: post-fix death status", "cohort",
           "name-identified row", "rules", "partner", "episode match (sheet E)", "sheet J", "type move (am_Q 3.5)", "stopping checks", "suppression", "colours"),
  value = c("R/219_6_name_match_report.R (helpers R/utils/utils_treatment.R medadmin_name_first_hits, R/utils/utils_uncoded_admin.R)", RUN_DATE,
            "Phase 219.6 stage 2: before / after comparison of the name-first rule (MEDADMIN_NAME_MATCH_SWITCH)",
            pin_line(pins$pre_gantt), pin_line(pins$pre_detail), pin_line(pins$pre_stage2), pin_line(pins$post_gantt),
            pin_line(pins$post_detail), pin_line(pins$post_stage2),
            if (is.na(pins$pre_death$path)) "not set (death block PENDING)" else pin_line(pins$pre_death),
            if (is.na(pins$post_death$path)) "not set (death block PENDING)" else pin_line(pins$post_death),
            glue("distinct patient_id in the pre-fix gantt ({length(cohort_ids)} patients); identical to the post-fix gantt (checked)"),
            "a detail row with triggering_code NAME:<drug>; the fix adds them for MED_ADMIN rows whose raw medication name resolves to a treatment drug with the pipeline's own vocabulary (ua_name_vocab / ua_resolve_all_names) and that have no usable code",
            "1: name first when no usable code; 4: exactly-zero dose left out for newly captured rows, missing dose kept; 5: usable code naming another treatment drug keeps the code result; 6: one row per drug; 7: patient + drug + date already on file is not added. Counts on sheet I are recomputed from MED_ADMIN with the same production function",
            "most common non-blank ENCOUNTER SOURCE per patient (R/169 rule, assign_primary_source with no R/169 input); sheet A third block uses the MED_ADMIN row's own SOURCE",
            "episodes are matched on patient_id, treatment_type and episode_start; episodes without a match print against '(no matching episode ...)'",
            "Gantt abvd_class, episode_number, episode_start / episode_stop and drug_names, pre-fix and post-fix pins: patients whose first chemotherapy episode was ABVD, AVD or JCODE_ABVD and is not after, by label now, by whether the start moved and by added drug; pre-fix ABVD-family episodes with no overlapping post-fix episode; R/205's matching key (patient, episode_number, start)",
            "Phase 204 name-tier rows of brentuximab, nivolumab and pembrolizumab were typed Chemotherapy; with R2195_OWN_LABELS and R2196_NAME_MATCH on they take the drug's own label. Verified row for row (patient, date, code); a moved row is a type move, not a loss and not an added row. The Death rule check, HL Diagnosis check and real-type checks are separate (QC sheet, with observed counts)",
            "see QC sheet (observed counts for every check); the script stops after the workbook is written if any check fails",
            "counts 1-10 shown <11. Where before + added = after is printed, a hidden small 'added' also hides 'after' ('suppressed'). Sheets print no other totals of their parts",
            "UF blue #0021A5 headers, orange #FA4616 KEY header, Arial"))
stopifnot("[R219.6] KEY item and value lengths differ" = length(key$item) == length(key$value))

# ---- workbook ------------------------------------------------------------------------------------------------------------------------------------------------------------------
wb <- openxlsx::createWorkbook()
hdr  <- openxlsx::createStyle(fontName = "Arial", fontSize = 10, fontColour = "#FFFFFF", fgFill = "#0021A5", textDecoration = "bold")
acc  <- openxlsx::createStyle(fontName = "Arial", fontSize = 10, fontColour = "#FFFFFF", fgFill = "#FA4616", textDecoration = "bold")
ttl  <- openxlsx::createStyle(fontName = "Arial", fontSize = 10, textDecoration = "bold")
body <- openxlsx::createStyle(fontName = "Arial", fontSize = 10, wrapText = TRUE, valign = "top")
rows_written <- integer(0)
write_sheet <- function(nm, x) {
  openxlsx::addWorksheet(wb, nm)
  blocks <- if (is.data.frame(x)) list(x) else x          # blocks are taken by position (a plain data frame has no block name)
  bnames <- names(blocks); if (is.null(bnames)) bnames <- rep("", length(blocks))
  r <- 1L; wmax <- 1L; n_rows <- 0L
  for (i in seq_along(blocks)) {
    df <- as.data.frame(blocks[[i]])
    if (nzchar(bnames[i])) { openxlsx::writeData(wb, nm, bnames[i], startRow = r); openxlsx::addStyle(wb, nm, ttl, rows = r, cols = 1); r <- r + 1L }
    openxlsx::writeData(wb, nm, df, startRow = r)
    openxlsx::addStyle(wb, nm, if (nm == "KEY") acc else hdr, rows = r, cols = seq_len(ncol(df)), gridExpand = TRUE)
    if (nrow(df)) openxlsx::addStyle(wb, nm, body, rows = (r + 1L):(r + nrow(df)), cols = seq_len(ncol(df)), gridExpand = TRUE)
    r <- r + nrow(df) + 3L; wmax <- max(wmax, ncol(df)); n_rows <- n_rows + nrow(df)
  }
  openxlsx::setColWidths(wb, nm, cols = seq_len(wmax), widths = c(60, rep(22, max(0, wmax - 1L)))[seq_len(wmax)])
  rows_written[[nm]] <<- n_rows
}
sheets <- list(KEY = key, A_detail_by_type_partner = sheet_A, B_patients_per_drug = sheet_B, C_treated_untreated = sheet_C,
               D_date_shifts = sheet_D, E_regimen = sheet_E, F_line_of_therapy = sheet_F, G_death_rule = sheet_G,
               H_three_flags = sheet_H, I_rule_counts = sheet_I, J_first_chemo_abvd = sheet_J, QC = chk_df)
for (sn in names(sheets)) write_sheet(sn, sheets[[sn]])
stopifnot("[R219.6] sheet(s) with no data rows before saving" = all(rows_written >= 1L))
dir.create(here::here("output"), showWarnings = FALSE)
out_xlsx <- here::here("output", glue("219_6_name_match_{RUN_DATE}.xlsx"))
openxlsx::saveWorkbook(wb, out_xlsx, overwrite = TRUE)
back <- vapply(names(sheets), function(sn) nrow(openxlsx::read.xlsx(out_xlsx, sheet = sn, colNames = FALSE, skipEmptyRows = FALSE)), integer(1))
if (any(back < 1L)) stop("[R219.6] saved workbook has empty sheet(s): ", paste(names(back)[back < 1L], collapse = ", "))
if (!identical(openxlsx::getSheetNames(out_xlsx)[1], "KEY")) stop("[R219.6] KEY is not the leftmost sheet")
message(glue("[219.6] workbook written: output/{basename(out_xlsx)} (sheets: {paste(names(sheets), collapse = ', ')})"))

# ---- console headline lines (suppressed) -----------------------------------------------------------------------------------------------------------------------------------------
cat("[219.6] --- sheet C: treated / untreated (all partners) ---\n")
print(as.data.frame(C[1, ]), row.names = FALSE)
cat("[219.6] --- sheet H: three flags ---\n")
print(as.data.frame(H), row.names = FALSE)
cat("[219.6] --- sheet I: rule counts ---\n")
print(as.data.frame(I1), row.names = FALSE)
cat("[219.6] --- QC (check, result, observed counts) ---\n")
print_chk(chk_df)

if (any(chk_df$result == "FAIL")) message("[219.6] FAILED: ", paste(chk_df$check[chk_df$result == "FAIL"], collapse = " | "))
stopifnot("[R219.6] a stopping check failed (see QC sheet)" = !any(chk_df$result == "FAIL"))
message("[219.6] REPORT COMPLETE")
