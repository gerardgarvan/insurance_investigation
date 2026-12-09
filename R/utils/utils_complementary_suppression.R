# ==============================================================================
# utils_complementary_suppression.R -- small-cell display helpers with complementary suppression
# ==============================================================================
# Pure functions, auto-sourced by R/00_config.R. Display only: they never change a count.
# Rule 1 (small cell): a count of 1-10 prints "<11".
# Rule 2 (complementary): a value hidden only so that a small count cannot be derived prints the word
#   "suppressed", never "<11". It applies only inside the group where the small cell lives:
#   in a table, a row or column with exactly one hidden cell also hides its next-smallest positive cell.
# Rule 3 (totals): overall totals and row/column totals of 11 or more always print. A small cell
#   elsewhere never masks a total.
# Exception to rule 3: a total that is a derived value (include total - removed = exclude total) is hidden
#   as "suppressed" when the removed count is 1-10 and the other total is shown (suppress_derived_total).

SUPP_WORD <- "suppressed"

#' Display one count: NA -> "", 1-10 -> "<11", otherwise with thousands separator.
supp_cell <- function(n) {
  n <- as.numeric(n)
  ifelse(is.na(n), "", ifelse(n >= 1 & n <= 10, "<11", formatC(n, format = "d", big.mark = ",")))
}

#' Display a total that equals (a shown total) minus (a small count). When the small count is 1-10
#' and the total is 11 or more, the total would reveal it, so it is shown as "suppressed".
#' A total of 1-10 is "<11". Otherwise the total prints.
#' @param n the derived total; @param hidden_n the count removed to get it (vector-recycled)
suppress_derived_total <- function(n, hidden_n) {
  n <- as.numeric(n); hidden_n <- as.numeric(hidden_n)
  out <- supp_cell(n)
  derived <- !is.na(n) & n > 10 & !is.na(hidden_n) & hidden_n >= 1 & hidden_n <= 10
  out[derived] <- SUPP_WORD
  out
}

#' Complementary suppression over a numeric matrix of cells (rows x columns). Totals are not in the
#' matrix and are never touched. Cells of 1-10 print "<11". Any row or column with exactly one hidden
#' cell also hides its smallest other positive cell, printed "suppressed"; repeated until stable.
#' @return character matrix, same dimensions and dimnames
suppress_table_complementary <- function(m) {
  m <- as.matrix(m); storage.mode(m) <- "double"
  small <- !is.na(m) & m >= 1 & m <= 10
  comp <- matrix(FALSE, nrow(m), ncol(m))
  hide_one <- function(vals, hid) {
    if (sum(hid) != 1L) return(NA_integer_)
    cand <- which(!hid & !is.na(vals) & vals > 0)
    if (length(cand) == 0L) return(NA_integer_)
    cand[which.min(vals[cand])]
  }
  repeat {
    changed <- FALSE
    for (i in seq_len(nrow(m))) {
      p <- hide_one(m[i, ], small[i, ] | comp[i, ])
      if (!is.na(p)) { comp[i, p] <- TRUE; changed <- TRUE }
    }
    for (j in seq_len(ncol(m))) {
      p <- hide_one(m[, j], small[, j] | comp[, j])
      if (!is.na(p)) { comp[p, j] <- TRUE; changed <- TRUE }
    }
    if (!changed) break
  }
  out <- matrix(supp_cell(m), nrow(m), ncol(m), dimnames = dimnames(m))
  out[comp] <- SUPP_WORD
  out
}

#' Complementary suppression for the cells of one group (one row of a table): when exactly one cell
#' is 1-10, the smallest other positive cell prints "suppressed". The group total is not an argument
#' and always prints.
suppress_cells_complementary <- function(n) {
  if (length(n) == 0L) return(character(0))
  as.vector(suppress_table_complementary(matrix(as.numeric(n), nrow = 1L)))
}
