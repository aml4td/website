# Computations for the linear embedding and Isomap results that are shown in
# chapters/embeddings.qmd. Run from the project's root directory.

library(tidymodels)
library(bestNormalize)
library(mirai)

# ------------------------------------------------------------------------------

tidymodels_prefer()
daemons(parallel::detectCores())

source("R/setup_chemometrics.R")

# ------------------------------------------------------------------------------
# Four component embeddings; the validation set scores and the loadings are
# shown in the shinylive apps

barley_norm_rec <-
  recipe(barley ~ ., data = barley_train) |>
  step_zv(all_predictors()) |>
  step_orderNorm(all_numeric_predictors()) |>
  prep()

barley_norm_train <- bake(barley_norm_rec, barley_val)

barley_pca <-
  barley_norm_rec |>
  step_pca(all_numeric_predictors(), num_comp = 4, id = "pca") |>
  prep()

barley_pca_val <- bake(barley_pca, barley_val)

barley_cumulative_variance <-
  tidy(barley_pca, id = "pca", type = "variance") |>
  dplyr::filter(terms == "cumulative percent variance" & component <= 10) |>
  mutate(
    previous_cum_var = dplyr::lag(value, n = 1),
    previous_cum_var = ifelse(component == 1, 0, previous_cum_var),
    pct_total_var = value - previous_cum_var
  )

# For reproducibility, initialize with our own random numbers.

set.seed(228)
initial_loadings <- matrix(rnorm(4^2), ncol = 4)

barley_ica <-
  recipe(barley ~ ., data = barley_train) |>
  step_zv(all_predictors()) |>
  step_normalize(all_numeric_predictors()) |>
  step_ica(
    all_numeric_predictors(),
    num_comp = 4,
    id = "ica",
    seed = 538,
    options = list(
      method = "C",
      w.init = initial_loadings,
      maxit = 1000
    )
  ) |>
  prep()

barley_ica_val <- bake(barley_ica, barley_val)

barley_pls <-
  barley_norm_rec |>
  step_pls(
    all_numeric_predictors(),
    outcome = "barley",
    num_comp = 4,
    id = "pls"
  ) |>
  prep()

barley_pls_val <- bake(barley_pls, barley_val)

# ------------------------------------------------------------------------------

pivot_me <- function(x, method) {
  x |>
    add_rowindex() |>
    pivot_longer(
      cols = c(-barley, -.row),
      names_to = "label",
      values_to = "value"
    ) |>
    mutate(
      component_num = gsub("[a-zA-Z]", "", label),
      component_num = as.numeric(component_num),
      Method = method
    )
}

all_scores_val <-
  bind_rows(
    pivot_me(barley_pca_val, "PCA"),
    pivot_me(barley_ica_val, "ICA"),
    pivot_me(barley_pls_val, "PLS")
  ) |>
  mutate(
    value = ifelse(label == "PLS1", -value, value)
  )

all_loadings <-
  bind_rows(
    tidy(barley_pca, id = "pca"),
    tidy(barley_ica, id = "ica"),
    tidy(barley_pls, id = "pls") |>
      # standardize signs
      mutate(value = ifelse(component == "PLS2", -value, value))
  ) |>
  mutate(
    index = gsub("wvlgth_", "", terms),
    index = as.integer(index),
    component_number = gsub("[a-zA-Z]", "", component),
    component_number = as.numeric(component_number),
    # make signs more consistent across methods
    value = ifelse(id == "pca" & component_number == 2, -value, value),
  ) |>
  dplyr::select(-terms) |>
  dplyr::filter(component_number <= 4) |>
  mutate(
    component_number = format(component_number),
    id = factor(id, levels = c("pca", "ica", "pls"))
  ) |>
  full_join(wave, by = "index")

# The chapter only plots two of the normalized predictors
barley_norm_train <-
  barley_norm_train |>
  dplyr::select(barley, wvlgth_001, wvlgth_050)

# ------------------------------------------------------------------------------
# Linear regressions that tune the number of components

ctrl <- control_grid(save_pred = TRUE)

barley_pca_tune <-
  recipe(barley ~ ., data = barley_train) |>
  step_zv(all_predictors()) |>
  step_orderNorm(all_numeric_predictors()) |>
  step_pca(all_numeric_predictors(), num_comp = tune()) |>
  step_normalize(all_predictors())

pca_wflow <- workflow(barley_pca_tune, linear_reg())

pca_res <-
  pca_wflow |>
  tune_grid(
    resamples = barley_rs,
    grid = tibble(num_comp = 1:25),
    metrics = metric_set(rmse),
    control = ctrl
  )

set.seed(38)
pca_int <-
  pca_res |>
  int_pctl(times = 2000, alpha = 0.1) |>
  mutate(method = "PCA")

# ------------------------------------------------------------------------------

barley_ica_tune <-
  recipe(barley ~ ., data = barley_train) |>
  step_zv(all_predictors()) |>
  step_normalize(all_numeric_predictors()) |>
  step_ica(all_numeric_predictors(), num_comp = tune()) |>
  step_normalize(all_predictors())

ica_wflow <- workflow(barley_ica_tune, linear_reg())

ica_res <-
  ica_wflow |>
  tune_grid(
    resamples = barley_rs,
    grid = tibble(num_comp = 1:25),
    metrics = metric_set(rmse),
    control = ctrl
  )

set.seed(38)
ica_int <-
  ica_res |>
  int_pctl(times = 2000, alpha = 0.1) |>
  mutate(method = "ICA")

# ------------------------------------------------------------------------------

barley_pls_tune <-
  recipe(barley ~ ., data = barley_train) |>
  step_zv(all_predictors()) |>
  step_orderNorm(all_numeric_predictors()) |>
  step_pls(all_numeric_predictors(), outcome = "barley", num_comp = tune()) |>
  step_normalize(all_predictors())

pls_wflow <- workflow(barley_pls_tune, linear_reg())

pls_res <-
  pls_wflow |>
  tune_grid(
    resamples = barley_rs,
    grid = tibble(num_comp = 1:25),
    metrics = metric_set(rmse),
    control = ctrl
  )

set.seed(38)
pls_int <-
  pls_res |>
  int_pctl(times = 2000, alpha = 0.1) |>
  mutate(method = "PLS")

# ------------------------------------------------------------------------------
# Isomap

neighbor_grid <- c(5, 20, 50)

isomap_grid <- NULL
for (i in neighbor_grid) {
  set.seed(1)
  tmp_rec <-
    barley_norm_rec |>
    step_isomap(all_numeric_predictors(), neighbors = i, num_terms = 2) |>
    prep()

  tmp_iso <-
    bake(tmp_rec, new_data = barley_val) |>
    mutate(Neighbors = i)

  isomap_grid <- bind_rows(isomap_grid, tmp_iso)
}

# ------------------------------------------------------------------------------

# This file is also downloaded by the shinylive apps (R/shiny-linear-*.R)
save(
  all_scores_val,
  all_loadings,
  file = "RData/barley_linear_embeddings.RData"
)

save(
  barley_norm_train,
  barley_cumulative_variance,
  barley_pca_val,
  barley_pls_val,
  pca_int,
  ica_int,
  pls_int,
  isomap_grid,
  file = "RData/barley_embeddings.RData",
  compress = TRUE
)

# ------------------------------------------------------------------------------
# Session versions

sessioninfo::session_info()

if (!interactive()) {
  q("no")
}
