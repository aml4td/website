# Requires the sources in shiny-setup.R

ui <- page_fillable(
  theme = bs_theme(bg = "#fcfefe", fg = "#595959"),
  padding = "1rem",
  layout_columns(
    fill = FALSE,
    col_widths = breakpoints(sm = c(-1, 10, -1)),
    column(
      width = 10,
      selectInput(
        inputId = "method",
        label = " ",
        choices = c(
          "Downsampled",
          "SMOTE (default)",
          "SMOTE (All NN)",
          "ROSE",
          "Near Miss",
          "Tomek"
        ),
        selected = c("Downsampled")
      )
    )
  ),
  as_fill_carrier(plotOutput("plot")),
  br(),
  textOutput("text")
)

server <- function(input, output) {
  load(url(
    "https://raw.githubusercontent.com/aml4td/myopia/main/results/myopia_sampled.RData"
  ))

  xrng <- range(imbalanced_sampled$spherical_equivalent_refraction)
  yrng <- range(imbalanced_sampled$vitreous_chamber_depth)

  orig <- imbalanced_sampled %>%
    dplyr::filter(Data == "Original")
  num_events <- sum(orig$class == "yes")

  output$plot <-
    renderPlot(
      {
        dat <- imbalanced_sampled %>%
          dplyr::filter(Data == input$method) |>
          dplyr::bind_rows(orig) |>
          dplyr::mutate(
            Data = factor(Data, levels = c("Original", input$method))
          )

        grid <- imbalanced_grid %>%
          dplyr::filter(Data == input$method) |>
          dplyr::select(-Data) |>
          filter(!is.na(.pred_yes))
        p <-
          dat |>
          ggplot(
            aes(
              spherical_equivalent_refraction,
              vitreous_chamber_depth
            )
          ) +
          geom_point(
            aes(
              col = class,
              pch = class
            ),
            cex = 1.6,
            alpha = 2 / 3
          ) +
          facet_wrap(~Data) +
          coord_fixed(ratio = 1.4, xlim = xrng, ylim = yrng)

        p <- p +
          theme(legend.position = "top") +
          scale_color_brewer(drop = FALSE, palette = "Set1", direction = 01) +
          theme_light_bl()

        p <-
          p +
          geom_tile(data = grid, aes(fill = .pred_yes), alpha = .1) +
          geom_contour(
            data = grid,
            aes(z = .pred_yes),
            breaks = 1 / 2,
            col = "black"
          ) +
          scale_fill_gradient2(
            low = "#377EB8",
            mid = "white",
            high = "#E41A1C",
            midpoint = 0.5
          ) +
          labs(
            x = "spherical equivalent refraction",
            y = "vitreous chamber depth",
            fill = "Probability"
          )
        print(p)
      },
      res = 100
    )

  output$text <-
    renderText(
      paste0(
        "Using the default 50% threshold, this method correctly identified ",
        imbalanced_hits[input$method],
        " truly myopic subjects (out of ",
        num_events,
        ")."
      )
    )
}

app <- shinyApp(ui = ui, server = server)
