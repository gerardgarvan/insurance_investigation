# ==============================================================================
# run_2199_hpg.R -- Phase 219.9 rerun on HiPerGator (visit diagnosis codes are no longer a treatment source)
#
# Run from the repo root, in a fresh session, after `git pull`:
#   module load R/4.5
#   R --no-save -q -e 'source("R/tools/run_2199_hpg.R")' 2>&1 | tee output/logs/run_2199_$(date +%Y%m%d_%H%M).log
# To resume after a failure, set the step first, for example:  export R2199_START_AT=180
#   valid values, in order: 26, 28, 180, 53, 29, 142, 206, consumers, report, 88
#   Any value after 26 reuses the backups made on the first attempt (they must exist). A first run (default) with a
#   backup already on disk stops: it will not overwrite or reuse one silently.
# To compare with the switch on (every output must equal the pre-fix output):  export R2199_DX_TREATMENT=on
#
# What it does, in order:
#   1. backs up the current Gantt, detail and stage2 files as output/internal/<name>_pre2199_<date>.<ext>
#      (refuses to overwrite a backup; refuses to back up files that a completed 219.9 run has already replaced)
#   2. chain   : R/26, R/28, the R/28 180-day pass, R/53, R/29, R/142, R/206 (direct mode)
#   3. consumers: R/203, R/219_3 (own RUN_DATE), R/202, R/205
#   4. report  : R/219_9_no_dx_treatment_report.R with its pins
#   5. R/88 LAST: it ends the R session
# Steps 1 and 2 stop at the first error. Steps 3 and 5 report an error and carry on; the report (4) stops on an error.
#
# This is a TEST of the change on an unchanged cohort (the cohort file is not touched). Do not send the resulting files on.
# R/25 is not a separate step: R/26 sources it, and nothing later reads treatment_durations.rds (only R/84 and R/85 tests do).
# ==============================================================================

t_start <- Sys.time()
say  <- function(...) cat(sprintf("\n[run_2199 %s] ", format(Sys.time(), "%H:%M:%S")), ..., "\n", sep = "")
fresh <- function() new.env(parent = globalenv())
run_script <- function(f, must = TRUE) {
  say("START ", f)
  t0 <- Sys.time()
  ok <- tryCatch({ source(f, local = fresh()); TRUE },
                 error = function(e) { say("ERROR in ", f, ": ", conditionMessage(e)); FALSE })
  say(if (ok) "DONE  " else "FAILED ", f, sprintf(" (%.1f min)", as.numeric(difftime(Sys.time(), t0, units = "mins"))))
  if (!ok && must) stop("[run_2199] stopped at ", f, ". Nothing after this step was run.", call. = FALSE)
  invisible(ok)
}

# ---- preflight -----------------------------------------------------------------
scripts <- c("R/00_config.R", "R/26_treatment_episodes.R", "R/28_episode_classification.R",
             "R/53_death_date_validation.R", "R/29_first_line_and_death_analysis.R", "R/142_gantt_180_export.R",
             "R/206_apply_decisions_gantt180.R", "R/219_9_no_dx_treatment_report.R", "R/203_no_treatment_characterization.R",
             "R/219_3_death_rule_report.R", "R/202_tr_sensitivity.R", "R/205_lot_output.R",
             "R/88_smoke_test_comprehensive.R", "R/utils/utils_no_dx_treatment.R", "R/25_treatment_durations.R")
miss <- scripts[!file.exists(scripts)]
if (length(miss)) stop("[run_2199] not in the repo root, or scripts missing: ", paste(miss, collapse = ", "), call. = FALSE)
say("branch: ", paste(system2("git", c("rev-parse", "--abbrev-ref", "HEAD"), stdout = TRUE), collapse = ""),
    " | HEAD: ", paste(system2("git", c("log", "--oneline", "-1"), stdout = TRUE), collapse = ""))
txt <- function(f) paste(readLines(f, warn = FALSE), collapse = "\n")
if (!grepl("DX_AS_TREATMENT_SWITCH", txt("R/00_config.R"), fixed = TRUE) ||
    !grepl("isTRUE(DX_AS_TREATMENT_SWITCH)", txt("R/26_treatment_episodes.R"), fixed = TRUE) ||
    !grepl("ndx_dx_code_set", txt("R/utils/utils_no_dx_treatment.R"), fixed = TRUE))
  stop("[run_2199] the 219.9 code is not in this checkout (DX_AS_TREATMENT_SWITCH / ndx_dx_code_set missing). Run `git pull` first.", call. = FALSE)

source("R/00_config.R")
say("DX_AS_TREATMENT_SWITCH = ", DX_AS_TREATMENT_SWITCH, " (env R2199_DX_TREATMENT = '", Sys.getenv("R2199_DX_TREATMENT"), "')")
if (DX_AS_TREATMENT_SWITCH) say("SWITCH ON: this run must reproduce the pre-fix files; the report will find no removed rows")
dir.create("output/internal", showWarnings = FALSE, recursive = TRUE)
dir.create("output/logs", showWarnings = FALSE, recursive = TRUE)

ORDER <- c("26", "28", "180", "53", "29", "142", "206", "consumers", "report", "88")
START_AT <- Sys.getenv("R2199_START_AT", "26")
if (!START_AT %in% ORDER) stop("[run_2199] R2199_START_AT = '", START_AT, "' is not a step. Valid values, in order: ", paste(ORDER, collapse = ", "), call. = FALSE)
todo <- function(step) match(step, ORDER) >= match(START_AT, ORDER)
say("starting at step: ", START_AT)

# ---- 1. backups ------------------------------------------------------------------------------------------------------
DONE_MARK <- "output/internal/run_2199_chain_done.txt"      # written after the chain finished; a file made by a finished run is post-fix
stage2_path <- file.path(CONFIG$cache$outputs_dir, "treatment_episodes_stage2.rds")
SRC <- list(gantt = c("output/gantt_episodes_180.csv", "gantt_episodes_180", "csv"),
            detail = c("output/gantt_detail_180.csv", "gantt_detail_180", "csv"),
            stage2 = c(stage2_path, "treatment_episodes_stage2", "rds"))
existing <- function(s) sort(Sys.glob(file.path("output/internal", paste0(s[2], "_pre2199_*.", s[3]))))
backup_of <- function(s) {
  old <- existing(s)
  if (identical(START_AT, "26")) {
    if (length(old)) stop("[run_2199] a backup already exists: ", old[1], ". Refusing to overwrite it or to back up files again. ",
                          "To continue a run that used it, set R2199_START_AT to a later step; to start over, move the backups away yourself.", call. = FALSE)
    if (file.exists(DONE_MARK))
      stop("[run_2199] ", DONE_MARK, " exists: a 219.9 chain already finished, so the current output files are post-fix and must not be ",
           "saved as the pre-fix backup. Restore the pre-fix files first (output/internal/*_pre2199_*), then remove the marker.", call. = FALSE)
    if (!file.exists(s[1])) stop("[run_2199] cannot back up, file missing: ", s[1], call. = FALSE)
    dst <- file.path("output/internal", sprintf("%s_pre2199_%s.%s", s[2], format(Sys.Date(), "%Y%m%d"), s[3]))
    if (file.exists(dst)) stop("[run_2199] refusing to overwrite ", dst, call. = FALSE)
    if (!file.copy(s[1], dst, overwrite = FALSE)) stop("[run_2199] backup failed: ", s[1], call. = FALSE)
    say("backed up ", s[1], " -> ", dst)
    return(dst)
  }
  if (!length(old)) stop("[run_2199] R2199_START_AT = ", START_AT, " needs the backup of ", s[1], " from the first attempt, and none exists.", call. = FALSE)
  if (length(old) > 1L) stop("[run_2199] more than one backup for ", s[2], ": ", paste(old, collapse = ", "), call. = FALSE)
  say("using backup ", old)
  old
}
pre_gantt <- backup_of(SRC$gantt); pre_detail <- backup_of(SRC$detail); pre_stage2 <- backup_of(SRC$stage2)
if (identical(START_AT, "26") && file.exists(DONE_MARK)) file.remove(DONE_MARK)
if (identical(normalizePath(pre_gantt), normalizePath(SRC$gantt[1])) || identical(normalizePath(pre_detail), normalizePath(SRC$detail[1])))
  stop("[run_2199] a backup path equals the live file", call. = FALSE)

# ---- 2. the treatment and Gantt chain ---------------------------------------------------------------------------------
if (todo("26")) run_script("R/26_treatment_episodes.R")
if (todo("28")) run_script("R/28_episode_classification.R")

if (todo("180")) {
  # 180-day enrichment pass, as run_2196_hpg.R (copied from R/39_run_all_investigations.R lines 168-175)
  say("START R/28 180-day pass")
  od <- CONFIG$cache$outputs_dir
  need180 <- file.path(od, c("treatment_episodes_180.rds", "treatment_episode_detail_180.rds"))
  if (!all(file.exists(need180)))
    stop("[run_2199] 180-day inputs missing (R/26 writes them): ", paste(need180[!file.exists(need180)], collapse = ", "), call. = FALSE)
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
    stop("[run_2199] treatment_episodes_180_enriched.rds was not rewritten by the 180-day pass.", call. = FALSE)
}

if (todo("53"))  run_script("R/53_death_date_validation.R")
if (todo("29"))  run_script("R/29_first_line_and_death_analysis.R")
if (todo("142")) run_script("R/142_gantt_180_export.R")
if (todo("206")) {
  Sys.setenv(R206_MODE = "direct"); run_script("R/206_apply_decisions_gantt180.R")
  writeLines(format(Sys.time()), DONE_MARK)          # the chain is complete: the live files are now post-fix
}

# ---- 3. consumers (R/219_3 writes the post-fix death status under its own RUN_DATE) --------------------------------------
res <- NULL
if (todo("consumers")) {
  res <- c(R203 = run_script("R/203_no_treatment_characterization.R", must = FALSE))
  old_rd <- Sys.getenv("RUN_DATE", NA_character_)
  Sys.setenv(RUN_DATE = paste0(format(Sys.Date(), "%Y%m%d"), "_p2199"))
  res <- c(res, R219_3 = run_script("R/219_3_death_rule_report.R", must = FALSE))
  if (is.na(old_rd)) Sys.unsetenv("RUN_DATE") else Sys.setenv(RUN_DATE = old_rd)
  res <- c(res, R202 = run_script("R/202_tr_sensitivity.R", must = FALSE),
                R205 = run_script("R/205_lot_output.R", must = FALSE))
}

# ---- 4. report ----------------------------------------------------------------------------------------------------------------
Sys.setenv(R2199_PRE_GANTT_CSV  = pre_gantt,
           R2199_PRE_DETAIL_CSV = pre_detail,
           R2199_POST_GANTT_CSV  = SRC$gantt[1],
           R2199_POST_DETAIL_CSV = SRC$detail[1])
if (todo("report")) run_script("R/219_9_no_dx_treatment_report.R")

say("FINISHED in ", sprintf("%.1f min", as.numeric(difftime(Sys.time(), t_start, units = "mins"))))
if (length(res)) say("consumers: ", paste(names(res), ifelse(res, "ok", "FAILED"), collapse = "; "))
say("pre-fix files kept: ", pre_gantt, " | ", pre_detail, " | ", pre_stage2)

# ---- 5. smoke test LAST: R/88 ends the R session when it finishes (known baseline: nine failures) ------------------------------
if (todo("88")) {
  say("R/88 runs now; the session ends when it finishes")
  run_script("R/88_smoke_test_comprehensive.R", must = FALSE)
}
