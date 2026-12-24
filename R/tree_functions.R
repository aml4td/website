# Complexity statistics for a fitted tree workflow. These are the same values
# that the model scripts in aml4td/forested_data save for each resample (via
# `control_grid(extract = )`), so results for a final fit are comparable to
# those from `collect_extracts()`.
tree_complexity_stats <- function(x) {
  fit <- workflows::extract_fit_engine(x)
  preds <-
    lorax::active_predictors(fit) |>
    dplyr::mutate(
      .estimate = purrr::map_int(active_predictors, length),
      .estimator = "none",
      .metric = "# Active Predictors"
    ) |>
    dplyr::select(-active_predictors)
  rules <-
    fit |>
    lorax::extract_rules() |>
    dplyr::mutate(
      terms = purrr::map_chr(rules, rlang::expr_deparse, width = 10^4),
      terms = strsplit(terms, split = "&"),
      num_terms = purrr::map_int(terms, length)
    ) |>
    dplyr::summarize(
      `Mean Rule Size` = mean(num_terms),
      `# Terminal Nodes` = length(num_terms)
    ) |>
    tidyr::pivot_longer(
      c(`Mean Rule Size`, `# Terminal Nodes`),
      names_to = ".metric",
      values_to = ".estimate"
    ) |>
    dplyr::mutate(.estimator = "none")
  dplyr::bind_rows(preds, rules)
}

# ggparty (<= 1.0.0.1) merges aesthetic mappings by resetting the class to
# "uneval". ggplot2 >= 4.0 mappings are S7 objects, so that drops the
# `ggplot2::mapping` class and `ggplot()` rejects the result. Rebuild the
# merged mapping with `aes()` instead. Remove once ggparty is fixed upstream.
if (
  utils::packageVersion("ggparty") <= "1.0.0.1" &&
    utils::packageVersion("ggplot2") >= "4.0.0"
) {
  utils::assignInNamespace(
    "adjust_mapping",
    function(default_mapping, mapping) {
      if (is.null(mapping)) {
        return(default_mapping)
      }
      merged <- utils::modifyList(unclass(default_mapping), unclass(mapping))
      ggplot2::aes(!!!merged)
    },
    ns = "ggparty"
  )
}
