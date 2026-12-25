library(tidymodels)
library(important)

# ------------------------------------------------------------------------------

tidymodels_prefer()
theme_set(theme_bw())
options(pillar.advice = FALSE, pillar.min_title_chars = Inf)
mirai::daemons(parallel::detectCores() - 2)

# ------------------------------------------------------------------------------

n_train <- 10^3
n_test <- 10^5
num_extra <- 20

# ------------------------------------------------------------------------------

set.seed(212)
sim_tr <- sim_regression(n_train, method = "hooker_2004")
sim_te <- sim_regression(n_test, method = "hooker_2004")

set.seed(348)
sim_tr <- sim_tr |> bind_cols(sim_noise(n_train, num_extra))
sim_te <- sim_te |> bind_cols(sim_noise(n_test, num_extra))

num_pred <- ncol(sim_tr) - 1

set.seed(260)
sim_rs <- vfold_cv(sim_tr)

# ------------------------------------------------------------------------------

sim_rec <- recipe(outcome ~ ., data = sim_tr) |>
  step_predictor_best(
    all_predictors(),
    score = "imp_rf",
    prop_terms = tune(),
    id = "filter"
  ) |>
  step_normalize(all_predictors())

mlp_spec <- mlp(
  hidden_units = tune(),
  penalty = tune(),
  epochs = 250,
  activation = tune(),
  learn_rate = tune()
) |>
  set_engine("brulee", stop_iter = 5, device = "cpu") |>
  set_mode("regression")

mlp_wflow <- workflow(sim_rec, mlp_spec)

mlp_param <- mlp_wflow |>
  extract_parameter_set_dials() |>
  update(
    learn_rate = learn_rate(c(-3, -1 / 2)),
    hidden_units = hidden_units(c(2, 20)),
    activation = activation(c("relu", "tanh", "log_sigmoid")),
  )

# ------------------------------------------------------------------------------

get_rm <- function(x) {
  require(tidymodels)
  x |>
    extract_recipe() |>
    tidy(id = "filter") |>
    dplyr::filter(removed) |>
    dplyr::select(terms)
}

ctrl_filter <- control_grid(save_workflow = TRUE, extract = get_rm)

set.seed(152)
mlp_rf_sfd_res <- mlp_wflow |>
  tune_grid(
    resamples = sim_rs,
    param_info = mlp_param,
    grid = 50,
    metrics = metric_set(rmse, rsq),
    control = ctrl_filter
  )

# ------------------------------------------------------------------------------

mlp_rf_fit <- fit_best(mlp_rf_sfd_res, metric = "rmse")
mlp_rf_mtr <- collect_metrics(mlp_rf_sfd_res) # save for later
mlp_rf_best <- select_best(mlp_rf_sfd_res, metric = "rmse")

mlp_rf_mtr <- mlp_rf_fit |>
  augment(sim_te) |>
  rmse(outcome, .pred)

retained_variables <- 
  map(
    mlp_rf_sfd_res$.extracts,
    ~ inner_join(
      .x,
      mlp_rf_best,
      by = join_by(
        prop_terms,
        hidden_units,
        penalty,
        activation,
        learn_rate,
        .config
      )
    )
  ) |>
  map( ~ .x$.extracts[[1]]) |>
  map( ~ anti_join(tibble(terms = names(sim_tr)[-1]), .x, by = "terms")) |>
  map_dfr( ~ .x, .id = "fold")

final_variables <- mlp_rf_fit |>
  extract_mold() |>
  pluck("predictors") |>
  names() |>
  sort()

num_noise <- sum(grepl("noise", final_variables))
non_noise <- final_variables[!grepl("noise", final_variables)]
non_noise <- gsub("predictor_", "", non_noise)
non_noise <- gsub("^0", "", non_noise)
non_noise <- paste0("$x_{", non_noise, "}$")

save(
  mlp_rf_best,
  mlp_rf_sfd_res,
  mlp_rf_mtr,
  retained_variables,
  num_noise,
  non_noise,
  final_variables,
  file = "RData/sim_filter_tune.RData"
)

if (!interactive()) {
  q("no")
}