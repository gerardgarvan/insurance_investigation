# ==============================================================================
# utils_no_dx_treatment.R -- Phase 219.9 helpers (diagnosis codes are not evidence of treatment)
# ==============================================================================
# Pure functions: no I/O, no database. Used by R/219_9_no_dx_treatment_report.R and
# tests/testthat/test-219-9-no-dx-treatment.R. Nothing here changes pipeline behaviour; the switch itself is
# DX_AS_TREATMENT_SWITCH in R/00_config.R and is applied in R/25 and R/26.

#' Visit diagnosis codes the extractors used as a treatment source (chemotherapy, immunotherapy, radiation lists),
#' normalised: upper case, dots removed.
ndx_norm_code <- function(x) toupper(gsub(".", "", trimws(as.character(x)), fixed = TRUE))
ndx_dx_code_set <- function(codes = TREATMENT_CODES) {
  nm <- c("chemo_dx_icd10", "chemo_dx_icd9", "immunotherapy_dx_icd10", "immunotherapy_dx_icd9",
          "radiation_dx_icd10", "radiation_dx_icd9")
  miss <- setdiff(nm, names(codes))
  if (length(miss)) stop("[ndx] TREATMENT_CODES lacks: ", paste(miss, collapse = ", "))
  sort(unique(ndx_norm_code(unlist(codes[nm], use.names = FALSE))))
}
ndx_is_dx_code <- function(code, set = ndx_dx_code_set()) !is.na(code) & ndx_norm_code(code) %in% set

NDX_BANDS <- c("under 30 days", "30 to 180 days", "over 180 days")
#' Band a positive number of days: under 30, 30 to 180 (inclusive), over 180.
ndx_band <- function(days) {
  factor(ifelse(is.na(days), NA_character_,
         ifelse(days < 30, NDX_BANDS[1], ifelse(days <= 180, NDX_BANDS[2], NDX_BANDS[3]))), levels = NDX_BANDS)
}

# ---- display helpers (small-cell suppression) -------------------------------------------------------------------------
#' Before / after / change with hiding of every 1-10 and of what arithmetic would reveal. Same idea as disp3 in
#' R/219_8_base_terms_report.R (a change of 1-10 in either direction prints "<11"; "after" is hidden when before and
#' after are both 11 or more), plus: when exactly one of before / after is 1-10 and the other is shown, the change is
#' hidden too, because the change would reveal it.
ndx_disp3 <- function(pre, post) {
  pre <- as.numeric(pre); post <- as.numeric(post)
  chg <- post - pre
  d_pre <- supp_cell(pre); d_post <- supp_cell(post); d_chg <- supp_cell(abs(chg))
  d_chg <- ifelse(!is.na(chg) & chg < 0 & d_chg != "<11", paste0("-", d_chg), d_chg)
  small_chg <- !is.na(chg) & abs(chg) >= 1 & abs(chg) <= 10
  d_chg[small_chg] <- "<11"
  hide_post <- small_chg & pre >= 11 & post >= 11
  d_post[hide_post] <- SUPP_WORD
  one_small <- xor(pre >= 1 & pre <= 10, post >= 1 & post <= 10) & !small_chg
  d_chg[one_small] <- SUPP_WORD
  data.frame(pre = d_pre, post = d_post, change = d_chg, stringsAsFactors = FALSE)
}
#' One-way split: 1-10 prints "<11"; when exactly one cell is 1-10 the smallest other positive cell is hidden too.
ndx_split <- function(n) {
  d <- supp_cell(n); small <- !is.na(n) & n >= 1 & n <= 10
  if (sum(small) == 1L) { cand <- which(!small & n > 0); if (length(cand)) d[cand[which.min(n[cand])]] <- SUPP_WORD }
  d
}
#' A total with its two parts: the total is hidden when exactly one part is 1-10 and the total is 11 or more.
ndx_part_total <- function(total, part_a, part_b) {
  out <- supp_cell(total)
  one <- xor(part_a >= 1 & part_a <= 10, part_b >= 1 & part_b <= 10) & total > 10
  out[one] <- SUPP_WORD
  out
}
#' Median to display: blank for none, "<11" when 1-10 values, otherwise the number.
ndx_median <- function(x) {
  x <- x[!is.na(x)]
  if (!length(x)) return("")
  if (length(x) <= 10L) return("<11")
  format(round(stats::median(x), 1), nsmall = 1)
}
#' TRUE if any displayed cell is a bare number of 1-10 (also negative).
ndx_has_bare_small <- function(df) any(vapply(as.data.frame(df), function(col) {
  if (is.numeric(col)) any(abs(col) >= 1 & abs(col) <= 10, na.rm = TRUE)
  else any(grepl("^\\s*-?([1-9]|10)\\s*$", as.character(col)))
}, logical(1)))

# ---- detail rows -----------------------------------------------------------------------------------------------------------
#' Rows of d0 (pre) not in d1 (post), by key. d0 / d1 need a `key` column.
ndx_removed <- function(d0, d1, real0 = rep(TRUE, nrow(d0))) which(real0 & !d0$key %in% d1$key)

#' Per patient and type: first and last treatment date before and after (patients with the type on both sides).
#' @param d0,d1 detail frames with patient_id, treatment_type, date
ndx_first_last <- function(d0, d1, types, by_type = TRUE) {
  agg <- function(d, suf) {
    d <- d[d$treatment_type %in% types & !is.na(d$date), , drop = FALSE]
    if (!by_type) d$treatment_type <- rep("(any treatment)", nrow(d))
    empty <- data.frame(patient_id = character(0), treatment_type = character(0), f = numeric(0), l = numeric(0))
    if (!nrow(d)) { names(empty)[3:4] <- paste0(c("first", "last"), suf); return(empty) }
    out <- stats::aggregate(as.numeric(date) ~ patient_id + treatment_type, data = d, FUN = function(z) c(min(z), max(z)))
    m <- out[[3]]
    res <- data.frame(patient_id = out$patient_id, treatment_type = out$treatment_type, f = m[, 1], l = m[, 2], stringsAsFactors = FALSE)
    names(res)[3:4] <- paste0(c("first", "last"), suf); res
  }
  a0 <- agg(d0, "0"); a1 <- agg(d1, "1")
  m <- merge(a0, a1, by = c("patient_id", "treatment_type"))
  m$first_shift <- m$first1 - m$first0      # > 0: first date moves later
  m$last_shift  <- m$last0 - m$last1        # > 0: last date moves earlier
  m
}

# ---- episodes --------------------------------------------------------------------------------------------------------------
NDX_FATES <- c("removed (diagnosis codes only)", "boundaries moved (dates divided differently between episodes)",
               "kept, fewer dates", "kept, same dates", "kept, more dates", "lost (not diagnosis-only)")
#' Fate of every pre-fix episode.
#' Episodes are fixed windows counted from the episode's first date (R/25 assign_episode_ids: a new episode starts when
#' date - episode_start >= threshold), not runs of dates separated by a gap. Removing an episode's first date therefore
#' restarts the window later, and every later boundary of that patient can move: a pre-fix episode's dates can end up
#' in two post-fix episodes, and one post-fix episode can hold dates from two neighbouring pre-fix episodes. Both are
#' "boundaries moved". "kept" is only said of a pre-fix episode that pairs one-to-one with a post-fix episode; for
#' those, more dates afterwards is impossible unless a row was added, so "kept, more dates" must be zero.
#' @param e0,e1 episodes (pre, post): patient_id, treatment_type, episode_number, start, stop (Date), n_dates (numeric)
#' @param dx_only_keys character vector "patient\rtype\repisode_number" of pre-fix episodes whose detail rows are all
#'   diagnosis codes
#' Overlap is on the date range [start, stop] of the same patient and type.
ndx_episode_fates <- function(e0, e1, dx_only_keys) {
  e0$ekey <- paste(e0$patient_id, e0$treatment_type, e0$episode_number, sep = "\r")
  j <- merge(e0[, c("ekey", "patient_id", "treatment_type", "start", "stop", "n_dates")],
             e1[, c("patient_id", "treatment_type", "start", "stop", "n_dates")],
             by = c("patient_id", "treatment_type"), suffixes = c("0", "1"), all.x = TRUE)
  ov <- !is.na(j$start1) & j$start1 <= j$stop0 & j$stop1 >= j$start0
  j <- j[ov, , drop = FALSE]
  n_ov <- table(factor(j$ekey, levels = e0$ekey))
  n_dates_post <- tapply(j$n_dates1, factor(j$ekey, levels = e0$ekey), sum)
  n_ov <- as.integer(n_ov[e0$ekey]); n_post <- as.numeric(n_dates_post[e0$ekey])
  # a post-fix episode that overlaps two or more pre-fix episodes holds dates from more than one of them
  k1 <- paste(j$patient_id, j$treatment_type, as.numeric(j$start1), as.numeric(j$stop1), sep = "\r")
  shared <- as.integer(table(k1)[k1]) >= 2L
  with_shared <- tapply(shared, factor(j$ekey, levels = e0$ekey), any)
  with_shared <- as.logical(with_shared[e0$ekey]); with_shared[is.na(with_shared)] <- FALSE
  fate <- ifelse(e0$ekey %in% dx_only_keys, NDX_FATES[1],
          ifelse(n_ov == 0L, NDX_FATES[6],
          ifelse(n_ov >= 2L | with_shared, NDX_FATES[2],
          ifelse(n_post < e0$n_dates, NDX_FATES[3], ifelse(n_post == e0$n_dates, NDX_FATES[4], NDX_FATES[5])))))
  data.frame(ekey = e0$ekey, patient_id = e0$patient_id, treatment_type = e0$treatment_type,
             start = e0$start, stop = e0$stop, fate = factor(fate, levels = NDX_FATES), stringsAsFactors = FALSE)
}
#' Post-fix episodes that overlap no pre-fix episode of the same patient and type (none are expected).
ndx_episodes_added <- function(e0, e1) {
  j <- merge(e1[, c("patient_id", "treatment_type", "start", "stop")], e0[, c("patient_id", "treatment_type", "start", "stop")],
             by = c("patient_id", "treatment_type"), suffixes = c("1", "0"), all.x = TRUE)
  ov <- !is.na(j$start0) & j$start0 <= j$stop1 & j$stop0 >= j$start1
  hit <- unique(paste(j$patient_id, j$treatment_type, as.numeric(j$start1), as.numeric(j$stop1), sep = "\r")[ov])
  all1 <- unique(paste(e1$patient_id, e1$treatment_type, as.numeric(e1$start), as.numeric(e1$stop), sep = "\r"))
  length(setdiff(all1, hit))
}

# ---- death rule -----------------------------------------------------------------------------------------------------------------
#' Death rows that differ between pre and post, and whether the configured rule explains them. The rule ignores a death
#' when a treatment date falls grace days or more AFTER it (basis last_treatment). Removing diagnosis-code dates can only
#' move the last treatment date earlier, so a Death row that was ignored before can become kept (gained). A Death row
#' that is lost, or a gained row the rule does not explain, is unexplained.
#' @param d0,d1 detail frames with patient_id, treatment_type, date, key
ndx_death_changes <- function(d0, d1, tx_types, grace = DEATH_RULE_GRACE_DAYS, inclusive = DEATH_RULE_INCLUSIVE,
                              basis = DEATH_RULE_BASIS, death_type = "Death") {
  dth0 <- d0[d0$treatment_type == death_type, , drop = FALSE]
  dth1 <- d1[d1$treatment_type == death_type, , drop = FALSE]
  lost <- dth0[!dth0$key %in% dth1$key, , drop = FALSE]
  gained <- dth1[!dth1$key %in% dth0$key, , drop = FALSE]
  last_of <- function(d, ids) {
    x <- d[d$treatment_type %in% tx_types & !is.na(d$date) & d$patient_id %in% ids, , drop = FALSE]
    if (nrow(x) == 0L) return(setNames(rep(as.Date(NA), length(ids)), ids))
    m <- tapply(as.numeric(x$date), x$patient_id, max)
    setNames(as.Date(unname(m[ids]), origin = "1970-01-01"), ids)
  }
  ign <- function(gap) !is.na(gap) & (if (isTRUE(inclusive)) gap >= grace else gap > grace)
  ids <- unique(gained$patient_id)
  pre_last <- last_of(d0, ids); post_last <- last_of(d1, ids)
  gap0 <- as.numeric(pre_last[gained$patient_id] - gained$date)
  gap1 <- as.numeric(post_last[gained$patient_id] - gained$date)
  expl <- identical(basis, "last_treatment") & ign(gap0) & !ign(gap1)
  list(kept_before = nrow(dth0), kept_after = nrow(dth1),
       lost = nrow(lost), gained = nrow(gained), gained_explained = sum(expl),
       unexplained = nrow(lost) + sum(!expl))
}
