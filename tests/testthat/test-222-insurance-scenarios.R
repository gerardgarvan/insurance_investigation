# Phase 222 (D07, D08, D09): insurance tier scenarios. Synthetic payer records only.
if (!exists("AMC_PAYER_LOOKUP") || !exists("LOOKUP_TABLES_DT")) {
  suppressMessages(source(here::here("R", "00_config.R")))
}

D1 <- as.Date("2020-01-01"); D2 <- as.Date("2020-02-01")
enc_row <- function(id, date, pri, sec = NA_character_, src = "UFH") {
  data.frame(ID = id, admit_date_parsed = as.Date(date), SOURCE = src, ENC_TYPE = "AV",
             PAYER_TYPE_PRIMARY = pri, PAYER_TYPE_SECONDARY = sec, stringsAsFactors = FALSE)
}
mil <- ins_military_codes(c("311", "312", "3111", "32", "5", "81"))
scn <- ins_scenarios(mil)
resolve <- function(enc, s) {
  r <- ins_resolve_same_day(ins_classify(enc, scn[[s]]))
  stats::setNames(r$resolved_payer, paste(r$ID, r$ADMIT_DATE))
}
day_tier <- function(enc, s, id = "a", date = D1) unname(resolve(enc, s)[paste(id, date)])

test_that("defaults leave classification unchanged; globals are never edited", {
  lk0 <- AMC_PAYER_LOOKUP; tm0 <- TIER_MAPPING
  enc <- rbind(enc_row("a", D1, "81"), enc_row("a", D1, "311"), enc_row("a", D2, "312"),
               enc_row("b", D1, "2"), enc_row("c", D1, "9"), enc_row("d", D1, NA, "5"),
               enc_row("e", D1, "OT", "NI"))
  base <- classify_payer_tier_dt(enc)
  expl <- classify_payer_tier_dt(enc, amc_lookup = AMC_PAYER_LOOKUP, category_recode = NULL)
  expect_identical(base, expl)
  d <- classify_payer_tier(enc)
  # the dplyr variant returns named vectors (existing behaviour); compare values
  expect_identical(unname(d$payer_category), base$payer_category)
  expect_identical(unname(d$tier), base$tier)
  expect_identical(unname(d$tier_rank), base$tier_rank)
  for (s in names(scn)) invisible(ins_classify(enc, scn[[s]]))
  expect_identical(AMC_PAYER_LOOKUP, lk0)
  expect_identical(TIER_MAPPING, tm0)
})

test_that("dplyr and data.table variants agree under a scenario", {
  enc <- rbind(enc_row("a", D1, "81"), enc_row("a", D2, "312"), enc_row("b", D1, "32"))
  for (s in names(scn)) {
    a <- classify_payer_tier(enc, amc_lookup = scn[[s]]$amc_lookup, category_recode = scn[[s]]$category_recode)
    b <- ins_classify(enc, scn[[s]])
    expect_identical(unname(a$tier), b$tier, info = s)
    expect_identical(unname(a$payer_category), b$payer_category, info = s)
  }
})

test_that("scenario set and code discovery", {
  expect_identical(ins_selfpay_codes(), "81")
  expect_setequal(mil$all, c("311", "312", "3111"))
  expect_false(mil$differs)
  expect_identical(names(scn), c("S0", "S1", "S2", "S3", "S4"))
  # a lookup-labelled code outside the 31x family makes the variant differ
  m2 <- ins_military_codes(c("312"), lookup = c(AMC_PAYER_LOOKUP, "77" = "Private"), labelled = c("311", "77"))
  expect_true(m2$differs)
  expect_true("S3b" %in% names(ins_scenarios(m2)))
})

test_that("code 81 alone: own tier under S0, Uninsured under S1 and S4", {
  e <- enc_row("a", D1, "81")
  expect_equal(day_tier(e, "S0"), "Self-pay")
  expect_equal(day_tier(e, "S1"), "Uninsured")
  expect_equal(day_tier(e, "S2"), "Self-pay")
  expect_equal(day_tier(e, "S3"), "Self-pay")
  expect_equal(day_tier(e, "S4"), "Uninsured")
})

test_that("code 81 and a private code on the same day: Private in every scenario", {
  e <- rbind(enc_row("a", D1, "81"), enc_row("a", D1, "5"))
  for (s in names(scn)) expect_equal(day_tier(e, s), "Private", info = s)
})

test_that("Other government alone and with Medicaid on the same day", {
  alone <- enc_row("a", D1, "32")
  expect_equal(day_tier(alone, "S0"), "Other govt")
  expect_equal(day_tier(alone, "S2"), "Other")
  expect_equal(day_tier(alone, "S4"), "Other")
  expect_equal(day_tier(alone, "S1"), "Other govt")
  with_mcaid <- rbind(enc_row("a", D1, "32"), enc_row("a", D1, "2"))
  for (s in names(scn)) expect_equal(day_tier(with_mcaid, s), "Medicaid", info = s)
  # Other govt plus Other on one day: resolves to Other govt (rank 4) under S0, Other under S2
  both <- rbind(enc_row("a", D1, "32"), enc_row("a", D1, "9"))
  expect_equal(day_tier(both, "S0"), "Other govt")
  expect_equal(day_tier(both, "S2"), "Other")
})

test_that("311 stays Private; a non-311 military code moves to Private only under S3 and S4", {
  e311 <- enc_row("a", D1, "311")
  e312 <- enc_row("a", D1, "312")
  for (s in names(scn)) expect_equal(day_tier(e311, s), "Private", info = s)
  expect_equal(day_tier(e312, "S0"), "Other govt")
  expect_equal(day_tier(e312, "S1"), "Other govt")
  expect_equal(day_tier(e312, "S2"), "Other")
  expect_equal(day_tier(e312, "S3"), "Private")
  expect_equal(day_tier(e312, "S4"), "Private")
  # a day with 312 and Medicare: Medicare wins everywhere (no change)
  e <- rbind(enc_row("a", D1, "312"), enc_row("a", D1, "1"))
  for (s in names(scn)) expect_equal(day_tier(e, s), "Medicare", info = s)
})

test_that("self-pay to uninsured only: an insurance change under S0 that disappears under S1", {
  e <- rbind(enc_row("a", D1, "81"), enc_row("a", D2, "8"))
  ch <- function(s) {
    cl <- ins_classify(e, scn[[s]]); cl <- cl[!is.na(cl$effective_payer), ]
    ins_patient_changes(cl)
  }
  expect_equal(ch("S0")$PAYER_TRANSITION, 1L)
  expect_equal(ch("S0")$n_changes, 1L)
  expect_equal(ch("S1")$PAYER_TRANSITION, 0L)
  expect_equal(ch("S1")$n_changes, 0L)
  expect_equal(ch("S4")$PAYER_TRANSITION, 0L)
})

test_that("S0 anchor categories equal map_payer_category (R/02) for the same codes", {
  # map_payer_category() lives in R/02 (a script that loads data); evaluate just that definition.
  ex <- parse(here::here("R", "02_harmonize_payer.R"))
  def <- Filter(function(e) is.call(e) && identical(e[[1]], as.name("<-")) &&
                  identical(e[[2]], as.name("map_payer_category")), as.list(ex))
  expect_length(def, 1L)
  library(dplyr); library(stringr)
  map_payer_category <- eval(def[[1]][[3]])
  codes <- c("81", "311", "312", "32", "2", "14", "5", "7", "9", "93", "99", "8", "UNKNOWN", "X1")
  enc <- do.call(rbind, lapply(seq_along(codes), function(i) enc_row(paste0("p", i), D1, codes[i])))
  cl <- ins_classify(enc, scn$S0)
  expect_identical(cl$payer_category, unname(map_payer_category(cl$effective_payer)))
})

test_that("anchor mode: window, count, alphabetical tie-break", {
  ev <- data.frame(ID = "a", admit_date_parsed = D1 + c(0, 1, 2, 100),
                   payer_category = c("Private", "Medicaid", "Medicaid", "Private"), stringsAsFactors = FALSE)
  anc <- data.frame(ID = "a", anchor_date = D1)
  expect_equal(ins_anchor_mode(ev, anc, 30)$payer, "Medicaid")
  expect_equal(ins_anchor_mode(ev)$payer, "Medicaid")  # 2 Medicaid vs 2 Private: tie, alphabetical
  expect_equal(nrow(ins_anchor_mode(ev, data.frame(ID = "a", anchor_date = D1 + 500), 30)), 0L)
})

# Reference: the R/60 expression, group by group (R/60_tiered_same_day_payer.R:238-253)
ref_resolve <- function(cl) {
  cl <- cl[!is.na(cl$admit_date_parsed), ]
  key <- paste(cl$ID, cl$admit_date_parsed)
  vapply(split(seq_len(nrow(cl)), key), function(ix) {
    g <- cl[ix, ]
    if (any(g$SOURCE == "FLM", na.rm = TRUE)) "Medicaid"
    else if (any(g$PAYER_TYPE_PRIMARY %in% c("93", "14") | g$PAYER_TYPE_SECONDARY %in% c("93", "14"), na.rm = TRUE)) "Medicaid"
    else g$tier[which.min(g$tier_rank)]
  }, character(1L))
}

test_that("vectorised same-day resolution equals the R/60 expression", {
  codes <- c("81", "311", "312", "32", "2", "14", "93", "5", "9", "8", "99", NA, "1")
  set.seed(222)
  n <- 400
  enc <- data.frame(ID = sample(paste0("p", 1:25), n, TRUE),
                    admit_date_parsed = D1 + sample(0:6, n, TRUE),
                    SOURCE = sample(c("UFH", "FLM", "ORH"), n, TRUE, prob = c(.6, .1, .3)),
                    ENC_TYPE = "AV",
                    PAYER_TYPE_PRIMARY = sample(codes, n, TRUE),
                    PAYER_TYPE_SECONDARY = sample(c(codes, "93"), n, TRUE), stringsAsFactors = FALSE)
  enc$admit_date_parsed[sample(n, 10)] <- NA
  for (s in names(scn)) {
    cl <- ins_classify(enc, scn[[s]])
    got <- ins_resolve_same_day(cl)
    ref <- ref_resolve(cl)
    expect_identical(unname(stats::setNames(got$resolved_payer, paste(got$ID, got$ADMIT_DATE))[names(ref)]),
                     unname(ref), info = s)
    expect_equal(nrow(got), length(ref), info = s)
  }
})

test_that("difference formatting never prints a 1-10 magnitude as a number", {
  expect_equal(ins_fmt_diff(c(0, 25, -1200, 3, -10, 11)),
               c("0", "+25", "-1,200", "<11 (increase)", "<11 (decrease)", "+11"))
})

test_that("crosstab: cells of 1-10 never print as numbers; totals of 11 or more print", {
  from <- c(rep("Self-pay", 30), rep("Private", 40), rep("Missing", 3))
  to   <- c(rep("Uninsured", 30), rep("Private", 37), rep("Other", 3), rep("Missing", 3))
  ct <- ins_supp_crosstab(from, to, c("Self-pay", "Private", "Missing"), c("Uninsured", "Private", "Other", "Missing"))
  cells <- unlist(ct[, c("Uninsured", "Private", "Other", "Missing")])
  expect_false(any(grepl("^[1-9]$|^10$", cells)))
  expect_equal(ct$row_total[ct$from_tier == "Private"], "40")
  expect_equal(ct$row_total[ct$from_tier == "column_total"], "73")
})

test_that("lookup descriptions come from the config comments; military label found without a typed list", {
  desc <- ins_lookup_descriptions()
  expect_true(all(c("81", "311", "32") %in% names(desc)))
  expect_true(all(names(desc) %in% names(AMC_PAYER_LOOKUP)))
  expect_identical(ins_lookup_military_labelled(desc), "311")
  expect_false(grepl("^Department of Veterans", desc[["311"]]))
})

test_that("population overlap: anchor file lacking some cohort patients is allowed; empty or small overlap stops", {
  coh <- paste0("p", 1:10)
  ok <- ins_population_overlap(coh, c(paste0("p", 1:8), "x1", "x2", "x3"), 0.5)
  expect_equal(c(ok$n_cohort, ok$n_hl, ok$n_overlap, ok$n_not_covered, ok$n_hl_not_in_cohort), c(10, 11, 8, 2, 3))
  expect_setequal(ok$overlap_ids, paste0("p", 1:8))
  expect_error(ins_population_overlap(coh, paste0("p", 1:4), 0.5), "only 4 of 10")
  expect_error(ins_population_overlap(coh, c("x1", "x2"), 0.5), "only 0 of 10")
  expect_equal(ins_population_overlap(coh, paste0("p", 1:4), 0.4)$n_overlap, 4L)
})

test_that("insurance-change measure needs encounters only; PAYER_CATEGORY_PRIMARY mode needs no anchor dates", {
  e <- rbind(enc_row("a", D1, "81"), enc_row("a", D2, "8"), enc_row("b", D1, "2"))
  cl <- ins_classify(e, scn$S0); cl <- cl[!is.na(cl$effective_payer), ]
  ch <- ins_patient_changes(cl)
  expect_equal(ch$PAYER_TRANSITION[ch$ID == "a"], 1L)
  expect_equal(nrow(ins_anchor_mode(cl)), 2L)
})

test_that("option-B count is replaced by words when it would reveal a difference of 1-10", {
  expect_equal(ins_option_b_count_text(100, 105), "about the same (difference <11)")
  expect_equal(ins_option_b_count_text(105, 100), "about the same (difference <11)")
  expect_equal(ins_option_b_count_text(100, 100), "100")
  expect_equal(ins_option_b_count_text(100, 111), "111")
  expect_equal(ins_option_b_count_text(100, 5), "<11")
  expect_equal(ins_option_b_count_text(5, 100), "100")
})

test_that("ins_count_cells reads count cells only: not tier counts, tier text, '-1 tier(s)' or codes", {
  d <- data.frame(X1 = c("D07 title", "item", "Patients with an encounter in an affected code", "Patients whose tier at first HL diagnosis changes",
                         "Patients with at least one insurance change (PAYER_TRANSITION)", "Tiers in the output tables (patient-day level)"),
                  X2 = c(NA, "A", "50", "not applicable", "7", "6: Private, Medicaid"),
                  X3 = c(NA, "B", "50", "3", "about the same (difference <11)", "7: a, b"),
                  X4 = c(NA, "Change", "not applicable", "3", "-2", "-1 tier(s)"), stringsAsFactors = FALSE)
  cells <- ins_count_cells(d, "D07")
  expect_true(all(c("50", "7", "3", "-2") %in% cells))
  expect_false(any(grepl("tier", cells)))
  num <- suppressWarnings(as.numeric(cells))
  expect_true(any(num >= 1 & num <= 10, na.rm = TRUE))   # 3 and 7 are real count cells and are flagged
  s <- data.frame(X1 = c("title", "scenario", "S1", "title2", "from_tier", "Private", "column_total"),
                  X2 = c(NA, "patient_days_total", "500", NA, "Private", "<11", "40"),
                  X3 = c(NA, "x", "20", NA, "Medicaid", "8", "9"),
                  X4 = c(NA, "y", "5", NA, "row_total", "30", "7"), stringsAsFactors = FALSE)
  expect_equal(sort(ins_count_cells(s, "INS03_scenarios")), sort(c("500", "20", "5", "<11", "8", "30", "40", "9", "7")))
})
