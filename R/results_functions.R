# Model results from separate GitHub repos (e.g. aml4td/forested_data), kept
# in the user's cache directory so that chapters don't refit or store them
# here. Each data set is downloaded once as a tarball of the repo's most recent
# GitHub release and extracted to <cache>/<data set>_results, keeping the
# repo's layout (results/, processed-data/, ...).

# `prefixes` are the starts of the file stems that each repo holds; they let
# results_load() find the repo from the stem alone.
results_repos <- list(
  forested = list(
    repo = "aml4td/forested_data",
    prefixes = "forested_"
  ),
  myopia = list(
    repo = "aml4td/myopia",
    prefixes = "myopia_"
  ),
  powerlifting = list(
    repo = "aml4td/powerlifting_data",
    prefixes = c("bench_", "weight_lifting")
  )
)

# The data set whose prefix starts `stem`
results_dataset <- function(stem, call = rlang::caller_env()) {
  matches <- purrr::map_lgl(
    results_repos,
    ~ any(startsWith(stem, .x$prefixes))
  )
  if (!any(matches)) {
    prefixes <- unlist(purrr::map(results_repos, "prefixes"))
    cli::cli_abort(
      "{.val {stem}} doesn't start with a known prefix ({.or {.val {prefixes}}}).",
      call = call
    )
  }
  names(results_repos)[matches][[1]]
}

results_repo <- function(dataset, call = rlang::caller_env()) {
  if (!dataset %in% names(results_repos)) {
    cli::cli_abort(
      "{.arg dataset} must be one of {.or {.val {names(results_repos)}}}, not {.val {dataset}}.",
      call = call
    )
  }
  results_repos[[dataset]]
}

results_cache_dir <- function(dataset) {
  results_repo(dataset)
  file.path(tools::R_user_dir("aml4td", "cache"), paste0(dataset, "_results"))
}

github_token <- function() {
  token <- Sys.getenv("GITHUB_PAT", Sys.getenv("GITHUB_TOKEN"))
  if (!nzchar(token)) {
    return(NULL)
  }
  token
}

# Download a GitHub API URL to `dest`. The API works for public repos without a
# token and for private repos with one.
github_download <- function(url, dest, what, call = rlang::caller_env()) {
  headers <- NULL
  token <- github_token()
  if (!is.null(token)) {
    headers <- c(Authorization = paste("token", token))
  }

  # download.file() reports HTTP errors (e.g. 404) as warnings; keep the last
  # one for the error message instead of printing them all.
  problem <- character()
  status <- try(
    withCallingHandlers(
      utils::download.file(
        url,
        dest,
        mode = "wb",
        quiet = TRUE,
        headers = headers
      ),
      warning = function(w) {
        problem <<- conditionMessage(w)
        invokeRestart("muffleWarning")
      }
    ),
    silent = TRUE
  )
  if (inherits(status, "try-error") || status != 0) {
    cli::cli_abort(
      c(
        "Could not download {what}.",
        "x" = "{problem}",
        "i" = "URL: {.url {url}}",
        "i" = "The repo needs a published release. For a private repo, set {.envvar GITHUB_PAT} to a GitHub token."
      ),
      call = call
    )
  }
  invisible(dest)
}

# The tag of the repo's most recent release (GitHub's "Latest" label)
results_latest_tag <- function(dataset) {
  info <- results_repo(dataset)
  url <- paste0("https://api.github.com/repos/", info$repo, "/releases/latest")
  json <- tempfile(fileext = ".json")
  on.exit(unlink(json), add = TRUE)
  github_download(url, json, what = paste("the latest", dataset, "release"))
  jsonlite::fromJSON(json)$tag_name
}

results_archive_url <- function(dataset, tag = results_latest_tag(dataset)) {
  info <- results_repo(dataset)
  paste0("https://api.github.com/repos/", info$repo, "/tarball/", tag)
}

# Download the archive for `dataset` and put its contents in the cache,
# replacing any earlier copy.
download_results <- function(dataset, url = results_archive_url(dataset)) {
  target <- results_cache_dir(dataset)
  cache_root <- dirname(target)
  dir.create(cache_root, recursive = TRUE, showWarnings = FALSE)

  # Extract next to the target so the final rename stays on one file system,
  # and the existing copy is only replaced after a complete extraction.
  staging <- tempfile(paste0(dataset, "_results-"), tmpdir = cache_root)
  dir.create(staging)
  on.exit(unlink(staging, recursive = TRUE), add = TRUE)

  # Archives can be a few hundred MB; the default 60 s timeout is too short.
  old_opts <- options(timeout = max(1200, getOption("timeout")))
  on.exit(options(old_opts), add = TRUE)

  tarball <- file.path(staging, "archive.tar.gz")
  cli::cli_inform("Downloading the {dataset} results from {.url {url}}")
  github_download(url, tarball, what = paste("the", dataset, "results"))

  utils::untar(tarball, exdir = staging)
  top <- list.dirs(staging, recursive = FALSE)
  if (length(top) != 1) {
    cli::cli_abort(
      "Expected one top-level directory in the archive, found {length(top)}."
    )
  }

  unlink(target, recursive = TRUE)
  if (!file.rename(top, target)) {
    cli::cli_abort("Could not move the extracted files to {.path {target}}.")
  }
  cli::cli_inform(c("v" = "The {dataset} results are in {.path {target}}."))
  invisible(target)
}

# Download the results only if the cache doesn't have them yet; `force = TRUE`
# replaces an existing copy. The cache directory only appears after a complete
# download (see download_results()), so its existence is enough.
results_init <- function(dataset, force = FALSE) {
  dir <- results_cache_dir(dataset)
  if (dir.exists(dir) && !force) {
    return(invisible(dir))
  }
  download_results(dataset)
}

# Path to the cached results, or to one file in them. `file` is a path inside
# the repo (e.g. "results/forested_c5_res.RData"); a bare file name is looked
# up in results/ and processed-data/.
results_path <- function(dataset, file = NULL) {
  dir <- results_init(dataset)
  if (is.null(file)) {
    return(dir)
  }

  if (dirname(file) == ".") {
    candidates <- file.path(dir, c("results", "processed-data"), file)
  } else {
    candidates <- file.path(dir, file)
  }
  found <- candidates[file.exists(candidates)]
  if (length(found) == 0) {
    cli::cli_abort(c(
      "Can't find {.file {file}} in the {dataset} results.",
      "i" = "Looked in {.path {dir}}.",
      "i" = "Run {.run results_init(\"{dataset}\", force = TRUE)} to download the latest results."
    ))
  }
  found[[1]]
}

# Load a cached result by its stem (e.g. "forested_c5_res" or
# "bench_lm_res_set"); the stem's prefix picks the repo. The objects in the
# file are assigned in `envir`, by default the calling environment. Returns
# their names invisibly.
results_load <- function(stem, envir = parent.frame()) {
  dataset <- results_dataset(stem)
  file <- results_path(dataset, paste0(stem, ".RData"))
  loaded <- new.env()
  obj_names <- load(file, envir = loaded)
  for (nm in obj_names) {
    assign(nm, get(nm, envir = loaded), envir = envir)
  }
  invisible(obj_names)
}

# MD5 sums of the cached files for `stems`. Chunks with `cache: true` that use
# loaded results should set `cache.extra: !expr results_hash("<stem>")` so that
# a new download of the results invalidates their knitr cache.
results_hash <- function(stems) {
  files <- purrr::map_chr(
    stems,
    ~ results_path(results_dataset(.x), paste0(.x, ".RData"))
  )
  unname(tools::md5sum(files))
}

# ------------------------------------------------------------------------------
# Shortcuts for each data set

forested_results_init <- function(force = FALSE) {
  results_init("forested", force = force)
}
forested_results_path <- function(file = NULL) {
  results_path("forested", file)
}

myopia_results_init <- function(force = FALSE) {
  results_init("myopia", force = force)
}
myopia_results_path <- function(file = NULL) {
  results_path("myopia", file)
}

powerlifting_results_init <- function(force = FALSE) {
  results_init("powerlifting", force = force)
}
powerlifting_results_path <- function(file = NULL) {
  results_path("powerlifting", file)
}
