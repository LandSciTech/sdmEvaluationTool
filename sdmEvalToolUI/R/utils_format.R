#' Prettify IDs as labels
#'
#' Underscores become spaces, 'id' is removed from the end, label is made title
#' case.
#'
#' @param x Character. Id to make pretty
#'
#' @returns Pretty text
#'
#' @noRd
#' @examples
#' fmt_pretty("model_id")
#' fmt_pretty("deployment_id")
#' fmt_pretty("species_id")
#' fmt_pretty("observations")
#' fmt_pretty("model_fit")

fmt_pretty <- function(x) {
  x |>
    stringr::str_replace_all("_|-", " ") |>
    stringr::str_remove_all("\\b ?id\\b") |>
    stringr::str_to_title()
}

#' Format species display names
#'
#' @param df Data frame to format. Must contain at least species name in French
#' or English as well as scientific name.
#'
#' @returns Formatted species display names.
#'
#' @export
fmt_species <- function(df) {
  df |>
    dplyr::mutate(
      # fmt: skip
      species_display = paste0(
        .data[[paste0(lang(), "_name")]],
        " (", .data$scientific_name, ")"
      ),
      species_display = dplyr::if_else(
        is.na(.data$species_id) | .data$species_id == "ALL",
        "Model",
        .data$species_display
      )
    )
}


#' Format time nicely for humans
#'
#' @param time POSIXct time
#'
#' @returns Character. Nicely formated date
#'
#' @export
#' @examples
#' fmt_time(Sys.time())
#' fmt_time(as.POSIXct("2026-02-01 16:02"))
fmt_time <- function(time) {
  time |>
    format("%a, %b %d %Y<br>%I:%M %p") |>
    stringr::str_remove_all("(?<=(\\s|<br>))0")
}

#' Create reactable `colDef()`s by column type
#'
#' Numeric get 3 digits by default, integers 0.
#'
#' @param df Data frame to be made into reactable table
#'
#' @returns
#'
#' @noRd
#' @examples
#' m <- mtcars
#' reactable::reactable(m, columns = col_defs(m))
#'
#' m$cyl <- as.integer(m$cyl)
#' reactable::reactable(m, columns = col_defs(m))
#'
col_defs <- function(df, dig = 3) {
  purrr::map(df, \(x) {
    switch(
      class(x),
      numeric = reactable::colDef(format = reactable::colFormat(digits = dig)),
      integer = reactable::colDef(format = reactable::colFormat(digits = 0))
    )
  }) |>
    purrr::compact()
}
