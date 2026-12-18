# ==============================================================================
# run_2196_hpg.R -- Phase 219.6 stage 2 rerun on HiPerGator (administered drugs identified by name)
#
# Run from the repo root, in a fresh session, after `git pull`:
#   module load R/4.5
#   R --no-save -q -e 'source("R/tools/run_2196_hpg.R")' 2>&1 | tee output/logs/run_2196_$(date +%Y%m%d_%H%M).log
# To resume after a failure, set the step first, for example:  export R2196_START_AT=180
#   valid values, in order: sizing, 26, 28, 180, 53, 29, 142, 206, consumers, report, 88
#   report = rerun only the before/after report (then R/88); 88 = run only R/88. A bad value stops with this list.
# To compare with the switch off (every output must equal the pre-fix output):  export R2196_NAME_MATCH=off
# Optional, for the death-rule block of the report: export R2196_PRE_DEATH_STATUS_CSV=output/internal/death_rule_status_<date>.csv
#   (the R/219_3 file written by the 219.5 rerun; it is never picked automatically)
#
# What it does, in order:
#   1. keeps the pre-fix Gantt, detail and stage2 files in output/internal (a backup from an earlier attempt is reused)
#   2. sizing  : reruns R/219_6_uncoded_admin_sizing.R on the pre-fix files (fixed workbook writer, candidate_codes.csv)
#   3. chain   : R/26, R/28, the R/28 180-day pass, R/53, R/29, R/142, R/206 (direct mode)
#   4. consumers: R/203, R/219_3 (own RUN_DATE so it does not overwrite the 219.5 file), R/202, R/205
#   5. report  : R/219_6_name_match_report.R with its pins
#   6. R/88 LAST: it ends the R session
# Steps 1 to 3 stop at the first error. Steps 4 and 6 report an error and carry on; the report (5) stops on an error.
#
# This is a TEST of the name-first fix on an unchanged cohort. Do not send the resulting files on.
# ==============================================================================

NEED_COMMIT <- "23b902d"    # stage 1 commit; the stage 2 commit is later in this branch and is checked by the file test below

t_start <- Sys.time()
say  <- function(...) cat(sprintf("\n[run_2196 %s] ", format(Sys.time(), "%H:%M:%S")), ..., "\n", sep = "")
fresh <- function() new.env(parent = globalenv())
run_script <- function(f, must = TRUE) {
  say("START ", f)
  t0 <- Sys.time()
  ok <- tryCatch({ source(f, local = fresh()); TRUE },
                 error = function(e) { say("ERROR in ", f, ": ", conditionMessage(e)); FALSE })
  say(if (ok) "DONE  " else "FAILED ", f, sprintf(" (%.1f min)", as.numeric(difftime(Sys.time(), t0, units = "mins"))))
  if (!ok && must) stop("[run_2196] stopped at ", f, ". Nothing after this step was run.", call. = FALSE)
  invisible(ok)
}

# ---- preflight -----------------------------------------------------------------
scripts <- c("R/00_config.R", "R/26_treatment_episodes.R", "R/28_episode_classification.R",
             "R/39_run_all_investigations.R", "R/53_death_date_validation.R",
             "R/29_first_line_and_death_analysis.R", "R/142_gantt_180_export.R",
             "R/206_apply_decisions_gantt180.R", "R/219_6_uncoded_admin_sizing.R", "R/219_6_name_match_report.R",
             "R/203_no_treatment_characterization.R", "R/219_3_death_rule_report.R", "R/202_tr_sensitivity.R",
             "R/205_lot_output.R", "R/88_smoke_test_comprehensive.R", "R/utils/utils_uncoded_admin.R")
miss <- scripts[!file.exists(scripts)]
if (length(miss)) stop("[run_2196] not in the repo root, or scripts missing: ", paste(miss, collapse = ", "), call. = FALSE)

say("branch: ", paste(system2("git", c("rev-parse", "--abbrev-ref", "HEAD"), stdout = TRUE), collapse = ""),
    " | HEAD: ", paste(system2("git", c("log", "--oneline", "-1"), stdout = TRUE), collapse = ""))
has_commit <- suppressWarnings(system2("git", c("merge-base", "--is-ancestor", NEED_COMMIT, "HEAD"),
                                       stdout = FALSE, stderr = FALSE)) == 0
if (!has_commit) stop("[run_2196] commit ", NEED_COMMIT, " is not in this checkout. Run `git pull` first.", call. = FALSE)
txt <- function(f) paste(readLines(f, warn = FALSE), collapse = "\n")
if (!grepl("MEDADMIN_NAME_MATCH_SWITCH", txt("R/00_config.R"), fixed = TRUE) ||
    !grepl("medadmin_name_first_hits", txt("R/utils/utils_treatment.R"), fixed = TRUE))
  stop("[run_2196] the stage 2 code is not in this checkout (MEDADMIN_NAME_MATCH_SWITCH / medadmin_name_first_hits missing). Run `git pull` first.", call. = FALSE)

source("R/00_config.R")     # CONFIG and helpers in the global environment
say("MEDADMIN_NAME_MATCH_SWITCH = ", MEDADMIN_NAME_MATCH_SWITCH, " (env R2196_NAME_MATCH = '", Sys.getenv("R2196_NAME_MATCH"), "')")
if (!MEDADMIN_NAME_MATCH_SWITCH) say("SWITCH OFF: this run must reproduce the pre-fix files; the report will find no added rows")
dir.create("output/internal", showWarnings = FALSE, recursive = TRUE)
dir.create("output/logs", showWarnings = FALSE, recursive = TRUE)

# ---- 1. keep the pre-fix files -------------------------------------------------------
# A backup from an earlier attempt is reused, so a second run never saves already-changed files as "pre".
keep_pre <- function(src, stem, ext) {
  old <- sort(Sys.glob(file.path("output/internal", paste0(stem, "_pre2196_*.", ext))))
  if (length(old)) { say("backup exists, reusing: ", old[1]); return(old[1]) }
  if (!file.exists(src)) stop("[run_2196] cannot back up, file missing: ", src, call. = FALSE)
  dst <- file.path("output/internal", sprintf("%s_pre2196_%s.%s", stem, format(Sys.Date(), "%Y%m%d"), ext))
  if (!file.copy(src, dst, overwrite = FALSE)) stop("[run_2196] backup failed: ", src, call. = FALSE)
  say("backed up ", src, " -> ", dst)
  dst
}
# Guard (am_Q Task 3.1): with no backup on disk, the current files are copied as "pre". If the current detail file already
# holds rows only this fix makes (a NAME: code on a row not typed Chemotherapy), it is a post-fix file: stop, never copy it.
have_detail_backup <- length(Sys.glob("output/internal/gantt_detail_180_pre2196_*.csv")) > 0
if (!have_detail_backup && file.exists("output/gantt_detail_180.csv")) {
  n_fix_rows <- detail_shows_name_first_fix("output/gantt_detail_180.csv")
  say("current detail file: name-first rows (NAME: code, not typed Chemotherapy): ", supp_cell(n_fix_rows))
  if (n_fix_rows > 0L)
    stop("[run_2196] no *_pre2196_* backup exists in output/internal, and output/gantt_detail_180.csv already holds rows from this fix ",
         "(NAME: codes on non-Chemotherapy rows). It is a post-fix file and must not be saved as the pre-fix backup. ",
         "Restore the pre-fix gantt_episodes_180.csv, gantt_detail_180.csv and treatment_episodes_stage2.rds as ",
         "output/internal/<name>_pre2196_<date>.<ext> (the Phase 219.5 test rerun files), then run again.", call. = FALSE)
}
pre_gantt  <- keep_pre("output/gantt_episodes_180.csv", "gantt_episodes_180", "csv")
pre_detail <- keep_pre("output/gantt_detail_180.csv",   "gantt_detail_180",   "csv")
pre_stage2 <- keep_pre(file.path(CONFIG$cache$outputs_dir, "treatment_episodes_stage2.rds"),
                       "treatment_episodes_stage2", "rds")

n_pre <- length(strsplit(readLines(pre_gantt, n = 1), ",", fixed = TRUE)[[1]])
say("pre-fix Gantt columns: ", n_pre, " (36 expected: the Phase 219.5 schema)")
if (n_pre != 36L)
  stop("[run_2196] the saved pre-fix Gantt has ", n_pre, " columns, not 36. It is not the 219.5 test rerun output. ",
       "Restore the 219.5 gantt_episodes_180.csv as ", pre_gantt, " before running.", call. = FALSE)

# ---- steps ------------------------------------------------------------------------------
# R2196_START_AT lets a failed run resume: sizing (default), 26, 28, 180, 53, 29, 142, 206, consumers, report, 88
ORDER <- c("sizing", "26", "28", "180", "53", "29", "142", "206", "consumers", "report", "88")
START_AT <- Sys.getenv("R2196_START_AT", "sizing")
if (!START_AT %in% ORDER) stop("[run_2196] R2196_START_AT = '", START_AT, "' is not a step. Valid values, in order: ", paste(ORDER, collapse = ", "), call. = FALSE)
todo <- function(step) match(step, ORDER) >= match(START_AT, ORDER)
say("starting at step: ", START_AT)

# ---- 2. sizing on the pre-fix files (fixed workbook writer; writes candidate_codes.csv) --------------------------------
if (todo("sizing")) {
  Sys.setenv(R2196_GANTT_CSV = pre_gantt, R2196_DETAIL_CSV = pre_detail)
  run_script("R/219_6_uncoded_admin_sizing.R", must = FALSE)
  Sys.unsetenv(c("R2196_GANTT_CSV", "R2196_DETAIL_CSV"))
}

# ---- 3. the treatment and Gantt chain ------------------------------------------------------------------------------------
if (todo("26")) run_script("R/26_treatment_episodes.R")
if (todo("28")) run_script("R/28_episode_classification.R")

if (todo("180")) {
  # 180-day enrichment pass, exactly as R/39_run_all_investigations.R lines 168-175 (checked 2026-12-18) and run_2195_hpg.R
  say("START R/28 180-day pass")
  od <- CONFIG$cache$outputs_dir
  need180 <- file.path(od, c("treatment_episodes_180.rds", "treatment_episode_detail_180.rds"))
  if (!all(file.exists(need180)))
    stop("[run_2196] 180-day inputs missing (R/26 writes them): ", paste(need180[!file.exists(need180)], collapse = ", "), call. = FALSE)
  t0 <- Sys.time()
  withr::with_options(
    list(p143_episodes_rds = file.path(od, "treatment_episodes_180.rds"),
         p143_detail_rds   = file.path(od, "treatment_episode_detail_180.rds"),
         p143_out_rds      = file.path(od, "treatment_episodes_180_enriched.rds"),
         p143_out_suffix   = "_180_enriched"),
    source("R/28_episode_classification.R", local = fresh())
  )
  say("DONE  R/28 180-day pass", sprintf(" (%.1f min)", as.numeric(difftime(Sys.time(), t0, units = "mins"))))
  enr <- file.path(od, "treatment_episodes_180_enriched.rds")
  if (!file.exists(enr) || file.mtime(enr) < file.mtime(need180[1]))
    stop("[run_2196] treatment_episodes_180_enriched.rds was not rewritten by the 180-day pass.", call. = FALSE)
}

if (todo("53"))  run_script("R/53_death_date_validation.R")
if (todo("29"))  run_script("R/29_first_line_and_death_analysis.R")
if (todo("142")) run_script("R/142_gantt_180_export.R")
if (todo("206")) { Sys.setenv(R206_MODE = "direct"); run_script("R/206_apply_decisions_gantt180.R") }

# ---- 4. consumers (before the report; R/219_3 writes the post-fix death status under its own RUN_DATE) -------------------
res <- NULL
post_death <- file.path("output/internal", sprintf("death_rule_status_%s_p2196.csv", format(Sys.Date(), "%Y%m%d")))
if (todo("consumers")) {
  res <- c(R203 = run_script("R/203_no_treatment_characterization.R", must = FALSE))
  old_rd <- Sys.getenv("RUN_DATE", NA_character_)
  Sys.setenv(RUN_DATE = paste0(format(Sys.Date(), "%Y%m%d"), "_p2196"))
  res <- c(res, R219_3 = run_script("R/219_3_death_rule_report.R", must = FALSE))
  if (is.na(old_rd)) Sys.unsetenv("RUN_DATE") else Sys.setenv(RUN_DATE = old_rd)
  res <- c(res, R202 = run_script("R/202_tr_sensitivity.R", must = FALSE),
                R205 = run_script("R/205_lot_output.R", must = FALSE))
}

# ---- 5. report ------------------------------------------------------------------------------------------------------------------
Sys.setenv(R2196_PRE_GANTT_CSV  = pre_gantt,
           R2196_PRE_DETAIL_CSV = pre_detail,
           R2196_PRE_STAGE2_RDS = pre_stage2,
           R2196_POST_GANTT_CSV  = "output/gantt_episodes_180.csv",
           R2196_POST_DETAIL_CSV = "output/gantt_detail_180.csv",
           R2196_POST_STAGE2_RDS = file.path(CONFIG$cache$outputs_dir, "treatment_episodes_stage2.rds"))
if (file.exists(post_death)) Sys.setenv(R2196_POST_DEATH_STATUS_CSV = post_death)
if (nzchar(Sys.getenv("R2196_PRE_DEATH_STATUS_CSV"))) say("pre-fix death status pinned: ", Sys.getenv("R2196_PRE_DEATH_STATUS_CSV"))
if (todo("report")) run_script("R/219_6_name_match_report.R")

say("FINISHED in ", sprintf("%.1f min", as.numeric(difftime(Sys.time(), t_start, units = "mins"))))
if (length(res)) say("consumers: ", paste(names(res), ifelse(res, "ok", "FAILED"), collapse = "; "))
say("pre-fix files kept: ", pre_gantt, " | ", pre_detail, " | ", pre_stage2)

# ---- 6. smoke test LAST: R/88 ends the R session when it finishes (compare its failures with the known baseline of nine) ------------
if (todo("88")) {
  say("R/88 runs now; the session ends when it finishes")
  run_script("R/88_smoke_test_comprehensive.R", must = FALSE)
}
