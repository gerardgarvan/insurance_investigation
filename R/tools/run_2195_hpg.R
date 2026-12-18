# ==============================================================================
# run_2195_hpg.R -- Phase 219.5 test rerun on HiPerGator (drug labels, J9268 fix)
#
# Run from the repo root, in a fresh session, after `git pull`:
#   module load R/4.5
#   R --no-save -q -e 'source("R/tools/run_2195_hpg.R")' 2>&1 | tee output/logs/run_2195_$(date +%Y%m%d_%H%M).log
# To resume after a failure, set the step first, for example:  export R2195_START_AT=180
#
# What it does, in order (steps from 219.5-03-SUMMARY.md, am_N section):
#   1. keeps the pre-phase Gantt and stage2 files in output/internal (never overwrites a backup)
#   2. reruns R/26, R/28, the R/28 180-day pass, R/53, R/29, R/142, R/206 (direct mode)
#   3. runs the Phase 219.5 report with its pins
#   4. reruns the consumers R/203, R/219_3, R/202, R/205
#   5. runs R/88 LAST (it ends the R session)
# Steps 1 to 3 stop at the first error. Steps 4 and 5 report an error and carry on.
#
# This is a TEST of the label work. The Gantt it writes mixes branch changes (new labels,
# per-drug episodes, death rule, age rule) with an unchanged cohort. Do not send it on.
# ==============================================================================

RUN_PROBE <- FALSE          # TRUE also writes .planning/schemas/219_5_detail_schema_<date>.md
NEED_COMMIT <- "7a7a9bc"    # am_N commit that the rerun depends on

t_start <- Sys.time()
say  <- function(...) cat(sprintf("\n[run_2195 %s] ", format(Sys.time(), "%H:%M:%S")), ..., "\n", sep = "")
fresh <- function() new.env(parent = globalenv())
run_script <- function(f, must = TRUE) {
  say("START ", f)
  t0 <- Sys.time()
  ok <- tryCatch({ source(f, local = fresh()); TRUE },
                 error = function(e) { say("ERROR in ", f, ": ", conditionMessage(e)); FALSE })
  say(if (ok) "DONE  " else "FAILED ", f, sprintf(" (%.1f min)", as.numeric(difftime(Sys.time(), t0, units = "mins"))))
  if (!ok && must) stop("[run_2195] stopped at ", f, ". Nothing after this step was run.", call. = FALSE)
  invisible(ok)
}

# ---- preflight -----------------------------------------------------------------
scripts <- c("R/00_config.R", "R/26_treatment_episodes.R", "R/28_episode_classification.R",
             "R/39_run_all_investigations.R", "R/53_death_date_validation.R",
             "R/29_first_line_and_death_analysis.R", "R/142_gantt_180_export.R",
             "R/206_apply_decisions_gantt180.R", "R/219_5_drug_label_report.R",
             "R/88_smoke_test_comprehensive.R", "R/203_no_treatment_characterization.R",
             "R/219_3_death_rule_report.R", "R/202_tr_sensitivity.R", "R/205_lot_output.R")
miss <- scripts[!file.exists(scripts)]
if (length(miss)) stop("[run_2195] not in the repo root, or scripts missing: ", paste(miss, collapse = ", "), call. = FALSE)

say("branch: ", paste(system2("git", c("rev-parse", "--abbrev-ref", "HEAD"), stdout = TRUE), collapse = ""),
    " | HEAD: ", paste(system2("git", c("log", "--oneline", "-1"), stdout = TRUE), collapse = ""))
has_commit <- suppressWarnings(system2("git", c("merge-base", "--is-ancestor", NEED_COMMIT, "HEAD"),
                                       stdout = FALSE, stderr = FALSE)) == 0
if (!has_commit) stop("[run_2195] commit ", NEED_COMMIT, " is not in this checkout. Run `git pull` first.", call. = FALSE)

source("R/00_config.R")     # CONFIG and helpers in the global environment
dir.create("output/internal", showWarnings = FALSE, recursive = TRUE)
dir.create("output/logs", showWarnings = FALSE, recursive = TRUE)

if (RUN_PROBE) {
  source("R/utils/utils_schema_probe.R")
  probe_inputs("219_5_detail", files = c("output/gantt_detail_180.csv"))
}

# ---- 1. keep the pre-phase files -----------------------------------------------
# A backup from an earlier attempt is reused, so a second run never saves already-changed files as "pre".
keep_pre <- function(src, stem, ext) {
  old <- sort(Sys.glob(file.path("output/internal", paste0(stem, "_pre2195_*.", ext))))
  if (length(old)) { say("backup exists, reusing: ", old[1]); return(old[1]) }
  if (!file.exists(src)) stop("[run_2195] cannot back up, file missing: ", src, call. = FALSE)
  dst <- file.path("output/internal", sprintf("%s_pre2195_%s.%s", stem, format(Sys.Date(), "%Y%m%d"), ext))
  if (!file.copy(src, dst, overwrite = FALSE)) stop("[run_2195] backup failed: ", src, call. = FALSE)
  say("backed up ", src, " -> ", dst)
  dst
}
pre_gantt  <- keep_pre("output/gantt_episodes_180.csv", "gantt_episodes_180", "csv")
pre_detail <- keep_pre("output/gantt_detail_180.csv",   "gantt_detail_180",   "csv")
pre_stage2 <- keep_pre(file.path(CONFIG$cache$outputs_dir, "treatment_episodes_stage2.rds"),
                       "treatment_episodes_stage2", "rds")

n_pre <- length(strsplit(readLines(pre_gantt, n = 1), ",", fixed = TRUE)[[1]])
say("pre-phase Gantt columns: ", n_pre, " (34 expected)")
if (n_pre != 34L)
  stop("[run_2195] the saved pre-phase Gantt has ", n_pre, " columns, not 34. It is not the delivered file. ",
       "Restore the delivered gantt_episodes_180.csv as ", pre_gantt, " before running.", call. = FALSE)

# ---- 2. rerun the treatment and Gantt steps --------------------------------------
# R2195_START_AT lets a failed run resume: 26 (default), 28, 180, 53, 29, 142, 206, report (R/88 and the consumers always run after it)
ORDER <- c("26", "28", "180", "53", "29", "142", "206", "report")
START_AT <- Sys.getenv("R2195_START_AT", "26")
if (!START_AT %in% ORDER) stop("[run_2195] R2195_START_AT must be one of: ", paste(ORDER, collapse = ", "), call. = FALSE)
todo <- function(step) match(step, ORDER) >= match(START_AT, ORDER)
say("starting at step: ", START_AT)

if (todo("26")) run_script("R/26_treatment_episodes.R")
if (todo("28")) run_script("R/28_episode_classification.R")

if (todo("180")) {
  # 180-day enrichment pass, exactly as R/39_run_all_investigations.R lines 168-175 (checked 2026-12-18)
  say("START R/28 180-day pass")
  od <- CONFIG$cache$outputs_dir
  need180 <- file.path(od, c("treatment_episodes_180.rds", "treatment_episode_detail_180.rds"))
  if (!all(file.exists(need180)))
    stop("[run_2195] 180-day inputs missing (R/26 writes them): ", paste(need180[!file.exists(need180)], collapse = ", "), call. = FALSE)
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
    stop("[run_2195] treatment_episodes_180_enriched.rds was not rewritten by the 180-day pass.", call. = FALSE)
}

if (todo("53"))  run_script("R/53_death_date_validation.R")
if (todo("29"))  run_script("R/29_first_line_and_death_analysis.R")
if (todo("142")) run_script("R/142_gantt_180_export.R")
if (todo("206")) { Sys.setenv(R206_MODE = "direct"); run_script("R/206_apply_decisions_gantt180.R") }

# ---- 3. report --------------------------------------------------------------------
Sys.setenv(R219_5_PRE_PHASE_GANTT_CSV  = pre_gantt,
           R219_5_PRE_PHASE_DETAIL_CSV = pre_detail,
           R219_5_STAGE2_PRE_RDS       = pre_stage2,
           R219_5_STAGE2_POST_RDS      = file.path(CONFIG$cache$outputs_dir, "treatment_episodes_stage2.rds"))
if (todo("report")) run_script("R/219_5_drug_label_report.R")

# ---- 4. consumers (R/88 ends the R session, so it runs LAST; in the first version it ran before these and they never ran) ----
res <- c(R203 = run_script("R/203_no_treatment_characterization.R", must = FALSE),
         R219_3 = run_script("R/219_3_death_rule_report.R", must = FALSE),
         R202 = run_script("R/202_tr_sensitivity.R", must = FALSE),
         R205 = run_script("R/205_lot_output.R", must = FALSE))

say("FINISHED in ", sprintf("%.1f min", as.numeric(difftime(Sys.time(), t_start, units = "mins"))))
say("consumers: ", paste(names(res), ifelse(res, "ok", "FAILED"), collapse = "; "))
say("pre-phase files kept: ", pre_gantt, " | ", pre_detail, " | ", pre_stage2)

# ---- 5. smoke test, last: R/88 ends the R session when it finishes (compare its failures with the known baseline) ----
say("R/88 runs now; the session ends when it finishes")
run_script("R/88_smoke_test_comprehensive.R", must = FALSE)
