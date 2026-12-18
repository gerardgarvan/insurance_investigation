# am_Q (Phase 219.6 follow-up): Death-row check, own-label type move, pre-fix backup guard. Synthetic rows only.
library(testthat)
if (!exists("DRUG_NAME_ALIASES")) source(here::here("R", "00_config.R"))

D <- as.Date("2020-01-01")
det <- function(pid, type, date, code = NA_character_) {
  x <- data.frame(patient_id = pid, treatment_type = type, date = as.Date(date), triggering_code = code, stringsAsFactors = FALSE)
  x$key <- paste(x$patient_id, x$treatment_type, as.character(x$date), x$triggering_code, sep = "\r")
  x
}
TX <- DEATH_RULE_TREATMENT_TYPES

test_that("Death check: a lost Death row is explained only by a treatment date the fix added 14+ days after the death", {
  # a: last treatment before the fix 5 days after death (kept); fix adds a dose 20 days after -> death ignored -> explained
  # b: lost Death row, nothing added after the death -> not explained
  # c: lost Death row, added dose only 13 days after death -> still consistent, so the row should not be lost -> not explained
  # d: Death row kept -> not lost
  d0 <- rbind(det("a", "Death", D), det("a", "Chemotherapy", D + 5, "J9000"),
              det("b", "Death", D), det("b", "Chemotherapy", D - 30, "J9000"),
              det("c", "Death", D), det("c", "Chemotherapy", D + 5, "J9000"),
              det("d", "Death", D), det("d", "Chemotherapy", D + 5, "J9000"))
  d1 <- rbind(det("a", "Chemotherapy", D + 5, "J9000"), det("a", "Chemotherapy", D + 20, "NAME:Doxorubicin"),
              det("b", "Chemotherapy", D - 30, "J9000"),
              det("c", "Chemotherapy", D + 5, "J9000"), det("c", "Chemotherapy", D + 13, "NAME:Doxorubicin"),
              det("d", "Death", D), det("d", "Chemotherapy", D + 5, "J9000"))
  r <- name_match_death_loss(d0, d1, TX, grace = 14L, inclusive = TRUE, basis = "last_treatment")
  expect_equal(r$lost, 3L)
  expect_equal(r$explained, 1L)
  expect_equal(r$unexplained, 2L)
  expect_equal(r$rows$explained[r$rows$patient_id == "a"], TRUE)
  expect_equal(r$rows$explained[r$rows$patient_id == "b"], FALSE)
  expect_equal(r$rows$explained[r$rows$patient_id == "c"], FALSE)
})

test_that("Death check: boundary follows the inclusive setting; other basis explains nothing; no lost rows = pass", {
  d0 <- rbind(det("a", "Death", D), det("a", "Chemotherapy", D, "J9000"))
  d1 <- det("a", "Chemotherapy", D + 14, "NAME:Doxorubicin"); d1 <- rbind(d1, det("a", "Chemotherapy", D, "J9000"))
  expect_equal(name_match_death_loss(d0, d1, TX, 14L, TRUE,  "last_treatment")$explained, 1L)
  expect_equal(name_match_death_loss(d0, d1, TX, 14L, FALSE, "last_treatment")$explained, 0L)   # 14 > 14 is FALSE
  expect_equal(name_match_death_loss(d0, d1, TX, 14L, TRUE,  "any_activity")$unexplained, 1L)
  r <- name_match_death_loss(d0, rbind(d0, det("a", "Radiation", D + 1)), TX, 14L, TRUE, "last_treatment")
  expect_equal(r$lost, 0L); expect_equal(r$unexplained, 0L)
})

test_that("Death check: a dose of a pseudo-type or after-the-fact non-treatment row does not count as treatment", {
  d0 <- rbind(det("a", "Death", D), det("a", "Chemotherapy", D, "J9000"))
  d1 <- rbind(det("a", "Chemotherapy", D, "J9000"), det("a", "HL Diagnosis", D + 40))
  r <- name_match_death_loss(d0, d1, TX, 14L, TRUE, "last_treatment")
  expect_equal(r$unexplained, 1L)
})

test_that("type move: Chemotherapy NAME: rows of the three drugs carry the own label afterwards, verified row for row", {
  skip_if_not(DRUG_OWN_LABELS_SWITCH && MEDADMIN_NAME_MATCH_SWITCH)
  d0 <- rbind(det("a", "Chemotherapy", D, "NAME:Nivolumab"), det("a", "Chemotherapy", D + 1, "NAME:Brentuximab Vedotin"),
              det("b", "Chemotherapy", D, "NAME:Pembrolizumab"), det("c", "Chemotherapy", D, "NAME:Doxorubicin"),
              det("c", "Chemotherapy", D + 2, "J9000"))
  d1 <- rbind(det("a", "Chemotherapy", D, "NAME:Nivolumab") |> transform(treatment_type = NIVOLUMAB_LABEL),
              det("a", BRENTUXIMAB_LABEL, D + 1, "NAME:Brentuximab Vedotin"),
              det("b", "Chemotherapy", D, "NAME:Pembrolizumab"),                      # not moved: must be reported
              det("c", "Chemotherapy", D, "NAME:Doxorubicin"), det("c", "Chemotherapy", D + 2, "J9000"))
  d1$key <- paste(d1$patient_id, d1$treatment_type, as.character(d1$date), d1$triggering_code, sep = "\r")
  m <- name_match_type_moves(d0, d1)
  expect_equal(m$candidates, 3L)
  expect_equal(m$moved, 2L)
  expect_equal(m$unmoved, 1L)
  expect_equal(sum(m$moved_pre), 2L)
  expect_equal(sum(m$moved_post), 2L)
  expect_false(m$moved_pre[which(d0$patient_id == "c")[1]])    # doxorubicin name row is not an own-label drug
})

test_that("type move: a wrong own label after the fix is not accepted as a move", {
  skip_if_not(DRUG_OWN_LABELS_SWITCH && MEDADMIN_NAME_MATCH_SWITCH)
  d0 <- det("a", "Chemotherapy", D, "NAME:Nivolumab")
  d1 <- det("a", PEMBROLIZUMAB_LABEL, D, "NAME:Nivolumab")
  expect_equal(name_match_type_moves(d0, d1)$moved, 0L)
})

test_that("split_own_label_name_rows moves only own-label NAME: rows, and only with both switches on", {
  skip_if_not(DRUG_OWN_LABELS_SWITCH && MEDADMIN_NAME_MATCH_SWITCH)
  x <- data.frame(ID = c("a", "a", "b", "c"), treatment_date = D, ENCOUNTERID = NA_character_,
                  triggering_code = c("NAME:Nivolumab", "NAME:Doxorubicin", "J9000", "NAME:Brentuximab Vedotin"),
                  stringsAsFactors = FALSE)
  s <- split_own_label_name_rows(x)
  expect_equal(nrow(s$moved), 2L)
  expect_equal(sort(s$moved$ID), c("a", "c"))
  expect_equal(nrow(s$keep), 2L)
  expect_equal(nrow(s$keep) + nrow(s$moved), nrow(x))
  expect_equal(own_label_of_name_code(c("NAME:Nivolumab", "J9000", NA, "NAME:Doxorubicin")),
               c(NIVOLUMAB_LABEL, NA, NA, NA))
})

test_that("backup guard: only rows this fix makes (NAME: on a row not typed Chemotherapy) mark a file as post-fix", {
  pre  <- data.frame(treatment_type = c("Chemotherapy", "Chemotherapy", "Immunotherapy", "Death"),
                     triggering_code = c("NAME:Nivolumab", "J9000", "J9999", NA), stringsAsFactors = FALSE)
  post <- rbind(pre, data.frame(treatment_type = NIVOLUMAB_LABEL, triggering_code = "NAME:Nivolumab", stringsAsFactors = FALSE),
                data.frame(treatment_type = "Immunotherapy", triggering_code = "NAME:Rituximab", stringsAsFactors = FALSE))
  expect_equal(detail_shows_name_first_fix(pre), 0L)
  expect_equal(detail_shows_name_first_fix(post), 2L)
  f <- tempfile(fileext = ".csv"); on.exit(unlink(f), add = TRUE)
  utils::write.csv(post, f, row.names = FALSE)
  expect_equal(detail_shows_name_first_fix(f), 2L)
})

test_that("split_own_label_name_rows is the identity with either switch off", {
  x <- data.frame(ID = "a", treatment_date = D, ENCOUNTERID = NA_character_, triggering_code = "NAME:Nivolumab", stringsAsFactors = FALSE)
  for (sw in c("MEDADMIN_NAME_MATCH_SWITCH", "DRUG_OWN_LABELS_SWITCH")) {
    old <- get(sw, envir = globalenv())
    assign(sw, FALSE, envir = globalenv())
    s <- split_own_label_name_rows(x)
    assign(sw, old, envir = globalenv())
    expect_equal(nrow(s$moved), 0L, info = sw)
    expect_equal(nrow(s$keep), 1L, info = sw)
  }
})
