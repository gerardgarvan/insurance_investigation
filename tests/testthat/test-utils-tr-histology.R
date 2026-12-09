# Phase 217: TR histology classification. In-test vectors only (no study data).
# Original (pre-217) lists, typed here so a change to the reference file is caught.
ORIG_HL <- c("9650", "9651", "9652", "9653", "9654", "9655", "9659",
             "9661", "9662", "9663", "9664", "9665", "9667")
ORIG_NHL <- c("9590", "9591", "9596", "9597",
              "9670", "9671", "9673", "9678", "9679", "9680", "9684", "9687", "9688",
              "9689", "9690", "9691", "9695", "9698", "9699",
              "9700", "9701", "9702", "9705", "9708", "9709", "9714", "9716", "9717",
              "9718", "9719", "9725", "9727", "9728", "9729")

ref_file <- here::here("reference", "tr_histology_categories.csv")
ref <- if (file.exists(ref_file)) utils::read.csv(ref_file, colClasses = "character") else NULL

# small synthetic reference for logic tests
sref <- data.frame(hist4 = c("9650", "9657", "9667", "9680", "9700"),
                   category_old = c("HL", "other", "HL", "NHL", "NHL"),
                   category_new = c("HL", "HL", "HL", "NHL", "NHL"), stringsAsFactors = FALSE)

test_that("reference file keeps the pre-217 lists and adds only 9657 as HL", {
  skip_if(is.null(ref), "reference file missing")
  expect_false(anyDuplicated(ref$hist4) > 0)
  expect_setequal(ref$hist4[ref$category_old == "HL"], ORIG_HL)
  expect_setequal(ref$hist4[ref$category_old == "NHL"], ORIG_NHL)
  expect_setequal(ref$hist4[ref$category_new == "HL"], c(ORIG_HL, "9657"))
  expect_setequal(ref$hist4[ref$category_new == "NHL"], ORIG_NHL)
})

test_that("normalizer handles five-digit, four-digit, blank, slash and invalid codes", {
  n <- normalize_tr_histology_code(c("96503", "9650", "", NA, " 96573 ", "9650/3", "9650.0", "96", "abcde", "965031"))
  expect_equal(n$code_shape, c("5digit", "4digit", "blank", "blank", "5digit", "5digit", "4digit",
                               "invalid", "invalid", "invalid"))
  expect_equal(n$hist4, c("9650", "9650", NA, NA, "9657", "9650", "9650", NA, NA, NA))
  expect_equal(n$behavior, c("3", NA, NA, NA, "3", "3", NA, NA, NA, NA))
})

test_that("96573 is HL under the new list and not under the old list (TR-01)", {
  expect_equal(classify_tr_histology("96573", sref)$category, "HL")
  expect_equal(classify_tr_histology("96573", sref, "category_old")$category, "other")
  expect_equal(classify_tr_histology("9657", sref)$category, "HL")
})

test_that("classification: HL, NHL, other, and NA for blank/invalid", {
  cl <- classify_tr_histology(c("96503", "9680", "96803", "81403", "", NA, "zz"), sref)
  expect_equal(cl$category, c("HL", "NHL", "NHL", "other", NA, NA, NA))
})

test_that("Hodgkin range 9650-9667: unlisted codes are flagged, listed ones are not", {
  codes <- c("96503", "96573", "96583", "96603", "96663", "96683", "96493", "81403")
  cl <- classify_tr_histology(codes, sref, "category_old")
  # old list: 9650 listed; 9657, 9658, 9660, 9666 in range but unlisted
  expect_equal(cl$in_hodgkin_range, c(TRUE, TRUE, TRUE, TRUE, TRUE, FALSE, FALSE, FALSE))
  expect_equal(cl$range_unlisted,   c(FALSE, TRUE, TRUE, TRUE, TRUE, FALSE, FALSE, FALSE))
  cl2 <- classify_tr_histology("96573", sref)           # new list: 9657 listed
  expect_false(cl2$range_unlisted)
})

test_that("lymphoid_unlisted flags 9590-9999 codes in neither list", {
  cl <- classify_tr_histology(c("97303", "96803", "81403", "9731", "95893"), sref)
  expect_equal(cl$lymphoid_unlisted, c(TRUE, FALSE, FALSE, TRUE, FALSE))
})

test_that("duplicate reference codes stop", {
  bad <- rbind(sref, sref[1, ])
  expect_error(classify_tr_histology("96503", bad), "duplicate")
})

test_that("flags: present/HL/NHL per patient, blank rows keep patient present", {
  long <- data.frame(ID = c("a", "a", "b", "c", "c", "d"),
                     raw_code = c("96503", "9680", "96573", "81403", "", ""),
                     stringsAsFactors = FALSE)
  f <- tr_flags_from_codes(long, hl_codes = c("9650", "9657"), nhl_codes = "9680")
  f <- f[order(f$ID), ]
  expect_equal(f$ID, c("a", "b", "c", "d"))
  expect_equal(f$tr_hl_dx,  c(TRUE, TRUE, FALSE, FALSE))     # a: 9650; b: 9657 (96573)
  expect_equal(f$tr_nhl_dx, c(TRUE, FALSE, FALSE, FALSE))
  expect_true(all(f$tr_present))
  # old list: b is not HL
  fo <- tr_flags_from_codes(long, hl_codes = "9650", nhl_codes = "9680")
  expect_false(fo$tr_hl_dx[fo$ID == "b"])
})

test_that("crosstab before/after moves 96573-only patients from neither to HL only", {
  long <- data.frame(ID = c("a", "b", "c"), raw_code = c("96503", "96573", "81403"),
                     stringsAsFactors = FALSE)
  before <- am_tr_crosstab(tr_flags_from_codes(long, "9650", "9680"))
  after  <- am_tr_crosstab(tr_flags_from_codes(long, c("9650", "9657"), "9680"))
  cell <- function(x, h, n) sum(x$n[x$`TR HL` == h & x$`TR NHL` == n])
  expect_equal(cell(before, "TRUE", "FALSE"), 1L); expect_equal(cell(before, "FALSE", "FALSE"), 2L)
  expect_equal(cell(after,  "TRUE", "FALSE"), 2L); expect_equal(cell(after,  "FALSE", "FALSE"), 1L)
})

# In-test rows in the real sitetype.icdo3.d20220429 format: Histology = 3-digit group code,
# Histology/Behavior = text "9650/3", rows repeat per Site.recode.
st <- data.frame(
  Site.recode = c("C81", "C77", "C81", "C81", "C34", "C34", "C81"),
  Site.Description = c("Lymph nodes", "Nodes", "Lymph nodes", "Lymph nodes", "Lung", "Lung", "Lymph nodes"),
  Histology = c(965, 965, 965, 965, 814, 814, 966),
  Histology.Description = c("Hodgkin lymphoma, group", "Hodgkin lymphoma, group", "Hodgkin lymphoma, group",
                            "Hodgkin lymphoma, group", "Adenocarcinoma, group", "Adenocarcinoma, group",
                            "Hodgkin lymphoma, group"),
  `Histology/Behavior` = c("9650/3", "9650/3", "9657/3", "9657/3", "8140/3", "8140/3", "9667/3"),
  `Histology/Behavior.Description` = c("Hodgkin lymphoma, NOS", "Hodgkin lymphoma, NOS",
                                       "Hodgkin lymphoma, lymphocytic depletion", "Hodgkin lymphoma, lymphocytic depletion",
                                       "Adeno NOS", "Adeno NOS", "Hodgkin lymphoma, NOS (9667)"),
  check.names = FALSE, stringsAsFactors = FALSE)
SC <- list(grp3 = "Histology", desc3 = "Histology.Description",
           key5 = "Histology/Behavior", desc5 = "Histology/Behavior.Description",
           site = "Site.recode", site_desc = "Site.Description")
lk <- prep_sitetype_lookup(st, SC)

test_that("sitetype key comes from Histology/Behavior: slash removed, one description per key", {
  expect_equal(nrow(lk$l5), 4L)
  expect_setequal(lk$l5$hist4, c("8140", "9650", "9657", "9667"))
  expect_equal(nrow(lk$l4), 4L)
  expect_equal(nrow(lk$l3), 3L)
  expect_equal(lk$l3$desc3[lk$l3$grp3 == "965"], "Hodgkin lymphoma, group")
  expect_gt(nrow(lk$sites), 0L)
  expect_setequal(lk$sites$site_recode[lk$sites$hist4 == "9650"], c("C81", "C77"))
  d <- describe_with_sitetype(c("96573", "9657", "96503", "99999", "96543", "96593", "96693", ""), lk)
  expect_equal(d$sitetype_match, c("5digit", "4digit", "5digit", "none", "group3", "group3", "group3", "none"))
  expect_equal(d$sitetype_desc4[1:2], rep("Hodgkin lymphoma, lymphocytic depletion", 2))
  expect_equal(d$sitetype_desc3[6], "Hodgkin lymphoma, group")
})

test_that("Hodgkin range 9650-9667 is found in sitetype", {
  pats <- data.frame(hist4 = "9650", n_patients = 20L)
  rt <- hodgkin_range_table(lk, sref, pats)
  found <- rt$hist4[rt$in_sitetype]
  expect_setequal(found, c("9650", "9657", "9667"))
  expect_true(all(found >= "9650" & found <= "9667"))
})

test_that("coverage assertion fails below half and passes at half or more", {
  expect_error(assert_sitetype_coverage(c("9650", "1111", "2222", "3333"), lk), "matches 1 of 4")
  expect_error(assert_sitetype_coverage(character(0), lk), "0 of 0")
  expect_equal(assert_sitetype_coverage(c("9650", "9657", "1111", "2222"), lk)$n_matched, 2L)
})

test_that("the old failure (key column unusable) matches nothing and is caught", {
  bad <- st; bad$`Histology/Behavior` <- NA_character_
  lk_bad <- prep_sitetype_lookup(bad, SC)
  expect_equal(nrow(lk_bad$l4), 0L)
  expect_error(assert_sitetype_coverage(c("9650", "9657"), lk_bad), "matches 0 of 2")
})

test_that("complementary disclosure masks small before/after differences", {
  m <- "suppressed (change <11)"
  out <- disclose_after_counts(c(710L, 129L, 11L, 152L), c(712L, 127L, 11L, 152L))
  expect_equal(out, c(m, m, "11", "152"))
  o2 <- disclose_after_counts(c(300L, 200L, 100L), c(302L, 150L, 148L))
  expect_equal(o2[1], m)
  expect_equal(sum(o2 == m), 2L)
  expect_equal(disclose_after_counts(c(50L, 20L), c(30L, 5L)), c("30", "<11"))
})

test_that("missing sitetype columns stop with the available names", {
  expect_error(prep_sitetype_lookup(st[, 1:2], SC), "lacks columns")
})

test_that("range table lists all 18 codes; proposals exclude listed HL and non-Hodgkin", {
  pats <- data.frame(hist4 = c("9650", "9657"), n_patients = c(30L, 5L))
  rt <- hodgkin_range_table(lk, sref, pats)
  expect_equal(nrow(rt), 18L)
  expect_equal(rt$hist4[1], "9650"); expect_equal(rt$hist4[18], "9667")
  expect_equal(rt$n_patients[rt$hist4 == "9657"], 5L)
  expect_equal(rt$n_patients[rt$hist4 == "9660"], 0L)
  expect_false(rt$in_sitetype[rt$hist4 == "9660"])
  # with the old reference, 9657 is present in sitetype, says Hodgkin, and is not HL
  rt_old <- hodgkin_range_table(lk, sref, pats, "category_old")
  expect_equal(propose_hodgkin_range_additions(rt_old), "9657")
  expect_equal(length(propose_hodgkin_range_additions(rt)), 0L)
  rt$sitetype_desc4[rt$hist4 == "9657"] <- "Non-Hodgkin lymphoma, NOS"
  rt$category_in_ref[rt$hist4 == "9657"] <- "other"
  expect_equal(length(propose_hodgkin_range_additions(rt)), 0L)
})

test_that("mapped diagnosis frequency suppresses 1-10 and labels blank / unmapped codes", {
  ids <- c(paste0("p", 1:12), "q1", "q2", "q3")
  df <- data.frame(ID = ids,
                   raw_code = c(rep("81403", 12), "", "99999", "zz"), stringsAsFactors = FALSE)
  fr <- mapped_diagnosis_frequency(df, lk)
  expect_equal(fr$n_patients[fr$mapped_diagnosis == "Adeno NOS"], "12")
  expect_equal(fr$n_patients[fr$mapped_diagnosis == "(blank code)"], "<11")
  expect_equal(fr$n_patients[fr$mapped_diagnosis == "(not in sitetype)"], "<11")
  fg <- mapped_diagnosis_frequency(data.frame(ID = "g1", raw_code = "96593", stringsAsFactors = FALSE), lk)
  expect_equal(fg$mapped_diagnosis, "Hodgkin lymphoma, group [group]")
  expect_equal(fr$n_patients[fr$mapped_diagnosis == "(unrecognised code format)"], "<11")
  expect_equal(sum(fr$n_patients_raw), 15L)
})
