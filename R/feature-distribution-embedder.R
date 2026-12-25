# Computations for the simplified two-stage illustration of the
# feature-distribution embedder (sec-cls-pfn-distribution). No plots are made
# here; the results are tibbles holding everything that the plots need:
#
#  - fde_train:           the training rows
#  - fde_inducing:        the inducing points on their original grid
#  - fde_prototypes:      Stage 1 results, with the grid position each came from
#  - fde_stage_1_weights: Stage 1 attention weights (inducing point by row)
#  - fde_followed:        the rows followed through Stage 2, before and after
#  - fde_stage_2_weights: Stage 2 attention weights (followed row by prototype)
#
# Simplifications relative to the real block:
#  - A cell's "embedding" is two feature values (A and B) plus a class
#    coordinate: -1 or +1 for training rows and 0 for unknown rows.
#  - Scores are local in the feature values (a Gaussian kernel). This equals
#    dot-product attention with a key-dependent offset.
#  - Neither stage uses a residual connection: a query is replaced by the
#    weighted average of its values.
#  - One head, no normalization, no MLP, no query scaling.

library(dplyr)
library(tibble)
library(tidyr)

# ------------------------------------------------------------------------------
# Settings

fde_seed <- 614083
fde_n_class <- 10
fde_bandwidth <- 0.5
fde_grid_vals <- seq(-2.5, 2.5, length.out = 3)

# Rows followed through Stage 2: one training row and one unknown row that is
# placed away from the data so that its update is large.
fde_train_row <- 9
fde_unknown <- tibble(A = 2, B = 1.5)

fde_classes <- c("1", "2")

# ------------------------------------------------------------------------------
# Functions

fde_softmax_rows <- function(scores) {
  scores <- scores - apply(scores, 1, max)
  exp(scores) / rowSums(exp(scores))
}

# Queries and keys are compared on the feature values only
fde_attention_weights <- function(query, key, bandwidth) {
  sq_dist <-
    outer(query$A, key$A, "-")^2 +
    outer(query$B, key$B, "-")^2
  fde_softmax_rows(-sq_dist / (2 * bandwidth^2))
}

fde_attend <- function(weights, values) {
  res <- weights %*% as.matrix(values[, c("A", "B", "class_coord")])
  as_tibble(res)
}

# ------------------------------------------------------------------------------
# Data: two interleaved crescents, one per class, so that the feature
# distribution is clearly not elliptical and the classes occupy different
# parts of it.

# With so few rows, evenly spaced angles keep the crescent shapes visible
fde_angle <- rep(seq(0.15, pi - 0.15, length.out = fde_n_class), times = 2)
fde_upper <- rep(c(TRUE, FALSE), each = fde_n_class)

# with_seed() leaves the random number stream of the calling document untouched
fde_noise <- withr::with_seed(
  fde_seed,
  matrix(rnorm(4 * fde_n_class, sd = 0.12), ncol = 2)
)

fde_train <-
  tibble(
    A = ifelse(fde_upper, cos(fde_angle), 1 - cos(fde_angle)),
    B = ifelse(fde_upper, sin(fde_angle), 0.5 - sin(fde_angle)),
    class_coord = ifelse(fde_upper, -1, 1)
  ) |>
  mutate(
    row = row_number(),
    A = as.vector(scale(A + fde_noise[, 1])),
    B = as.vector(scale(B + fde_noise[, 2])),
    class = factor(ifelse(class_coord < 0, "1", "2"), levels = fde_classes)
  ) |>
  select(row, A, B, class, class_coord)

fde_inducing <-
  crossing(A = fde_grid_vals, B = fde_grid_vals) |>
  mutate(point = row_number(), class_coord = 0) |>
  select(point, A, B, class_coord)

# ------------------------------------------------------------------------------
# Stage 1: inducing points (queries) attend to training rows (keys/values)

fde_wts_1 <- fde_attention_weights(fde_inducing, fde_train, fde_bandwidth)

fde_prototypes <-
  bind_cols(
    fde_inducing |> select(point, A_start = A, B_start = B),
    fde_attend(fde_wts_1, fde_train)
  )

fde_stage_1_weights <-
  crossing(point = fde_inducing$point, row = fde_train$row) |>
  mutate(weight = fde_wts_1[cbind(point, row)]) |>
  inner_join(fde_train |> select(row, A, B, class), by = "row")

# ------------------------------------------------------------------------------
# Stage 2: the followed rows (queries) attend to the Stage 1 results
# (keys/values)

fde_followed <-
  bind_rows(
    fde_train |>
      slice(fde_train_row) |>
      mutate(type = "Training") |>
      select(type, A, B, class, class_coord),
    fde_unknown |> mutate(type = "Unknown", class_coord = 0)
  ) |>
  mutate(type = factor(type, levels = c("Training", "Unknown")))

fde_wts_2 <- fde_attention_weights(fde_followed, fde_prototypes, fde_bandwidth)

fde_followed <-
  bind_cols(
    fde_followed,
    fde_attend(fde_wts_2, fde_prototypes) |>
      rename(A_new = A, B_new = B, class_coord_new = class_coord)
  )

fde_stage_2_weights <-
  crossing(
    followed = seq_len(nrow(fde_followed)),
    point = fde_prototypes$point
  ) |>
  mutate(
    type = fde_followed$type[followed],
    weight = fde_wts_2[cbind(followed, point)]
  ) |>
  inner_join(
    fde_prototypes |> select(point, A, B, class_coord),
    by = "point"
  ) |>
  select(type, point, A, B, class_coord, weight)

# ------------------------------------------------------------------------------

rm(fde_angle, fde_upper, fde_noise, fde_wts_1, fde_wts_2)

save(
  fde_train,
  fde_inducing,
  fde_prototypes,
  fde_stage_1_weights,
  fde_followed,
  fde_stage_2_weights,
  file = "RData/feature_distribution_embedder.RData"
)
