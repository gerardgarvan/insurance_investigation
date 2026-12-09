# ==============================================================================
# utils_complementary_suppression.R -- small-cell display helpers with complementary suppression
# ==============================================================================
# Pure functions, auto-sourced by R/00_config.R. Display only: they never change a count.
# Rule 1 (cell): 1-10 -> "<11".
# Rule 2 (close totals): when two totals that describe related sets differ by 1-10, the second one
#   is shown "<11" too, because (first - second) would otherwise reveal the masked difference.
# Rule 3 (cells of one group): when exactly one cell of a group is masked and the group total is
#   shown, the smallest other positive cell is masked as well.

#' Display one count: NA -> "", 1-10 -> "<11", otherwise with thousands separator.
supp_cell <- function(n) {
  n <- as.numeric(n)
  ifelse(is.na(n), "", ifelse(n >= 1 & n <= 10, "<11", formatC(n, format = "d", big.mark = ",")))
}

#' Display a vector of related totals. The first element is the reference. Element i is shown "<11"
#' when it is itself 1-10, or when it differs by 1-10 from any earlier element (shown or not).
#' A total of 0 is never masked by rule 2 (it carries no small cell).
#' @param n numeric vector of related totals, in reporting order
#' @return character vector, same length
suppress_close_totals <- function(n) {
  n <- as.numeric(n)
  out <- supp_cell(n)
  for (i in seq_along(n)) {
    if (i == 1L || is.na(n[i]) || n[i] == 0) next
    prev <- n[seq_len(i - 1L)]
    d <- abs(n[i] - prev[!is.na(prev)])
    if (any(d >= 1 & d <= 10)) out[i] <- "<11"
  }
  out
}

#' Display the cells of one group (e.g. year bands that add up to a shown total). When exactly one
#' cell is 1-10, the smallest other positive cell is also masked.
suppress_cells_complementary <- function(n) {
  n <- as.numeric(n)
  out <- supp_cell(n)
  small <- !is.na(n) & n >= 1 & n <= 10
  if (sum(small) == 1L) {
    cand <- which(!small & !is.na(n) & n > 0)
    if (length(cand) > 0L) out[cand[which.min(n[cand])]] <- "<11"
  }
  out
}
