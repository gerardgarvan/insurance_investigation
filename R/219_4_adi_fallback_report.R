# R/219_4_adi_fallback_report.R
# ==============================================================================
# Phase 219.4 (D10 = A): report on the switch of the 5-digit ADI fallback (tier 4, zip5_representative) from the unweighted
# ZIP5 median to the population-weighted average. Run AFTER R/116 has been rerun with the new method.
# One encounter file holds both sides: adi_natrank_zip5_median (before; R/116 keeps it unchanged) and adi_natrank_zip5 (after),
# with adi_zip5_source as provenance. Read-only; no patient-level data is written.
#
# Inputs (pinned by env var, dated default; path, pinned TRUE/FALSE on KEY; stop if missing):
#   R2194_ENC_SES_RDS  output/encounter_ses_index_<date>.rds (R/116), default = highest date in the file NAME
#   R2194_COHORT_RDS   output/confirmed_hl_cohort.rds (column ID)
# Output: output/219_4_adi_fallback_<date>.xlsx (KEY, tier4_by_source, diff_distribution, patient_change, cohort_adi, zip5_coverage).
# Counts 1-10 print "<11"; means, SDs and quantiles only where n >= 11.
# Run (interactive R on HiPerGator): source("R/219_4_adi_fallback_report.R", local = new.env(parent = globalenv()))
# ==============================================================================

source(here::here("R/00_config.R"))
suppressPackageStartupMessages({ library(dplyr); library(glue); library(openxlsx) })
UF_BLUE <- "#0021A5"; UF_ORANGE <- "#FA4616"   # utils_pptx.R redefines UF_BLUE; pin the project colours here
run_date <- Sys.getenv("R2194_DATE", unset = format(Sys.Date(), "%Y%m%d"))
if (!grepl("^[0-9]{8}$", run_date)) stop("[R219.4] R2194_DATE must be YYYYMMDD, got: ", run_date)

pin <- function(env, default) { v <- Sys.getenv(env, unset = ""); list(env = env, path = if (nzchar(v)) v else default, pinned = nzchar(v)) }
f_enc <- sort(list.files(CONFIG$output_dir, pattern = "^encounter_ses_index_[0-9]{8}[.]rds$", full.names = TRUE))   # newest by NAME, not mtime
pin_enc    <- pin("R2194_ENC_SES_RDS", if (length(f_enc)) f_enc[length(f_enc)] else file.path(CONFIG$output_dir, "encounter_ses_index_NOTFOUND.rds"))
pin_cohort <- pin("R2194_COHORT_RDS", file.path(CONFIG$output_dir, "confirmed_hl_cohort.rds"))
for (p in list(pin_enc, pin_cohort)) if (!file.exists(p$path)) stop("[R219.4] input not found for ", p$env, ": ", p$path, ". Set ", p$env, ".")

enc_raw <- readRDS(pin_enc$path)
need <- c("PATID", "zip9_source", "ZIP5", "adi_natrank", "adi_natrank_zip5_median", "adi_natrank_zip5", "adi_zip5_source")
if (!all(need %in% names(enc_raw)))
  stop("[R219.4] encounter file lacks column(s): ", paste(setdiff(need, names(enc_raw)), collapse = ", "),
       ". Rerun R/116 (Phase 219.4 version) first. Columns found: ", paste(names(enc_raw), collapse = ", "))
cohort_obj <- readRDS(pin_cohort$path)
if (!"ID" %in% names(cohort_obj)) stop("[R219.4] cohort file lacks column ID. Available: ", paste(names(cohort_obj), collapse = ", "))
cohort_ids <- unique(as.character(cohort_obj$ID))

enc <- data.frame(id = as.character(enc_raw$PATID), tier = as.character(enc_raw$zip9_source), zip5 = as.character(enc_raw$ZIP5),
                  adi = suppressWarnings(as.numeric(enc_raw$adi_natrank)),
                  old = suppressWarnings(as.numeric(enc_raw$adi_natrank_zip5_median)),
                  new = suppressWarnings(as.numeric(enc_raw$adi_natrank_zip5)),
                  src = as.character(enc_raw$adi_zip5_source), stringsAsFactors = FALSE)
rm(enc_raw)
enc$tier4 <- enc$tier == ADI_TIER4 & !is.na(enc$tier)
enc$in_cohort <- enc$id %in% cohort_ids
enc$before <- ifelse(enc$tier4, enc$old, enc$adi)
enc$after  <- ifelse(enc$tier4, enc$new, enc$adi)
message(glue("[R219.4] encounters {format(nrow(enc), big.mark=',')}; tier-4 {format(sum(enc$tier4), big.mark=',')}; cohort patients in file {format(length(unique(enc$id[enc$in_cohort])), big.mark=',')}; method {ADI_ZIP5_FALLBACK_METHOD}; low-coverage rule {ADI_ZIP5_LOW_COVERAGE_RULE}"))
if (!any(enc$in_cohort)) stop("[R219.4] no encounter belongs to a cohort patient.")
t4 <- enc[enc$tier4, ]
if (any(is.na(t4$src))) stop("[R219.4] ", supp_cell(sum(is.na(t4$src))), " tier-4 encounters lack adi_zip5_source; R/116 was not rerun with the Phase 219.4 code.")

num_ok <- function(x, f, digits = 2) adi_stat_ok(x, f, digits)   # drops NA before f (mean/sd of a vector with NA is NA)
q_ok <- function(x, p) if (sum(!is.na(x)) >= 11L) round(unname(quantile(x, p, na.rm = TRUE, type = 7)), 2) else NA_real_
blank_na <- function(v) ifelse(is.na(v), "", as.character(v))

# ---- 1. tier-4 encounters and patients by provenance ------------------------------------------------------------
src_tab <- function(d, scope) {
  g <- d |> group_by(provenance = src) |>
    summarise(encounters = n(), patients = n_distinct(id), encounters_with_value = sum(!is.na(new)), .groups = "drop") |> arrange(desc(encounters))
  tot <- sum(g$encounters)
  data.frame(scope = scope, provenance = g$provenance, encounters = supp_cell(g$encounters), patients = supp_cell(g$patients),
             encounters_with_value = supp_cell(g$encounters_with_value),
             pct_of_tier4 = ifelse(g$encounters >= 11L & tot >= 11L, round(100 * g$encounters / tot, 1), NA_real_), stringsAsFactors = FALSE)
}
t4c <- t4[t4$in_cohort, ]
none_row <- function(d, scope) data.frame(scope = scope, provenance = "of which: no value under either method (new and old both missing)",
  encounters = supp_cell(adi_n_no_value_either(d$new, d$old)), patients = supp_cell(n_distinct(d$id[is.na(d$new) & is.na(d$old)])),
  encounters_with_value = "0", pct_of_tier4 = NA_real_, stringsAsFactors = FALSE)
tier4_disp <- rbind(src_tab(t4c, "cohort"), none_row(t4c, "cohort"), src_tab(t4, "all encounters"), none_row(t4, "all encounters"))
tier4_disp$pct_of_tier4 <- blank_na(tier4_disp$pct_of_tier4)

# ---- 2. distribution of (new - old), tier-4 cohort encounters with both values --------------------------------------
dd <- t4c$new - t4c$old
d_ok <- dd[!is.na(dd)]
diff_tab <- data.frame(
  statistic = c("tier-4 encounters (cohort)", "with both values", "new value missing", "old value missing",
                "mean", "SD", "min", "5th percentile", "25th", "median", "75th", "95th percentile", "max", "encounters with |difference| >= 5"),
  value = blank_na(c(supp_cell(nrow(t4c)), supp_cell(length(d_ok)), supp_cell(sum(is.na(t4c$new))), supp_cell(sum(is.na(t4c$old))),
            num_ok(d_ok, mean), num_ok(d_ok, sd), q_ok(d_ok, 0), q_ok(d_ok, .05), q_ok(d_ok, .25), q_ok(d_ok, .5), q_ok(d_ok, .75), q_ok(d_ok, .95), q_ok(d_ok, 1),
            supp_cell(sum(abs(d_ok) >= 5)))), stringsAsFactors = FALSE)

# ---- 3. per-patient mean ADI change (cohort patients with a tier-4 encounter) ---------------------------------------
pat <- enc[enc$in_cohort, ] |> group_by(id) |>
  summarise(before = if (any(!is.na(before))) mean(before, na.rm = TRUE) else NA_real_,
            after  = if (any(!is.na(after)))  mean(after,  na.rm = TRUE) else NA_real_,
            has_t4 = any(tier4), .groups = "drop")
pch <- pat[pat$has_t4, ]; chg <- pch$after - pch$before; chg_ok <- chg[!is.na(chg)]
patient_change <- data.frame(
  statistic = c("cohort patients with a tier-4 encounter", "with a before and an after value", "mean change", "5th percentile", "95th percentile",
                "patients moving 5 or more points (either direction)", "patients moving 5 or more points up", "patients moving 5 or more points down"),
  value = blank_na(c(supp_cell(nrow(pch)), supp_cell(length(chg_ok)), num_ok(chg_ok, mean), q_ok(chg_ok, .05), q_ok(chg_ok, .95),
            supp_cell(sum(abs(chg_ok) >= 5)), supp_cell(sum(chg_ok >= 5)), supp_cell(sum(chg_ok <= -5)))), stringsAsFactors = FALSE)

# ---- 4. cohort ADI before and after (patient mean over encounters with a value) -------------------------------------
cohort_adi <- do.call(rbind, lapply(c("before", "after"), function(v) {
  x <- pat[[v]]
  data.frame(version = v, patients_with_value = supp_cell(sum(!is.na(x))), mean = blank_na(num_ok(x, mean)), SD = blank_na(num_ok(x, sd)),
             Q1 = blank_na(q_ok(x, .25)), median = blank_na(q_ok(x, .5)), Q3 = blank_na(q_ok(x, .75)), stringsAsFactors = FALSE)
}))

# ---- 5. ZIP5s with low coverage or no weighted value (distinct ZIP5s among tier-4 cohort encounters) ----------------
z5 <- t4c |> group_by(provenance = src) |> summarise(distinct_zip5 = n_distinct(zip5), .groups = "drop")
meaning <- c(zip5_weighted = "weighted value used", zip5_median_lowcov = "weighted value low coverage; median kept",
             zip5_median_no_weighted = "no weighted value; median kept", zip5_na_lowcov = "weighted value low coverage; set to NA",
             zip5_na_no_weighted = "no weighted value; set to NA", zip5_median_configured = "method = median (no weighting)")
zip5_coverage <- data.frame(provenance = z5$provenance, distinct_zip5 = supp_cell(z5$distinct_zip5),
                            meaning = unname(meaning[z5$provenance]), stringsAsFactors = FALSE)

# ---- console (same numbers as the workbook) ----------------------------------------------------------------------
for (nm in c("tier4_disp", "diff_tab", "patient_change", "cohort_adi", "zip5_coverage")) { message("==== ", nm, " ===="); print(get(nm), row.names = FALSE) }

# ---- workbook ---------------------------------------------------------------------------------------------------
file_facts <- function(p) { fi <- file.info(p$path); sprintf("%s | pinned: %s | modified %s | %s bytes", p$path, if (p$pinned) "TRUE" else "FALSE (default path)", format(fi$mtime, "%Y-%m-%d %H:%M"), format(fi$size, big.mark = ",")) }
key <- data.frame(item = c("Workbook", "Run date", "Decision", "Method (config)", "Low-coverage rule (config)", "Low-coverage floor", "Before / after",
                           "Tier 4", "Weighting", "Summary value", "Scope", "Patient ADI", "Suppression", "Input: encounter file", "Input: cohort file"),
                  value = c("ADI 5-digit fallback: unweighted ZIP5 median vs population-weighted average (Phase 219.4)", run_date,
                            "D10 = A (GG 2026-12-11): follow the Analytic Manual, population-weighted average when only a 5-digit ZIP is available",
                            ADI_ZIP5_FALLBACK_METHOD, ADI_ZIP5_LOW_COVERAGE_RULE, as.character(ADI_ZIP5_LOW_COVERAGE_FLOOR),
                            "Before = adi_natrank_zip5_median (unchanged in R/116); after = adi_natrank_zip5. Non-tier-4 encounters keep adi_natrank in both.",
                            "zip5_representative of .classify_zip9_source: no 9-digit ZIP, ADI taken at ZIP5 level.",
                            "pop_whole: block-group rank x block-group population; pop_apport; addresses (see the R/118_1_build_zip5_adi_weighted.R header). Vintage Neighborhood Atlas 2024; NHGIS 2020 population.",
                            "A weighted mean of percentile ranks is a summary value, not itself a percentile.",
                            "Confirmed HL cohort patients unless a table says all encounters.",
                            "Mean over the patient's encounters with a value.",
                            "Counts 1-10 shown as <11; means, SD and quantiles only where n >= 11.",
                            file_facts(pin_enc), file_facts(pin_cohort)), stringsAsFactors = FALSE)
wb <- createWorkbook()
hdr <- createStyle(fgFill = UF_BLUE, fontColour = "white", textDecoration = "bold", fontName = "Arial", fontSize = 10, wrapText = TRUE)
ttl <- createStyle(fontColour = UF_ORANGE, textDecoration = "bold", fontName = "Arial", fontSize = 12)
body <- createStyle(wrapText = TRUE, valign = "top", fontName = "Arial", fontSize = 10)
add_sheet <- function(name, df, title = NULL, widths = 30) {
  addWorksheet(wb, name); r <- 1L
  if (!is.null(title)) { writeData(wb, name, title, startRow = 1); addStyle(wb, name, ttl, rows = 1, cols = 1); r <- 2L }
  writeData(wb, name, df, startRow = r, headerStyle = hdr)
  if (nrow(df)) addStyle(wb, name, body, rows = (r + 1L):(r + nrow(df)), cols = seq_len(ncol(df)), gridExpand = TRUE, stack = TRUE)
  setColWidths(wb, name, cols = seq_len(ncol(df)), widths = widths)
}
add_sheet("KEY", key, widths = c(34, 120))
add_sheet("tier4_by_source", tier4_disp, "Tier-4 encounters and patients by provenance")
add_sheet("diff_distribution", diff_tab, "New minus old ADI, tier-4 cohort encounters", widths = c(44, 18))
add_sheet("patient_change", patient_change, "Per-patient mean ADI change (after minus before)", widths = c(54, 18))
add_sheet("cohort_adi", cohort_adi, "Cohort patient ADI before and after", widths = 20)
add_sheet("zip5_coverage", zip5_coverage, "Distinct ZIP5s among tier-4 cohort encounters, by provenance", widths = c(28, 18, 48))
out_path <- file.path(CONFIG$output_dir, glue("219_4_adi_fallback_{run_date}.xlsx"))
saveWorkbook(wb, out_path, overwrite = TRUE)
message(glue("[R219.4] workbook written: {out_path}"))
