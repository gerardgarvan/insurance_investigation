# R/223_adi_zip5_fallback_comparison.R
# ==============================================================================
# Phase 223 (milestone v3.17, brief phase B): decision support for D10.
# Compares the current 5-digit ADI fallback (tier 4, zip5_representative: unweighted median of ADI over ZIP+4
# records, R/118) with the population-weighted ZIP5 values built in August 2026 outside this repo.
# Read-only: no delivered file, lookup or mapping changes. ADI is used as a continuous value in the code
# (R/183); category tables here are illustrations only.
#
# Inputs (each pinned by env var; path, pinned TRUE/FALSE, mtime, size, md5 on the KEY sheet; stop if missing):
#   R223_ENC_SES_RDS      output/encounter_ses_index_<date>.rds (R/116); default = highest date in the file name
#   R223_ZIP5_MEDIAN_CSV  data/reference/zip5_adi_summary.csv (R/118)
#   R223_COHORT_RDS       output/confirmed_hl_cohort.rds (column ID)
#   R223_WEIGHTED_DIR     ADI_ZIP5_WEIGHTED_DIR (/blue/erin.mobley-hl.bcu/ADI/out): zip5_weighted_adi_all_methods.csv,
#                         zip5_weighted_adi.csv (primary method label only)
# Output: output/223_adi_zip5_fallback_comparison_<date>.xlsx
#   (KEY, ADI01_reach, ADI03_zip_compare, ADI04_effect, D10, QC). No patient-level data is written.
# Requirements: ADI-01 to ADI-05
# Run (interactive R on HiPerGator): source("R/223_adi_zip5_fallback_comparison.R", local = new.env(parent = globalenv()))
# ==============================================================================

source(here::here("R/00_config.R"))
suppressPackageStartupMessages({ library(dplyr); library(glue); library(openxlsx) })

UF_BLUE <- "#0021A5"; UF_ORANGE <- "#FA4616"   # utils_pptx.R redefines UF_BLUE as #003087; pin the project colours here
run_date <- Sys.getenv("R223_DATE", unset = format(Sys.Date(), "%Y%m%d"))
if (!grepl("^[0-9]{8}$", run_date)) stop("[R223] R223_DATE must be YYYYMMDD, got: ", run_date)
message(glue("R/223 ADI ZIP5 fallback comparison, run_date = {run_date}"))

# ------------------------------------------------------------------------------
# SECTION 1: pinned inputs ----
# ------------------------------------------------------------------------------
pin <- function(env, default) {
  v <- Sys.getenv(env, unset = "")
  list(env = env, path = if (nzchar(v)) v else default, pinned = nzchar(v))
}
must_exist <- function(p) {
  if (!file.exists(p$path)) stop("[R223] input not found for ", p$env, ": ", p$path, ". Set ", p$env, " to an existing file.")
  p
}
latest_by_name <- function(dir, pattern) {   # newest by the date in the file NAME (not file mtime)
  f <- sort(list.files(dir, pattern = pattern, full.names = TRUE))
  if (length(f)) f[length(f)] else file.path(dir, "encounter_ses_index_NOTFOUND.rds")
}
W_DIR <- Sys.getenv("R223_WEIGHTED_DIR", unset = ADI_ZIP5_WEIGHTED_DIR)
pin_enc    <- must_exist(pin("R223_ENC_SES_RDS", latest_by_name(CONFIG$output_dir, "^encounter_ses_index_[0-9]{8}[.]rds$")))
pin_med    <- must_exist(pin("R223_ZIP5_MEDIAN_CSV", here::here("data", "reference", "zip5_adi_summary.csv")))
pin_cohort <- must_exist(pin("R223_COHORT_RDS", file.path(CONFIG$output_dir, "confirmed_hl_cohort.rds")))
pin_wall   <- must_exist(list(env = "R223_WEIGHTED_DIR (all methods)", path = file.path(W_DIR, "zip5_weighted_adi_all_methods.csv"),
                              pinned = nzchar(Sys.getenv("R223_WEIGHTED_DIR", unset = ""))))
pin_wprim  <- list(env = "R223_WEIGHTED_DIR (primary)", path = file.path(W_DIR, "zip5_weighted_adi.csv"), pinned = pin_wall$pinned)
pins <- list(pin_enc, pin_med, pin_cohort, pin_wall, pin_wprim)
file_facts <- function(p) {
  if (!file.exists(p$path)) return(sprintf("%s | pinned: %s | NOT FOUND", p$path, p$pinned))
  fi <- file.info(p$path)
  sprintf("%s | pinned: %s | modified %s | %s bytes | md5 %s", p$path, if (p$pinned) "TRUE" else "FALSE (default path)",
          format(fi$mtime, "%Y-%m-%d %H:%M"), format(fi$size, big.mark = ","), unname(tools::md5sum(p$path)))
}

# ------------------------------------------------------------------------------
# SECTION 2: load ----
# ------------------------------------------------------------------------------
cohort_obj <- readRDS(pin_cohort$path)
if (!"ID" %in% names(cohort_obj)) stop("[R223] cohort file lacks column ID. Available: ", paste(names(cohort_obj), collapse = ", "))
cohort_ids <- unique(as.character(cohort_obj$ID)); N_COHORT <- length(cohort_ids)

enc_raw <- readRDS(pin_enc$path)
COL <- adi_resolve_cols(names(enc_raw))
enc <- data.frame(id = as.character(enc_raw[[COL$id]]), tier = as.character(enc_raw[[COL$tier]]),
                  zip5 = adi_pad_zip5(enc_raw[[COL$zip5]]), adi = suppressWarnings(as.numeric(enc_raw[[COL$adi]])),
                  med = suppressWarnings(as.numeric(enc_raw[[COL$med]])), stringsAsFactors = FALSE)
# Phase 219.4: R/116 now also writes adi_natrank_zip5 (value for the configured method) and adi_zip5_source (provenance).
# adi_natrank_zip5_median is still the unweighted median, so the check below holds under every method. Optional columns.
enc$zip5_cfg <- if ("adi_natrank_zip5" %in% names(enc_raw)) suppressWarnings(as.numeric(enc_raw[["adi_natrank_zip5"]])) else NA_real_
enc$zip5_src <- if ("adi_zip5_source" %in% names(enc_raw)) as.character(enc_raw[["adi_zip5_source"]]) else NA_character_
rm(enc_raw)
enc$in_cohort <- enc$id %in% cohort_ids
enc$tier4 <- enc$tier == ADI_TIER4 & !is.na(enc$tier)
message(glue("[R223] encounters {format(nrow(enc), big.mark=',')}; patients {format(length(unique(enc$id)), big.mark=',')}; ",
             "cohort N {format(N_COHORT, big.mark=',')}; cohort patients with encounters {format(length(unique(enc$id[enc$in_cohort])), big.mark=',')}; ",
             "tier-4 encounters {format(sum(enc$tier4), big.mark=',')}"))
if (!any(enc$in_cohort)) stop("[R223] no encounter belongs to a cohort patient (id column used: ", COL$id, ").")

med_raw <- readr::read_csv(pin_med$path, col_types = readr::cols(.default = readr::col_character()), progress = FALSE)
if (!all(c("ZIP5", "adi_natrank_median") %in% names(med_raw)))
  stop("[R223] zip5_adi_summary.csv lacks ZIP5 / adi_natrank_median. Columns found: ", paste(names(med_raw), collapse = ", "))
med_tab <- data.frame(zip5 = adi_pad_zip5(med_raw$ZIP5), med_file = suppressWarnings(as.numeric(med_raw$adi_natrank_median)), stringsAsFactors = FALSE)
med_tab <- med_tab[!is.na(med_tab$zip5) & !duplicated(med_tab$zip5), ]

w_raw <- readr::read_csv(pin_wall$path, col_types = readr::cols(.default = readr::col_character()), progress = FALSE)
W <- adi_clean_weighted(as.data.frame(w_raw))
METHODS <- sort(unique(W$method))
w_prim <- readr::read_csv(pin_wprim$path, col_types = readr::cols(.default = readr::col_character()), progress = FALSE)
PRIMARY <- if ("method" %in% names(w_prim)) sort(unique(w_prim$method)) else NA_character_
message(glue("[R223] weighted file rows {nrow(W)}; methods: {paste(METHODS, collapse=', ')}; primary-file method(s): {paste(PRIMARY, collapse=', ')}"))
W_BY <- lapply(stats::setNames(METHODS, METHODS), function(m) W[W$method == m, , drop = FALSE])
FIRST_SPEC <- "pop_whole"

# ------------------------------------------------------------------------------
# SECTION 3: reproduction check (tier-4 encounters carry exactly the median in zip5_adi_summary.csv) ----
# ------------------------------------------------------------------------------
t4 <- enc[enc$tier4, ]
mf <- med_tab$med_file[match(t4$zip5, med_tab$zip5)]
repro_bad <- sum(!( (is.na(t4$med) & is.na(mf)) | (!is.na(t4$med) & !is.na(mf) & abs(t4$med - mf) < 1e-9) ))
if (repro_bad > 0L)
  stop("[R223] tier-4 encounter ADI does not reproduce zip5_adi_summary.csv: ", supp_cell(repro_bad), " of ",
       format(nrow(t4), big.mark = ","), " tier-4 encounters differ. Is R223_ENC_SES_RDS built from the same summary file?")
message(glue("[R223] reproduction check: PASS ({format(nrow(t4), big.mark=',')} tier-4 encounters carry the file median)"))
# Phase 219.4: where R/116 ran with method "median" (provenance zip5_median_configured), the configured value must equal the median too.
cfg_med <- t4$zip5_src %in% ADI_SRC_MED_CONFIG
if (any(cfg_med)) {
  cfg_bad <- sum(!((is.na(t4$zip5_cfg[cfg_med]) & is.na(t4$med[cfg_med])) |
                   (!is.na(t4$zip5_cfg[cfg_med]) & !is.na(t4$med[cfg_med]) & abs(t4$zip5_cfg[cfg_med] - t4$med[cfg_med]) < 1e-9)))
  if (cfg_bad > 0L) stop("[R223] ", supp_cell(cfg_bad), " tier-4 encounters have provenance zip5_median_configured but adi_natrank_zip5 differs from the median.")
  message(glue("[R223] configured-method check (method = median): PASS ({format(sum(cfg_med), big.mark=',')} tier-4 encounters)"))
} else if (any(!is.na(t4$zip5_src))) {
  message(glue("[R223] encounter file was built with a weighted ADI method (R/116 with R2194_ADI_METHOD != median); this script still compares the median column, which R/116 keeps unchanged."))
}
enc$cur <- adi_current_value(enc$tier, enc$adi, enc$med)

# ------------------------------------------------------------------------------
# SECTION 4: ADI-01 reach ----
# ------------------------------------------------------------------------------
tiers <- sort(unique(enc$tier), na.last = TRUE)
tier_label <- ifelse(is.na(tiers), "(missing tier)", tiers)
reach_col <- function(sub) {
  e <- vapply(tiers, function(t) sum(if (is.na(t)) is.na(sub$tier) else sub$tier %in% t), numeric(1))
  p <- vapply(tiers, function(t) length(unique(sub$id[if (is.na(t)) is.na(sub$tier) else sub$tier %in% t])), numeric(1))
  list(e = e, p = p, e_tot = nrow(sub), p_tot = length(unique(sub$id)))
}
ra <- reach_col(enc); rc <- reach_col(enc[enc$in_cohort, ])
share <- function(num, den) ifelse(num >= 11 & den >= 11, sprintf("%.1f%%", 100 * num / den), "")
reach <- data.frame(
  assignment_tier = c(tier_label, "Total"),
  encounters_cohort = c(suppress_cells_complementary(rc$e), supp_cell(rc$e_tot)),
  share_of_encounters_cohort = c(share(rc$e, rc$e_tot), ""),
  patients_with_any_cohort = c(suppress_cells_complementary(rc$p), supp_cell(rc$p_tot)),
  encounters_all = c(suppress_cells_complementary(ra$e), supp_cell(ra$e_tot)),
  share_of_encounters_all = c(share(ra$e, ra$e_tot), ""),
  patients_with_any_all = c(suppress_cells_complementary(ra$p), supp_cell(ra$p_tot)),
  stringsAsFactors = FALSE)
reach_note <- data.frame(note = c(
  "Tier 4 = zip5_representative: no 9-digit ZIP, ADI taken from the unweighted ZIP5 median (R/118). Its share is the ceiling on what D10 can change.",
  "Patients are counted once per tier they have an encounter in, so patient columns do not add to the total.",
  "Tiers 1-3 use the ZIP9 (observed, modal or centroid) ADI and are never touched by the fallback lookup."), stringsAsFactors = FALSE)
t4c <- enc[enc$tier4 & enc$in_cohort, ]
N_T4_ENC <- nrow(t4c); N_T4_PAT <- length(unique(t4c$id)); N_ENC_COHORT <- sum(enc$in_cohort)

# ------------------------------------------------------------------------------
# SECTION 5: ADI-03 ZIP-level comparison (ZIP5s used by tier 4 in the cohort) ----
# ------------------------------------------------------------------------------
zip_cur <- t4c[!duplicated(t4c$zip5) & !is.na(t4c$zip5), c("zip5", "med")]
N_T4_ZIP <- nrow(zip_cur)
combos <- expand.grid(method = METHODS, stat = names(ADI_STATS), stringsAsFactors = FALSE)
combo_lab <- function(m, s) paste0(m, " / ", s)
zip_rows <- lapply(seq_len(nrow(combos)), function(i) {
  m <- combos$method[i]; s <- combos$stat[i]; wt <- W_BY[[m]]
  j <- match(zip_cur$zip5, wt$zip5)
  v <- wt[[ADI_STATS[[s]]]][j]
  d <- v - zip_cur$med
  cr <- adi_cor(zip_cur$med, v)
  cbind(data.frame(method_and_statistic = combo_lab(m, s),
                   zip5_in_tier4 = supp_cell(N_T4_ZIP),
                   zip5_compared = supp_cell(sum(!is.na(d))),
                   zip5_absent_from_weighted_file = supp_cell(sum(is.na(j))),
                   zip5_low_coverage = supp_cell(sum(wt$low_coverage[j[!is.na(j)]])),
                   stringsAsFactors = FALSE),
        adi_diff_summary(d)[, -1],
        data.frame(pearson = cr[["pearson"]], spearman = cr[["spearman"]]))
})
zip_compare <- do.call(rbind, zip_rows)
# spread between weighting methods (wmean), ZIP5s present in every method
wide <- Reduce(function(a, b) merge(a, b, by = "zip5"),
               lapply(METHODS, function(m) stats::setNames(W_BY[[m]][, c("zip5", ADI_STATS[["wmean"]])], c("zip5", m))))
wide <- wide[wide$zip5 %in% zip_cur$zip5, ]
spread_rng <- if (nrow(wide)) apply(wide[, METHODS, drop = FALSE], 1, function(r) if (any(is.na(r))) NA_real_ else diff(range(r))) else numeric(0)
spread_tab <- cbind(data.frame(comparison = "range across methods (max - min), weighted mean", zip5_compared = supp_cell(sum(!is.na(spread_rng))),
                               stringsAsFactors = FALSE), adi_diff_summary(spread_rng)[, -1])
if (length(METHODS) > 1L) for (m in setdiff(METHODS, METHODS[1L])) {
  dd <- wide[[m]] - wide[[METHODS[1L]]]
  spread_tab <- rbind(spread_tab, cbind(data.frame(comparison = paste0(m, " minus ", METHODS[1L], " (weighted mean)"),
                                                    zip5_compared = supp_cell(sum(!is.na(dd))), stringsAsFactors = FALSE), adi_diff_summary(dd)[, -1]))
}
gap_tab <- data.frame(item = c("ZIP5s used by tier 4 (cohort encounters)", "of which absent from the weighted file (any method)",
                               "ZIP5s in the weighted file (all methods, distinct)"),
                      value = c(supp_cell(N_T4_ZIP), supp_cell(sum(!zip_cur$zip5 %in% W$zip5)), supp_cell(length(unique(W$zip5)))), stringsAsFactors = FALSE)
method_rows <- as.data.frame(table(method = W$method), responseName = "rows_in_file", stringsAsFactors = FALSE)
method_rows$rows_in_file <- format(method_rows$rows_in_file, big.mark = ",")

# ------------------------------------------------------------------------------
# SECTION 6: ADI-04 encounter and patient effect ----
# ------------------------------------------------------------------------------
cohort_enc <- enc[enc$in_cohort, ]
cur_pm <- adi_patient_mean(cohort_enc$id, cohort_enc$cur)
t4_pat_ids <- unique(cohort_enc$id[cohort_enc$tier4])
alt_store <- list(); enc_rows <- list(); pat_rows <- list(); dist_rows <- list()
dist_rows[[1]] <- cbind(data.frame(option = "current (unweighted median fallback)", stringsAsFactors = FALSE), adi_dist_summary(cur_pm$value))
for (i in seq_len(nrow(combos))) {
  m <- combos$method[i]; s <- combos$stat[i]; lab <- combo_lab(m, s)
  alt <- adi_alt_value(cohort_enc$zip5, cohort_enc$tier, cohort_enc$cur, W_BY[[m]], ADI_STATS[[s]])
  if (any(alt$value[!cohort_enc$tier4] != cohort_enc$cur[!cohort_enc$tier4], na.rm = TRUE) ||
      any(xor(is.na(alt$value[!cohort_enc$tier4]), is.na(cohort_enc$cur[!cohort_enc$tier4]))))
    stop("[R223] an encounter outside tier 4 changed under ", lab, "; the swap must touch the fallback lookup only.")
  alt_store[[lab]] <- alt$value
  rep_ix <- alt$replaced
  d_enc <- alt$value[cohort_enc$tier4] - cohort_enc$cur[cohort_enc$tier4]
  enc_rows[[lab]] <- cbind(data.frame(method_and_statistic = lab, tier4_encounters = supp_cell(N_T4_ENC),
                                      encounters_replaced = supp_cell(sum(rep_ix)),
                                      encounters_kept_zip5_absent = supp_cell(N_T4_ENC - sum(rep_ix)),
                                      stringsAsFactors = FALSE), adi_diff_summary(d_enc[!is.na(d_enc)])[, -1])
  alt_pm <- adi_patient_mean(cohort_enc$id, alt$value)
  pm <- merge(cur_pm, alt_pm, by = "id", suffixes = c("_cur", "_alt"))
  pm4 <- pm[pm$id %in% t4_pat_ids, ]
  dp <- pm4$value_alt - pm4$value_cur
  n5 <- sum(abs(dp) >= 5, na.rm = TRUE)
  pat_rows[[lab]] <- cbind(data.frame(method_and_statistic = lab, patients_with_any_tier4 = supp_cell(length(t4_pat_ids)),
                                      patients_mean_moves_5_or_more = supp_cell(n5),
                                      share_of_those = if (nrow(pm4) >= 11 && n5 >= 11) sprintf("%.1f%%", 100 * n5 / nrow(pm4)) else "",
                                      stringsAsFactors = FALSE), adi_diff_summary(dp)[, -c(1, 8, 9)])
  dist_rows[[length(dist_rows) + 1L]] <- cbind(data.frame(option = lab, stringsAsFactors = FALSE), adi_dist_summary(alt_pm$value))
}
eff_enc <- do.call(rbind, enc_rows); eff_pat <- do.call(rbind, pat_rows); eff_dist <- do.call(rbind, dist_rows)
rownames(eff_enc) <- rownames(eff_pat) <- rownames(eff_dist) <- NULL
ILLUS <- if (FIRST_SPEC %in% METHODS) combo_lab(FIRST_SPEC, "wmean") else combo_lab(METHODS[1L], "wmean")
alt_pm_illus <- adi_patient_mean(cohort_enc$id, alt_store[[ILLUS]])
pm_i <- merge(cur_pm, alt_pm_illus, by = "id", suffixes = c("_cur", "_alt"))
ft_blocks <- lapply(c(tercile = 3L, quintile = 5L), function(k) adi_from_to(pm_i$value_cur, pm_i$value_alt, k))
ft_note <- function(nm, tb) paste0("ILLUSTRATION ONLY (the analyses use ADI as a continuous value): per-patient mean ADI, ", nm,
                                  " groups cut at the current distribution (cut points ", if (is.null(tb)) "n/a" else paste(attr(tb, "cut_points"), collapse = ", "),
                                  "), option ", ILLUS, ". G1 = lowest ADI.")

# ------------------------------------------------------------------------------
# SECTION 7: ADI-05 decision sheet D10 ----
# ------------------------------------------------------------------------------
first_lab <- if (FIRST_SPEC %in% METHODS) combo_lab(FIRST_SPEC, "wmean") else NA_character_
pick <- function(df, lab, col) if (is.na(lab) || !lab %in% df[[1]]) "not in file" else as.character(df[[col]][match(lab, df[[1]])])
pick_pct <- function(df, lab, col) { v <- suppressWarnings(as.numeric(pick(df, lab, col))); if (is.na(v)) "not shown (fewer than 11)" else sprintf("%.0f%%", 100 * v) }
share_t4 <- if (N_T4_ENC >= 11 && N_ENC_COHORT >= 11) sprintf("%.1f%%", 100 * N_T4_ENC / N_ENC_COHORT) else "<11 or not shown"
d10_summary <- data.frame(
  item = c("Reach: cohort encounters using the 5-digit fallback (tier 4)", "Reach: cohort patients with any tier-4 encounter",
           "ZIP5s used by tier 4 / absent from the weighted file (any method)",
           "August build primary method (method value in zip5_weighted_adi.csv)",
           paste0("Typical change, ", ifelse(is.na(first_lab), "first-specified method", first_lab), ": median ZIP-level difference (points)"),
           paste0("Typical change, ", ifelse(is.na(first_lab), "first-specified method", first_lab), ": share of ZIP5s moving 5 or more points"),
           paste0("Patients whose mean ADI moves 5 or more points, ", ifelse(is.na(first_lab), "first-specified method", first_lab))),
  value = c(paste0(supp_cell(N_T4_ENC), " of ", supp_cell(N_ENC_COHORT), " (", share_t4, ")"), supp_cell(N_T4_PAT),
            paste0(supp_cell(N_T4_ZIP), " / ", supp_cell(sum(!zip_cur$zip5 %in% W$zip5))),
            paste(PRIMARY, collapse = ", "),
            pick(zip_compare, first_lab, "median_diff"), pick_pct(zip_compare, first_lab, "share_abs_diff_5_or_more"),
            pick(eff_pat, first_lab, "patients_mean_moves_5_or_more")), stringsAsFactors = FALSE)
d10_methods <- data.frame(option = zip_compare$method_and_statistic,
                          zip5_compared = zip_compare$zip5_compared, zip_median_diff = zip_compare$median_diff,
                          zip_p5 = zip_compare$p5, zip_p95 = zip_compare$p95,
                          zip_share_5_or_more = zip_compare$share_abs_diff_5_or_more,
                          patients_mean_moves_5_or_more = eff_pat$patients_mean_moves_5_or_more[match(zip_compare$method_and_statistic, eff_pat$method_and_statistic)],
                          stringsAsFactors = FALSE)
d10_text <- data.frame(option = c("A: keep current", paste0("B: ", ifelse(is.na(first_lab), "weighted", first_lab), " (manual as first specified)"),
                                  "C: another weighting method or statistic"),
  plain_sentence = c(
    glue("Keep the unweighted median over ZIP+4 records for the {supp_cell(N_T4_ENC)} cohort encounters ({supp_cell(N_T4_PAT)} patients) that rely on a 5-digit ZIP; nothing changes."),
    glue("Use the population-weighted ZIP5 value (each block group touching the ZIP5 counts with its whole population) in place of the median for those encounters; the typical ZIP5 value moves by {pick(zip_compare, first_lab, 'median_diff')} points (median difference) and {pick_pct(zip_compare, first_lab, 'share_abs_diff_5_or_more')} of ZIP5s move 5 or more points."),
    "Use a weighting by ZIP+4 record counts or an apportioned population, or the weighted median instead of the weighted mean; the rows above show how far each differs from the current median."),
  stringsAsFactors = FALSE)
d10_text$plain_sentence <- as.character(d10_text$plain_sentence)

# ------------------------------------------------------------------------------
# SECTION 8: QC ----
# ------------------------------------------------------------------------------
qc <- data.frame(check = c("Tier-4 encounter ADI reproduces zip5_adi_summary.csv median",
                           "Encounters outside tier 4 unchanged under every option",
                           "Weighted file: one row per zip5 x method",
                           "Weighted file rows (GG listing: 5,724 all methods)",
                           "Primary file rows (GG listing: 1,431)",
                           "Tier-4 encounters in the cohort",
                           "Configured-method column (adi_natrank_zip5, written by R/116) in the encounter file; not used in the comparison"),
                 result = c(paste0("PASS (", format(nrow(t4), big.mark = ","), " tier-4 encounters, in the encounter file)"),
                            "PASS", "PASS",
                            if (nrow(W) == 5724L) "PASS (5,724)" else paste0("WARN (", format(nrow(W), big.mark = ","), " rows read)"),
                            if (nrow(w_prim) == 1431L) "PASS (1,431)" else paste0("WARN (", format(nrow(w_prim), big.mark = ","), " rows read)"),
                            supp_cell(N_T4_ENC),
                            if (any(!is.na(t4$zip5_src))) paste0("PRESENT (", supp_cell(sum(!is.na(t4$zip5_cfg))), " tier-4 encounters with a value; this workbook compares the median column, which R/116 keeps unchanged)")
                            else "ABSENT (encounter file built before Phase 219.4; no effect on this comparison)"),
                 stringsAsFactors = FALSE)

# ------------------------------------------------------------------------------
# SECTION 9: workbook ----
# ------------------------------------------------------------------------------
wb <- createWorkbook()
hdr <- createStyle(fgFill = UF_BLUE, fontColour = "white", textDecoration = "bold", fontName = "Arial", fontSize = 10, wrapText = TRUE)
ttl <- createStyle(fontColour = UF_ORANGE, textDecoration = "bold", fontName = "Arial", fontSize = 12)
wrap <- createStyle(wrapText = TRUE, valign = "top", fontName = "Arial", fontSize = 10)
add_sheet <- function(name, blocks, widths = 24) {
  addWorksheet(wb, name)
  r <- 1L
  for (b in blocks) {
    if (!is.null(b$title)) { writeData(wb, name, b$title, startRow = r); addStyle(wb, name, ttl, rows = r, cols = 1); r <- r + 1L }
    df <- as.data.frame(b$df, stringsAsFactors = FALSE)
    writeData(wb, name, df, startRow = r, headerStyle = hdr)
    if (nrow(df)) addStyle(wb, name, wrap, rows = (r + 1L):(r + nrow(df)), cols = seq_len(ncol(df)), gridExpand = TRUE, stack = TRUE)
    r <- r + nrow(df) + 3L
  }
  setColWidths(wb, name, cols = if (length(widths) == 1L) 1:14 else seq_along(widths), widths = widths)
}
blk <- function(title, df) list(title = title, df = df)

key <- tibble::tribble(
  ~item, ~value,
  "Workbook", "ADI 5-digit fallback comparison for decision D10 (decision support; nothing delivered changes)",
  "Run date", run_date,
  "Cohort", sprintf("Confirmed HL cohort, N = %s", format(N_COHORT, big.mark = ",")),
  "Encounters read", sprintf("%s encounters, %s patients (%s encounters of cohort patients)", format(nrow(enc), big.mark = ","),
                             format(length(unique(enc$id)), big.mark = ","), format(N_ENC_COHORT, big.mark = ",")),
  "Encounter file columns resolved", paste(sprintf("%s = %s", names(COL), unlist(COL)), collapse = "; "),
  "Current 5-digit fallback", "Tier 4 (zip5_representative) of .classify_zip9_source: adi_natrank_zip5_median from data/reference/zip5_adi_summary.csv (R/118): unweighted median over ZIP+4 records of the Neighborhood Atlas national rank; ZIP5s with under 50% usable ZIP+4 set to NA; vintage Neighborhood Atlas 2024 v4.0.1.",
  "How ADI is used", "As a continuous value (R/183); no ADI categories exist in the code. Quintile and tercile tables are illustrations only.",
  "Weighted ZIP5 values: provenance", "As documented by GG; builder script is not in this repo. Built August 2026 outside the repo in /blue/erin.mobley-hl.bcu/ADI/out/ (files dated 2026-08-27). Source: Neighborhood Atlas 2024 ZIP+4 linkage files (2020 block groups), all states, de-duplicated; block-group populations from NHGIS 2020 (nhgis0001_ds248_2020_blck_grp.csv).",
  "Weighting methods (as documented by GG)", "pop_whole: each block group touching the ZIP5 contributes its entire population (the method as first specified). addresses: weight = distinct ZIP+4 records in the ZIP5 x block-group cell. pop_apport: block-group population x share of that block group's ZIP+4 records falling in the ZIP5. A fourth label (addresses restricted to residential records) may be present; the method values actually in the file are listed below.",
  "Method values in the file (rows)", paste(sprintf("%s (%s)", method_rows$method, method_rows$rows_in_file), collapse = "; "),
  "Primary method of the August build", paste(PRIMARY, collapse = ", "),
  "Weighted statistics", "adi_nat_wmean = weighted mean of the national percentile rank (1 to 100); adi_nat_wmedian = weighted median. coverage = share of weight with a usable ADI; low_coverage flags ZIP5s below the build's minimum coverage (0.80). Suppressed and non-residential ZIP+4 codes were dropped from numerator and denominator.",
  "Interpretation", "A weighted mean of percentile ranks is a summary, not itself a percentile.",
  "ZIP5 coverage gap", sprintf("The weighted ZIP5 list was the ZIP5s with no 9-digit ZIP in the cohort's encounters as of August, so it may not cover every ZIP5 tier 4 uses today: %s of %s tier-4 ZIP5s (cohort) are absent. Their encounters keep the current median in the effect tables.",
                               supp_cell(sum(!zip_cur$zip5 %in% W$zip5)), supp_cell(N_T4_ZIP)),
  "Low-coverage ZIP5s", "Kept in all comparisons with their weighted value; their count is reported in ADI03_zip_compare.",
  "Alternative rule applied to encounters", "Only tier-4 encounters change; the current median is replaced by the weighted value for that ZIP5 (when present and not missing). Tiers 1-3 and unresolved encounters are never changed (checked, QC).",
  "Patient ADI", "Per-patient mean of the encounter-level ADI over all that patient's encounters with a value (current rule or alternative). Cohort = confirmed cohort patients with at least one encounter in the file.",
  "Small-cell rule", "Counts of 1 to 10 print as <11 with complementary suppression where a total is shown; totals of 11 or more always print; shares and distributions only when 11 or more. ZIP-level values are reference data and are not patient counts.",
  "Colours and font", "UF blue #0021A5, UF orange #FA4616, Arial"
)
for (p in pins) key <- bind_rows(key, tibble::tibble(item = paste0("Input: ", p$env), value = file_facts(p)))
add_sheet("KEY", list(blk(NULL, key)), widths = c(44, 130))
add_sheet("ADI01_reach", list(blk("ADI-01 Encounters and patients by ADI assignment tier", reach), blk("Notes", reach_note)), c(30, 18, 18, 18, 18, 18, 18))
add_sheet("ADI03_zip_compare", c(
  list(blk("ADI-03 ZIP5s used by tier 4 (cohort encounters): weighted value minus current median (points)", zip_compare),
       blk("Spread between weighting methods (ZIP5s present in every method)", spread_tab),
       blk("Coverage of the weighted file", gap_tab), blk("Rows per method in the weighted file", method_rows))), 22)
add_sheet("ADI04_effect", c(
  list(blk("ADI-04 Tier-4 cohort encounters: weighted value minus current median (points)", eff_enc),
       blk("Patients with any tier-4 encounter: change in the per-patient mean ADI (points)", eff_pat),
       blk("Cohort ADI distribution (per-patient mean) under each option", eff_dist)),
  Filter(Negate(is.null), list(if (!is.null(ft_blocks$tercile)) blk(ft_note("tercile", ft_blocks$tercile), ft_blocks$tercile),
                               if (!is.null(ft_blocks$quintile)) blk(ft_note("quintile", ft_blocks$quintile), ft_blocks$quintile)))), 22)
add_sheet("D10", list(blk("D10 ADI 5-digit fallback: unweighted median or population-weighted value", d10_summary),
                      blk("Size of change by option", d10_methods), blk("Options in plain words", d10_text)), c(52, 40, 22, 14, 14, 20, 28))
add_sheet("QC", list(blk("QC", qc)), c(60, 60))
if (names(wb)[1] != "KEY") stop("[R223] KEY must be the first sheet.")
out_path <- file.path(CONFIG$output_dir, glue("223_adi_zip5_fallback_comparison_{run_date}.xlsx"))
saveWorkbook(wb, out_path, overwrite = TRUE)
message(glue("[R223] wrote {out_path}"))

# ------------------------------------------------------------------------------
# SECTION 10: console print (paste back) ----
# ------------------------------------------------------------------------------
op <- options(width = 250)
cat("\n==== ADI-01 reach ====\n"); print(reach, right = FALSE, row.names = FALSE)
cat("\n==== D10 ====\n"); print(d10_summary, right = FALSE, row.names = FALSE)
print(d10_methods, right = FALSE, row.names = FALSE)
print(d10_text, right = FALSE, row.names = FALSE)
cat("\n==== QC ====\n"); print(qc, right = FALSE, row.names = FALSE)
options(op)
invisible(NULL)
