# R/118_1_build_zip5_adi_weighted.R
# ==============================================================================
# Phase 219.4 (decision D10 = A, GG 2026-12-11): build zip5_adi_weighted.csv -- population-weighted ZIP5 ADI,
# national (every ZIP5 in the parquet), so the file never needs rebuilding for a new ZIP list.
# Analytic Manual, ADI domain: when only a 5-digit ZIP is available, use the population-weighted average ADI.
#
# Method (the August 2026 method as documented by GG; the August builder script is not in the repo):
#   - ADI national rank values that are not numbers 1-100 (suppression codes GQ, PH, GQ-PH, QDI; P = PO box;
#     U = unique-entity ZIP; blanks) are not usable: dropped from numerator and denominator.
#   - Collapse to one row per ZIP5 x block group (a block group's rank is constant; where a cell mixes a numeric rank
#     with codes the numeric rank is kept) with the count of ZIP+4 records in the cell.
#   - Weights, all three built side by side so the result can be checked against August:
#       pop_whole   each block group touching the ZIP5 contributes its whole population
#       addresses   ZIP+4 records in the ZIP5 x block-group cell
#       pop_apport  block-group population x the cell's share of that block group's ZIP+4 records nationally
#                   (denominator = all ZIP+4 records with that block group in the parquet, usable or not)
#   - Cells whose block group has no population in the NHGIS file get no weight under the two population methods.
#   - Per ZIP5 and method: weighted mean and weighted median (first rank whose cumulative weight reaches 50%) of the
#     national rank, coverage = usable weight / total weight, low_coverage = coverage < ADI_ZIP5_LOW_COVERAGE_FLOOR (0.80)
#     or undefined, n_bg, n_bg_usable, n_zip9.
#   - A weighted mean of percentile ranks is a summary value, not itself a percentile.
#
# Inputs (external reference data on HiPerGator, outside the repo; each pinned by env var, dated default; stop if missing):
#   R2194_ADI_PARQUET   /blue/erin.mobley-hl.bcu/ADI/out/adi_2024_zip9_all_dedup.parquet (read through DuckDB read_parquet)
#   R2194_NHGIS_CSV     /blue/erin.mobley-hl.bcu/ADI/nhgis0001_ds248_2020_blck_grp.csv (NHGIS 2020 block-group population)
#   R2194_NHGIS_POP_COL optional: population column name (default U7B001 when the file has the U7B series; otherwise stop if ambiguous)
#   R2194_COL_ZIP9 / R2194_COL_GEOID / R2194_COL_NATRANK optional parquet column overrides
#   R2194_AUG_FILE      /blue/erin.mobley-hl.bcu/ADI/out/zip5_weighted_adi_all_methods.csv (reproduction check; skipped if absent)
# Output: data/reference/zip5_adi_weighted.csv, next to zip5_adi_summary.csv and with the same convention as R/118:
#   written by this script, NOT tracked in git (reference data, redistribution policy), vintage / method / source columns.
#   Long format, one row per ZIP5 x weight_method: ZIP5, weight_method, n_bg, n_bg_usable, n_zip9, w_total, w_usable,
#   coverage, adi_natrank_wmean, adi_natrank_wmedian, low_coverage, vintage, method, source
# Run (interactive R on HiPerGator): source("R/118_1_build_zip5_adi_weighted.R", local = new.env(parent = globalenv()))
# ==============================================================================

source(here::here("R/00_config.R"))
suppressPackageStartupMessages({ library(dplyr); library(glue); library(DBI) })

ADI_VINTAGE <- "Neighborhood Atlas 2024 v4.0.1; NHGIS 2020 block-group population (ds248)"
ADI_METHOD  <- "zip5_adi_weighted; weight_method pop_whole / addresses / pop_apport; weighted mean and weighted median of ADI national rank over ZIP5 x block-group cells with a numeric rank; coverage = usable weight / total weight"
ADI_SOURCE  <- "University of Wisconsin Neighborhood Atlas (neighborhoodatlas.medicine.wisc.edu), registration required; IPUMS NHGIS (nhgis.org). Redistribution: file not tracked in git per project policy."

pin <- function(env, default) { v <- Sys.getenv(env, unset = ""); list(env = env, path = if (nzchar(v)) v else default, pinned = nzchar(v)) }
must_exist <- function(p) {
  if (!file.exists(p$path)) stop("[R/118.1] input not found for ", p$env, ": ", p$path, ". Set ", p$env, " to an existing file.")
  p
}
pin_pq   <- must_exist(pin("R2194_ADI_PARQUET", "/blue/erin.mobley-hl.bcu/ADI/out/adi_2024_zip9_all_dedup.parquet"))
pin_nh   <- must_exist(pin("R2194_NHGIS_CSV", "/blue/erin.mobley-hl.bcu/ADI/nhgis0001_ds248_2020_blck_grp.csv"))
pin_aug  <- pin("R2194_AUG_FILE", file.path(Sys.getenv("R223_WEIGHTED_DIR", unset = ADI_ZIP5_WEIGHTED_DIR), "zip5_weighted_adi_all_methods.csv"))
message(glue("[R/118.1] parquet pinned: {pin_pq$pinned}; NHGIS pinned: {pin_nh$pinned}; August file present: {file.exists(pin_aug$path)}"))

# ---- NHGIS block-group population ---------------------------------------------------------------------------
nh_names <- names(readr::read_csv(pin_nh$path, n_max = 0L, col_types = readr::cols(.default = "c"), progress = FALSE))
pop_col  <- adi_resolve_nhgis_pop_col(nh_names, Sys.getenv("R2194_NHGIS_POP_COL", unset = ""))
nh_raw   <- readr::read_csv(pin_nh$path, col_types = readr::cols(.default = "c"), progress = FALSE)
adi_check_nhgis_u7b(as.data.frame(nh_raw), pop_col)
bgpop    <- adi_nhgis_geoid_pop(as.data.frame(nh_raw), pop_col)
message(glue("[R/118.1] NHGIS rows read {format(nrow(nh_raw), big.mark=',')}; population column {pop_col}; block groups with GEOID and population {format(nrow(bgpop), big.mark=',')}"))
if (nrow(bgpop) < 200000L) warning("[R/118.1] fewer than 200,000 block groups with population (a national 2020 file has about 242,000)")
rm(nh_raw)

# ---- ZIP+4 parquet: resolve columns, build in DuckDB (own connection, opened and closed here) ---------------
con <- DBI::dbConnect(duckdb::duckdb())
DBI::dbExecute(con, glue("PRAGMA threads={max(1L, as.integer(Sys.getenv('SLURM_CPUS_PER_TASK', '4')))}"))
DBI::dbExecute(con, "PRAGMA memory_limit='24GB'")
from_sql <- glue("read_parquet('{adi_sql_str(pin_pq$path)}')")
pq_names <- DBI::dbGetQuery(con, glue("DESCRIBE SELECT * FROM {from_sql}"))$column_name
ov <- c(zip9 = Sys.getenv("R2194_COL_ZIP9", ""), geoid = Sys.getenv("R2194_COL_GEOID", ""), natrank = Sys.getenv("R2194_COL_NATRANK", ""))
cols <- adi_resolve_parquet_cols(pq_names, ov)
message(glue("[R/118.1] parquet columns resolved: ZIP+4 = {cols$zip9}; block group = {cols$geoid}; national rank = {cols$natrank}"))
n_src <- DBI::dbGetQuery(con, glue("SELECT count(*) AS n FROM {from_sql}"))$n
message(glue("[R/118.1] parquet rows {format(n_src, big.mark=',')}"))

out <- adi_build_zip5_weighted(con, from_sql, cols, bgpop, floor = ADI_ZIP5_LOW_COVERAGE_FLOOR)
n_rec <- DBI::dbGetQuery(con, "SELECT count(*) AS n, count(rank_num) AS n_num, count(geoid) AS n_geo FROM adi_rec")
message(glue("[R/118.1] records with a valid ZIP+4 {format(n_rec$n, big.mark=',')}; numeric national rank {format(n_rec$n_num, big.mark=',')}; valid block-group GEOID {format(n_rec$n_geo, big.mark=',')}"))
DBI::dbDisconnect(con, shutdown = TRUE)

stopifnot("ZIP5 must be 5 digits" = all(grepl("^[0-9]{5}$", out$ZIP5)),
          "one row per ZIP5 x weight_method" = !anyDuplicated(out[, c("ZIP5", "weight_method")]))
out$vintage <- ADI_VINTAGE; out$method <- ADI_METHOD; out$source <- ADI_SOURCE

# ---- checkpoints --------------------------------------------------------------------------------------------
message(glue("[R/118.1] ZIP5s {format(dplyr::n_distinct(out$ZIP5), big.mark=',')}; rows {format(nrow(out), big.mark=',')}"))
chk <- out |> group_by(weight_method) |>
  summarise(with_mean = sum(!is.na(adi_natrank_wmean)), low_cov = sum(low_coverage), no_weight = sum(w_usable <= 0), .groups = "drop")
for (i in seq_len(nrow(chk)))
  message(glue("  {chk$weight_method[i]}: weighted mean for {format(chk$with_mean[i], big.mark=',')}; low coverage {format(chk$low_cov[i], big.mark=',')}; no usable weight {format(chk$no_weight[i], big.mark=',')}"))

# ---- reproduction check against the August all-methods file (warn, do not stop) -------------------------------
if (file.exists(pin_aug$path)) {
  aug <- readr::read_csv(pin_aug$path, col_types = readr::cols(.default = "c"), progress = FALSE)
  if (all(c("zip5", "method", "adi_nat_wmean") %in% names(aug))) {
    aug <- aug |> transmute(ZIP5 = adi_pad_zip5(zip5), weight_method = method, aug = suppressWarnings(as.numeric(adi_nat_wmean)))
    for (m in intersect(ADI_WEIGHT_METHODS, unique(aug$weight_method))) {
      j <- inner_join(filter(out, weight_method == m), filter(aug, weight_method == m), by = c("ZIP5", "weight_method")) |>
        filter(!is.na(aug), !is.na(adi_natrank_wmean))
      d <- abs(j$adi_natrank_wmean - j$aug)
      share <- if (nrow(j)) mean(d <= 0.01) else NA_real_
      message(glue("[R/118.1] reproduction vs August, {m}: {format(nrow(j), big.mark=',')} ZIP5s compared; within 0.01: {round(100 * share, 1)}%; largest difference {if (nrow(j)) round(max(d), 3) else NA}"))
      if (is.na(share) || share < 0.99) warning(glue("[R/118.1] {m}: under 99% of ZIP5s match August (dedup rules reconstructed from notes); {sum(d > 0.01)} of {nrow(j)} differ by more than 0.01"))
    }
  } else warning("[R/118.1] August file lacks zip5 / method / adi_nat_wmean; reproduction check skipped. Columns: ", paste(names(aug), collapse = ", "))
} else message("[R/118.1] August all-methods file not found; reproduction check skipped")

readr::write_csv(out, ADI_ZIP5_WEIGHTED_REF_PATH)
message(glue("[R/118.1] written: {ADI_ZIP5_WEIGHTED_REF_PATH} ({format(nrow(out), big.mark=',')} rows)"))
