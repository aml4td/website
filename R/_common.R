# ------------------------------------------------------------------------------

# This determines if RData files are saved at the end of the qmd files. The
# teardown can often take a while and will produce a lot of RData files that
# may take time to commit.

# During content/code development, a value of FALSE is good when the saved results
# are not changing.
teardown <- TRUE

# ------------------------------------------------------------------------------
# formatting for package names

pkg <- function(x) {
  cl <- match.call()
  x <- as.character(cl$x)
  paste0('<span class="pkg">', x, '</span>')
}

pkg_chr <- function(x) {
  paste0('<span class="pkg">', x, '</span>')
}

# ------------------------------------------------------------------------------

holdout_plots <- function(x, resid_rng, alpha = 3 / 4) {
  require(patchwork)

  y_nm <- .get_tune_outcome_names(x)
  met <- .get_tune_metric_names(x)[1]

  tuned <- length(.get_tune_parameter_names(x)) > 0
  if (tuned) {
    bst <- select_best(x, metric = met)
    preds <- collect_predictions(x, parameters = bst, summarize = TRUE)
  } else {
    preds <- collect_predictions(x, summarize = TRUE)
  }

  preds <-
    preds %>%
    mutate(.resid = !!sym(y_nm) - .pred)

  o_v_p <-
    preds %>%
    ggplot(aes(.pred, y = !!sym(y_nm))) +
    geom_abline(col = "green", lty = 2) +
    geom_point(alpha = alpha) +
    coord_obs_pred() +
    labs(x = "Predicted")

  r_v_p <-
    preds %>%
    ggplot(aes(.pred, y = .resid)) +
    geom_hline(col = "green", lty = 2, yintercept = 0) +
    geom_point(alpha = alpha) +
    labs(x = "Predicted", y = "Residual") +
    lims(y = resid_rng)
  o_v_p + r_v_p
}

# ------------------------------------------------------------------------------

val_roc_plots <- function(x) {
  new_nm <- x$Model[1]
  new_res <- dplyr::filter(x, Model == new_nm)
  prev_res <- dplyr::filter(x, Model != new_nm)

  x %>%
    ggplot(aes(x = 1 - specificity, y = sensitivity)) +
    geom_abline(col = "red", lty = 3) +
    geom_step(
      data = prev_res,
      aes(group = Model),
      show.legend = FALSE,
      col = "blue",
      alpha = 0.2
    ) +
    geom_step(data = new_res, col = "black") +
    coord_obs_pred()
}

val_roc_curves <- function(x, prev = NULL) {
  x_nm <- match.call()$x
  x_nm <- as.character(x_nm)
  res <-
    x %>%
    collect_predictions(parameters = select_best(x, metric = "roc_auc")) %>%
    roc_curve(truth = on_goal, .pred_yes) %>%
    mutate(Model = x_nm)
  if (!is.null(prev)) {
    res <- bind_rows(res, prev)
  }
  res
}

is_m1_mac <- Sys.info()["machine"] == "arm64"

export_resamples <- function(x, label = NULL) {
  if (inherits(x, "tune_results")) {
    cl <- match.call()
    res <-
      list(
        x = collect_metrics(x, summarize = FALSE) %>%
          dplyr::mutate(model = label)
      )
    names(res) <- label
  } else {
    labs <- x$wflow_id
    res <-
      purrr::map(x$result, collect_metrics, summarize = FALSE) %>%
      purrr::map2(labs, ~ .x %>% dplyr::mutate(model = .y))
    names(res) <- labs
  }
  res
}

# ------------------------------------------------------------------------------
# Misc options for chunks and printing

set_options <- function() {
  options(digits = 4, width = 84)
  options(dplyr.print_min = 6, dplyr.print_max = 6)
  options(cli.width = 85)
  options(crayon.enabled = FALSE)
  options(pillar.advice = FALSE, pillar.min_title_chars = Inf)
  invisible(NULL)
}

# ------------------------------------------------------------------------------
# triggers for target format and architecture

is_html <- knitr::is_html_output()
is_tex <- knitr::is_latex_output()
is_m1_mac <- Sys.info()["machine"] == "arm64"

# ------------------------------------------------------------------------------
# Convenience functions

fmt <- function(x, digits = 3, ...) {
  format(x, digits = digits, big.mark = ",", scientific = FALSE)
}

# ------------------------------------------------------------------------------
# Differentially set the graphics device depending on the target format

if (is_html) {
  knitr::opts_chunk$set(
    comment = "#>",
    collapse = TRUE,
    fig.align = 'center',
    fig.width = 10,
    fig.height = 6,
    out.width = "95%",
    dev = 'svg',
    dev.args = list(bg = "transparent"),
    tidy = FALSE,
    echo = FALSE
  )
} else {
  knitr::opts_chunk$set(
    comment = "#>",
    collapse = TRUE,
    fig.align = 'center',
    fig.width = 10,
    fig.height = 6,
    out.width = "95%",
    dev = "pdf",
    tidy = FALSE,
    echo = FALSE
  )
}

# ------------------------------------------------------------------------------

r_comp <- function(stub) {
  glue::glue(
    '<a href="https://tidymodels.aml4td.org/chapters/[stub]">{{< fa brands r-project size=Large >}}</a>',
    .open = "[",
    .close = "]"
  )
}

# ------------------------------------------------------------------------------
# formatting data

pval <- function(x, format = "html", max_zeros = 4) {
  if (is.na(x)) {
    return("")
  }

  min_log <- floor(-log10(x))
  if (min_log < max_zeros) {
    res <- format(x, digits = 3, scientific = FALSE)
  } else {
    if (format == "plain") {
      res <- paste0("<10^-", min_log)
    } else if (format == "html") {
      res <- paste0("< 10<sup>-", min_log, "</sup>")
    } else {
      res <- paste0("$<10^{-", min_log, "}$")
    }
  }
  res
}

# ------------------------------------------------------------------------------
# From recipes::names0 and used in shinylive chunks; see https://github.com/aml4td/website/pull/80

names_zero_padded <- function(num, prefix = "x", call = rlang::caller_env()) {
  rlang:::check_number_whole(num, min = 1, call = call)
  ind <- format(seq_len(num))
  ind <- gsub(" ", "0", ind)
  paste0(prefix, ind)
}

# ------------------------------------------------------------------------------

# Basemap for leaflet maps

# CARTO has required an API key on its basemap tiles since September 2026 and
# `leaflet::addProviderTiles()` cannot pass one, so the tile URL is built here.
# The key is read from the environment to keep it out of the repository. It is
# still visible in the rendered HTML, so restrict it to the site's host in the
# CARTO basemaps dashboard.
carto_api_key <- function(call = rlang::caller_env()) {
  key <- Sys.getenv("CARTO_API_KEY")
  if (!nzchar(key)) {
    cli::cli_abort(
      c(
        "A CARTO basemaps API key is needed to draw the maps.",
        "i" = "Set {.envvar CARTO_API_KEY} in {.file ~/.Renviron} (e.g., with
               {.run usethis::edit_r_environ()}) and restart R.",
        "i" = "A key can be requested at {.url https://carto.com/basemaps/apikey/}."
      ),
      call = call
    )
  }
  key
}

add_carto_tiles <- function(map, style = "light_nolabels") {
  url <- paste0(
    "https://{s}.basemaps.cartocdn.com/",
    style,
    "/{z}/{x}/{y}{r}.png?key=",
    carto_api_key()
  )
  leaflet::addTiles(
    map,
    urlTemplate = url,
    attribution = paste(
      '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>',
      'contributors &copy; <a href="https://carto.com/attributions">CARTO</a>'
    ),
    options = leaflet::tileOptions(subdomains = "abcd", maxZoom = 20)
  )
}

# ------------------------------------------------------------------------------

log_2_breaks <- scales::trans_breaks("log2", function(x) 2^x)
log_2_labs <- scales::trans_format("log2", scales::math_format(2^.x))

# ------------------------------------------------------------------------------

fmt_sched <- function(x) {
  x[x == "none"] <- "constant learning rate"
  x[x == "decay_time"] <- "time-decayed learning rate"
  x[x == "decay_expo"] <- "exponential-decayed learning rate"
  x[x == "cyclic"] <- "cyclic learning rate"
  x[x == "step"] <- "step function learning rate"
  x
}

write_parameter_list <- function(res) {
  param_info <- .get_tune_parameters(res)
  
  rm_lst <- c(".metric", ".estimator", "mean", "n", "std_err", ".config")
  mtr <- 
    collect_metrics(res) |> 
    dplyr::select(-all_of(rm_lst)) |> 
    dplyr::distinct()
  
  lst <- purrr::map2_chr(param_info$id, param_info$object, param_item, mtr)
  cat(lst, sep = "\n")
  cat("\n")
  invisible(lst)
  
}

param_item <- function(nm, obj, mtr) {
  vals <- mtr[[nm]]
  lab <- obj$label
  lab <- gsub("#", "number of", tolower(lab))
  if (inherits(obj, "quant_param")) {
    trns <- obj$trans$name %||% ""
    logged <- grepl("log", trns)
    if (logged) {
      base <- gsub("log-", "", trns)
      vals <- log(vals, base = as.numeric(base))
    } 
    min_val <- min(vals)
    max_val <- max(vals)
    if (logged) {
      # fmt: skip
      res <- paste0(
        " - ", lab, ": ", 
        base, "<sup>", format(min_val, digitis = 2), "</sup> to ", 
        base, "<sup>", format(max_val, digitis = 2), "</sup>"
      )
    } else {
      # fmt: skip
      res <- paste0(
        " - ", lab, ": ", 
        format(min_val, digitis = 2), " to ", 
        format(max_val, digitis = 2)
      )
    }
  } else {
    vals <- sort(unique(vals))
    vals <- fmt_sched(vals)
    vals <- gsub(" learning rate", "", vals)
    res <- paste0(" - ", lab, ": ", cli::format_inline("{vals}"))
  }
  res
}
