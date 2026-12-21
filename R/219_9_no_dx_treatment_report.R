# ==============================================================================
# 219_9_no_dx_treatment_report.R -- Phase 219.9: before / after report, diagnosis codes no longer count as treatment
# ==============================================================================
# READ-ONLY. Compares the pre-fix Gantt and detail files with the post-fix files and counts the effect of
# DX_AS_TREATMENT_SWITCH (R/00_config.R, env R2199_DX_TREATMENT). Writes one workbook and one internal patient list; no
# pipeline file, config constant or flag is changed. Conventions follow R/219_8_base_terms_report.R.
#
# Inputs (pinned by env var; stop if missing; nothing is picked as "most recent")
#   R2199_PRE_GANTT_CSV   REQUIRED  gantt_episodes_180.csv before the fix (runner backup *_pre2199_<date>.csv)
#   R2199_PRE_DETAIL_CSV  REQUIRED  gantt_detail_180.csv before the fix (runner backup)
#   R2199_POST_GANTT_CSV  default output/gantt_episodes_180.csv
#   R2199_POST_DETAIL_CSV default output/gantt_detail_180.csv
#   DuckDB (read-only, opened and closed in one block each): ENCOUNTER (ID, SOURCE) for the partner split;
#   TUMOR_REGISTRY_ALL through build_tr_treatment_flags() (R/utils/utils_cancer.R, the R/203 logic)
# Column names used (R/142 EPISODES_SCHEMA / DETAIL_SCHEMA; .planning/schemas/216_am_audit_schema_20261209.md)
#   gantt:  patient_id, treatment_type, episode_number, episode_start, episode_stop, episode_length_days,
#           distinct_dates_in_episode, drug_names, abvd_class
#   detail: patient_id, treatment_type, treatment_date, triggering_code, drug_name, episode_number
# Outputs
#   output/219_9_no_dx_treatment_<RUN_DATE>.xlsx             KEY first; counts 1-10 "<11" with complementary suppression
#   output/internal/no_dx_treatment_patients_<RUN_DATE>.csv  patient-level (git-ignored)
#
# Run interactively on HiPerGator (fresh session), after R/tools/run_2199_hpg.R set the pins:
#   module load R/4.5; R --no-save
#   source("R/219_9_no_dx_treatment_report.R", local = new.env(parent = globalenv()))
# ==============================================================================

suppressPackageStartupMessages({ library(dplyr); library(glue); library(tibble) })
source("R/00_config.R")
message("=== R/219.9: no-diagnosis-treatment before / after report (read-only) ===")
RUN_DATE <- Sys.getenv("RUN_DATE", format(Sys.Date(), "%Y%m%d"))

# ---- pins -----------------------------------------------------------------------------------------------------------
pin <- function(env, default = NULL) {
  v <- Sys.getenv(env, "")
  list(env = env, path = if (nzchar(v)) v else default, pinned = nzchar(v))
}
pins <- list(
  pre_gantt   = pin("R2199_PRE_GANTT_CSV"),
  pre_detail  = pin("R2199_PRE_DETAIL_CSV"),
  post_gantt  = pin("R2199_POST_GANTT_CSV",  here::here("output", "gantt_episodes_180.csv")),
  post_detail = pin("R2199_POST_DETAIL_CSV", here::here("output", "gantt_detail_180.csv")))
for (p in pins) {
  message(glue("[219.9] pin {p$env}: {p$path %||% '(not set)'} (pinned = {p$pinned})"))
  if (is.null(p$path) || !file.exists(p$path)) stop("[R219.9] required input missing or not set: ", p$env)
}
for (pp in list(c("pre_gantt", "post_gantt"), c("pre_detail", "post_detail")))
  if (identical(normalizePath(pins[[pp[1]]]$path), normalizePath(pins[[pp[2]]]$path)))
    stop("[R219.9] the pre-fix and post-fix pins point at the same file: ", pins[[pp[1]]]$path)
message(glue("[219.9] DX_AS_TREATMENT_SWITCH = {DX_AS_TREATMENT_SWITCH} (env R2199_DX_TREATMENT = '{Sys.getenv('R2199_DX_TREATMENT')}')"))
if (DX_AS_TREATMENT_SWITCH) message("[219.9] SWITCH ON: this run must reproduce the pre-fix files; no removed rows expected")

# ---- names used (constants; sources above) ---------------------------------------------------------------------------
G_COLS <- c("patient_id", "treatment_type", "episode_number", "episode_start", "episode_stop", "episode_length_days",
            "distinct_dates_in_episode", "drug_names", "abvd_class")
D_COLS <- c("patient_id", "treatment_type", "treatment_date", "triggering_code", "drug_name", "episode_number")
PSEUDO_TYPES <- c("Death", "HL Diagnosis")
CHEMO <- "Chemotherapy"; IMMUNO <- "Immunotherapy"
TX_TYPES <- DEATH_RULE_TREATMENT_TYPES
TR_NOTX_TYPES <- c("chemo", "radiation", "immuno", "sct")     # as R/203_no_treatment_characterization.R
OWN_DRUG_REGEX <- "brentuximab|nivolumab|pembrolizumab"
DX_SET <- ndx_dx_code_set()
need_cols <- function(have, need, what) {
  miss <- setdiff(need, have)
  if (length(miss)) stop("[R219.9] ", what, " lacks column(s): ", paste(miss, collapse = ", "), ". Available: ", paste(have, collapse = ", "))
}
as_day <- function(x) as.Date(substr(as.character(x), 1, 10))
npat <- function(x) dplyr::n_distinct(x)
blank0 <- function(x) ifelse(is.na(x) | !nzchar(trimws(x)), "(blank)", trimws(x))
lose_label <- function(df) { df$change <- sub("^-", "", df$change); df }   # a count of patients who lose something

# ---- load ----------------------------------------------------------------------------------------------------------------
rd <- function(path) vroom::vroom(path, col_types = vroom::cols(.default = "c"), show_col_types = FALSE)
g0 <- rd(pins$pre_gantt$path);  g1 <- rd(pins$post_gantt$path)
d0 <- rd(pins$pre_detail$path); d1 <- rd(pins$post_detail$path)
for (x in list(list(g0, "pre gantt"), list(g1, "post gantt"))) need_cols(names(x[[1]]), G_COLS, x[[2]])
for (x in list(list(d0, "pre detail"), list(d1, "post detail"))) need_cols(names(x[[1]]), D_COLS, x[[2]])
cohort_ids <- unique(g0$patient_id)
stopifnot("[R219.9] pre and post Gantt hold different patient sets (cohort must not change)" = setequal(cohort_ids, unique(g1$patient_id)))
prep_detail <- function(d) {
  d |> filter(patient_id %in% cohort_ids) |>
    mutate(date = as_day(treatment_date), code = ifelse(is.na(triggering_code), "", triggering_code),
           key = paste(patient_id, treatment_type, as.character(as_day(treatment_date)), triggering_code, sep = "\r"))
}
d0 <- prep_detail(d0); d1 <- prep_detail(d1)
message(glue("[219.9] cohort {length(cohort_ids)} patients; detail rows pre {nrow(d0)}, post {nrow(d1)}; gantt rows pre {nrow(g0)}, post {nrow(g1)}"))
message(glue("[219.9] diagnosis codes treated as a treatment source before the change: {paste(DX_SET, collapse = ', ')}"))

# ---- DuckDB block 1: ENCOUNTER SOURCE counts (partner) -------------------------------------------------------------------------
enc <- NULL
open_pcornet_con()
tryCatch({
  duckdb::duckdb_register(pcornet_con, "u219_9r_cohort", tibble(ID = cohort_ids))
  ef <- toupper(DBI::dbListFields(pcornet_con, "ENCOUNTER"))
  need_cols(ef, c("ID", "SOURCE"), "DuckDB table ENCOUNTER")
  enc <- DBI::dbGetQuery(pcornet_con, "SELECT t.ID AS ID, t.SOURCE AS SOURCE, COUNT(*) AS n_enc_at_source FROM ENCOUNTER t JOIN u219_9r_cohort c ON c.ID = t.ID GROUP BY t.ID, t.SOURCE")
}, finally = {
  try(duckdb::duckdb_unregister(pcornet_con, "u219_9r_cohort"), silent = TRUE)
  close_pcornet_con()
})
site <- assign_primary_source(cohort_ids, tibble(ID = character(0), primary_source = character(0)), enc)
partner_of <- setNames(site$site, site$ID)
d0$partner <- unname(partner_of[d0$patient_id]); d1$partner <- unname(partner_of[d1$patient_id])

REAL0 <- !d0$treatment_type %in% PSEUDO_TYPES
REAL1 <- !d1$treatment_type %in% PSEUDO_TYPES
is_dx0 <- ndx_is_dx_code(d0$code)
rm_idx <- ndx_removed(d0, d1, REAL0)
removed <- d0[rm_idx, , drop = FALSE]
added_idx <- which(REAL1 & !d1$key %in% d0$key)

# ---- Sheet A: rows ---------------------------------------------------------------------------------------------------------------
tx_real <- sort(unique(c(d0$treatment_type[REAL0], d1$treatment_type[REAL1])))
r0 <- vapply(tx_real, function(t) sum(d0$treatment_type == t), numeric(1))
r1 <- vapply(tx_real, function(t) sum(d1$treatment_type == t), numeric(1))
A1 <- cbind(`treatment type` = tx_real, setNames(ndx_disp3(r0, r1), c("rows before", "rows after", "rows removed (change)")))
if (nrow(removed)) {
  A2raw <- removed |> count(`treatment type` = treatment_type, `triggering code` = blank0(triggering_code), name = "n")
  A2raw <- A2raw[order(A2raw$`treatment type`, A2raw$`triggering code`), ]
  A2 <- data.frame(`treatment type` = A2raw$`treatment type`, `triggering code` = A2raw$`triggering code`,
                   `rows removed` = unlist(lapply(split(A2raw$n, A2raw$`treatment type`), ndx_split), use.names = FALSE),
                   check.names = FALSE, stringsAsFactors = FALSE)
  A3raw <- removed |> count(`treatment type` = treatment_type, partner = blank0(partner), name = "n") |> arrange(`treatment type`, partner)
  A3 <- data.frame(`treatment type` = A3raw$`treatment type`, partner = A3raw$partner,
                   `rows removed` = unlist(lapply(split(A3raw$n, A3raw$`treatment type`), ndx_split), use.names = FALSE),
                   check.names = FALSE, stringsAsFactors = FALSE)
} else {
  A2 <- data.frame(`treatment type` = "(none)", `triggering code` = "(none)", `rows removed` = "0", check.names = FALSE)
  A3 <- data.frame(`treatment type` = "(none)", partner = "(none)", `rows removed` = "0", check.names = FALSE)
}
sheet_A <- list(`Detail rows by treatment type` = A1, `Removed rows by treatment type and triggering code` = A2,
                `Removed rows by treatment type and partner` = A3)

# ---- Sheet B: patients -----------------------------------------------------------------------------------------------------------
pat_type <- function(d, real, tp) unique(d$patient_id[real & d$treatment_type == tp])
B_types <- c(tx_real[tx_real %in% TX_TYPES])
b_pre <- lapply(B_types, function(t) pat_type(d0, REAL0, t)); b_post <- lapply(B_types, function(t) pat_type(d1, REAL1, t))
tr0 <- unique(d0$patient_id[REAL0 & d0$treatment_type %in% TX_TYPES]); tr1 <- unique(d1$patient_id[REAL1 & d1$treatment_type %in% TX_TYPES])
n_pre <- c(vapply(b_pre, length, numeric(1)), length(tr0)); n_post <- c(vapply(b_post, length, numeric(1)), length(tr1))
n_lose <- c(vapply(seq_along(B_types), function(i) length(setdiff(b_pre[[i]], b_post[[i]])), numeric(1)), length(setdiff(tr0, tr1)))
n_gain <- c(vapply(seq_along(B_types), function(i) length(setdiff(b_post[[i]], b_pre[[i]])), numeric(1)), length(setdiff(tr1, tr0)))
b3 <- ndx_disp3(n_pre, n_post)
B1 <- cbind(`treatment type` = c(B_types, "(any treatment)"),
            setNames(cbind(b3[, c("pre", "post")], lose_label(b3)[, "change", drop = FALSE]),
                     c("patients before", "patients after", "patients who lose the type")))
untreated_now <- setdiff(tr0, tr1)       # treated before, untreated after
untreated_part <- tibble(patient_id = untreated_now, partner = blank0(unname(partner_of[untreated_now])))

# DuckDB block 2 (inside build_tr_treatment_flags, which opens and closes its own connection): registry first-course
tr_given_ids <- character(0)
if (length(untreated_now)) {
  tr_tx <- build_tr_treatment_flags(ids = untreated_now)
  tr_given_ids <- unique(as.character(tr_tx$ID[tr_tx$trtype %in% TR_NOTX_TYPES & tr_tx$tr_given %in% TRUE]))
}
untreated_part$tr_treated <- untreated_part$patient_id %in% tr_given_ids
B2raw <- untreated_part |> group_by(partner) |> summarise(n = n(), n_tr = sum(tr_treated), .groups = "drop") |> arrange(partner)
if (nrow(B2raw)) {
  B2 <- data.frame(partner = B2raw$partner, `no longer treated at all` = ndx_split(B2raw$n),
                   `of those, registry record says treated` = ndx_split(B2raw$n_tr), check.names = FALSE, stringsAsFactors = FALSE)
  B2 <- rbind(B2, data.frame(partner = "all partners", `no longer treated at all` = supp_cell(length(untreated_now)),
                             `of those, registry record says treated` = supp_cell(length(tr_given_ids)), check.names = FALSE))
} else B2 <- data.frame(partner = "(none)", `no longer treated at all` = "0", `of those, registry record says treated` = "0", check.names = FALSE)
B3 <- data.frame(measure = c("cohort patients", "patients with a treatment row before"),
                 patients = c(supp_cell(length(cohort_ids)), supp_cell(length(tr0))), stringsAsFactors = FALSE)
sheet_B <- list(`Patients with the type, before and after` = B1, `Patients treated before and untreated after, by partner` = B2,
                `Cohort` = B3)

# ---- Sheet C: episodes -------------------------------------------------------------------------------------------------------------
ep <- function(g) g |> filter(patient_id %in% cohort_ids, !treatment_type %in% PSEUDO_TYPES) |>
  transmute(patient_id, treatment_type, episode_number = as.character(episode_number), start = as_day(episode_start), stop = as_day(episode_stop),
            len = suppressWarnings(as.numeric(episode_length_days)), n_dates = suppressWarnings(as.numeric(distinct_dates_in_episode)),
            drugs = drug_names, label = blank0(abvd_class))
e0 <- ep(g0); e1 <- ep(g1)
dd <- d0[REAL0 & !is.na(d0$episode_number), , drop = FALSE]
dd$ekey <- paste(dd$patient_id, dd$treatment_type, dd$episode_number, sep = "\r")
all_dx_ep <- tapply(is_dx0[REAL0 & !is.na(d0$episode_number)], dd$ekey, all)
dx_only_keys <- names(all_dx_ep)[as.logical(all_dx_ep)]
fates <- ndx_episode_fates(e0, e1, dx_only_keys)
e0$fate <- fates$fate[match(paste(e0$patient_id, e0$treatment_type, e0$episode_number, sep = "\r"), fates$ekey)]
n_ep_added <- ndx_episodes_added(e0, e1)
ep_types <- sort(unique(c(e0$treatment_type, e1$treatment_type)))
c0 <- vapply(ep_types, function(t) sum(e0$treatment_type == t), numeric(1)); c1 <- vapply(ep_types, function(t) sum(e1$treatment_type == t), numeric(1))
fate_n <- function(t, f) sum(e0$treatment_type == t & e0$fate == f)
C1 <- cbind(`treatment type` = ep_types, setNames(ndx_disp3(c0, c1), c("episodes before", "episodes after", "episodes (change)")))
fate_tab <- do.call(rbind, lapply(ep_types, function(t) {
  n <- vapply(NDX_FATES, function(f) fate_n(t, f), numeric(1))
  data.frame(`treatment type` = t, outcome = NDX_FATES, episodes = ndx_split(n), check.names = FALSE, stringsAsFactors = FALSE)
}))
C3 <- do.call(rbind, lapply(ep_types, function(t) data.frame(
  `treatment type` = t, `median length (days) before` = ndx_median(e0$len[e0$treatment_type == t]),
  `median length (days) after` = ndx_median(e1$len[e1$treatment_type == t]), check.names = FALSE, stringsAsFactors = FALSE)))
sheet_C <- list(`Episodes by treatment type` = C1, `What happened to each pre-fix episode` = fate_tab,
                `Episode length` = C3)

# ---- Sheet D: dates ----------------------------------------------------------------------------------------------------------------
fl_type <- ndx_first_last(d0[REAL0, ], d1[REAL1, ], TX_TYPES, by_type = TRUE)
fl_any  <- ndx_first_last(d0[REAL0, ], d1[REAL1, ], TX_TYPES, by_type = FALSE)
fl <- rbind(fl_type, fl_any)
band_tab <- function(shift) {
  do.call(rbind, lapply(sort(unique(fl$treatment_type)), function(t) {
    s <- shift[fl$treatment_type == t]; s <- s[!is.na(s) & s > 0]
    n <- as.numeric(table(ndx_band(s)))
    data.frame(`treatment type` = t, band = NDX_BANDS, patients = ndx_split(n), check.names = FALSE, stringsAsFactors = FALSE)
  }))
}
n_both <- vapply(sort(unique(fl$treatment_type)), function(t) sum(fl$treatment_type == t), numeric(1))
D0 <- data.frame(`treatment type` = names(n_both), `patients with the type before and after` = supp_cell(n_both),
                 check.names = FALSE, stringsAsFactors = FALSE)
D1 <- band_tab(fl$first_shift); D2 <- band_tab(fl$last_shift)
hl <- function(d) { x <- d[d$treatment_type == "HL Diagnosis" & !is.na(d$date), ]; tapply(as.numeric(x$date), x$patient_id, min) }
hl0 <- hl(d0); hl1 <- hl(d1)
ch0 <- fl_type[fl_type$treatment_type == CHEMO, ]
rel0 <- ch0$first0 - hl0[ch0$patient_id]; rel1 <- ch0$first1 - hl1[ch0$patient_id]
ok_rel <- !is.na(rel0) & !is.na(rel1)
D3 <- data.frame(measure = c("patients with Chemotherapy before and after and an HL Diagnosis date",
                             "median days from HL diagnosis to first Chemotherapy date, before",
                             "median days from HL diagnosis to first Chemotherapy date, after"),
                 value = c(supp_cell(sum(ok_rel)), ndx_median(rel0[ok_rel]), ndx_median(rel1[ok_rel])), stringsAsFactors = FALSE)
sheet_D <- list(`Patients with the type on both sides` = D0, `First treatment date moves later (patients)` = D1,
                `Last treatment date moves earlier (patients)` = D2, `First Chemotherapy date relative to HL diagnosis` = D3)

# ---- Sheet E: regimens -------------------------------------------------------------------------------------------------------------------
x0 <- e0[e0$treatment_type == CHEMO, ]; x1 <- e1[e1$treatment_type == CHEMO, ]
lv <- sort(unique(c(x0$label, x1$label)))
E1 <- cbind(`regimen label (abvd_class), Chemotherapy episodes` = lv,
            setNames(ndx_disp3(as.numeric(table(factor(x0$label, lv))), as.numeric(table(factor(x1$label, lv)))),
                     c("episodes before", "episodes after", "episodes (change)")))
first_lab <- function(e) e |> group_by(patient_id) |> arrange(start, .by_group = TRUE) |> summarise(first = dplyr::first(label), .groups = "drop")
f0 <- first_lab(x0); f1 <- first_lab(x1)
lv2 <- sort(unique(c(f0$first, f1$first)))
E2 <- cbind(`first-line regimen (first Chemotherapy episode)` = lv2,
            setNames(ndx_disp3(as.numeric(table(factor(f0$first, lv2))), as.numeric(table(factor(f1$first, lv2)))),
                     c("patients before", "patients after", "patients (change)")))
has_line <- function(x) unique(x$patient_id[first_line_eligible(ifelse(x$label == "(blank)", NA_character_, x$label)) %in% TRUE])
l0 <- has_line(x0); l1 <- has_line(x1)
E3 <- cbind(measure = "patients with a recognised regimen (first_line_eligible() label on a Chemotherapy episode)",
            setNames(ndx_disp3(length(l0), length(l1)), c("before", "after", "change")))
sheet_E <- list(`Chemotherapy episode labels` = E1, `First-line regimen` = E2, `Recognised regimen` = E3)

# ---- Sheet F: death rule -------------------------------------------------------------------------------------------------------------------
dc <- ndx_death_changes(d0, d1, TX_TYPES)
F1 <- data.frame(measure = c("Death rows kept, before", "Death rows kept, after", "deaths kept after the change that the rule ignored before",
                             "deaths kept before that the rule ignores after", "newly kept deaths not explained by the rule"),
                 value = c(supp_cell(dc$kept_before), ndx_disp3(dc$kept_before, dc$kept_after)$post, supp_cell(dc$gained_explained),
                           supp_cell(dc$lost), supp_cell(dc$unexplained)), stringsAsFactors = FALSE)
if (dc$gained >= 1 && dc$gained <= 10) F1$value[2] <- SUPP_WORD
if (dc$gained > 10 && dc$kept_before >= 1 && dc$kept_before <= 10) F1$value[3] <- SUPP_WORD
sheet_F <- list(`Death rule` = F1)

# ---- Sheet G: immunotherapy ----------------------------------------------------------------------------------------------------------------------
g_e0 <- e0[e0$treatment_type == IMMUNO, ]; g_e1 <- e1[e1$treatment_type == IMMUNO, ]
own0 <- e0[e0$treatment_type %in% OWN_DRUG_LABELS | grepl(OWN_DRUG_REGEX, tolower(ifelse(is.na(e0$drugs), "", e0$drugs))), ]
rem_imm <- g_e0[g_e0$fate == NDX_FATES[1], ]
rem_ov <- vapply(seq_len(nrow(rem_imm)), function(i) {
  o <- own0[own0$patient_id == rem_imm$patient_id[i], ]
  nrow(o) > 0 && any(o$start <= rem_imm$stop[i] & o$stop >= rem_imm$start[i], na.rm = TRUE)
}, logical(1))
n_rem <- nrow(rem_imm); n_ov <- sum(rem_ov); n_nov <- n_rem - n_ov
G1 <- rbind(
  cbind(measure = "Immunotherapy episodes", setNames(ndx_disp3(nrow(g_e0), nrow(g_e1)), c("before", "after", "change"))),
  cbind(measure = "patients with an Immunotherapy episode", setNames(ndx_disp3(npat(g_e0$patient_id), npat(g_e1$patient_id)), c("before", "after", "change"))))
G2 <- data.frame(measure = c("removed Immunotherapy episodes (visit diagnosis codes only)",
                             "of these, overlapping an episode of brentuximab, nivolumab or pembrolizumab (any day in common)",
                             "of these, overlapping none"),
                 episodes = c(ndx_part_total(n_rem, n_ov, n_nov), ndx_split(c(n_ov, n_nov))[1], ndx_split(c(n_ov, n_nov))[2]),
                 stringsAsFactors = FALSE)
sheet_G <- list(`Immunotherapy type` = G1, `Removed visit-code episodes against the three own-label drugs` = G2)

# ---- QC: stopping checks ---------------------------------------------------------------------------------------------------------------------------
chk <- list()
add_chk <- function(check, ok, detail = "", na = FALSE) chk[[length(chk) + 1L]] <<- data.frame(
  check = check, result = if (na) "n/a" else if (isTRUE(ok)) "pass" else "FAIL", detail = detail, stringsAsFactors = FALSE)
print_chk <- function(df) for (i in seq_len(nrow(df)))
  message(sprintf("[219.9 QC] %s | %s%s", df$result[i], df$check[i], if (nzchar(df$detail[i])) paste0(" | observed: ", df$detail[i]) else ""))

n_removed_not_dx <- sum(!ndx_is_dx_code(removed$code))
add_chk("every removed real-type detail row has a diagnosis triggering code from the lists", n_removed_not_dx == 0L,
        paste0("removed rows ", supp_cell(nrow(removed)), "; with another code: ", supp_cell(n_removed_not_dx)))
nondx_lost <- sum(REAL0 & !is_dx0 & !d0$key %in% d1$key)
add_chk("no row with any other triggering code is lost", nondx_lost == 0L,
        paste0("pre-fix real rows with another code ", supp_cell(sum(REAL0 & !is_dx0)), "; lost: ", supp_cell(nondx_lost)))
add_chk("no real-type row is added", length(added_idx) == 0L, paste0("rows added: ", supp_cell(length(added_idx))))
h0 <- d0$key[d0$treatment_type == "HL Diagnosis"]; h1 <- d1$key[d1$treatment_type == "HL Diagnosis"]
add_chk("HL Diagnosis rows are identical before and after", setequal(h0, h1) && length(h0) == length(h1),
        paste0("HL Diagnosis rows before ", supp_cell(length(h0)), ", after ", supp_cell(length(h1))))
add_chk("Death rows differ only as the death rule explains (none lost; every newly kept death was ignored only because of a diagnosis-code date)",
        dc$unexplained == 0L,
        paste0("Death rows before ", supp_cell(dc$kept_before), ", after ", supp_cell(dc$kept_after),
               "; lost ", supp_cell(dc$lost), "; newly kept ", supp_cell(dc$gained), " (not explained ", supp_cell(dc$unexplained), ")"))
n_ep_lost <- sum(e0$fate == NDX_FATES[6])
add_chk("every pre-fix episode that is not diagnosis-only still has an episode after", n_ep_lost == 0L, paste0("episodes lost: ", supp_cell(n_ep_lost)))
add_chk("no episode is added", n_ep_added == 0L, paste0("post-fix episodes overlapping no pre-fix episode: ", supp_cell(n_ep_added)))
add_chk("no episode gains dates", sum(e0$fate == NDX_FATES[5]) == 0L, paste0("episodes with more dates: ", supp_cell(sum(e0$fate == NDX_FATES[5]))))
add_chk("nobody gains a treatment type or becomes treated", all(n_gain == 0), paste0("patient x type gains: ", supp_cell(sum(n_gain))))
add_chk("switch on removes no rows", !DX_AS_TREATMENT_SWITCH || nrow(removed) == 0L, paste0("removed rows ", supp_cell(nrow(removed))))
add_chk("switch on reproduces the pre-fix files (checked by tests/testthat/test-219-9-no-dx-treatment.R on fixtures, not here)", TRUE,
        "unit test", na = TRUE)

# ---- internal patient list -------------------------------------------------------------------------------------------------------------------------
dir.create(here::here("output", "internal"), recursive = TRUE, showWarnings = FALSE)
int_csv <- here::here("output", "internal", glue("no_dx_treatment_patients_{RUN_DATE}.csv"))
lost_any_type <- unique(unlist(lapply(seq_along(B_types), function(i) setdiff(b_pre[[i]], b_post[[i]]))))
internal <- tibble(ID = cohort_ids) |>
  mutate(partner = unname(partner_of[ID]), treated_before = ID %in% tr0, treated_after = ID %in% tr1,
         untreated_now = ID %in% untreated_now, tr_says_treated = ID %in% tr_given_ids, lost_a_type = ID %in% lost_any_type,
         n_detail_rows_removed = as.integer(table(factor(removed$patient_id, levels = cohort_ids))))
stopifnot("[R219.9] internal list: one row per patient" = !anyDuplicated(internal$ID))
readr::write_csv(internal, int_csv)
ign <- suppressWarnings(system2("git", c("-C", shQuote(here::here()), "check-ignore", "-q", file.path("output", "internal", basename(int_csv))),
                                stdout = FALSE, stderr = FALSE))
internal_ignored <- identical(as.integer(ign), 0L)
message(glue("[219.9] internal list written: output/internal/{basename(int_csv)} ({nrow(internal)} rows); git-ignored: {internal_ignored}"))
add_chk("internal list is git-ignored", internal_ignored, paste0("patients in the internal list: ", supp_cell(nrow(internal))))
chk_df <- bind_rows(chk)

# ---- no displayed count of 1-10 anywhere in the aggregate workbook ----------------------------------------------------------------------------------
as_blocks <- function(x) if (is.data.frame(x)) list(x) else x
display <- c(as_blocks(sheet_A), as_blocks(sheet_B), as_blocks(sheet_C), as_blocks(sheet_D), as_blocks(sheet_E),
             as_blocks(sheet_F), as_blocks(sheet_G))
stopifnot("[R219.9] a number of 1-10 reached an aggregate sheet" = !any(vapply(display, ndx_has_bare_small, logical(1))))

# ---- KEY ------------------------------------------------------------------------------------------------------------------------------------------------
pin_line <- function(p) glue("{p$path}; pinned = {p$pinned}")
key <- tibble(
  item = c("script", "run date", "stage", "DX_AS_TREATMENT_SWITCH", "pin: pre-fix gantt", "pin: pre-fix detail", "pin: post-fix gantt",
           "pin: post-fix detail", "cohort", "diagnosis codes", "removed rows", "episodes", "dates", "death rule", "recognised regimen",
           "registry treatment", "own-label overlap", "stopping checks", "suppression", "colours"),
  value = c("R/219_9_no_dx_treatment_report.R (helpers in R/utils/utils_no_dx_treatment.R)", RUN_DATE,
            "Phase 219.9: before / after comparison, visit diagnosis codes are not a treatment source",
            glue("{DX_AS_TREATMENT_SWITCH} (env R2199_DX_TREATMENT = '{Sys.getenv('R2199_DX_TREATMENT')}'); default off"),
            pin_line(pins$pre_gantt), pin_line(pins$pre_detail), pin_line(pins$post_gantt), pin_line(pins$post_detail),
            glue("distinct patient_id in the pre-fix gantt ({length(cohort_ids)} patients); identical to the post-fix gantt (checked)"),
            glue("TREATMENT_CODES chemo / immunotherapy / radiation diagnosis lists, dots ignored: {paste(DX_SET, collapse = ', ')}"),
            "detail rows (real treatment types) whose key (patient, type, date, triggering code) is on the pre-fix file only",
            "pre-fix episodes matched to post-fix episodes of the same patient and type by overlap of [episode_start, episode_stop]; 'diagnosis codes only' = every detail row of the episode carries a diagnosis code; 'split' = overlaps two or more post-fix episodes; 'fewer dates' = distinct_dates_in_episode lower",
            "first / last date per patient and type over detail rows; moves counted for patients who have the type on both sides; bands under 30, 30 to 180, over 180 days",
            glue("rule: a death is ignored when a treatment date falls {DEATH_RULE_GRACE_DAYS} or more days after it (basis {DEATH_RULE_BASIS}); removing diagnosis-code dates can only move the last treatment date earlier, so Death rows can only be gained"),
            "proxy: a Chemotherapy episode whose abvd_class passes first_line_eligible() (R/utils/utils_regimen.R); R/205 line numbering is not rerun here",
            "build_tr_treatment_flags() (R/utils/utils_cancer.R, as R/203): any registry first-course treatment of type chemo, radiation, immuno or sct marked given; sources UFH and ORL",
            "episodes (any day in common) with a pre-fix episode of treatment_type brentuximab / nivolumab / pembrolizumab, or drug_names naming one of them",
            "see QC sheet (observed counts for every check); the script stops after the workbook is written if any check fails",
            "counts 1-10 shown <11; a change of 1-10 in either direction prints <11 and hides 'after' or the change where arithmetic would reveal it; medians of 1-10 values show <11",
            "UF blue #0021A5 headers, orange #FA4616 KEY header, Arial"))
stopifnot("[R219.9] KEY item and value lengths differ" = length(key$item) == length(key$value))

# ---- workbook ---------------------------------------------------------------------------------------------------------------------------------------------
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
sheets <- list(KEY = key, A_rows = sheet_A, B_patients = sheet_B, C_episodes = sheet_C, D_dates = sheet_D,
               E_regimens = sheet_E, F_death_rule = sheet_F, G_immunotherapy = sheet_G, QC = chk_df)
for (sn in names(sheets)) write_sheet(sn, sheets[[sn]])
stopifnot("[R219.9] sheet(s) with no data rows before saving" = all(rows_written >= 1L))
dir.create(here::here("output"), showWarnings = FALSE)
out_xlsx <- here::here("output", glue("219_9_no_dx_treatment_{RUN_DATE}.xlsx"))
openxlsx::saveWorkbook(wb, out_xlsx, overwrite = TRUE)
if (!identical(openxlsx::getSheetNames(out_xlsx)[1], "KEY")) stop("[R219.9] KEY is not the leftmost sheet")
message(glue("[219.9] workbook written: output/{basename(out_xlsx)} (sheets: {paste(names(sheets), collapse = ', ')})"))

# ---- console headline lines (suppressed) --------------------------------------------------------------------------------------------------------------
cat("[219.9] --- A: detail rows by treatment type ---\n"); print(as.data.frame(sheet_A[[1]]), row.names = FALSE)
cat("[219.9] --- B: patients with the type, before and after ---\n"); print(as.data.frame(sheet_B[[1]]), row.names = FALSE)
cat("[219.9] --- B: untreated after, by partner ---\n"); print(as.data.frame(sheet_B[[2]]), row.names = FALSE)
cat("[219.9] --- D: first Chemotherapy date relative to HL diagnosis ---\n"); print(as.data.frame(sheet_D[[4]]), row.names = FALSE)
cat("[219.9] --- G: Immunotherapy ---\n"); print(as.data.frame(sheet_G[[1]]), row.names = FALSE); print(as.data.frame(sheet_G[[2]]), row.names = FALSE)
cat("[219.9] --- QC ---\n"); print_chk(chk_df)

if (any(chk_df$result == "FAIL")) message("[219.9] FAILED: ", paste(chk_df$check[chk_df$result == "FAIL"], collapse = " | "))
stopifnot("[R219.9] a stopping check failed (see QC sheet)" = !any(chk_df$result == "FAIL"))
message("[219.9] NO-DX TREATMENT REPORT COMPLETE")
