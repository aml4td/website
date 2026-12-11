# Runs after each `q2 render` (see `project: post-render` in `_quarto.yml`).

# Shinylive apps need `shinylive-sw.js` at the top of the site. Quarto 2 does
# not support the `serviceworkers` field of an HTML dependency, so the file
# only reaches `site_libs/`. Copy it to where Quarto 1 put it.
out_dir <- Sys.getenv("QUARTO_PROJECT_OUTPUT_DIR")
sw_files <- list.files(
  file.path(out_dir, "site_libs", "libs", "shinylive"),
  pattern = "^shinylive-sw\\.js$",
  recursive = TRUE,
  full.names = TRUE
)
if (length(sw_files) > 0) {
  copied <- file.copy(
    sw_files[1],
    file.path(out_dir, "shinylive-sw.js"),
    overwrite = TRUE
  )
}
