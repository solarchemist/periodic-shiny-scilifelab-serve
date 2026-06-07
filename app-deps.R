# this is where you add packages you want to load
# this variable is then picked up by both app.R and the Dockerfile
# thus we can avoid specifying the package list more than once
pkg_deps <- c(
   "shiny",
   "here",
   "yaml",
   "dplyr",
   "tibble",
   "tidyr",
   "ggplot2",
   # https://wilkelab.org/ggtext
   "ggtext",
   "knitr",
   # stringr::str_trim
   "stringr"
)
