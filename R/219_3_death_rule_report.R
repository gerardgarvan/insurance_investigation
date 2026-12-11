# ==============================================================================
# 219_3_death_rule_report.R -- Phase 219.3: death-date rule, 14 days to last treatment encounter
# ==============================================================================
# Decision D05 (GG 2026-12-11): Analytic Manual, Domain: Death -- ignore the death date when the last
# treatment encounter is 14+ days after it (inclusive). Old code rule (Phase 161): ignore when any
# recorded activity is more than 30 days after it. Read-only: does NOT write validated_death_dates.rds,
# does NOT rerun the chain.
#
# Inputs (pinned; stop if missing; paths and pinned TRUE/FALSE are recorded in KEY)
#   R2193_COHORT_RDS  default output/confirmed_hl_cohort.rds   (column ID, as R/53 reads it)
#   R2193_DETAIL_RDS  default <cache outputs>/treatment_episode_detail_180.rds (config DEATH_RULE_DETAIL_RDS;
#                     columns patient_id, treatment_type, treatment_date: .planning/schemas/187_schema_20261022.md)
#   DuckDB: DEATH (ID, DEATH_DATE, DEATH_SOURCE) and the tables read by get_last_activity()
#
# Outputs
#   output/219_3_death_rule_<RUN_DATE>.xlsx       KEY first; UF colours; Arial; 1-10 -> "<11" with
#                                                 complementary suppression; totals of 11+ print; no IDs, no dates
#   output/internal/death_rule_status_<RUN_DATE>.csv  ID + flags only, no dates; stays on /blue (git-ignored)
#
# Run interactively on HiPerGator:
#   module load R/4.5; R --no-save
#   source("R/219_3_death_rule_report.R", local = new.env(parent = globalenv()))
# ==============================================================================

suppressPackageStartupMessages({ library(dplyr); library(glue); library(tibble) })
source("R/00_config.R")
message("=== R/219.3: death-date rule report ===")
RUN_DATE <- Sys.getenv("RUN_DATE", format(Sys.Date(), "%Y%m%d"))
CUTOFF <- as.Date(Sys.getenv("HL_CUTOFF_DATE", "2025-12-31"))   # as R/142, R/216
C_ID <- "ID"

pin <- function(env, default) { v <- Sys.getenv(env, ""); list(path = if (nzchar(v)) v else default, pinned = nzchar(v)) }
p_cohort <- pin("R2193_COHORT_RDS", here::here("output", "confirmed_hl_cohort.rds"))
p_detail <- list(path = DEATH_RULE_DETAIL_RDS, pinned = DEATH_RULE_DETAIL_PINNED)
for (p in list(p_cohort, p_detail)) if (!file.exists(p$path)) stop("[R219.3] input missing: ", p$path)

cohort <- readRDS(p_cohort$path)
if (!C_ID %in% names(cohort)) stop("[R219.3] cohort rds lacks ID. Available: ", paste(names(cohort), collapse = ", "))
cohort_ids <- tibble(ID = as.character(unique(cohort[[C_ID]])))
message(glue("  cohort patients: {nrow(cohort_ids)} (distinct ID)"))

# ---- death records, last activity, last treatment (one connection, closed before the rest) -------------
open_pcornet_con()
death_raw <- get_pcornet_table("DEATH") |> select(any_of(c("ID", "DEATH_DATE", "DEATH_SOURCE"))) |> collect()
activity  <- get_last_activity(pcornet_con, cohort_ids, CUTOFF)
close_pcornet_con()
death_rows <- tibble(ID = as.character(death_raw$ID), DEATH_DATE = parse_pcornet_date(death_raw$DEATH_DATE),
                     DEATH_SOURCE = if ("DEATH_SOURCE" %in% names(death_raw)) death_raw$DEATH_SOURCE else NA_character_) |>
  semi_join(cohort_ids, by = "ID")
trt <- load_last_treatment_dates(detail_rds = p_detail$path, cutoff = CUTOFF)
message(glue("  death rows (cohort): {nrow(death_rows)}; patients with a treatment date: {nrow(trt)}"))

# ---- four combinations: (basis) x (14-or-more | more-than-30) ------------------------------------------
res <- function(basis, grace, inclusive) resolve_death_date(death_rows, activity, grace_days = grace,
                                                           treatment_tbl = trt, basis = basis, inclusive = inclusive)
r_tr14  <- res("last_treatment", 14L, TRUE);  r_tr30  <- res("last_treatment", 30L, FALSE)
r_act14 <- res("any_activity",  14L, TRUE);   r_act30 <- res("any_activity",  30L, FALSE)
has_rec <- r_tr14$death_flag != "no_death_record"
n_rec   <- sum(has_rec)
ign <- function(r) sum(has_rec & is.na(r$death_date_resolved))
m <- matrix(c(ign(r_tr14), ign(r_tr30), ign(r_act14), ign(r_act30)), nrow = 2, byrow = TRUE,
            dimnames = list(c("last treatment encounter", "any recorded activity"),
                            c("14 or more days after death", "more than 30 days after death")))
m_disp <- suppress_table_complementary(m)

# ---- status change old default (any activity, >30) -> new default (last treatment, >=14) ----------------
old_ign <- has_rec & is.na(r_act30$death_date_resolved)
new_ign <- has_rec & is.na(r_tr14$death_date_resolved)
chg <- c(`ignored under old, kept under new` = sum(old_ign & !new_ign),
         `kept under old, ignored under new` = sum(!old_ign & new_ign),
         `ignored under both` = sum(old_ign & new_ign),
         `kept under both` = sum(has_rec & !old_ign & !new_ign))
stopifnot(sum(chg) == n_rec)
chg_disp <- suppress_cells_complementary(chg)

# ---- among deaths kept under the new rule: non-treatment activity > 30 days after death ----------------
kept_new <- has_rec & !new_ign
late <- kept_new & r_tr14$post_death_activity_days > 30L
kept_split <- c(`non-treatment activity more than 30 days after death` = sum(late),
                `no activity more than 30 days after death` = sum(kept_new & !late))
kept_disp <- suppress_cells_complementary(kept_split)

# ---- console (same numbers as the workbook) -------------------------------------------------------------
message(glue("  cohort patients with a death record: {supp_cell(n_rec)}"))
for (i in 1:2) message(glue("  death ignored, {rownames(m)[i]}: 14+ days {m_disp[i, 1]}; >30 days {m_disp[i, 2]}"))
message(glue("  status change old(any activity >30) -> new(last treatment >=14): ",
             paste0(names(chg), " ", chg_disp, collapse = "; ")))
message(glue("  kept under new rule: {supp_cell(sum(kept_new))}; ",
             paste0(names(kept_split), " ", kept_disp, collapse = "; ")))

# ---- internal patient-level list (ID + flags, no dates) --------------------------------------------------
dir.create(here::here("output", "internal"), recursive = TRUE, showWarnings = FALSE)
int_csv <- here::here("output", "internal", glue("death_rule_status_{RUN_DATE}.csv"))
internal <- tibble(ID = r_tr14$ID, has_death_record = has_rec,
                   ignored_last_trt_14 = new_ign,
                   ignored_last_trt_30 = has_rec & is.na(r_tr30$death_date_resolved),
                   ignored_any_act_14  = has_rec & is.na(r_act14$death_date_resolved),
                   ignored_any_act_30  = old_ign,
                   has_treatment = r_tr14$ID %in% trt$ID,
                   kept_new_late_nontreatment_activity = late)
readr::write_csv(internal, int_csv)
chk <- suppressWarnings(system2("git", c("-C", shQuote(here::here()), "check-ignore", "-q",
                                         file.path("output", "internal", basename(int_csv)))))
message(glue("  internal list written: output/internal/{basename(int_csv)} ({supp_cell(nrow(internal))} rows); git-ignored: {identical(chk, 0L)}"))

# ---- workbook ---------------------------------------------------------------------------------------------
key <- tibble(
  item = c("script", "run date", "decision", "rule (new default)", "rule (old, Phase 161)", "config at run time",
           "treatment encounter", "ignore", "cohort", "cause of death", "descriptive flag",
           "pin: cohort rds", "pin: treatment detail rds", "reference values", "suppression", "colours", "assumptions"),
  value = c("R/219_3_death_rule_report.R", RUN_DATE, "D05 (GG 2026-12-11): Analytic Manual, Domain: Death, manual rule chosen over code rule",
            "ignore the death date when the last treatment encounter is 14 or more days after it (inclusive)",
            "ignore the death date when any recorded activity is more than 30 days after it",
            glue("DEATH_RULE_BASIS = {DEATH_RULE_BASIS}; DEATH_RULE_GRACE_DAYS = {DEATH_RULE_GRACE_DAYS}; DEATH_RULE_INCLUSIVE = {DEATH_RULE_INCLUSIVE} (this report evaluates all four combinations regardless)"),
            glue("any treatment_date in the treatment episode detail for: {paste(DEATH_RULE_TREATMENT_TYPES, collapse = ', ')}; Death and HL-diagnosis pseudo-rows are not treatment (working assumption, GG to confirm)"),
            "resolved death date is NA: patient treated as not known dead for follow-up and censoring (the outcome the 30-day rule gave); a patient with no treatment date keeps the death (working assumption)",
            "patients in the pinned cohort rds (may predate the Phase 220 rerun)", "not used",
            "post_death_activity (any activity after death, R/53) is unchanged and descriptive only",
            glue("{basename(p_cohort$path)}; pinned = {p_cohort$pinned}"), glue("{basename(p_detail$path)}; pinned = {p_detail$pinned}"),
            "compare the any-activity column with the Phase 216 audit workbook (read by label there); no values typed here",
            "counts 1-10 shown <11; cells hidden only to block derivation shown 'suppressed' (within a table or group); totals of 11+ print; no IDs, dates or ZIPs",
            "UF blue #0021A5 headers, orange #FA4616 KEY header, Arial", "see 219.3-01-SUMMARY.md, Assumptions (headless run)"))
sheet_n <- tibble(item = "Cohort patients with a death record", patients = supp_cell(n_rec))
sheet_ign <- tibble(`last evidence date` = rownames(m_disp), `14 or more days after death` = m_disp[, 1],
                    `more than 30 days after death` = m_disp[, 2])
sheet_chg <- tibble(group = names(chg), patients = chg_disp)
sheet_kept <- bind_rows(tibble(group = "Deaths kept under the new rule", patients = supp_cell(sum(kept_new))),
                        tibble(group = names(kept_split), patients = kept_disp))
sheets <- list(KEY = key, death_records = sheet_n, ignored_by_rule = sheet_ign,
               status_change = sheet_chg, kept_under_new_rule = sheet_kept)
wb <- openxlsx::createWorkbook()
hdr  <- openxlsx::createStyle(fontName = "Arial", fontSize = 10, fontColour = "#FFFFFF", fgFill = "#0021A5", textDecoration = "bold")
acc  <- openxlsx::createStyle(fontName = "Arial", fontSize = 10, fontColour = "#FFFFFF", fgFill = "#FA4616", textDecoration = "bold")
body <- openxlsx::createStyle(fontName = "Arial", fontSize = 10, wrapText = TRUE, valign = "top")
for (nm in names(sheets)) {
  openxlsx::addWorksheet(wb, nm)
  openxlsx::writeData(wb, nm, as.data.frame(sheets[[nm]]))
  openxlsx::addStyle(wb, nm, body, rows = 2:(nrow(sheets[[nm]]) + 1), cols = seq_len(ncol(sheets[[nm]])), gridExpand = TRUE)
  openxlsx::addStyle(wb, nm, if (nm == "KEY") acc else hdr, rows = 1, cols = seq_len(ncol(sheets[[nm]])), gridExpand = TRUE)
  openxlsx::setColWidths(wb, nm, cols = seq_len(ncol(sheets[[nm]])), widths = c(60, 40, 30)[seq_len(ncol(sheets[[nm]]))])
}
dir.create(here::here("output"), showWarnings = FALSE)
out_xlsx <- here::here("output", glue("219_3_death_rule_{RUN_DATE}.xlsx"))
openxlsx::saveWorkbook(wb, out_xlsx, overwrite = TRUE)
message(glue("  workbook written: output/{basename(out_xlsx)} (sheets: {paste(names(sheets), collapse = ', ')})"))
message("=== R/219.3 done ===")
