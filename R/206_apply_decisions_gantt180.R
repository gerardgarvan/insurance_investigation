# ==============================================================================
# R/206_apply_decisions_gantt180.R
# Apply the 2026-11-14 team decisions to the delivered Phase 204 Gantt file.
#
#   (A) D-201-01 = NO : GnRH-agonist supportive agents do NOT make an episode
#       ABVD_PLUS. Chemotherapy rows that are ABVD_PLUS in the base (Phase 204)
#       file and carry one of {ABVD, AVD, BV+AVD, Nivo+AVD} in the Phase 205
#       candidate take the Phase 205 abvd_class.
#   (B) 205-2 = NO    : ABVD/AVD partial does NOT count toward ever_abvd. No new
#       Phase 205 label is introduced; every other row/column is left as in base.
#   (C) Phase 210 rule: abvd_episode / avd_episode are recomputed from drug_names
#       (plus J-code evidence in triggering_codes; JCODE_ABVD fallback) with
#       compute_abvd_avd_flags() (ABVD-01/02). ever_abvd / ever_avd = any() over the
#       patient's rows. ever_abvd_plus is deprecated (old definition kept).
#       AVD_INCLUDES_BV_NIVO is honoured.
#   (D) Phase 219.5: ever_nivolumab / ever_pembrolizumab are carried from the live file by
#       patient_id (legacy mode). The output has the columns of R/142 EPISODES_SCHEMA, parsed
#       from R/142 at run time (36 at Phase 219.5); no column count is typed here.
#
# Inputs (pinned, env-overridable; stop if missing):
#   R206_BASE_GANTT  default output/internal/pre205_run_backup/gantt_episodes_180.csv
#   R206_P205_GANTT  default output/internal/p205_candidate_v4/gantt_episodes_180.csv
#   R206_LIVE_GANTT  default output/gantt_episodes_180.csv (live file written by R/142; legacy mode reads
#                    the Phase 219.5 patient-level flags from it before it is overwritten)
# Outputs:
#   output/gantt_episodes_180.csv                          (EPISODES_SCHEMA columns: 32 base + avd_episode, ever_avd + 219.5 flags)
#   output/gantt_episodes_180_flag_dictionary.csv          (no patient data)
#   output/internal/gantt_episodes_180_pre_decisions_20261114.csv (copy, no overwrite)
#   output/internal/decisions_20261114_changes.csv         (internal only)
# Mode (Phase 213, DEC-213-01): R206_MODE = "legacy" (default, behaviour above) or
#   "direct": verify the decision rules on output/gantt_episodes_180.csv as written by
#   R/142 at HEAD (no BASE/P205 inputs, no EXPECTED_ROWS); writes only a pre-copy.
# Interactive HiPerGator only: source("R/206_apply_decisions_gantt180.R",
#   local = new.env(parent = globalenv()))
# ==============================================================================

suppressPackageStartupMessages(library(here))
source(here::here("R", "00_config.R"), local = FALSE)
stopifnot(exists("compute_abvd_avd_flags"))

BASE_GANTT <- Sys.getenv("R206_BASE_GANTT",
  here::here("output", "internal", "pre205_run_backup", "gantt_episodes_180.csv"))
P205_GANTT <- Sys.getenv("R206_P205_GANTT",
  here::here("output", "internal", "p205_candidate_v4", "gantt_episodes_180.csv"))
LIVE_GANTT <- Sys.getenv("R206_LIVE_GANTT", here::here("output", "gantt_episodes_180.csv"))
PRE_COPY   <- here::here("output", "internal", "gantt_episodes_180_pre_decisions_20261114.csv")
CHANGES_CSV <- here::here("output", "internal", "decisions_20261114_changes.csv")

EXPECTED_ROWS <- 22548L
TAKE_P205_CLASSES <- c("ABVD", "AVD", "BV+AVD", "Nivo+AVD")
# Column vectors come from R/142 EPISODES_SCHEMA (parsed from that file; no literal names or
# counts here). The 32- and 34-column schemas of Phases 201b and 210 are prefixes of it.
EPISODES_SCHEMA <- episodes_schema_from_r142()
SCHEMA_32 <- schema_prefix(EPISODES_SCHEMA, "ever_abvd_plus")   # Phase 201b: base file
SCHEMA_34 <- schema_prefix(EPISODES_SCHEMA, "ever_avd")         # Phase 210
SCHEMA_36 <- EPISODES_SCHEMA                                    # Phase 219.5: current schema (name kept for R/88 and tests)
NEW_PATIENT_FLAG_COLS <- setdiff(SCHEMA_36, SCHEMA_34)          # ever_nivolumab, ever_pembrolizumab
N_SCHEMA <- length(SCHEMA_36)

fmt_sup <- function(n) if (n >= 1L && n <= 10L) "<11" else format(n, big.mark = ",")
qc_fail <- function(...) stop("R/206 QC FAIL: ", ..., call. = FALSE)
qc_ok   <- function(msg) message("  OK: ", msg)

read_chr <- function(path) {
  utils::read.csv(path, colClasses = "character", na.strings = "",
                  check.names = FALSE, stringsAsFactors = FALSE)
}
ep_key <- function(d) paste(d$patient_id, d$treatment_type, d$episode_start, sep = "\r")

R206_MODE <- Sys.getenv("R206_MODE", "legacy")
if (!R206_MODE %in% c("legacy", "direct")) stop("R206_MODE must be 'legacy' or 'direct'", call. = FALSE)
message("R/206 mode: ", R206_MODE)

if (identical(R206_MODE, "direct")) {
  # ---- direct mode: verify R/142 output, write nothing but a pre-copy ---------------
  source(here::here("R", "tools", "213_chain_checks.R"), local = FALSE)
  if (!file.exists(LIVE_GANTT)) stop("Input missing (stop): ", LIVE_GANTT, call. = FALSE)
  run_date <- Sys.getenv("RUN_DATE", format(Sys.Date(), "%Y%m%d"))
  DIRECT_COPY <- here::here("output", "internal", sprintf("gantt_episodes_180_pre206_direct_%s.csv", run_date))
  dir.create(dirname(DIRECT_COPY), recursive = TRUE, showWarnings = FALSE)
  if (file.exists(DIRECT_COPY)) {
    message("  pre-206 copy already exists, not overwritten: ", DIRECT_COPY)
  } else {
    if (!file.copy(LIVE_GANTT, DIRECT_COPY, overwrite = FALSE)) qc_fail("could not copy live file")
    message("  wrote pre-206 copy: ", DIRECT_COPY)
  }
  d <- read_chr(LIVE_GANTT)
  message("  AVD_INCLUDES_BV_NIVO = ", AVD_INCLUDES_BV_NIVO)
  if (identical(names(d), SCHEMA_34)) {
    qc_fail("live file has the pre-219.5 schema (", length(SCHEMA_34), " columns, no ",
            paste(NEW_PATIENT_FLAG_COLS, collapse = "/"), "); rerun R/142 first")
  }
  res <- direct_mode_checks(d, SCHEMA_36, expected_hl = CHAIN_EXPECTED_COHORT)
  for (nm in names(res)) chk_true(paste0("R/206 direct: ", nm), res[[nm]])
  message("  rows: ", fmt_sup(nrow(d)), "; patients: ", fmt_sup(length(unique(d$patient_id))),
          "; abvd_episode episodes: ", fmt_sup(sum(d$abvd_episode == "TRUE")),
          "; avd_episode episodes: ", fmt_sup(sum(d$avd_episode == "TRUE")))
  if (!all(unlist(res))) qc_fail("direct-mode checks failed: ", paste(names(res)[!unlist(res)], collapse = ", "))
  qc_ok("direct mode: all checks pass; gantt_episodes_180.csv unchanged")
  message("R/206 done (direct)")
}
if (!identical(R206_MODE, "direct")) {
message("R/206: apply 2026-11-14 decisions to gantt_episodes_180.csv")
for (p in c(BASE_GANTT, P205_GANTT, LIVE_GANTT)) {
  if (!file.exists(p)) stop("Input missing (stop): ", p, call. = FALSE)
}
message("  base: ", BASE_GANTT, " (pinned = ", nzchar(Sys.getenv("R206_BASE_GANTT")), ")")
message("  p205: ", P205_GANTT, " (pinned = ", nzchar(Sys.getenv("R206_P205_GANTT")), ")")

base <- read_chr(BASE_GANTT)
p205 <- read_chr(P205_GANTT)
# Phase 219.5: patient-level flags come from the live file (read here, before it is overwritten).
live <- read_chr(LIVE_GANTT)
message("  live: ", LIVE_GANTT, " (pinned = ", nzchar(Sys.getenv("R206_LIVE_GANTT")), ")")
if (!all(NEW_PATIENT_FLAG_COLS %in% names(live)))
  qc_fail("live file lacks ", paste(setdiff(NEW_PATIENT_FLAG_COLS, names(live)), collapse = ", "), "; rerun R/142 first")
message("  rows: base ", nrow(base), ", p205 ", nrow(p205))

# ---- QC: inputs ---------------------------------------------------------------
if (!identical(names(base), SCHEMA_32)) qc_fail("base columns differ from the ", length(SCHEMA_32), "-column schema")
if (!all(SCHEMA_32 %in% names(p205)))   qc_fail("p205 file lacks required columns")
if (nrow(base) != EXPECTED_ROWS) qc_fail(sprintf("base rows %d != %d", nrow(base), EXPECTED_ROWS))
if (nrow(p205) != EXPECTED_ROWS) qc_fail(sprintf("p205 rows %d != %d", nrow(p205), EXPECTED_ROWS))
kb <- ep_key(base); kp <- ep_key(p205)
if (anyDuplicated(kb)) qc_fail("duplicate patient_id + treatment_type + episode_start in base")
if (anyDuplicated(kp)) qc_fail("duplicate patient_id + treatment_type + episode_start in p205")
if (!setequal(kb, kp)) qc_fail("base and p205 episode keys are not 1:1")
qc_ok("join key unique and 1:1; row counts both match expected")

# ---- Apply decisions ------------------------------------------------------------
p205_class <- p205$abvd_class[match(kb, kp)]
is_chemo   <- !is.na(base$treatment_type) & base$treatment_type == "Chemotherapy"
changed    <- is_chemo & !is.na(base$abvd_class) & base$abvd_class == "ABVD_PLUS" &
              !is.na(p205_class) & p205_class %in% TAKE_P205_CLASSES

out <- base
out$abvd_class[changed] <- p205_class[changed]

message("  AVD_INCLUDES_BV_NIVO = ", AVD_INCLUDES_BV_NIVO)
# Phase 210: flags from drug_names (+ J-code evidence in triggering_codes); abvd_class
# (final, after the decision logic above) only feeds the JCODE_ABVD fallback.
fl <- compute_abvd_avd_flags(out$drug_names, out$treatment_type,
                             abvd_class = out$abvd_class, code_text = out$triggering_codes)
stopifnot("abvd_episode and avd_episode mutually exclusive" = !any(fl$abvd_episode & fl$avd_episode))
tf <- function(x) ifelse(x, "TRUE", "FALSE")
out$abvd_episode <- tf(fl$abvd_episode)
out$avd_episode  <- tf(fl$avd_episode)
out$ever_abvd    <- tf(patient_ever_flag(out$patient_id, fl$abvd_episode))
out$ever_avd     <- tf(patient_ever_flag(out$patient_id, fl$avd_episode))
# ever_abvd_plus: DEPRECATED (Phase 210); old definition kept.
ever_plus_pt <- tapply(!is.na(out$abvd_class) & out$abvd_class == "ABVD_PLUS",
                       out$patient_id, any)
out$ever_abvd_plus <- as.character(ifelse(ever_plus_pt[out$patient_id], "TRUE", "FALSE"))
out <- carry_patient_flags(out, live, NEW_PATIENT_FLAG_COLS)
out <- out[, SCHEMA_36]
n_jfb <- sum(fl$abvd_jcode_fallback)

# ---- QC: results ----------------------------------------------------------------
message("\nQC")
if (!identical(names(out), SCHEMA_36)) qc_fail("output schema differs from the ", N_SCHEMA, "-column schema")
if (nrow(out) != EXPECTED_ROWS)        qc_fail("output row count changed")
qc_ok(sprintf("schema identical (%d columns, same order); rows = %s", N_SCHEMA, fmt_sup(nrow(out))))

new_vals <- setdiff(unique(out$abvd_class[!is.na(out$abvd_class)]),
                    unique(base$abvd_class[!is.na(base$abvd_class)]))
if (length(new_vals)) qc_fail("new abvd_class values introduced: ", paste(new_vals, collapse = ", "))
qc_ok("no new abvd_class values")

untouched <- setdiff(SCHEMA_32, c("abvd_class", "abvd_episode", "ever_abvd", "ever_abvd_plus"))
for (cn in untouched) {
  if (!identical(out[[cn]], base[[cn]])) qc_fail("unexpected change in column ", cn)
}
qc_ok(sprintf("all other %d columns identical to base", length(untouched)))
if (any(out$abvd_class[!changed] != base$abvd_class[!changed], na.rm = TRUE) ||
    !identical(is.na(out$abvd_class), is.na(base$abvd_class))) {
  qc_fail("abvd_class changed on rows outside the decision set")
}
for (cn in c("ever_abvd", "ever_avd", "ever_abvd_plus")) {
  if (any(tapply(out[[cn]], out$patient_id, function(x) length(unique(x))) != 1L)) {
    qc_fail(cn, " not constant within patient")
  }
}
for (pr in list(c("ever_abvd", "abvd_episode"), c("ever_avd", "avd_episode"))) {
  pt_any <- tapply(out[[pr[2]]] == "TRUE", out$patient_id, any)
  if (!identical(unname(as.logical(pt_any[out$patient_id])), out[[pr[1]]] == "TRUE"))
    qc_fail(pr[1], " does not equal any(", pr[2], ") over the patient")
}
qc_ok("ever_abvd / ever_avd / ever_abvd_plus constant within patient; ever_* = any(episode flag)")
if (any(out$abvd_episode == "TRUE" & !is_chemo)) qc_fail("abvd_episode TRUE on a non-Chemotherapy row")
if (any(out$avd_episode == "TRUE" & !is_chemo))  qc_fail("avd_episode TRUE on a non-Chemotherapy row")
if (any(out$abvd_episode == "TRUE" & out$avd_episode == "TRUE")) qc_fail("a row has both abvd_episode and avd_episode TRUE")
qc_ok("flags only on Chemotherapy rows; abvd_episode and avd_episode never both TRUE")
# Informational (intended change from base; not a failure).
xt <- table(base = base$abvd_episode, new = out$abvd_episode)
message("  info: abvd_episode base vs new (episodes)")
for (b in c("FALSE", "TRUE")) for (nw in c("FALSE", "TRUE")) {
  v <- if (b %in% rownames(xt) && nw %in% colnames(xt)) as.integer(xt[b, nw]) else 0L
  message(sprintf("    base %s -> new %s: %s", b, nw, fmt_sup(v)))
}
message("  info: avd_episode TRUE episodes by abvd_class:\n",
        tab_str_pre <- {
          x <- out$abvd_class[out$avd_episode == "TRUE"]
          if (!length(x)) "    (none)" else {
            t <- table(ifelse(is.na(x), "(NA)", x))
            paste0("    ", names(t), ": ", vapply(as.integer(t), fmt_sup, ""), collapse = "\n")
          }
        })

# ---- Console summary ------------------------------------------------------------
tab_str <- function(x) {
  t <- table(ifelse(is.na(x), "(NA, non-chemo)", x))
  paste0("    ", names(t), ": ", vapply(as.integer(t), fmt_sup, ""), collapse = "\n")
}
n_pt <- function(flag, d) fmt_sup(length(unique(d$patient_id[d[[flag]] == "TRUE"])))
message("\nabvd_class BEFORE:\n", tab_str(base$abvd_class))
message("abvd_class AFTER:\n",  tab_str(out$abvd_class))
message(sprintf("ever_abvd patients:      before %s, after %s", n_pt("ever_abvd", base), n_pt("ever_abvd", out)))
message(sprintf("ever_avd patients:       after %s", n_pt("ever_avd", out)))
message(sprintf("abvd_episode episodes:   after %s; avd_episode episodes: after %s",
                fmt_sup(sum(out$abvd_episode == "TRUE")), fmt_sup(sum(out$avd_episode == "TRUE"))))
message("JCODE_ABVD fallback episodes (no drug/code evidence, abvd_episode kept TRUE): ", fmt_sup(n_jfb))
message(sprintf("ever_abvd_plus patients: before %s, after %s", n_pt("ever_abvd_plus", base), n_pt("ever_abvd_plus", out)))
message(sprintf("changed episodes: %s; changed patients: %s",
                fmt_sup(sum(changed)), fmt_sup(length(unique(base$patient_id[changed])))))

# ---- Write ----------------------------------------------------------------------
dir.create(dirname(PRE_COPY), recursive = TRUE, showWarnings = FALSE)
if (file.exists(PRE_COPY)) {
  message("  pre-decisions copy already exists, not overwritten: ", PRE_COPY)
} else {
  if (!file.copy(LIVE_GANTT, PRE_COPY, overwrite = FALSE)) qc_fail("could not copy live file to pre-decisions backup")
  message("  wrote pre-decisions copy: ", PRE_COPY)
}

chg <- data.frame(
  patient_id = base$patient_id[changed], episode_start = base$episode_start[changed],
  old_class = base$abvd_class[changed], new_class = out$abvd_class[changed],
  drug_names = base$drug_names[changed], stringsAsFactors = FALSE)
utils::write.csv(chg, CHANGES_CSV, row.names = FALSE, na = "")
message("  wrote ", CHANGES_CSV, " (internal; ", nrow(chg), " rows)")

# Quote only text-typed columns (logical/numeric stay bare), as write.csv does
# for the typed frame in R/142; NA written as blank.
is_text <- vapply(out, function(x) is.character(utils::type.convert(x, as.is = TRUE, na.strings = "")),
                  logical(1))
utils::write.csv(out, LIVE_GANTT, row.names = FALSE, na = "", quote = which(is_text))
chk <- read_chr(LIVE_GANTT)
if (!identical(names(chk), SCHEMA_36) || nrow(chk) != EXPECTED_ROWS) qc_fail("written file failed read-back check")
if (!identical(chk, out)) { bad <- names(out)[!vapply(names(out), function(cn) identical(chk[[cn]], out[[cn]]), NA)]; qc_fail("written file does not round-trip to the in-memory result; columns: ", paste(bad, collapse = ","), "; attrs equal: ", isTRUE(all.equal(attributes(chk), attributes(out)))) }
message("  wrote ", LIVE_GANTT, " (", ncol(chk), " columns, ", fmt_sup(nrow(chk)), " rows); read-back OK")

# Flag dictionary (no patient data) plus QC row for Phase 211.
dict <- abvd_flag_dictionary()
dict <- rbind(dict, data.frame(
  column = "qc: jcode_abvd_fallback_episodes", level = "qc",
  definition = fmt_sup(n_jfb), status = "qc", stringsAsFactors = FALSE))
DICT_CSV <- here::here("output", "gantt_episodes_180_flag_dictionary.csv")
utils::write.csv(dict, DICT_CSV, row.names = FALSE, na = "")
message("  wrote ", DICT_CSV, " (", nrow(dict), " rows)")
message("R/206 done")
}  # end legacy mode
