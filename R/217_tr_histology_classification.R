# ==============================================================================
# 217_tr_histology_classification.R -- Phase 217: TR histology classification (TR-01..TR-06)
# ==============================================================================
# Inputs: TUMOR_REGISTRY1/2/3 (DuckDB); staged tr_both, EMM, neither and sitetype files; reference/tr_histology_categories.csv; pinned flags rds (R217_* env vars; see Pinned inputs below).
# Outputs
#   output/tr_histology_classification_<RUN_DATE>.xlsx   KEY sheet first; counts 1-10 -> "<11";
#       no patient IDs. Sheets: KEY, crosstab_before_after, transitions, code_level, hodgkin_range,
#       neither_mapped_dx, neither_code_shapes, both_final_decision
#   output/internal/tr_neither_mapped_dx_<RUN_DATE>.csv  patient-level (IDs): internal only
#
# Input names come from .planning/schemas/217_tr_histology_schema_20261209.md.
# Read-only. Does not change cohort membership: ICD_CODES$hl_histology / nhl_histology
# (category_old) are untouched; only the TR flags use the category_new lists.
# The EMM workbook's Final.Decision is authoritative for the patients with both HL and NHL:
# it is read and counted, never recomputed or overridden.
#
# Pinned inputs (env var -> default; path and pinned TRUE/FALSE recorded in KEY; stop if missing):
#   R217_TR_BOTH_CSV      <tr_review_dir>/tr_both_hl_nhl_dx.csv
#   R217_TR_BOTH_EMM      <tr_review_dir>/tr_both_hl_nhl_dx_EMM.xlsx
#   R217_TR_NEITHER_CSV   <tr_review_dir>/tr_neither_hl_nhl_dx.csv
#   R217_SITETYPE_XLSX    <tr_review_dir>/sitetype.icdo3.d20220429.xlsx
#   R217_TRFLAGS_RDS      output/internal/tr_lymphoma_flags_all_patients_20261113.rds  (as R/216)
#
# Run interactively on HiPerGator:
#   module load R/4.5; R --no-save
#   source("R/217_tr_histology_classification.R", local = new.env(parent = globalenv()))
# ==============================================================================

suppressPackageStartupMessages({ library(dplyr); library(tidyr); library(glue) })
source("R/00_config.R")
message("=== R/217: TR histology classification ===")
RUN_DATE <- Sys.getenv("RUN_DATE", format(Sys.Date(), "%Y%m%d"))

# --- name constants (217 schema probe) ------------------------------------------------
SITETYPE_SHEET <- "sitetype.icdo3.d20220429"
# Histology = 3-digit group code (965); full code is Histology/Behavior text ("9650/3"); rows repeat per Site.recode
SITETYPE_COLS  <- list(grp3 = "Histology", desc3 = "Histology.Description",
                       key5 = "Histology/Behavior", desc5 = "Histology/Behavior.Description",
                       site = "Site.recode", site_desc = "Site.Description")
EMM_SHEET <- "tr_both_hl_nhl_dx"; EMM_ID <- "ID"; EMM_DECISION <- "Final.Decision"
NEITHER_COLS <- c(id = "ID", code = "dx_code", src = "source_table")
BOTH_CSV_COLS <- c(id = "ID", code = "dx_code")
TR_TABLES <- list(TUMOR_REGISTRY1 = "HISTOLOGICAL_TYPE",   # code column per table (DATE_OF_DIAGNOSIS /
                  TUMOR_REGISTRY2 = "MORPH",               # DXDATE are not needed here)
                  TUMOR_REGISTRY3 = "MORPH")
TRFLAGS_COLS <- c("ID", "tr_hl_dx", "tr_nhl_dx")           # pinned flags rds, as R/216

pins <- list()
pin_input <- function(key, env_var, default_path) {
  v <- Sys.getenv(env_var, "")
  p <- if (nzchar(v)) v else default_path
  if (is.null(p) || !file.exists(p)) stop("[R217] input missing (", env_var, "): ", p)
  pins[[key]] <<- list(env_var = env_var, path = p, pinned = nzchar(v))
  p
}
rev_dir <- CONFIG$tr_review_dir
if (is.null(rev_dir)) stop("[R217] CONFIG$tr_review_dir is NULL (IS_LOCAL). Run on HiPerGator.")
p_both_csv <- pin_input("tr_both_csv", "R217_TR_BOTH_CSV", file.path(rev_dir, "tr_both_hl_nhl_dx.csv"))
p_both_emm <- pin_input("tr_both_emm", "R217_TR_BOTH_EMM", file.path(rev_dir, "tr_both_hl_nhl_dx_EMM.xlsx"))
p_neither  <- pin_input("tr_neither_csv", "R217_TR_NEITHER_CSV", file.path(rev_dir, "tr_neither_hl_nhl_dx.csv"))
p_sitetype <- pin_input("sitetype_xlsx", "R217_SITETYPE_XLSX", file.path(rev_dir, "sitetype.icdo3.d20220429.xlsx"))
p_trflags  <- pin_input("trflags_rds", "R217_TRFLAGS_RDS",
                        here::here("output", "internal", "tr_lymphoma_flags_all_patients_20261113.rds"))
p_ref      <- CONFIG$tr_histology_categories_path
if (!file.exists(p_ref)) stop("[R217] reference file missing: ", p_ref)
for (k in names(pins)) message(glue("[R217] input {k}: pinned={pins[[k]]$pinned}"))

read_chr_csv <- function(p, need) {
  d <- utils::read.csv(p, colClasses = "character", check.names = FALSE, na.strings = character(0))
  if (!all(need %in% names(d)))
    stop("[R217] ", basename(p), " lacks columns: ", paste(setdiff(need, names(d)), collapse = ", "),
         ". Available: ", paste(names(d), collapse = ", "))
  d
}
tf <- function(x) ifelse(is.na(x), "NA (not in TR)", ifelse(x, "TRUE", "FALSE"))

# --- reference + sitetype ----------------------------------------------------------------
ref <- utils::read.csv(p_ref, colClasses = "character", stringsAsFactors = FALSE)
message(glue("[R217] reference rows: {nrow(ref)}; HL old/new: {sum(ref$category_old=='HL')}/{sum(ref$category_new=='HL')}; ",
             "NHL old/new: {sum(ref$category_old=='NHL')}/{sum(ref$category_new=='NHL')}"))
stopifnot(setequal(ref$hist4[ref$category_old == "HL"],  ICD_CODES$hl_histology),
          setequal(ref$hist4[ref$category_new == "HL"],  ICD_CODES$tr_hl_histology))
st_sheets <- openxlsx::getSheetNames(p_sitetype)
if (!SITETYPE_SHEET %in% st_sheets)
  stop("[R217] sitetype sheet not found: ", SITETYPE_SHEET, ". Available: ", paste(st_sheets, collapse = ", "))
st_raw <- openxlsx::read.xlsx(p_sitetype, sheet = SITETYPE_SHEET)
lk <- prep_sitetype_lookup(st_raw, SITETYPE_COLS)
message(glue("[R217] sitetype rows: {nrow(st_raw)}; distinct 4-digit codes: {nrow(lk$l4)}; 5-digit keys: {nrow(lk$l5)}; ",
             "3-digit groups: {nrow(lk$l3)}; site rows kept: {nrow(lk$sites)}"))
if (nrow(lk$l4) == 0L) stop("[R217] sitetype lookup has 0 four-digit codes; Histology/Behavior not parsed.")
rm(st_raw)

# --- TR rows from the three tables (one open/close block) -----------------------------------
open_pcornet_con()
tr_long <- bind_rows(lapply(names(TR_TABLES), function(tb) {
  col <- TR_TABLES[[tb]]
  t <- get_pcornet_table(tb)
  if (!all(c("ID", col) %in% colnames(t)))
    stop("[R217] ", tb, " lacks ID / ", col, ". Available: ", paste(colnames(t), collapse = ", "))
  t |> select(ID, all_of(col)) |> collect() |>
    transmute(ID = as.character(ID), raw_code = as.character(.data[[col]]), source_table = tb)
}))
close_pcornet_con()
message(glue("[R217] TR1-3 rows: {nrow(tr_long)}; distinct IDs: {n_distinct(tr_long$ID)}"))

# normalizer check: rows where the legacy substr(code, 1, 4) differs from the normalized 4-digit code
nm_all <- normalize_tr_histology_code(tr_long$raw_code)
legacy4 <- substr(tr_long$raw_code, 1L, 4L)
n_diff <- sum(!is.na(legacy4) & nzchar(legacy4) & !is.na(nm_all$hist4) & legacy4 != nm_all$hist4) +
  sum(!is.na(legacy4) & nzchar(legacy4) & is.na(nm_all$hist4) & nm_all$code_shape == "invalid" &
        legacy4 %in% c(ICD_CODES$hl_histology, ICD_CODES$nhl_histology))
shape_tr <- table(nm_all$code_shape)
message(glue("[R217] TR code shapes: {paste(names(shape_tr), am_fmt_n(as.integer(shape_tr)), sep='=', collapse='; ')}; ",
             "rows where legacy substr(1,4) != normalized hist4: {am_fmt_n(n_diff)}"))

# --- TR-05: before / after flags, reproduction check ---------------------------------------
flags_before <- tr_flags_from_codes(tr_long, ICD_CODES$hl_histology,    ICD_CODES$nhl_histology)
flags_after  <- tr_flags_from_codes(tr_long, ICD_CODES$tr_hl_histology, ICD_CODES$tr_nhl_histology)

trf_pin <- readRDS(p_trflags)
if (!all(TRFLAGS_COLS %in% names(trf_pin)))
  stop("[R217] pinned TR flags rds lacks ", paste(setdiff(TRFLAGS_COLS, names(trf_pin)), collapse = ", "),
       ". Available: ", paste(names(trf_pin), collapse = ", "))
xt_pin <- am_tr_crosstab(trf_pin)
xt_bef <- am_tr_crosstab(flags_before)
cell <- function(x, h, n) { v <- x$n[x$`TR HL` == h & x$`TR NHL` == n]; if (length(v)) sum(v) else 0L }
cells <- expand.grid(h = c("TRUE", "FALSE"), n = c("TRUE", "FALSE"), stringsAsFactors = FALSE)
repro <- vapply(seq_len(nrow(cells)), function(i) cell(xt_pin, cells$h[i], cells$n[i]) == cell(xt_bef, cells$h[i], cells$n[i]), logical(1))
message(glue("[R217] before-flags reproduce pinned flags crosstab (4 TR cells): {all(repro)}"))
if (!all(repro)) {
  message("  pinned: ", paste(sprintf("HL=%s NHL=%s n=%s", xt_pin$`TR HL`, xt_pin$`TR NHL`, xt_pin$n_display), collapse = " | "))
  message("  recomputed: ", paste(sprintf("HL=%s NHL=%s n=%s", xt_bef$`TR HL`, xt_bef$`TR NHL`, xt_bef$n_display), collapse = " | "))
  stop("[R217] recomputed 'before' flags do not reproduce the pinned flags; stopping before any new result.")
}
rm(trf_pin)

# --- code-level counts and TR-03 range table ---------------------------------------------
code_rows <- bind_cols(tr_long, nm_all |> select(hist4, code_shape))
pat_by_code <- code_rows |> filter(!is.na(hist4)) |>
  group_by(hist4) |> summarise(n_patients = n_distinct(ID), n_rows = n(), .groups = "drop")
cov <- assert_sitetype_coverage(pat_by_code$hist4, lk, min_frac = 0.5)   # stops if < half of registry codes match
message(glue("[R217] registry codes matched in sitetype: {cov$n_matched} of {cov$n_codes} (distinct codes, not patients)"))
range_tbl <- hodgkin_range_table(lk, ref, pat_by_code, "category_new")
proposed <- propose_hodgkin_range_additions(range_tbl)
message(glue("[R217] Hodgkin range 9650-9667: codes in sitetype {am_fmt_n(sum(range_tbl$in_sitetype))}/18; ",
             "seen in TR {am_fmt_n(sum(range_tbl$n_patients > 0))}; proposed HL additions beyond reference: {am_fmt_n(length(proposed))}"))

# 'after + proposals' = reference category_new plus range codes sitetype describes as Hodgkin
flags_prop <- tr_flags_from_codes(tr_long, union(ICD_CODES$tr_hl_histology, proposed), ICD_CODES$tr_nhl_histology)

# --- TR-02: code-level table ---------------------------------------------------------------
terms <- tryCatch({
  d <- describe_histology(pat_by_code$hist4, lookup = load_histology_lookup())
  d$description
}, error = function(e) { message("[R217] describe_histology unavailable: ", conditionMessage(e)); rep(NA_character_, nrow(pat_by_code)) })
cl_old <- classify_tr_histology(pat_by_code$hist4, ref, "category_old")
cl_new <- classify_tr_histology(pat_by_code$hist4, ref, "category_new")
sd <- describe_with_sitetype(pat_by_code$hist4, lk)
lym_txt <- grepl("lymphoma|hodgkin|lymphoid|lymphoproliferative|leukemia|mycosis|sezary",
                 tolower(dplyr::coalesce(sd$sitetype_desc4, "")))
code_level <- pat_by_code |>
  mutate(sitetype_description = sd$sitetype_desc4,
         icdo3_term_215 = terms,
         category_old = cl_old$category, category_new = cl_new$category,
         changed = category_old != category_new,
         in_hodgkin_range = cl_new$in_hodgkin_range,
         review_flag = case_when(
           cl_new$range_unlisted                       ~ "Hodgkin-range code not HL",
           cl_new$lymphoid_unlisted                    ~ "lymphoid code (9590-9999) in neither list",
           lym_txt & category_new == "other"           ~ "sitetype describes lymphoma/leukemia; category other",
           is.na(sitetype_description)                 ~ "code not in sitetype",
           TRUE                                        ~ "")) |>
  arrange(desc(n_patients)) |>
  mutate(n_patients_display = am_fmt_n(n_patients), n_rows_display = am_fmt_n(n_rows))
n_changed <- sum(code_level$changed)
message(glue("[R217] distinct 4-digit codes in TR: {nrow(code_level)}; category changed: {am_fmt_n(n_changed)}; ",
             "flagged for review: {am_fmt_n(sum(nzchar(code_level$review_flag)))}; no sitetype description: {am_fmt_n(sum(is.na(code_level$sitetype_description)))}; ",
             "no ICD-O-3 term (R/215 lookup): {am_fmt_n(sum(is.na(code_level$icdo3_term_215)))}"))

# --- both HL and NHL: EMM Final.Decision (authoritative; read only) -----------------------------
emm_sheets <- openxlsx::getSheetNames(p_both_emm)
if (!EMM_SHEET %in% emm_sheets)
  stop("[R217] EMM sheet not found: ", EMM_SHEET, ". Available: ", paste(emm_sheets, collapse = ", "))
emm <- openxlsx::read.xlsx(p_both_emm, sheet = EMM_SHEET)
if (!all(c(EMM_ID, EMM_DECISION) %in% names(emm)))
  stop("[R217] EMM sheet lacks ", paste(setdiff(c(EMM_ID, EMM_DECISION), names(emm)), collapse = ", "),
       ". Available: ", paste(names(emm), collapse = ", "))
emm$dec <- ifelse(is.na(emm[[EMM_DECISION]]) | !nzchar(trimws(as.character(emm[[EMM_DECISION]]))),
                  "(blank)", trimws(as.character(emm[[EMM_DECISION]])))
emm$ID <- as.character(emm[[EMM_ID]])
by_row <- emm |> count(dec, name = "n_rows")
by_pat <- emm |> distinct(ID, dec) |> count(dec, name = "n_patient_decision_pairs")
dec_per_pat <- emm |> group_by(ID) |> summarise(k = n_distinct(dec), .groups = "drop")
both_decision <- full_join(by_row, by_pat, by = "dec") |>
  arrange(dec) |>
  transmute(Final.Decision = dec, rows = am_fmt_n(n_rows), patients = am_fmt_n(n_patient_decision_pairs))
# Decision 2026-12-10 (analyst): Final.Decision NHL = counted as NHL (tr_hl_dx FALSE, tr_nhl_dx TRUE);
# the cohort rule then excludes the patient. Read from the file; no IDs in code.
decisions_217 <- hl_dx_decisions_from_emm(emm)
flags_dec <- apply_nhl_decision_to_flags(flags_after, decisions_217)
ids_both_before <- flags_before$ID[flags_before$tr_hl_dx & flags_before$tr_nhl_dx]
message(glue("[R217] EMM rows: {am_fmt_n(nrow(emm))}; distinct IDs: {am_fmt_n(n_distinct(emm$ID))}; ",
             "IDs with >1 distinct Final.Decision: {am_fmt_n(sum(dec_per_pat$k > 1))}; ",
             "EMM IDs also HL+NHL in recomputed 'before' flags: {am_fmt_n(sum(unique(emm$ID) %in% ids_both_before))} of {am_fmt_n(length(ids_both_before))}"))
for (i in seq_len(nrow(both_decision)))
  message(glue("  Final.Decision [{both_decision[[1]][i]}]: rows {both_decision$rows[i]}; patients {both_decision$patients[i]}"))
both_csv <- read_chr_csv(p_both_csv, BOTH_CSV_COLS)
message(glue("[R217] tr_both csv rows: {am_fmt_n(nrow(both_csv))}; distinct IDs: {am_fmt_n(n_distinct(both_csv[[BOTH_CSV_COLS['id']]]))}; ",
             "same ID set as EMM: {setequal(both_csv[[BOTH_CSV_COLS['id']]], emm$ID)} (csv Diagnosis Category is not used)"))
rm(both_csv)

# --- TR-04: the neither-HL-nor-NHL patients -------------------------------------------------------
nei <- read_chr_csv(p_neither, unname(NEITHER_COLS))
nei <- nei |> transmute(ID = .data[[NEITHER_COLS["id"]]], raw_code = .data[[NEITHER_COLS["code"]]],
                        source_table = .data[[NEITHER_COLS["src"]]])
nei_nm <- normalize_tr_histology_code(nei$raw_code)
nei_shapes <- as.data.frame(table(code_shape = nei_nm$code_shape), responseName = "n_rows") |>
  mutate(n_rows = am_fmt_n(n_rows))
ids_neither_before <- flags_before$ID[!flags_before$tr_hl_dx & !flags_before$tr_nhl_dx]
nei_cl_new <- classify_tr_histology(nei$raw_code, ref, "category_new")
nei_ids <- unique(nei$ID)
n_now_hl_nhl <- sum(flags_after$tr_hl_dx[match(nei_ids, flags_after$ID)] |
                      flags_after$tr_nhl_dx[match(nei_ids, flags_after$ID)], na.rm = TRUE)
message(glue("[R217] neither csv: rows {am_fmt_n(nrow(nei))}; distinct IDs {am_fmt_n(length(nei_ids))}; ",
             "code shapes: {paste(nei_shapes$code_shape, nei_shapes$n_rows, sep='=', collapse='; ')}; ",
             "IDs also 'neither' in recomputed before flags: {am_fmt_n(sum(nei_ids %in% ids_neither_before))} of {am_fmt_n(length(ids_neither_before))}; ",
             "IDs HL or NHL under new lists: {am_fmt_n(n_now_hl_nhl)}"))
nei_freq <- mapped_diagnosis_frequency(nei, lk) |> select(mapped_diagnosis, n_rows, n_patients)
nei_internal <- bind_cols(nei, describe_with_sitetype(nei$raw_code, lk) |>
                            select(code_shape, sitetype_desc4, sitetype_desc5, sitetype_match)) |>
  rename(dx_code = raw_code)
dir.create(here::here("output", "internal"), recursive = TRUE, showWarnings = FALSE)
f_int <- here::here("output", "internal", glue("tr_neither_mapped_dx_{RUN_DATE}.csv"))
write.csv(nei_internal, f_int, row.names = FALSE, na = "")
message(glue("[R217] mapped-diagnosis categories: {nrow(nei_freq)}; internal patient-level file rows: {nrow(nei_internal)} -> {f_int}"))

# --- crosstab sheets -------------------------------------------------------------------------------
xt_aft  <- am_tr_crosstab(flags_after)
xt_prop <- am_tr_crosstab(flags_prop)
all_cells <- bind_rows(xt_bef |> select(`TR HL`, `TR NHL`), xt_aft |> select(`TR HL`, `TR NHL`),
                       xt_prop |> select(`TR HL`, `TR NHL`)) |> distinct()
cell_n <- function(x) all_cells |> left_join(x |> select(`TR HL`, `TR NHL`, n), by = c("TR HL", "TR NHL")) |>
  mutate(n = coalesce(n, 0L)) |> pull(n)
cross <- all_cells |>
  mutate(n_before = cell_n(xt_bef), n_after = cell_n(xt_aft), n_after_with_range_proposals = cell_n(xt_prop)) |>
  arrange(desc(`TR HL`), desc(`TR NHL`))
# Complementary disclosure: where before/after differ by 1-10 the exact change would be derivable
# (e.g. 710 -> 712), so those 'after' displays are masked (disclose_after_counts()).
crosstab_out <- cross |>
  transmute(`TR HL`, `TR NHL`, before = am_fmt_n(n_before),
            after = disclose_after_counts(n_before, n_after),
            after_with_range_proposals = disclose_after_counts(n_before, n_after_with_range_proposals))
# before / after the NHL decision (lists = category_new in both): masked so the moved count is not derivable.
# The decision 'before' is the crosstab_before_after 'after' column; where that was masked, the decision
# 'before' is masked too (otherwise it would unmask it).
dec_tabs <- hl_dx_nhl_decision_tables(flags_after, flags_dec, nrow(flags_after), nrow(flags_after))
dec_cross <- dec_tabs$crosstab
prev_masked <- crosstab_out$after[match(paste(dec_cross$`TR HL`, dec_cross$`TR NHL`),
                                        paste(crosstab_out$`TR HL`, crosstab_out$`TR NHL`))] %in% "suppressed (change <11)"
dec_cross$before[prev_masked] <- "suppressed (change <11)"
dec_cross$after[prev_masked]  <- "suppressed (change <11)"
crosstab_decision <- dplyr::rename(dec_cross, `before NHL decision` = before, `after NHL decision` = after)
message(glue("[R217] Final.Decision NHL patients moved from HL to NHL only: {dec_tabs$moved_display}"))
for (i in seq_len(nrow(crosstab_decision)))
  message(glue("  decision HL={crosstab_decision[[1]][i]} NHL={crosstab_decision[[2]][i]}: ",
               "before {crosstab_decision[[3]][i]}; after {crosstab_decision[[4]][i]}"))
cell_lab <- function(f) paste0("HL=", tf(f$tr_hl_dx), " NHL=", tf(f$tr_nhl_dx))
tr_move <- inner_join(flags_before |> transmute(ID, b = cell_lab(flags_before)),
                      flags_after  |> transmute(ID, a = cell_lab(flags_after)), by = "ID")
transitions <- tr_move |> filter(b != a) |> count(b, a, name = "n") |>
  mutate(n = am_fmt_n(n)) |> rename(before = b, after = a, patients = n)
message(glue("[R217] patients whose HL x NHL cell changed (new lists): {am_fmt_n(sum(tr_move$b != tr_move$a))}"))
for (i in seq_len(nrow(crosstab_out)))
  message(glue("  HL={crosstab_out[[1]][i]} NHL={crosstab_out[[2]][i]}: before {crosstab_out$before[i]}; after {crosstab_out$after[i]}; ",
               "after+proposals {crosstab_out$after_with_range_proposals[i]}"))

# --- workbook -----------------------------------------------------------------------------------------
key <- bind_rows(
  tibble::tibble(item = c("run_date", "script", "phase", "schema_probe", "suppression", "cohort_membership",
                          "final_decision", "reference_file", "proposed_range_additions", "notes"),
                 value = c(RUN_DATE, "R/217_tr_histology_classification.R", "217 (TR-01..TR-06)",
                           ".planning/schemas/217_tr_histology_schema_20261209.md",
                           "Counts 1-10 shown as <11; no patient-level values in this workbook",
                           "unchanged: ICD_CODES$hl_histology / nhl_histology keep category_old; only TR flags use category_new",
                           paste0("Read from ", EMM_SHEET, "$", EMM_DECISION, "; never overridden. Final.Decision NHL = counted as NHL (decision 2026-12-10): sheet crosstab_nhl_decision shows the HL x NHL crosstab before and after"),
                           "reference/tr_histology_categories.csv (category_old, category_new)",
                           if (length(proposed)) paste(proposed, collapse = ", ") else "none",
                           paste("'after' = reference category_new (adds 9657). 'after_with_range_proposals' adds Hodgkin-range codes",
                                 "that sitetype describes as Hodgkin; proposals are reported, not applied.",
                                 "Where after differs from before by 1-10 patients the after display is masked (complementary disclosure).",
                                 "The NHL list is unchanged (UNVERIFIED, D-201-03); review_flag in code_level marks codes for registry review."))),
  tibble::tibble(item = paste0("input_", names(pins)),
                 value = vapply(pins, function(p) paste0(p$path, " | pinned=", p$pinned), character(1))),
  tibble::tibble(item = "sheets",
                 value = "KEY, crosstab_before_after, crosstab_nhl_decision, transitions, code_level, hodgkin_range, neither_mapped_dx, neither_code_shapes, both_final_decision"))
code_out <- code_level |>
  select(hist4, sitetype_description, icdo3_term_215, category_old, category_new, changed,
         in_hodgkin_range, review_flag, n_patients = n_patients_display, n_rows = n_rows_display)
range_out <- range_tbl |>
  mutate(proposed_HL_addition = hist4 %in% proposed, n_patients = am_fmt_n(n_patients)) |>
  select(hist4, in_sitetype, sitetype_desc4, category_in_ref, proposed_HL_addition, n_patients)
sheets <- list(KEY = key, crosstab_before_after = crosstab_out, crosstab_nhl_decision = crosstab_decision, transitions = transitions,
               code_level = code_out, hodgkin_range = range_out,
               neither_mapped_dx = nei_freq, neither_code_shapes = nei_shapes,
               both_final_decision = both_decision)
out_path <- here::here("output", glue("tr_histology_classification_{RUN_DATE}.xlsx"))
am_write_workbook(sheets, out_path)
message(glue("[R217] wrote {out_path} ({length(sheets)} sheets, KEY first)"))
message("==== R/217 complete (read-only) ====")
