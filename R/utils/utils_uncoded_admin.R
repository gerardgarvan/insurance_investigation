# ==============================================================================
# utils_uncoded_admin.R -- Phase 219.6 stage 1 helpers (read-only sizing of uncoded administration rows)
# ==============================================================================
# Pure functions: no I/O, no database. Used by R/219_6_uncoded_admin_sizing.R and tests/testthat/test-219-6-*.R.
# Pipeline behaviour is NOT changed by anything here. See .planning/phases/219.6-uncoded-admin/219.6-FINDING.md.

UA_STATUS_LEVELS <- c("usable code",
                      "no code at all",
                      "code present, type not handled",
                      "code present, type handled, code not in lists")

#' Classify MED_ADMIN rows by whether the episode builder would match them today.
#'
#' Mirrors get_chemo_hits("MED_ADMIN") in R/utils/utils_treatment.R: a row is matched only when
#'   MEDADMIN_TYPE == "RX" and MEDADMIN_CODE is in the RxNorm list, or
#'   MEDADMIN_TYPE == "ND" and normalize_ndc(MEDADMIN_CODE) maps through the NDC crosswalk to a listed RxNorm CUI.
#' Every other combination is unmatched by code.
#'
#' @param type,code  character vectors (MEDADMIN_TYPE, MEDADMIN_CODE)
#' @param rxnorm     character vector of listed RxNorm CUIs (chemo list plus immunotherapy list)
#' @param ndc_xwalk  named character vector NDC -> RxCUI (may be character(0))
#' @return character vector, one of UA_STATUS_LEVELS
ua_code_status <- function(type, code, rxnorm, ndc_xwalk = character(0)) {
  type <- toupper(trimws(ifelse(is.na(type), "", as.character(type))))
  code <- trimws(ifelse(is.na(code), "", as.character(code)))
  has_code <- nzchar(code)
  rx_ok <- type == "RX" & has_code & code %in% rxnorm
  nd_ok <- rep(FALSE, length(code))
  if (length(ndc_xwalk) > 0L) {
    idx <- type == "ND" & has_code
    if (any(idx)) {
      cui <- unname(ndc_xwalk[normalize_ndc(code[idx])])
      nd_ok[idx] <- !is.na(cui) & cui %in% rxnorm
    }
  }
  out <- rep(UA_STATUS_LEVELS[4], length(code))
  out[type %in% c("RX", "ND") & has_code & !(rx_ok | nd_ok)] <- UA_STATUS_LEVELS[4]
  out[has_code & !type %in% c("RX", "ND")] <- UA_STATUS_LEVELS[3]
  out[!has_code] <- UA_STATUS_LEVELS[2]
  out[rx_ok | nd_ok] <- UA_STATUS_LEVELS[1]
  out
}

#' Treatment type for each canonical drug name, from the pipeline's own tables.
#'
#' A drug's type is the DRUG_GROUPINGS type (Chemotherapy or Immunotherapy) of the codes whose
#' MEDICATION_LOOKUP name equals the drug (majority type if a drug has both). Supportive Care is excluded.
#' Brentuximab, nivolumab and pembrolizumab take their own label when DRUG_OWN_LABELS_SWITCH is on.
#' A drug that is in DRUG_NAME_ALIASES but has no listed code takes "Chemotherapy", the type the name tier in
#' R/26 gives it (get_chemo_hits(return_name_capture = TRUE) is called from the chemotherapy extraction).
#' @return tibble(canonical, treatment_type, type_basis)
ua_drug_type_map <- function(drug_groupings = DRUG_GROUPINGS, lookup = MEDICATION_LOOKUP,
                             aliases = DRUG_NAME_ALIASES, sc_names = SUPPORTIVE_CARE_NAMES,
                             own_labels = if (DRUG_OWN_LABELS_SWITCH) OWN_DRUG_LABELS else character(0)) {
  codes <- intersect(names(drug_groupings), names(lookup))
  tt <- unname(drug_groupings[codes]); nm <- unname(lookup[codes])
  keep <- tt %in% c("Chemotherapy", "Immunotherapy") & !is.na(nm) & nzchar(nm) & !tolower(trimws(nm)) %in% sc_names
  from_codes <- tibble::tibble(canonical = nm[keep], treatment_type = tt[keep]) |>
    dplyr::count(canonical, treatment_type) |>
    dplyr::group_by(canonical) |>
    dplyr::slice_max(n, n = 1L, with_ties = FALSE) |>
    dplyr::ungroup() |>
    dplyr::transmute(canonical, treatment_type, type_basis = "listed code")
  alias_only <- setdiff(unique(unname(aliases)), c(from_codes$canonical, sc_names))
  alias_only <- alias_only[!tolower(alias_only) %in% sc_names]
  out <- dplyr::bind_rows(
    from_codes,
    tibble::tibble(canonical = alias_only, treatment_type = "Chemotherapy",
                   type_basis = "name tier default (no listed code)"))
  own <- out$canonical %in% own_labels
  out$treatment_type[own] <- out$canonical[own]
  out
}

# Words that are salts, carriers or generic descriptors, never a drug base term (Phase 219.8).
UA_BASE_TERM_STOPWORDS <- c("sodium", "calcium", "potassium", "acetate", "sulfate", "sulphate", "phosphate", "hydrochloride",
                            "hydrobromide", "citrate", "tartrate", "mesylate", "besylate", "maleate", "chloride", "liposomal",
                            "liposome", "injection", "infusion", "solution", "tablet", "capsule", "hydroxide", "oxide",
                            "human", "recombinant", "pegylated", "protein", "bound", "monohydrate", "anhydrous")

#' Base terms (Phase 219.8): the ingredient word of a listed drug whose canonical name has a suffix.
#' A base term is the first word of a canonical name that has more than one word or a hyphenated suffix. It is kept only when
#' it has `min_chars`+ characters, is not a salt/carrier/generic word, is not already a term in `vocab`, and maps to exactly
#' one drug among the canonical names in `type_map`. Two drugs with the same base word add nothing; they are returned in
#' `ambiguous`. Multi-ingredient names (containing "/" or "+") are skipped.
#' @return list(added = tibble(term, canonical, treatment_type), ambiguous = tibble(term, canonical),
#'              skipped = tibble(term, canonical, reason))
ua_base_terms <- function(type_map, vocab, min_chars = 5L, stopwords = UA_BASE_TERM_STOPWORDS) {
  empty3 <- function(...) tibble::tibble(...)
  cn <- unique(type_map$canonical[!is.na(type_map$canonical)])
  cn <- cn[!grepl("[/+]", cn)]
  low <- tolower(trimws(cn))
  suffixed <- grepl("[[:space:]-]", low)
  cand <- tibble::tibble(canonical = cn[suffixed],
                         term = sub("[[:space:]-].*$", "", low[suffixed]))
  if (!nrow(cand)) return(list(added = empty3(term = character(0), canonical = character(0), treatment_type = character(0)),
                               ambiguous = empty3(term = character(0), canonical = character(0)),
                               skipped = empty3(term = character(0), canonical = character(0), reason = character(0))))
  # drugs sharing a base word: any other canonical name (suffixed or not) whose first word is the same
  first_word <- sub("[[:space:]-].*$", "", low)
  n_drugs <- vapply(cand$term, function(t) length(unique(cn[first_word == t])), integer(1))
  reason <- rep(NA_character_, nrow(cand))
  reason[nchar(cand$term) < min_chars] <- "shorter than 5 characters"
  reason[is.na(reason) & cand$term %in% stopwords] <- "salt, carrier or generic word"
  reason[is.na(reason) & n_drugs > 1L] <- "shared by two or more listed drugs"
  reason[is.na(reason) & cand$term %in% vocab$term] <- "already a vocabulary term"
  ok <- is.na(reason)
  added <- cand[ok & !duplicated(cand$term), , drop = FALSE]
  added$treatment_type <- type_map$treatment_type[match(added$canonical, type_map$canonical)]
  list(added = added[order(added$canonical), c("term", "canonical", "treatment_type"), drop = FALSE],
       ambiguous = cand[!is.na(reason) & reason == "shared by two or more listed drugs", c("term", "canonical"), drop = FALSE],
       skipped = tibble::tibble(term = cand$term[!ok], canonical = cand$canonical[!ok], reason = reason[!ok]))
}

#' Name vocabulary (lower-case term -> canonical drug) built only from the pipeline's own tables:
#' DRUG_NAME_ALIASES keys and values plus MEDICATION_LOOKUP values, for drugs in the type map.
#' Terms shorter than `min_chars` are dropped (a short term would match inside unrelated words).
#' With `base_terms` TRUE (NAME_BASE_TERMS_SWITCH, Phase 219.8) the base term of each suffixed drug is added (ua_base_terms());
#' FALSE returns the pre-219.8 vocabulary exactly. Every caller of the vocabulary gets the base terms through this function.
ua_name_vocab <- function(type_map, aliases = DRUG_NAME_ALIASES, lookup = MEDICATION_LOOKUP, min_chars = 5L,
                          base_terms = isTRUE(NAME_BASE_TERMS_SWITCH)) {
  v <- dplyr::bind_rows(
    tibble::tibble(term = tolower(trimws(names(aliases))), canonical = unname(aliases)),
    tibble::tibble(term = tolower(trimws(unname(lookup))), canonical = canonicalize_drug_name(unname(lookup))),
    tibble::tibble(term = tolower(trimws(type_map$canonical)), canonical = type_map$canonical))
  v <- v[!is.na(v$term) & nchar(v$term) >= min_chars & v$canonical %in% type_map$canonical, , drop = FALSE]
  v <- v[!duplicated(v$term), , drop = FALSE]
  if (isTRUE(base_terms)) {
    b <- ua_base_terms(type_map, v, min_chars = min_chars)$added
    if (nrow(b)) v <- dplyr::bind_rows(v, b[, c("term", "canonical")])
  }
  v[order(-nchar(v$term)), , drop = FALSE]
}

#' Resolve raw medication-name strings to a canonical treatment drug.
#' Step 1 is the pipeline's own exact match (canonicalize_drug_name, as R/26 and get_chemo_hits use it).
#' Step 2 is a contained-term match, as get_drug_exposure_ids() does with LIKE '%term%', here over the
#' pipeline's own name vocabulary and with a start-of-word boundary. Longest term wins.
#' @return character vector, NA when no treatment drug is named
ua_resolve_names <- function(raw, vocab, type_map) {
  raw <- as.character(raw)
  u <- unique(raw[!is.na(raw)])
  low <- tolower(trimws(u))
  res <- rep(NA_character_, length(u))
  exact <- canonicalize_drug_name(low)
  hit_exact <- !is.na(exact) & exact != low & exact %in% type_map$canonical
  res[hit_exact] <- exact[hit_exact]
  esc <- function(s) gsub("([.|()^{}+$*?]|\\[|\\]|\\\\)", "\\\\\\1", s)
  for (i in seq_len(nrow(vocab))) {
    todo <- is.na(res)
    if (!any(todo)) break
    m <- todo & grepl(paste0("(^|[^a-z0-9])", esc(vocab$term[i])), low)
    res[m] <- vocab$canonical[i]
  }
  res[match(raw, u)]
}

#' Is each uncoded row's (patient, drug, date) already in the detail file?
#' @param rows    data.frame(ID, canonical, date)
#' @param detail  data.frame(ID, canonical, date): one row per patient x drug x date already captured
#' @param window  0 = same day; 1 = within +/- 1 day
#' @return logical vector, same length as rows
ua_already_captured <- function(rows, detail, window = 0L) {
  if (nrow(rows) == 0L) return(logical(0))
  if (nrow(detail) == 0L) return(rep(FALSE, nrow(rows)))
  d <- detail[!is.na(detail$date) & !is.na(detail$canonical), , drop = FALSE]
  d <- d[!duplicated(paste(d$ID, d$canonical, as.integer(d$date), sep = "\r")), , drop = FALSE]
  keys <- unlist(lapply(seq.int(-window, window), function(o)
    paste(d$ID, d$canonical, as.integer(d$date) + o, sep = "\r")), use.names = FALSE)
  paste(rows$ID, rows$canonical, as.integer(rows$date), sep = "\r") %in% keys
}

#' Band for a date shift in days (positive = the shift is in the direction of interest).
ua_shift_band <- function(days) {
  cut(days, breaks = c(-Inf, 0, 29, 180, Inf), labels = c("none", "under 30 days", "30 to 180 days", "over 180 days"))
}

#' Patient-level effect of new dose-dates on the current treatment picture.
#' @param new_dd data.frame(ID, canonical, treatment_type, date): NEW dose-dates only (distinct)
#' @param cur    data.frame(ID, canonical, treatment_type, date): current treatment detail rows (cohort)
#' @param all_ids character: cohort patient IDs
#' @return tibble, one row per patient in new_dd, with the flags behind sheet D
ua_patient_effect <- function(new_dd, cur, all_ids) {
  if (nrow(new_dd) == 0L)
    return(tibble::tibble(ID = character(0), n_new_dose_dates = integer(0), new_first = as.Date(character(0)),
                          new_last = as.Date(character(0)), cur_first = as.Date(character(0)),
                          cur_last = as.Date(character(0)), currently_untreated = logical(0),
                          gains_new_type = logical(0), gains_new_drug_in_type = logical(0),
                          first_earlier_days = integer(0), last_later_days = integer(0)))
  cur_pt <- cur |> dplyr::group_by(ID) |>
    dplyr::summarise(cur_first = min(date, na.rm = TRUE), cur_last = max(date, na.rm = TRUE), .groups = "drop")
  new_pt <- new_dd |> dplyr::group_by(ID) |>
    dplyr::summarise(n_new_dose_dates = dplyr::n(), new_first = min(date), new_last = max(date), .groups = "drop")
  out <- dplyr::left_join(new_pt, cur_pt, by = "ID")
  out$currently_untreated <- is.na(out$cur_first)
  has_type <- paste(new_dd$ID, new_dd$treatment_type) %in% paste(cur$ID, cur$treatment_type)
  has_drug <- paste(new_dd$ID, new_dd$canonical) %in% paste(cur$ID, cur$canonical)
  tmp <- tibble::tibble(ID = new_dd$ID,
                        new_type = !has_type,
                        new_drug_in_type = has_type & !has_drug)
  tmp <- tmp |> dplyr::group_by(ID) |>
    dplyr::summarise(gains_new_type = any(new_type), gains_new_drug_in_type = any(new_drug_in_type), .groups = "drop")
  out <- dplyr::left_join(out, tmp, by = "ID")
  treated <- !out$currently_untreated
  out$gains_new_type <- treated & out$gains_new_type
  out$gains_new_drug_in_type <- treated & !out$gains_new_type & out$gains_new_drug_in_type
  out$first_earlier_days <- ifelse(treated & out$new_first < out$cur_first, as.integer(out$cur_first - out$new_first), NA_integer_)
  out$last_later_days    <- ifelse(treated & out$new_last  > out$cur_last,  as.integer(out$new_last  - out$cur_last),  NA_integer_)
  out
}

#' Resolve raw medication-name strings to EVERY treatment drug they name (Phase 219.6 stage 2, rule 6).
#' Same two steps and same vocabulary as ua_resolve_names(): the pipeline's exact canonicalize_drug_name(), then the
#' contained-term match over `vocab`. The difference is that all matching terms are kept, not only the longest.
#' A term that lies wholly inside a longer matched term is dropped, so "doxorubicin liposomal" does not also name
#' "doxorubicin" through the shorter term. For a name that resolves to one drug the result equals ua_resolve_names().
#' @return data.frame(raw, canonical): one row per (distinct raw string, drug); strings naming no drug are absent
ua_resolve_all_names <- function(raw, vocab, type_map) {
  u <- unique(as.character(raw[!is.na(raw)]))
  empty <- data.frame(raw = character(0), canonical = character(0), stringsAsFactors = FALSE)
  if (!length(u)) return(empty)
  low <- tolower(trimws(u))
  exact <- canonicalize_drug_name(low)
  hit_exact <- !is.na(exact) & exact != low & exact %in% type_map$canonical
  esc <- function(s) gsub("([.|()^{}+$*?]|\\[|\\]|\\\\)", "\\\\\\1", s)
  out <- list()
  for (i in which(hit_exact)) out[[length(out) + 1L]] <- data.frame(raw = u[i], canonical = exact[i], stringsAsFactors = FALSE)
  todo <- which(!hit_exact)
  if (length(todo) && nrow(vocab)) {
    m <- vapply(seq_len(nrow(vocab)), function(k)
      grepl(paste0("(^|[^a-z0-9])", esc(vocab$term[k])), low[todo]), logical(length(todo)))
    if (!is.matrix(m)) m <- matrix(m, nrow = length(todo))
    for (j in seq_along(todo)) {
      k <- which(m[j, ])
      if (!length(k)) next
      terms <- vocab$term[k]
      keep <- vapply(seq_along(terms), function(a)
        !any(vapply(seq_along(terms), function(b) b != a && nchar(terms[b]) > nchar(terms[a]) &&
                      grepl(terms[a], terms[b], fixed = TRUE), logical(1))), logical(1))
      out[[length(out) + 1L]] <- data.frame(raw = u[todo[j]], canonical = unique(vocab$canonical[k[keep]]),
                                            stringsAsFactors = FALSE)
    }
  }
  if (!length(out)) return(empty)
  do.call(rbind, out)
}

# ==============================================================================
# Phase 219.6 follow-up (am_Q): checks used by R/219_6_name_match_report.R and R/tools/run_2196_hpg.R.
# Pure functions on data frames (no database, no files except detail_shows_name_first_fix).
# ==============================================================================

#' Own label a "NAME:<drug>" code stands for, or NA (also NA when either switch is off).
own_label_of_name_code <- function(code) {
  code <- ifelse(is.na(code), "", as.character(code))
  lab <- apply_own_drug_type(rep("Immunotherapy", length(code)), code)
  ifelse(startsWith(code, "NAME:") & lab != "Immunotherapy", lab, NA_character_)
}

#' Row-for-row check of the Task 3.5 type move: Phase 204 name-tier rows of the three own-label drugs, typed
#' Chemotherapy before, carry the drug's own label after. d0 / d1: patient_id, treatment_type, date (Date),
#' triggering_code. A before row counts as moved only when the same patient, date and code exists after under the
#' expected own label and no longer exists under Chemotherapy.
#' @return list(candidates, moved, unmoved, moved_pre (lgl per d0 row), moved_post (lgl per d1 row))
name_match_type_moves <- function(d0, d1) {
  k3 <- function(d) paste(d$patient_id, as.character(d$date), ifelse(is.na(d$triggering_code), "", d$triggering_code), sep = "\r")
  lab0 <- own_label_of_name_code(d0$triggering_code)
  cand <- which(!is.na(lab0) & d0$treatment_type == "Chemotherapy")
  k0 <- k3(d0)[cand]
  k1 <- k3(d1)
  typed1 <- paste(k1, d1$treatment_type, sep = "\r")
  want <- paste(k0, lab0[cand], sep = "\r")
  ok <- want %in% typed1 & !paste(k0, "Chemotherapy", sep = "\r") %in% typed1
  moved_pre <- logical(nrow(d0)); moved_pre[cand[ok]] <- TRUE
  list(candidates = length(cand), moved = sum(ok), unmoved = sum(!ok),
       moved_pre = moved_pre, moved_post = typed1 %in% want[ok])
}

#' Death pseudo-rows present before and absent after, and whether each is explained by the death rule.
#' A lost Death row is explained when, after the fix, the patient's last treatment date (types tx_types) is 14 or more
#' days (DEATH_RULE_GRACE_DAYS; inclusive per DEATH_RULE_INCLUSIVE) after that death date, before the fix it was not,
#' and the last treatment date moved later (so a date the fix added is the cause). Only the "last_treatment" basis
#' can be judged from the detail file; any other basis leaves every lost row unexplained.
#' d0 / d1: patient_id, treatment_type, date (Date), key. d1 should have type moves reverted (see name_match_type_moves).
#' @return list(lost, explained, unexplained, lost_patients, unexplained_patients, rows = data.frame)
name_match_death_loss <- function(d0, d1, tx_types, grace = DEATH_RULE_GRACE_DAYS, inclusive = DEATH_RULE_INCLUSIVE,
                                  basis = DEATH_RULE_BASIS, death_type = "Death") {
  dth <- d0[d0$treatment_type == death_type, , drop = FALSE]
  lost <- dth[!dth$key %in% d1$key, , drop = FALSE]
  last_of <- function(d, ids) {
    x <- d[d$treatment_type %in% tx_types & !is.na(d$date) & d$patient_id %in% ids, , drop = FALSE]
    if (nrow(x) == 0L) return(setNames(rep(as.Date(NA), length(ids)), ids))
    m <- tapply(as.numeric(x$date), x$patient_id, max)
    setNames(as.Date(unname(m[ids]), origin = "1970-01-01"), ids)
  }
  ign <- function(gap) !is.na(gap) & (if (isTRUE(inclusive)) gap >= grace else gap > grace)
  ids <- unique(lost$patient_id)
  pre_last <- last_of(d0, ids); post_last <- last_of(d1, ids)
  gap0 <- as.numeric(pre_last[lost$patient_id] - lost$date)
  gap1 <- as.numeric(post_last[lost$patient_id] - lost$date)
  later <- is.na(pre_last[lost$patient_id]) | (!is.na(post_last[lost$patient_id]) & post_last[lost$patient_id] > pre_last[lost$patient_id])
  expl <- identical(basis, "last_treatment") & ign(gap1) & !ign(gap0) & later
  list(lost = nrow(lost), explained = sum(expl), unexplained = sum(!expl),
       lost_patients = length(ids), unexplained_patients = length(unique(lost$patient_id[!expl])),
       rows = data.frame(patient_id = lost$patient_id, explained = expl, stringsAsFactors = FALSE))
}

#' Number of detail rows that only the name-first fix produces: a "NAME:" triggering code on a row that is not typed
#' Chemotherapy (before the fix the name tier lived in the Chemotherapy extractor only). Used by
#' R/tools/run_2196_hpg.R to refuse to save already-fixed files as the "pre-fix" backup.
#' @param detail data.frame with treatment_type and triggering_code, or a path to gantt_detail_180.csv
detail_shows_name_first_fix <- function(detail) {
  if (is.character(detail) && length(detail) == 1L) {
    detail <- vroom::vroom(detail, delim = ",", col_select = c("treatment_type", "triggering_code"),
                           col_types = vroom::cols(.default = "c"), show_col_types = FALSE)
  }
  code <- ifelse(is.na(detail$triggering_code), "", detail$triggering_code)
  sum(startsWith(code, "NAME:") & !detail$treatment_type %in% "Chemotherapy")
}
