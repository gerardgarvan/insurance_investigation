# Phase 218.1: tests for R/utils/utils_dob_discrepancy.R (synthetic data only)
source(file.path(here::here(), "R", "utils", "utils_age_masking.R"), local = TRUE)
source(file.path(here::here(), "R", "utils", "utils_dob_discrepancy.R"), local = TRUE)

# TR2 BDATE is a birth year read as a day count from 1899-12-30: year 1950 -> 1899-12-30 + 1950 days
bd <- function(y) as.Date("1899-12-30") + y
mk <- function() dobd_entries(rbind(
  data.frame(ID = c("a", "a", "b", "c", "d", "e", "f"), dob_source = "DEMOGRAPHIC",
             value = as.Date(c("1950-03-04", "1950-03-04", "1900-01-01", "1960-01-01", "1970-05-05", "1980-01-01", "1990-01-01"))),
  data.frame(ID = c("a", "b", "c", "d", "e"), dob_source = "TUMOR_REGISTRY1",
             value = as.Date(c("1950-03-05", "1940-01-01", "1962-01-01", "1970-05-05", "1980-12-31"))),
  data.frame(ID = c("a", "c", "d", "f"), dob_source = "TUMOR_REGISTRY2", value = bd(c(1950, 1900, 1971, 1995))),
  data.frame(ID = c("a", "a"), dob_source = "TUMOR_REGISTRY3", value = as.Date(c("1950-03-04", "1951-03-04")))))

test_that("entries: masked values, year-only TR2, TR3 auto, duplicate DEMOGRAPHIC row dropped, multi values kept", {
  e <- mk()
  expect_equal(sum(e$ID == "a" & e$dob_source == "DEMOGRAPHIC"), 1L)
  expect_equal(e$value_type[e$ID == "b" & e$dob_source == "DEMOGRAPHIC"], "masked")
  expect_equal(e$value_type[e$ID == "a" & e$dob_source == "TUMOR_REGISTRY2"], "year only")
  expect_equal(e$dob_year[e$ID == "a" & e$dob_source == "TUMOR_REGISTRY2"], 1950L)
  expect_equal(e$value_type[e$ID == "c" & e$dob_source == "TUMOR_REGISTRY2"], "masked")   # recovered 1900
  expect_true(is.na(e$dob_year[e$ID == "c" & e$dob_source == "TUMOR_REGISTRY2"]))
  # TR3 stored dates in 1950/1951 are real dates in auto mode; two distinct values kept
  expect_equal(sum(e$ID == "a" & e$dob_source == "TUMOR_REGISTRY3" & e$value_type == "full date"), 2L)
  # a TR3 value stored in 1905 is a day-count birth year
  e3 <- dobd_entries(data.frame(ID = "z", dob_source = "TUMOR_REGISTRY3", value = bd(1944)))
  expect_equal(c(e3$value_type, e3$dob_year), c("year only", "1944"))
})

test_that("pairs and flags: three levels, masked never compared, year-only vs full date", {
  e <- mk(); p <- dobd_pairs(e); f <- dobd_patient_flags(p)
  g <- function(id) f[f$ID == id, ]
  expect_true(g("a")$dob_diff_any && g("a")$birth_year_diff && !g("a")$birth_year_diff_gt1)  # 03-04 vs 03-05; TR3 1951
  expect_false(g("a")$p218_conflict)
  expect_false("b" %in% f$ID)                       # masked DEMOGRAPHIC, only one unmasked source left
  expect_true(g("c")$birth_year_diff_gt1 && g("c")$max_year_diff == 2L)   # 1960 vs 1962; TR2 masked is skipped
  expect_equal(g("d")$max_year_diff, 1L)            # 1970 vs TR2 year 1971
  expect_false(g("d")$birth_year_diff_gt1)
  expect_false(g("d")$dob_diff_any)                 # full vs year-only: no full-date difference
  expect_true(g("e")$dob_diff_any && !g("e")$birth_year_diff)   # same year, different dates
  expect_true(g("f")$p218_conflict)                 # 1990 vs TR2 1995
})

test_that("birth_year_diff_gt1 DEMOGRAPHIC vs TR1/TR2 equals the Phase 218 helper", {
  e <- mk(); f <- dobd_patient_flags(dobd_pairs(e))
  d <- data.frame(ID = c("a", "b", "c", "d", "e", "f"),
                  dob = as.Date(c("1950-03-04", "1900-01-01", "1960-01-01", "1970-05-05", "1980-01-01", "1990-01-01")))
  t1 <- data.frame(ID = c("a", "b", "c", "d", "e"), dob = as.Date(c("1950-03-05", "1940-01-01", "1962-01-01", "1970-05-05", "1980-12-31")))
  t2 <- data.frame(ID = c("a", "c", "d", "f"), dob = bd(c(1950, 1900, 1971, 1995)))
  rec <- rbind(age_tr_demo_dob_records(t1$ID, rep("TUMOR_REGISTRY1", 5), t1$dob, d$ID, d$dob),
               age_tr_demo_dob_records(t2$ID, rep("TUMOR_REGISTRY2", 4), t2$dob, d$ID, d$dob))
  expect_setequal(age_tr_demo_dob_conflict_ids(rec), f$ID[f$p218_conflict])
})

test_that("negative age: date compare, year compare for year-only, masked excluded, registry age < 0", {
  e <- mk()
  dx <- data.frame(ID = c("a", "d", "b", "e"), dx_kind = DOBD_DX_KINDS[3], dx_source = "DIAGNOSIS",
                   dx_date = as.Date(c("1950-03-04", "1970-12-31", "1930-01-01", "1980-06-06")))
  n <- dobd_negative_rows(e, dx, data.frame(ID = c("x", "y", "z"), table = "TUMOR_REGISTRY2", age = c(-3, 999, 200)))
  # a: dx 1950-03-04 equals DEMOGRAPHIC dob (not before) but before TR3 1951-03-04
  expect_true(any(n$ID == "a" & n$dob_source == "TUMOR_REGISTRY3"))
  expect_false(any(n$ID == "a" & n$dob_source == "DEMOGRAPHIC"))
  # d: year-only TR2 1971 > dx year 1970 -> negative; DEMOGRAPHIC 1970-05-05 < dx 1970-12-31 -> fine
  expect_true(any(n$ID == "d" & n$dob_source == "TUMOR_REGISTRY2"))
  expect_false(any(n$ID == "d" & n$dob_source == "DEMOGRAPHIC"))
  # b: masked DEMOGRAPHIC gives no negative even for a 1930 date; TR1 1940 does
  expect_false(any(n$ID == "b" & n$dob_source == "DEMOGRAPHIC"))
  expect_true(any(n$ID == "b" & n$dob_source == "TUMOR_REGISTRY1"))
  expect_equal(n$ID[n$dx_kind == DOBD_REG_AGE_KIND], "x")   # 999 missing, 200 recorded: not negative
})

test_that("aggregate: <11 display, totals always print, no number 1-10 in any displayed cell", {
  ids <- sprintf("p%03d", 1:40)
  ent <- dobd_entries(rbind(
    data.frame(ID = ids, dob_source = "DEMOGRAPHIC", value = as.Date("1950-01-01")),
    data.frame(ID = ids[1:25], dob_source = "TUMOR_REGISTRY1",
               value = as.Date("1950-01-01") + c(rep(0, 15), rep(366, 4), rep(3 * 366, 6)))))
  p <- dobd_pairs(ent); f <- dobd_patient_flags(p)
  a <- dobd_aggregate(ent, p, f, dobd_negative_rows(ent, data.frame(ID = character(), dx_kind = character(),
        dx_source = character(), dx_date = as.Date(character()))), ids, ids[1:20])
  allv <- unlist(lapply(a, function(t) unlist(t[setdiff(names(t), "row")])))
  expect_false(any(grepl("^([1-9]|10)$", allv)))
  d <- a$year_diff_distribution
  expect_equal(d$`All patients`[d$row == "0 | all patients with a pair"], "15")
  expect_equal(d$`All patients`[d$row == "1 | all patients with a pair"], "<11")
  expect_equal(a$sources$`All patients`[a$sources$row == "Patients with DEMOGRAPHIC value (any, incl. masked)"], "40")
})

test_that("dobd_min_by_id: earliest date and tied tables", {
  m <- dobd_min_by_id(c("a", "a", "b"), as.Date(c("2010-01-01", "2010-01-01", "2011-01-01")),
                      c("T1", "T2", "T3"), c("a", "b", "c"))
  expect_equal(m$label, c("T1; T2", "T3", ""))
  expect_true(is.na(m$date[3]))
})

# ---- am_H2: DOB_long with data-partner SOURCE -----------------------------------------------------------
test_that("DOB_long source: present, missing column for one table, same DOB under two SOURCE values, sort order", {
  raw <- rbind(
    data.frame(ID = c("b", "a"), dob_source = "DEMOGRAPHIC", value = as.Date(c("1960-01-01", "1950-03-04")),
               source = c("FLM", "UFH"), stringsAsFactors = FALSE),
    data.frame(ID = c("a", "a", "a"), dob_source = "TUMOR_REGISTRY1",
               value = as.Date(c("1950-03-04", "1950-03-04", "1950-03-05")),
               source = c("UFH", "ORH", ""), stringsAsFactors = FALSE),
    data.frame(ID = "a", dob_source = "TUMOR_REGISTRY3", value = as.Date("1951-03-04"), source = NA_character_))
  l <- dobd_long_with_source(raw)
  expect_equal(names(l), c("ID", "dob_source", "source", "dob_value", "value_type"))
  expect_equal(l$source[l$ID == "b"], "FLM")
  # same DOB under two SOURCE values = two rows; blank SOURCE = NA, not ""
  t1 <- l[l$ID == "a" & l$dob_source == "TUMOR_REGISTRY1", ]
  expect_equal(sum(t1$dob_value == "1950-03-04"), 2L)
  expect_setequal(t1$source[t1$dob_value == "1950-03-04"], c("UFH", "ORH"))
  expect_true(is.na(t1$source[t1$dob_value == "1950-03-05"]))
  expect_false(any(l$source == "", na.rm = TRUE))
  # sort: ID, dob_source fixed order, source, dob_value (NA source last)
  expect_equal(l$ID, c("a", "a", "a", "a", "a", "b"))
  expect_equal(l$dob_source[1:5], c("DEMOGRAPHIC", rep("TUMOR_REGISTRY1", 3), "TUMOR_REGISTRY3"))
  expect_equal(t1$source, c("ORH", "UFH", NA))
  # a table with no SOURCE column: source NA for every row
  nos <- dobd_long_with_source(data.frame(ID = "z", dob_source = "TUMOR_REGISTRY2", value = bd(1950)))
  expect_true(all(is.na(nos$source)) && nrow(nos) == 1L)
  # distinct (ID, dob_source, dob_value) count is unchanged by SOURCE
  e <- dobd_entries(raw[c("ID", "dob_source", "value")])
  expect_silent(dobd_check_long_rows(l, e))
  expect_error(dobd_check_long_rows(l[-1, ], e), "changed by adding SOURCE")
})

test_that("dobd_source_counts: 1-10 shown as <11 with complementary suppression, total prints", {
  long <- data.frame(ID = as.character(1:25), dob_source = "DEMOGRAPHIC",
                     source = c(rep("FLM", 12), rep("UFH", 3), rep("ORH", 10)), stringsAsFactors = FALSE)
  long <- rbind(long, data.frame(ID = c("x", "y"), dob_source = "TUMOR_REGISTRY1", source = NA_character_))
  s <- dobd_source_counts(long)
  d <- s[s$dob_source == "DEMOGRAPHIC", ]
  expect_equal(d$rows[d$source == "All SOURCE values"], "25")
  expect_equal(d$rows[d$source == "UFH"], "<11")
  expect_equal(d$rows[d$source == "ORH"], "<11")      # 3 and 10 both hidden
  expect_equal(d$rows[d$source == "FLM"], "12")
  t <- s[s$dob_source == "TUMOR_REGISTRY1", ]
  expect_equal(t$source, c("(missing)", "All SOURCE values")); expect_equal(t$rows, c("<11", "<11"))
})
