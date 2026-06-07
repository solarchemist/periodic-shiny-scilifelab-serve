# loads pkg_deps
source("app-deps.R")
# https://stackoverflow.com/questions/8175912/load-multiple-packages-at-once
# load the packages
lapply(pkg_deps, require, character.only = TRUE)


# # since this is meant to be Dockerized, it is absolutely crucial to not depend
# # on outside folders, such as the renv cache mechanism which must be DISABLED
# # https://rstudio.github.io/renv/reference/isolate.html
# # When setting up the renv you should issue: renv::isolate()
# # The option below should ensure that *future* invocations of renv::install etc.
# # never symlink to the cache, but copy their files instead
# options(renv.config.cache.symlinks = FALSE)
# # or just disable renv cache altogether
# settings$use.cache(FALSE)


### SOURCE DATA
# vi ugår från YAML filen (som vi avser fetcha från KTH-DR i framtida iteration)
yaml_path <- here("sources/periodicdata.yml")


### ELEMENTAL PROPERTIES
# for the time being only allow exploration of the following elemental properties
# (we set limits to make the code easier to write, easier to test)
# TESTING: for now, only allow continuous properties
property_names_allowed <- c(
   "Melting_Point",
   "Boiling_Point",
   "Density",
   "Heat_of_Fusion",
   "Heat_of_Vapourization",
   "Thermal_Conductivity",
   "Density_Liquid",
   "Molar_Volume",
   "Electronegativity",
   "Electron_Affinity",
   "Electrical_Conductivity",
   "Percent_in_Universe",
   "Percent_in_Sun",
   "Percent_in_Meteorites",
   "Percent_in_Earths_Crust",
   "Percent_in_Oceans",
   "Percent_in_Humans",
   "Atomic_Radius",
   "Covalent_Radius",
   "Half_Life",
   "Production_2010",
   "Price_2010"
   # "Block",
   # "Electrical_Type",
   # "Magnetic_Type",
   # "XKCD_Four_Elements",
   # "Natural_Occurrence"
)
# always-included property names
default_columns <- c("Symbol", "Name", "Atomic_Number", "Conventional_Atomic_Weight", "Group", "Period", "Series")

# adjusted vertical position for lanthanide period
lanthanoids.vpos <- 8.5
# adjusted vertical position for actinide period
actinoids.vpos <- 9.5


### DATA
# compare this approach with periodicdata.Rmd vignette in periodicdata package
pd_yaml <- yaml::read_yaml(file = yaml_path)
pdl_fields <- c("title", "title_symbol", "unit", "description", "footnote", "value")
pdl <- setNames(vector("list", length = length(pd_yaml)), names(pd_yaml))
# The "note" field cannot be expected to have the same number of rows as "value"
pdl_note <- setNames(vector("list", length = length(pd_yaml)), names(pd_yaml))
for (p in 1:length(pd_yaml)) {
   pdl[[p]] <-
      pd_yaml[[p]][names(pd_yaml[[p]]) %in% pdl_fields] %>%
      tibble::as_tibble() %>%
      # https://tidyr.tidyverse.org/reference/unnest_longer.html
      tidyr::unnest_longer(col = value, indices_to = "Symbol") %>%
      # note that this "value" column automatically gets an attribute "names"
      # which is redundant since we have the "symbol" column. Get rid of it.
      # To drop attributes from all columns at once: mutate(across(everything(), as.vector))
      mutate(value = as.vector(value))
   # now let's take care of the "note" field
   if (any(names(pd_yaml[[p]]) %in% c("note"))) {
      pdl_note[[p]] <-
         pd_yaml[[p]][names(pd_yaml[[p]]) %in% c("note")] %>%
         tibble::as_tibble() %>%
         tidyr::unnest_longer(col = note, indices_to = "Symbol")
      # now we can easily put "note" into place in each tibble
      # by joining by "symbol" we ensure that each note goes on the correct element's row
      pdl[[p]] <- left_join(pdl[[p]], pdl_note[[p]], by = "Symbol")
   }
}
# I will not handle the "reference" field at this time
# join `value` from all elemental properties into a wide-form tibble
pdt <- tibble(Symbol = pdl$Symbol$value)
for (p in which(names(pdl) != "Symbol")) {
   pdt <- left_join(
      x = pdt,
      y = pdl[[p]] |>
         # discard all columns except $value
         select(value, Symbol) |>
         # value in column $title should be set as new name for column $value.
         # Turns out it is doable, but note the unusual syntax !! :=
         # https://stackoverflow.com/questions/45472480/how-to-rename-a-column-to-a-variable-name-in-a-tidyverse-way
         dplyr::rename(!!names(pdl)[p] := value),
      by = "Symbol")
}
pdt %<>%
   # adjust vertical position for La and Ac periods *before* changing type to character
   # https://stackoverflow.com/questions/22337394/dplyr-mutate-with-conditional-values
   mutate(Period = case_when(
      # Atomic_Number >= 57 & Atomic_Number <= 71 ~ lanthanides.vpos,
      Series == "Lanthanide" ~ lanthanoids.vpos,
      # Atomic_Number >= 89 & Atomic_Number <= 103 ~ actinides.vpos,
      Series == "Actinide" ~ actinoids.vpos,
      TRUE ~ Period)) %>%
   mutate(Atomic_Number = as.character(Atomic_Number)) %>%
   # create two virtual elements as placeholders for the lanthanoids/lanthanoids labels
   tibble::add_row(
      Name = c("lanthanoids", "actinoids"),
      Group = c(3, 3),
      Period = c(6, 7),
      Atomic_Number = c("57-71", "89-103"),
      Series = c("Lanthanide", "Actinide"))


### METADATA
# at the moment it's enough to get title, symbol, and unit
yq_query_metadata <- paste(
   # "yq '.[] |= pick([\"title\", \"title_symbol\", \"description\", \"unit\"]) | ... comments=\"\"'",
   "yq '.[] |= pick([\"title\", \"title_symbol\", \"unit\"]) | ... comments=\"\"'",
   yaml_path)
metadata_tibble_long <-
   system(yq_query_metadata, intern = TRUE) %>%
   # yaml.load() returns a list
   yaml::yaml.load() %>%
   # transform the list into a tibble with column "property" containing the column name
   # and column "text" which contains everything else (nested column)
   tibble::tibble(property = names(.), text = .) %>%
   # transform the nested column into two columns, "type" and "text"
   unnest_longer(col = text, indices_to = "type") %>%
   # better to have a determined order, in case we want to merge with other columns later
   arrange(property, type)
# convert metadata from long format to wide
metadata_tibble_wide <-
   metadata_tibble_long %>%
   # this gives the machine-readable property name in "property", and the human-readable
   # title in "title"
   tidyr::pivot_wider(names_from = type, values_from = text, values_fill = "") %>%
   select(property, title, sort(names(.)))
# determine the type of each column in DATA (discrete or continuous) and add that info
# to metadata tibble
metadata_tibble_wide <-
   pdt %>%
   lapply(typeof) %>%
   as_tibble() %>%
   pivot_longer(
      cols = everything(),
      names_to = "property",
      values_to = "typeof") %>%
   left_join(metadata_tibble_wide, by = "property") %>%
   filter(property %in% property_names_allowed)


# Vertical UI
ui <- fluidPage(
   titlePanel("Periodic table of the elements"),
   # https://shiny.posit.co/r/reference/shiny/latest/verticallayout.html
   verticalLayout(
      # plotOutput("periodicPlot", width = "900px", height = "525px"),
      plotOutput("periodicPlot", width = "1200px", height = "700px"),
      selectInput(
            "property_user_choice",
            "Select property",
            # we can use setNames to create named vector, which is what choices expects
            choices = setNames(metadata_tibble_wide$property, metadata_tibble_wide$title)
         )
   )
)


# Sidebar UI
# ui <- fluidPage(

#    # Application title
#    titlePanel("Periodic table of elements"),

#    # Sidebar with a drop-down menu
#    # https://shiny.posit.co/r/reference/shiny/latest/sidebarlayout.html
#    sidebarLayout(
#       sidebarPanel(
#          # nice list in a drop-down, but requires confirming selection with button
#          # https://stackoverflow.com/questions/61044496/how-to-create-a-simple-drop-down-menu-in-shiny
#          selectInput(
#             "property_user_choice",
#             "Select property",
#             # we can use setNames to create named vector, which is what choices expects
#             choices = setNames(metadata_tibble_wide$property, metadata_tibble_wide$title)
#          ),
#          width = 3
#       ),

#       # Show a plot of the generated distribution
#       mainPanel(
#          # you can specify width, for example plotOutput(..., width="600px")
#          # https://mastering-shiny.org/basic-ui.html#plots
#          # 400px high by default
#          # docs recommend setting "res=96" as that will match RStudio's default
#          # since my ggplot implementation of the periodic table is fragile with
#          # respect to plot dimension, let's set a static size, at least while testing
#          plotOutput("periodicPlot", width = "900px", height = "525px")
#       ),

#       position = "right",
#       # fluid = FALSE
#    )
# )


# Define server logic required to draw periodic table
server <- function(input, output, session) {

   # we need the human-readable title for the legend box title
   ptable_meta <- reactive({
      metadata_tibble_wide %>%
      filter(property == input$property_user_choice)
   })

   # construct a tibble more suitable for plotting
   # Do not worry about LEGEND BOX for now...
   ptable_iupac <- reactive({
      pdt %>%
      # create a tibble that contains the default columns plus
      # the column (property) chosen by the user
      select(all_of(c(default_columns, input$property_user_choice))) %>%
      # in order to make it easier to make the plotting code generic, let's rename
      # the property chosen by the user to something static
      # https://tidyselect.r-lib.org/reference/faq-external-vector.html
      # https://stackoverflow.com/questions/62397267/why-should-i-use-all-of-to-select-columns
      # https://tidyselect.r-lib.org/reference/all_of.html
      rename(current_property = all_of(input$property_user_choice))
   })

   output$periodicPlot <- renderPlot({
      # plot parameters
      element.symbol.voffset <- 0.035 #0.10
      element.name.voffset   <- 0.12
      element.period.voffset <- 0.32
      ggplot() +
         ### ELEMENTS
         scale_x_continuous(
            breaks = seq(
               min(ptable_iupac()$Group),
               max(ptable_iupac()$Group)),
            limits = c(
               min(ptable_iupac()$Group) - 1.2,
               max(ptable_iupac()$Group) + 0.8),
            expand = c(0, 0)) +
         scale_y_continuous(
            trans = "reverse",
            breaks = seq(
               min(ptable_iupac()$Period),
               max(ptable_iupac()$Period)),
            limits = c(
               max(ptable_iupac()$Period) + 1,
               min(ptable_iupac()$Period) - 1.5),
            expand = c(0, 0)) +
         # boxes for all elements
         geom_point(
            data = ptable_iupac(),
            # size adjusted by trial-and-error and depends entirely on plot dimensions!
            # Given width = "1200px", height = "700px", size = 22.35 leaves no interstitial space
            # Given width = "1200px", height = "700px", size = 21.85 leaves thin white line
            size = 21.85, #22.3, #16,
            # shape 22 both fill and colour
            # shape 15 colour only (is always filled)
            # shape 0 colour only (is always empty)
            shape = 15,
            aes(y = Period, x = Group, colour = current_property)) +
         # element symbol
         geom_text(
            data = ptable_iupac(),
            size = 3.6, #3.5,
            colour = "white",
            fontface = "bold",
            aes(label = Symbol, y = Period - element.symbol.voffset, x = Group)) +
         # atomic number
         geom_text(
            data = ptable_iupac(),
            size = 2.4, # 1.8,
            colour = "black",
            aes(label = Atomic_Number, y = Period - element.period.voffset, x = Group)) +
         # hide element name to save visual space
         # # element name
         # geom_text(
         #    data = ptable_iupac(),
         #    size = 2.2, # 1.6,
         #    colour = "white",
         #    aes(label = tolower(Name), y = Period + element.name.voffset, x = Group)) +
         # let's try to replace weight with the value of the current property
         # # atomic weight
         # geom_text(
         #    data = ptable_iupac(),
         #    size = 2.2, # 1.6,
         #    colour = "black",
         #    aes(label = Conventional_Atomic_Weight, y = Period + element.period.voffset, x = Group)) +
         # value of property
         geom_label(
            data = ptable_iupac(),
            size = 2.2, # 1.6,
            colour = "black",
            fill = "white",
            aes(
               # formatC introduces NA where we used to have empty strings (no values)
               label = ifelse(
                  current_property == "",
                  "",
                  # formatC returns strings with leading whitespace in some cases,
                  # which makes the text background box look skewed
                  str_trim(formatC(current_property, format="g", digits=4), side="left")
               ),
               y = Period + element.period.voffset,
               x = Group)
         ) +
         # period labels
         geom_text(
            data = ptable_iupac() %>% filter(Period <= 7) %>% filter(Group == 1),
            size = 2.2, # 1.7,
            colour = "black",
            aes(label = Period, y = Period),
            x = 0.38) +
         # group labels # positions manually adjusted
         geom_text(
            data = data.frame(
               y = c(0.38, 1.38, rep(3.38, 10), rep(1.38, 5), 0.38),
               x = seq(1, 18)),
            size = 2.2, # 1.7,
            colour = "black",
            aes(label = x, x = x, y = y)) +
         # LEGEND COLOUR
         scale_colour_continuous(
            low = "#56B1F7", high = "#132B43",
            # colour if value is NA
            na.value = "grey70") +
         labs(
            # we don't need title or subtitle, only legend title
            # title = "Title",
            # subtitle = "Subtitle",
            # construct a legent title containing unit if unit is defined
            # (and not "1") for this property
            colour = ifelse(
               ptable_meta()$unit != "",
               paste0(ptable_meta()$title, " / ", ptable_meta()$unit),
               ptable_meta()$title)
         ) +
         theme(
            panel.grid.major = element_blank(),
            panel.grid.minor = element_blank(),
            panel.background = element_rect(fill = "white"),
            plot.margin = unit(c(0, 0, -0.85, -0.85), "line"),
            axis.title = element_blank(),
            axis.text = element_blank(),
            axis.ticks = element_blank(),
            # legend should be centered over the transition metal block
            # with its top edge (not counting legend title) in line with top of period 2
            # coordinates a result of trial-and-error and eye-balling it
            legend.position = c(0.41, 0.88),
            legend.justification = c(0.5, 1),
            # # center (roughly) over transition metal block
            # legend.position.inside = c(0.42, 0.91),
            # legend.justification = c(0.5, 1),
            legend.direction = "horizontal",
            # make the legend colourbar a little wider
            legend.key.width = unit(2.5, "line"),
            legend.title.position = "top",
            # https://wilkelab.org/ggtext/reference/element_markdown.html
            legend.title = element_markdown(
               # shift the legend title a little closer to the legend box
               margin = margin(t = 0, r = 0, b = 2, l = 0, unit = "pt"),
               size = rel(0.95)),
            legend.background = element_rect(fill = "transparent"))
   }, res = 96)
}

# Run the application
shinyApp(ui = ui, server = server)
