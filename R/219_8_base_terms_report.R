# ==============================================================================
# 219_8_base_terms_report.R -- Phase 219.8: before / after report for base-name terms in the shared name vocabulary
# ==============================================================================
# READ-ONLY. Compares the pre-fix Gantt and detail files with the post-fix files and counts the effect of
# NAME_BASE_TERMS_SWITCH (R/00_config.R, env R2198_BASE_TERMS). Writes one workbook and one internal patient list; no
# pipeline file, config constant or flag is changed. Conventions follow R/219_6_name_match_report.R.
#
# Inputs (pinned by env var; stop if missing; nothing is picked as "most recent")
#   R2198_PRE_GANTT_CSV   REQUIRED  gantt_episodes_180.csv before the fix (runner backup *_pre2198_<date>.csv)
#   R2198_PRE_DETAIL_CSV  REQUIRED  gantt_detail_180.csv before the fix (runner backup)
#   R2198_POST_GANTT_CSV  default output/gantt_episodes_180.csv
#   R2198_POST_DETAIL_CSV default output/gantt_detail_180.csv
#   DuckDB (read-only, one connection opened and closed in one block): ENCOUNTER (ID, SOURCE) for the partner split
# Column names used (R/142 EPISODES_SCHEMA / DETAIL_SCHEMA; .planning/schemas/216_am_audit_schema_20261209.md)
#   gantt:  patient_id, treatment_type, episode_number, episode_start, drug_names, abvd_class
#   detail: patient_id, treatment_type, treatment_date, triggering_code, drug_name
# Outputs
#   output/219_8_base_terms_<RUN_DATE>.xlsx             KEY first; counts 1-10 "<11" with complementary suppression
#   output/internal/base_terms_patients_<RUN_DATE>.csv  patient-level (git-ignored)
#
# Run interactively on HiPerGator (fresh session), after R/tools/run_2198_hpg.R set the pins:
#   module load R/4.5; R --no-save
#   source("R/219_8_base_terms_report.R", local = new.env(parent = globalenv()))
# ==============================================================================

suppressPackageStartupMessages({ library(dplyr); library(glue); library(tibble) })
source("R/00_config.R")
message("=== R/219.8: base-name terms before / after report (read-only) ===")
RUN_DATE <- Sys.getenv("RUN_DATE", format(Sys.Date(), "%Y%m%d"))

# ---- pins -----------------------------------------------------------------------------------------------------------
pin <- function(env, default = NULL) {
  v <- Sys.getenv(env, "")
  list(env = env, path = if (nzchar(v)) v else default, pinned = nzchar(v))
}
pins <- list(
  pre_gantt   = pin("R2198_PRE_GANTT_CSV"),
  pre_detail  = pin("R2198_PRE_DETAIL_CSV"),
  post_gantt  = pin("R2198_POST_GANTT_CSV",  here::here("output", "gantt_episodes_180.csv")),
  post_detail = pin("R2198_POST_DETAIL_CSV", here::here("output", "gantt_detail_180.csv")))
for (p in pins) {
  message(glue("[219.8] pin {p$env}: {p$path %||% '(not set)'} (pinned = {p$pinned})"))
  if (is.null(p$path) || !file.exists(p$path)) stop("[R219.8] required input missing or not set: ", p$env)
}
for (pp in list(c("pre_gantt", "post_gantt"), c("pre_detail", "post_detail")))
  if (identical(normalizePath(pins[[pp[1]]]$path), normalizePath(pins[[pp[2]]]$path)))
    stop("[R219.8] the pre-fix and post-fix pins point at the same file: ", pins[[pp[1]]]$path)
message(glue("[219.8] NAME_BASE_TERMS_SWITCH = {NAME_BASE_TERMS_SWITCH} (env R2198_BASE_TERMS = '{Sys.getenv('R2198_BASE_TERMS')}')"))

# ---- names used (constants; sources above) ---------------------------------------------------------------------------
G_COLS <- c("patient_id", "treatment_type", "episode_number", "episode_start", "drug_names", "abvd_class")
D_COLS <- c("patient_id", "treatment_type", "treatment_date", "triggering_code", "drug_name")
PSEUDO_TYPES <- c("Death", "HL Diagnosis")
CHEMO <- "Chemotherapy"
TX_TYPES <- DEATH_RULE_TREATMENT_TYPES
# Six combinations on the team's To_label list (HL_chemo_combinations_to_label.xlsx, 2026-12-18), supplied by GG on
# 2026-12-21. Semicolon-joined, sorted, as in Gantt drug_names after normalisation. The list is not in docs/combo_audit/.
COMBOS_TO_LABEL <- c(
  "Carmustine;Cytarabine;Etoposide;Melphalan",
  "Carboplatin;Carmustine;Cytarabine;Etoposide;Ifosfamide;Melphalan;Mesna",
  "Cyclophosphamide;Etoposide;Mesna",
  "Cyclophosphamide;Mesna",
  "Carmustine;Cytarabine;Etoposide;Melphalan;Rituximab",
  "Carmustine;Cytarabine;Doxorubicin;Etoposide;Gemcitabine;Melphalan;Vinorelbine Tartrate")
N_TO_LABEL_EXPECTED <- 6L
need_cols <- function(have, need, what) {
  miss <- setdiff(need, have)
  if (length(miss)) stop("[R219.8] ", what, " lacks column(s): ", paste(miss, collapse = ", "), ". Available: ", paste(have, collapse = ", "))
}
as_day <- function(x) as.Date(substr(as.character(x), 1, 10))
npat <- function(x) dplyr::n_distinct(x)
blank0 <- function(x) ifelse(is.na(x) | !nzchar(trimws(x)), "(blank)", trimws(x))

# disp3: pre / post / added with complementary suppression (as R/219_6_name_match_report.R)
disp3 <- function(pre, post) {
  added <- post - pre
  d_pre <- supp_cell(pre); d_post <- supp_cell(post); d_add <- supp_cell(added)
  small <- !is.na(added) & abs(added) >= 1 & abs(added) <= 10      # a small change in either direction is not shown
  d_add[small] <- "<11"
  hide_post <- small & pre >= 11 & post >= 11
  d_post[hide_post] <- SUPP_WORD
  data.frame(pre = d_pre, post = d_post, added = d_add, stringsAsFactors = FALSE)
}
supp_split <- function(n) {     # one-way split: when exactly one cell is 1-10 the smallest shown cell is hidden too
  d <- supp_cell(n); small <- n >= 1 & n <= 10
  if (sum(small) == 1L) { cand <- which(!small & n > 0); if (length(cand)) d[cand[which.min(n[cand])]] <- SUPP_WORD }
  d
}

# ---- load ----------------------------------------------------------------------------------------------------------------
rd <- function(path) vroom::vroom(path, col_types = vroom::cols(.default = "c"), show_col_types = FALSE)
g0 <- rd(pins$pre_gantt$path);  g1 <- rd(pins$post_gantt$path)
d0 <- rd(pins$pre_detail$path); d1 <- rd(pins$post_detail$path)
for (x in list(list(g0, "pre gantt"), list(g1, "post gantt"))) need_cols(names(x[[1]]), G_COLS, x[[2]])
for (x in list(list(d0, "pre detail"), list(d1, "post detail"))) need_cols(names(x[[1]]), D_COLS, x[[2]])
cohort_ids <- unique(g0$patient_id)
stopifnot("[R219.8] pre and post Gantt hold different patient sets (cohort must not change)" = setequal(cohort_ids, unique(g1$patient_id)))
prep_detail <- function(d) {
  d |> filter(patient_id %in% cohort_ids) |>
    mutate(date = as_day(treatment_date), code = ifelse(is.na(triggering_code), "", triggering_code),
           key = paste(patient_id, treatment_type, as.character(as_day(treatment_date)), triggering_code, sep = "\r"))
}
d0 <- prep_detail(d0); d1 <- prep_detail(d1)
message(glue("[219.8] cohort {length(cohort_ids)} patients; detail rows pre {nrow(d0)}, post {nrow(d1)}; gantt rows pre {nrow(g0)}, post {nrow(g1)}"))

# ---- drugs that gained a base term (shared vocabulary; the switch-off vocabulary is the baseline) -----------------------
type_map <- ua_drug_type_map()
bt <- ua_base_terms(type_map, ua_name_vocab(type_map, base_terms = FALSE))
gained <- bt$added
message(glue("[219.8] base terms in the shared vocabulary: {nrow(gained)} (ambiguous pairs: {nrow(bt$ambiguous)})"))
if (!NAME_BASE_TERMS_SWITCH) message("[219.8] SWITCH OFF: this run must reproduce the pre-fix files; no added rows expected")

# ---- DuckDB: ENCOUNTER SOURCE counts (partner) -------------------------------------------------------------------------------
enc <- NULL
open_pcornet_con()
tryCatch({
  duckdb::duckdb_register(pcornet_con, "u219_8r_cohort", tibble(ID = cohort_ids))
  ef <- toupper(DBI::dbListFields(pcornet_con, "ENCOUNTER"))
  need_cols(ef, c("ID", "SOURCE"), "DuckDB table ENCOUNTER")
  enc <- DBI::dbGetQuery(pcornet_con, "SELECT t.ID AS ID, t.SOURCE AS SOURCE, COUNT(*) AS n_enc_at_source FROM ENCOUNTER t JOIN u219_8r_cohort c ON c.ID = t.ID GROUP BY t.ID, t.SOURCE")
}, finally = {
  try(duckdb::duckdb_unregister(pcornet_con, "u219_8r_cohort"), silent = TRUE)
  close_pcornet_con()
})
site <- assign_primary_source(cohort_ids, tibble(ID = character(0), primary_source = character(0)), enc)
partner_of <- setNames(site$site, site$ID)
d0$partner <- unname(partner_of[d0$patient_id]); d1$partner <- unname(partner_of[d1$patient_id])

REAL0 <- !d0$treatment_type %in% PSEUDO_TYPES
REAL1 <- !d1$treatment_type %in% PSEUDO_TYPES
added_key <- setdiff(d1$key[REAL1], d0$key)
added <- d1[d1$key %in% added_key & REAL1, , drop = FALSE]
name_drug <- ifelse(startsWith(added$code, "NAME:"), substring(added$code, 6L), NA_character_)

# ---- Sheet A: per drug that gained a base term -----------------------------------------------------------------------------
# A row belongs to a drug when its code is NAME:<drug> or the drug is listed in drug_name (semicolon-separated).
row_has_drug <- function(d, drug) {
  nm <- strsplit(ifelse(is.na(d$drug_name), "", d$drug_name), "\\s*[;|]\\s*")
  d$code == paste0("NAME:", drug) | vapply(nm, function(z) drug %in% z, logical(1))
}
A_one <- function(drug, term) {
  s0 <- d0[REAL0 & row_has_drug(d0, drug), , drop = FALSE]; s1 <- d1[REAL1 & row_has_drug(d1, drug), , drop = FALSE]
  tibble(drug = drug, term = term, p0 = npat(s0$patient_id), p1 = npat(s1$patient_id),
         dd0 = npat(paste(s0$patient_id, s0$date)), dd1 = npat(paste(s1$patient_id, s1$date)),
         newp = length(setdiff(unique(s1$patient_id), unique(s0$patient_id))))
}
A_raw <- bind_rows(Map(A_one, gained$canonical, gained$term))
sheet_A <- cbind(`drug (canonical)` = A_raw$drug, `base term` = A_raw$term,
                 setNames(disp3(A_raw$p0, A_raw$p1), c("patients before", "patients after", "patients added")),
                 setNames(disp3(A_raw$dd0, A_raw$dd1), c("dose-dates before", "dose-dates after", "dose-dates added")),
                 `new patients (none before)` = supp_cell(A_raw$newp))

# ---- Sheet B: detail rows by type, and added rows by partner ----------------------------------------------------------
all_types <- sort(unique(c(d0$treatment_type, d1$treatment_type)))
r0 <- vapply(all_types, function(t) sum(d0$treatment_type == t), numeric(1))
r1 <- vapply(all_types, function(t) sum(d1$treatment_type == t), numeric(1))
B1 <- cbind(`treatment type` = all_types, setNames(disp3(r0, r1), c("rows before", "rows after", "rows added")))
if (nrow(added)) {
  B2raw <- added |> count(partner = blank0(partner), `treatment type` = treatment_type, name = "n")
  B2 <- data.frame(partner = B2raw$partner, `treatment type` = B2raw$`treatment type`, `rows added` = supp_split(B2raw$n),
                   check.names = FALSE, stringsAsFactors = FALSE)
} else B2 <- data.frame(partner = "(none)", `treatment type` = "(none)", `rows added` = "0", check.names = FALSE)
sheet_B <- list(`Detail rows by treatment type` = B1, `Added rows by partner` = B2)

# ---- Sheet C: patients ----------------------------------------------------------------------------------------------------------
tr0 <- unique(d0$patient_id[d0$treatment_type %in% TX_TYPES]); tr1 <- unique(d1$patient_id[d1$treatment_type %in% TX_TYPES])
newly_treated <- setdiff(tr1, tr0)
pt0 <- unique(paste(d0$patient_id[REAL0], d0$treatment_type[REAL0], sep = "\r"))
pt1 <- unique(paste(d1$patient_id[REAL1], d1$treatment_type[REAL1], sep = "\r"))
gain_type_pairs <- setdiff(pt1, pt0); gain_type_ids <- unique(sub("\r.*$", "", gain_type_pairs))
patient_drugs <- function(d, real) {
  r <- d[real, , drop = FALSE]
  nm <- ifelse(startsWith(r$code, "NAME:"), substring(r$code, 6L), NA_character_)
  parts <- strsplit(ifelse(is.na(r$drug_name), "", r$drug_name), "\\s*[;|]\\s*")
  from_parts <- unlist(Map(function(id, z) if (length(z)) paste(id, z, sep = "\r") else character(0), r$patient_id, parts), use.names = FALSE)
  unique(c(paste(r$patient_id[!is.na(nm)], nm[!is.na(nm)], sep = "\r"), from_parts))
}
dp0 <- patient_drugs(d0, REAL0); dp1 <- patient_drugs(d1, REAL1)
gain_drug_pairs <- setdiff(dp1, dp0); gain_drug_ids <- unique(sub("\r.*$", "", gain_drug_pairs))
C1 <- tibble(measure = c("cohort patients", "patients with a treatment row before", "patients with a treatment row after",
                         "newly treated (untreated before)", "patients gaining a treatment type", "patients gaining a drug (any type)"),
             patients = c(supp_cell(length(cohort_ids)), supp_cell(length(tr0)), supp_cell(length(tr1)), supp_cell(length(newly_treated)),
                          supp_cell(length(gain_type_ids)), supp_cell(length(gain_drug_ids))))
if (length(newly_treated) >= 1 && length(newly_treated) <= 10) C1$patients[3] <- SUPP_WORD   # after = before + small: not printed
gt <- as.data.frame(table(sub("^.*\r", "", gain_type_pairs)), stringsAsFactors = FALSE)
C2 <- if (nrow(gt)) data.frame(`treatment type gained` = gt$Var1, patients = supp_split(gt$Freq), check.names = FALSE) else
  data.frame(`treatment type gained` = "(none)", patients = "0", check.names = FALSE)
sheet_C <- list(Patients = as.data.frame(C1), `Patients gaining a treatment type, by type` = C2)

# ---- Sheet D: regimen labels (episodes) and first-line regimen (patients) ------------------------------------------------------
ep <- function(g) g |> filter(patient_id %in% cohort_ids, treatment_type == CHEMO) |>
  transmute(patient_id, start = as.character(as_day(episode_start)), label = blank0(abvd_class), drugs = drug_names)
e0 <- ep(g0); e1 <- ep(g1)
lv <- sort(unique(c(e0$label, e1$label)))
D1 <- cbind(`regimen label (abvd_class), Chemotherapy episodes` = lv,
            setNames(disp3(as.numeric(table(factor(e0$label, lv))), as.numeric(table(factor(e1$label, lv)))),
                     c("episodes before", "episodes after", "episodes added")))
mm <- inner_join(e0 |> select(patient_id, start, pre = label), e1 |> select(patient_id, start, post = label), by = c("patient_id", "start"))
chg <- mm |> filter(pre != post) |> count(pre, post, name = "n") |> arrange(desc(n))
D2 <- if (nrow(chg)) data.frame(`label before` = chg$pre, `label after` = chg$post, episodes = supp_split(chg$n), check.names = FALSE) else
  data.frame(`label before` = "(none)", `label after` = "(none)", episodes = "0", check.names = FALSE)
first_lab <- function(e) e |> group_by(patient_id) |> arrange(start, .by_group = TRUE) |> summarise(first = dplyr::first(label), .groups = "drop")
f0 <- first_lab(e0); f1 <- first_lab(e1)
fl <- inner_join(f0, f1, by = "patient_id", suffix = c("_pre", "_post"))
n_first_changed <- sum(fl$first_pre != fl$first_post)
lv2 <- sort(unique(c(f0$first, f1$first)))
D3 <- cbind(`first-line regimen (first Chemotherapy episode)` = lv2,
            setNames(disp3(as.numeric(table(factor(f0$first, lv2))), as.numeric(table(factor(f1$first, lv2)))),
                     c("patients before", "patients after", "patients added")))
D4 <- data.frame(measure = c("patients with a Chemotherapy episode before and after", "of these, first-line regimen label changed"),
                 patients = c(supp_cell(nrow(fl)), supp_cell(n_first_changed)), stringsAsFactors = FALSE)
if (n_first_changed >= 1 && n_first_changed <= 10) D4$patients[1] <- SUPP_WORD
sheet_D <- list(`Chemotherapy episode labels` = D1, `Label changes (episodes matched on patient and start)` = D2,
                `First-line regimen` = D3, `First-line label changed` = D4)

# ---- Sheet E: chemotherapy drug combinations -------------------------------------------------------------------------------------
norm_combo <- function(x) vapply(strsplit(ifelse(is.na(x), "", x), "\\s*[;|]\\s*"),
                                 function(z) paste(sort(unique(z[nzchar(z)])), collapse = ";"), character(1))
c0 <- table(norm_combo(e0$drugs)); c1 <- table(norm_combo(e1$drugs))
c0 <- c0[names(c0) != ""]; c1 <- c1[names(c1) != ""]
new_c <- setdiff(names(c1), names(c0)); gone_c <- setdiff(names(c0), names(c1))
allc <- union(names(c0), names(c1))
n0 <- as.numeric(c0[allc]); n0[is.na(n0)] <- 0; n1 <- as.numeric(c1[allc]); n1[is.na(n1)] <- 0
count_of <- function(k, n) if (k %in% allc) n[match(k, allc)] else 0
lab0 <- vapply(COMBOS_TO_LABEL, count_of, numeric(1), n = n0); lab1 <- vapply(COMBOS_TO_LABEL, count_of, numeric(1), n = n1)
n_lab_chg <- sum(lab0 != lab1)
E1 <- data.frame(measure = c("distinct combinations before", "distinct combinations after", "new combinations (none before)",
                             "combinations gone (none after)", "combinations in both with a changed episode count",
                             paste0("To_label combinations available in this script (of ", N_TO_LABEL_EXPECTED, " expected)"),
                             "of those, episode count changes"),
                 value = c(supp_cell(length(c0)), supp_cell(length(c1)), supp_cell(length(new_c)), supp_cell(length(gone_c)),
                           supp_cell(sum(n0 != n1 & n0 > 0 & n1 > 0)), paste(length(COMBOS_TO_LABEL), "combinations"), supp_cell(n_lab_chg)),
                 stringsAsFactors = FALSE)
# Phase 219.9 repair: before and after printed side by side let a difference of 1-10 be read by subtraction; disp3 hides it.
E2 <- cbind(`To_label combination` = COMBOS_TO_LABEL,
            setNames(disp3(as.numeric(lab0), as.numeric(lab1)), c("episodes before", "episodes after", "episodes added")))
sheet_E <- list(`Chemotherapy drug combinations` = E1, `To_label combinations` = E2)

# ---- QC: stopping checks -------------------------------------------------------------------------------------------------------------
chk <- list()
add_chk <- function(check, ok, detail = "") chk[[length(chk) + 1L]] <<- data.frame(check = check, result = if (isTRUE(ok)) "pass" else "FAIL", detail = detail, stringsAsFactors = FALSE)
print_chk <- function(df) for (i in seq_len(nrow(df)))
  message(sprintf("[219.8 QC] %s | %s%s", df$result[i], df$check[i], if (nzchar(df$detail[i])) paste0(" | observed: ", df$detail[i]) else ""))

miss_idx <- which(REAL0 & !d0$key %in% d1$key)
add_chk("no pre-fix real-type detail row is missing afterwards", length(miss_idx) == 0L,
        paste0("pre-fix real rows ", supp_cell(sum(REAL0)), "; missing after: ", supp_cell(length(miss_idx))))
lost_pair <- setdiff(pt0, pt1)
add_chk("no patient loses a treatment type", length(lost_pair) == 0L,
        paste0("patient x type pairs before ", supp_cell(length(pt0)), "; lost: ", supp_cell(length(lost_pair))))
gained_names <- paste0("NAME:", gained$canonical)
n_bad <- sum(!added$code %in% gained_names)
add_chk("every added real-type detail row carries a NAME: triggering code of a drug that gained a base term", n_bad == 0L,
        paste0("added rows ", supp_cell(nrow(added)), "; not of that kind: ", supp_cell(n_bad)))
add_chk("switch off adds no rows", NAME_BASE_TERMS_SWITCH || nrow(added) == 0L, paste0("added rows ", supp_cell(nrow(added))))
dl <- name_match_death_loss(d0, d1, TX_TYPES)
add_chk("Death rows: every Death row lost is a death the configured rule now ignores because the fix added a later treatment date",
        dl$unexplained == 0L,
        paste0("Death rows before ", supp_cell(sum(d0$treatment_type == "Death")), ", after ", supp_cell(sum(d1$treatment_type == "Death")),
               "; lost ", supp_cell(dl$lost), " (not explained ", supp_cell(dl$unexplained), ")"))
hl0 <- d0$key[d0$treatment_type == "HL Diagnosis"]; hl1 <- d1$key[d1$treatment_type == "HL Diagnosis"]
add_chk("HL Diagnosis rows are identical before and after", setequal(hl0, hl1) && length(hl0) == length(hl1),
        paste0("HL Diagnosis rows before ", supp_cell(length(hl0)), ", after ", supp_cell(length(hl1))))
add_chk("treated after = treated before + newly treated (nobody leaves)", length(tr1) == length(tr0) + length(newly_treated) && all(tr0 %in% tr1),
        paste0("treated before ", supp_cell(length(tr0)), "; after ", supp_cell(length(tr1)), "; newly treated ", supp_cell(length(newly_treated))))

# ---- internal patient list ----------------------------------------------------------------------------------------------------------
dir.create(here::here("output", "internal"), recursive = TRUE, showWarnings = FALSE)
int_csv <- here::here("output", "internal", glue("base_terms_patients_{RUN_DATE}.csv"))
internal <- tibble(ID = cohort_ids) |>
  mutate(partner = unname(partner_of[ID]), treated_before = ID %in% tr0, treated_after = ID %in% tr1,
         newly_treated = ID %in% newly_treated, gained_type = ID %in% gain_type_ids, gained_drug = ID %in% gain_drug_ids,
         n_detail_rows_added = as.integer(table(factor(added$patient_id, levels = cohort_ids))))
stopifnot("[R219.8] internal list: one row per patient" = !anyDuplicated(internal$ID))
readr::write_csv(internal, int_csv)
ign <- suppressWarnings(system2("git", c("-C", shQuote(here::here()), "check-ignore", "-q", file.path("output", "internal", basename(int_csv))),
                                stdout = FALSE, stderr = FALSE))
internal_ignored <- identical(as.integer(ign), 0L)
message(glue("[219.8] internal list written: output/internal/{basename(int_csv)} ({nrow(internal)} rows); git-ignored: {internal_ignored}"))
add_chk("internal list is git-ignored", internal_ignored, paste0("patients in the internal list: ", supp_cell(nrow(internal))))
chk_df <- bind_rows(chk)

# ---- no displayed count of 1-10 anywhere in the aggregate workbook ------------------------------------------------------------------
as_blocks <- function(x) if (is.data.frame(x)) list(x) else x
display <- c(as_blocks(sheet_A), as_blocks(sheet_B), as_blocks(sheet_C), as_blocks(sheet_D), as_blocks(sheet_E))
bad_cell <- function(df) any(vapply(as.data.frame(df), function(col) {
  if (is.numeric(col)) any(col >= 1 & col <= 10, na.rm = TRUE) else any(grepl("^\\s*([1-9]|10)\\s*$", as.character(col)))
}, logical(1)))
stopifnot("[R219.8] a numeric count of 1-10 reached an aggregate sheet" = !any(vapply(display, bad_cell, logical(1))))

# ---- KEY ----------------------------------------------------------------------------------------------------------------------------
pin_line <- function(p) glue("{p$path}; pinned = {p$pinned}")
key <- tibble(
  item = c("script", "run date", "stage", "NAME_BASE_TERMS_SWITCH", "pin: pre-fix gantt", "pin: pre-fix detail", "pin: post-fix gantt",
           "pin: post-fix detail", "cohort", "base terms", "added rows", "regimen labels", "combinations", "To_label list",
           "stopping checks", "suppression", "colours"),
  value = c("R/219_8_base_terms_report.R (vocabulary helper ua_base_terms in R/utils/utils_uncoded_admin.R)", RUN_DATE,
            "Phase 219.8: before / after comparison of base-name terms in the shared name vocabulary",
            glue("{NAME_BASE_TERMS_SWITCH} (env R2198_BASE_TERMS = '{Sys.getenv('R2198_BASE_TERMS')}')"),
            pin_line(pins$pre_gantt), pin_line(pins$pre_detail), pin_line(pins$post_gantt), pin_line(pins$post_detail),
            glue("distinct patient_id in the pre-fix gantt ({length(cohort_ids)} patients); identical to the post-fix gantt (checked)"),
            glue("{nrow(gained)} drugs gained a base term; list in .planning/phases/219.8-base-name-terms/added_terms.csv; ambiguous pairs: {nrow(bt$ambiguous)}"),
            "detail rows (real treatment types) whose key (patient, type, date, triggering code) is on the post-fix file only",
            "Gantt abvd_class of Chemotherapy episodes; episodes before / after matched on patient and episode_start; first-line = first Chemotherapy episode by start date",
            "Chemotherapy episodes: drug_names split on ; or |, sorted, joined with ;",
            glue("{length(COMBOS_TO_LABEL)} of {N_TO_LABEL_EXPECTED} combinations hard-coded in the script (the 2026-12-18 To_label list)"),
            "see QC sheet (observed counts for every check); the script stops after the workbook is written if any check fails",
            "counts 1-10 shown <11. Where before + added = after is printed, a hidden small 'added' also hides 'after' ('suppressed')",
            "UF blue #0021A5 headers, orange #FA4616 KEY header, Arial"))
stopifnot("[R219.8] KEY item and value lengths differ" = length(key$item) == length(key$value))

# ---- workbook -------------------------------------------------------------------------------------------------------------------------
wb <- openxlsx::createWorkbook()
hdr  <- openxlsx::createStyle(fontName = "Arial", fontSize = 10, fontColour = "#FFFFFF", fgFill = "#0021A5", textDecoration = "bold")
acc  <- openxlsx::createStyle(fontName = "Arial", fontSize = 10, fontColour = "#FFFFFF", fgFill = "#FA4616", textDecoration = "bold")
ttl  <- openxlsx::createStyle(fontName = "Arial", fontSize = 10, textDecoration = "bold")
body <- openxlsx::createStyle(fontName = "Arial", fontSize = 10, wrapText = TRUE, valign = "top")
rows_written <- integer(0)
write_sheet <- function(nm, x) {
  openxlsx::addWorksheet(wb, nm)
  blocks <- if (is.data.frame(x)) list(x) else x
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
sheets <- list(KEY = key, A_drugs = sheet_A, B_rows = sheet_B, C_patients = sheet_C, D_regimens = sheet_D,
               E_combinations = sheet_E, QC = chk_df)
for (sn in names(sheets)) write_sheet(sn, sheets[[sn]])
stopifnot("[R219.8] sheet(s) with no data rows before saving" = all(rows_written >= 1L))
dir.create(here::here("output"), showWarnings = FALSE)
out_xlsx <- here::here("output", glue("219_8_base_terms_{RUN_DATE}.xlsx"))
openxlsx::saveWorkbook(wb, out_xlsx, overwrite = TRUE)
if (!identical(openxlsx::getSheetNames(out_xlsx)[1], "KEY")) stop("[R219.8] KEY is not the leftmost sheet")
message(glue("[219.8] workbook written: output/{basename(out_xlsx)} (sheets: {paste(names(sheets), collapse = ', ')})"))

# ---- console headline lines (suppressed) -----------------------------------------------------------------------------------------------
cat("[219.8] --- sheet A: drugs that gained a base term ---\n")
print(as.data.frame(sheet_A), row.names = FALSE)
cat("[219.8] --- sheet C: patients ---\n")
print(as.data.frame(sheet_C$Patients), row.names = FALSE)
cat("[219.8] --- sheet D: first-line label changed ---\n")
print(as.data.frame(sheet_D[["First-line label changed"]]), row.names = FALSE)
cat("[219.8] --- QC ---\n")
print_chk(chk_df)

if (any(chk_df$result == "FAIL")) message("[219.8] FAILED: ", paste(chk_df$check[chk_df$result == "FAIL"], collapse = " | "))
stopifnot("[R219.8] a stopping check failed (see QC sheet)" = !any(chk_df$result == "FAIL"))
message("[219.8] BASE TERMS REPORT COMPLETE")
