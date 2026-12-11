# Migrate the aml4td book to Quarto 2

## Context

The book (`/Users/max/content/website`, `project: type: book`, 26 pages, R/knitr) renders with Quarto 1.10.15. The goal is a hard cutover to Quarto 2 (`q2` 2.0.51 is installed), including the publish scripts.

The method comes from `~/github/q2-migration` (`skills/q2-migrate/SKILL.md`, `skills/q2-compare-sites/SKILL.md`, `guides/`, `tools/`). Its core rule: a clean `q2 render` proves nothing. Every claim is checked against an untouched Quarto 1 render.

Caveats about that repository for this project:

- Its guides were tested up to q2 0.48.0 and on websites with Python. They do not cover books, R/knitr, `freeze`, shinylive, or custom crossref floats. For those, use `q2 docs llms <page>` (notably `guides/projects/book.md`, `guides/authoring/knitr.md`, `guides/authoring/migrating-markdown.md`, `guides/authoring/lua-filters.md`).
- Version-specific workarounds in the guides must be re-tested on 2.0.51 before use.

Decisions made:

- Hard cutover: official q2 fixes are fine even if Quarto 1 no longer renders. Add `quarto-required: "^2"`.
- Work on a branch in the real repo (no `quarto-2/` working copy).
- Let q2 run the R code, using the existing `_cache/`.
- Port publishing (`previews/*.sh`, `release.md`, README, contributing text).

## What is already known

From `q2 render --dry-run` and the earlier attempt in `~/tmp/q2_render.txt`:

| Problem | Where | Likely cause | Planned fix |
|---|---|---|---|
| Lua error `pseudocode.lua:213` on every page that parses (19 pages) | `_extensions/leovan/pseudocode/pseudocode.lua` | `doc.meta["book"]["render"]` is nil in q2 | Guard the nil; get the chapter number another way (check `q2 docs llms guides/authoring/lua-filters.md`); check upstream for a q2-ready release first |
| Parse errors, cascading | `cls-linear.qmd:1463` | Blockquote opens `"` and ends with `[...]`, no closing quote | Close the quote, escape `\[...\]` |
| Parse errors, cascading (35) | `cls-neural-nets.qmd:546` | Inline `` `r ` `` inside `$...$` math | Move the value out of the math span, or build the string in R |
| Knitr error: inline R gets `\*` | `iterative-search.qmd:196` | Same: inline R inside `$...$` | Same fix; grep all chapters for the pattern |
| Parse error | `cls-trees.qmd:2326` | Two inline R spans containing `$` on one line | Diagnose; likely precompute values in a chunk |
| Q-2-41 | `embeddings.qmd:1377` | Bare `\begin{equation}` | Use `$$ ... $$` |
| Q-2-11 | `initial-data-splitting.qmd:436` | Unbalanced `"` in a quotation | Fix the quote |
| `object '.Random.seed' not found` | `cls-metrics.qmd` chunk `mushrooms-nb` | tune needs RNG state; q2 runs knitr where Quarto 1 used `_freeze` | Diagnose; probably a `set.seed()` in an uncached chunk |
| Q-1-20 warning (23 chapters) | `knitr: opts_chunk: cache.path: "../_cache/x/"` | Value parsed as markdown | Tag with `!str` |
| Q-2-9 warnings (~80) | `<sup>`, `<img>` etc. in prose, `index.qmd:61` | Raw HTML | Check output; convert to `^sup^` / `{=html}` where simple |
| Q-5-53 | `_quarto.yml` | No version declared | `quarto-required: "^2"` |

Open risks to test early, because q2 gives no error for them:

- **`freeze`**: the log shows q2 ran knitr for every chapter, so it does not appear to reuse the Quarto 1 `_freeze/`. Confirm, then decide what `execute: freeze: auto` and the tracked `_freeze/` (207 files) become.
- **Filters**: `shinylive` (19 `{shinylive-r}` cells) and `pseudocode` with `at: pre-ast` (3 blocks, `@alg-` refs, custom `crossref` float kind).
- **Shortcodes**: `{{< pct >}}` (66) and `{{< fa >}}` (2) from `fancy-text` / `fontawesome`. `pct()` calls `quarto.doc.is_format`.
- **Book features**: `sharing`, `reader-mode`, `google-analytics`, `sidebar` options, empty parts (`Regression`, `Characterization`, `Finalization`), `date: last-modified`, references placement (no `references.qmd`), KaTeX, `.content-visible` (26 uses), 666 cross-references.

## Steps

### 1. Set up

1. Ask the user to commit or stash the uncommitted changes (`chapters/cls-metrics.qmd`, two `RData` files) so the branch and the reference share one base commit.
2. Create branch `q2-migration` from `main`.
3. Make the Quarto 1 reference outside the repo, never edited:

   ```bash
   mkdir -p ~/content/website-q2-ref/quarto-1
   git archive main | tar -x -C ~/content/website-q2-ref/quarto-1
   cd ~/content/website-q2-ref/quarto-1 && quarto render > ../q1-render.log 2>&1
   ```

   `_freeze/` is tracked, so this should take about 1m30s and run no code. If a chapter re-executes, APFS-clone the cache in (`cp -Rc _cache ...`).
4. Logs and `MIGRATION-NOTES.md` go in `~/content/website-q2-ref/`. Add the untracked `chapters/*_files/` debris from the earlier q2 run to `.gitignore` or delete it (ask first).
5. `npm install` in `~/github/q2-migration/tools` and `pip install beautifulsoup4` for the comparison tools.

### 2. Parse errors (no code runs)

Loop on `q2 render --dry-run` until `0 errors`. It reports all parse errors in every file and writes nothing. Apply the fixes in the table. Grep all chapters for inline R inside math (`\$[^$]*` + `` `r ``), `--->`, and lettered lists (already checked: none of the last two).

### 3. Extensions and filters

1. Fix `pseudocode.lua` (see table). Record that the vendored extension is patched.
2. Render one small chapter per feature and inspect the HTML: `resampling.qmd` (pseudocode + `@alg-`), `cls-metrics.qmd` (shinylive), any chapter with `{{< pct >}}`.
3. If a filter runs but does nothing, follow `guides/lua-filter-extensions.md`: filter form, then timing (`at:`), then client-side markup. Check Q-16-13 for extensions that are now built in.

### 4. Execution

1. Render one cached chapter with `q2 render chapters/<x>.qmd` and confirm whether `_freeze/` is read and whether the knitr cache in `_cache/` is hit.
2. Fix the `iterative-search` and `cls-metrics` failures.
3. Full `q2 render > ~/content/website-q2-ref/q2-render-N.log 2>&1`; summarize with `python3 ~/github/q2-migration/tools/q2-log-summary.py`. Repeat until all 26 pages render with no errors.
4. Decide on `freeze`: if q2 ignores it, remove `execute: freeze` and stop tracking `_freeze/` only after the user agrees (this changes how collaborators render).

### 5. Configuration (`_quarto.yml`)

- Add `quarto-required: "^2"`.
- Check each `book:` and `format.html` key against `q2 get-config` and the rendered site; remove or replace keys q2 does not support.
- Add `project.resources` for files that only raw HTML refers to, if the asset check finds any.

### 6. Compare with the reference (`q2-compare-sites`)

Run in this order, REF = `~/content/website-q2-ref/quarto-1/_book`, CAND = `_book`:

```bash
T=~/github/q2-migration/tools
python3 $T/site-text-diff.py REF CAND --show 5
python3 $T/site-text-diff.py REF CAND --chrome
python3 $T/site-asset-check.py CAND
python3 $T/site-asset-check.py REF CAND --comparative-only --links
python3 $T/site-css-hooks.py REF CAND --css includes/aml4td.scss
node $T/site-visual-diff.mjs REF CAND --out ../website-q2-ref/visual-out --pages index.html,chapters/resampling.html,chapters/cls-metrics.html,chapters/cls-neural-nets.html,chapters/grid-search.html
```

Then look at those pages with `q2 preview --static`. Check specifically: figure, table, equation and algorithm numbering; citations and the reference list; shinylive apps load; KaTeX math; sidebar parts; search.

Classify each difference: accepted change, project problem, known q2 problem, new q2 problem. Numeric differences from re-executed code (vs. frozen results) are expected; separate them from text loss.

### 7. Publishing

- `previews/2-publish-dev.sh:189`: `quarto render --output-dir` becomes `q2 render`. The guides report `--output-dir` as broken in projects up to 0.48.0, so test it on 2.0.51; if still wrong, set `project.output-dir` in the generated `_quarto-dev-<slug>.yml` profile instead. Confirm `QUARTO_PROFILE` works (`q2 docs llms guides/projects/profiles.md`).
- `previews/dev-site-lib.sh`, `previews/README.md`, `release.md`, `README.md`: `quarto` commands become `q2`; check `q2 publish gh-pages --help` for a `--no-render` equivalent.
- `chapters/contributing.qmd:65-73`: version call and `quarto add` lines become `q2`.
- Do not publish to production or to `dev.aml4td.org` without explicit approval. Test the preview script up to, but not including, the push.

### 8. Report

Write `~/content/website-q2-ref/MIGRATION-NOTES.md` using the structure in `skills/q2-migrate/SKILL.md` (environment, result table, changes, q2 problems, open items). For each new q2 problem, make a minimal made-up repro; the user decides whether to report it. Archive this plan to `plans/2026-12-10-q2-migration.md`.

## Files that change

- `_quarto.yml`
- `chapters/cls-linear.qmd`, `cls-neural-nets.qmd`, `cls-trees.qmd`, `embeddings.qmd`, `initial-data-splitting.qmd`, `iterative-search.qmd`, `cls-metrics.qmd`, `contributing.qmd`; front matter of the 23 chapters with `cache.path`
- `_extensions/leovan/pseudocode/pseudocode.lua` (others only if testing shows a need)
- `previews/2-publish-dev.sh`, `previews/dev-site-lib.sh`, `previews/README.md`, `release.md`, `README.md`
- Possibly `.gitignore`, `_freeze/`

Prose changes are syntax only. Any fix that changes visible text is listed in the notes and raised first.

## Verification

- `q2 render --dry-run --strict`: 0 errors; remaining warnings are each explained or turned off with a reason.
- Full `q2 render`: 26 of 26 pages, no `profile-pass skipped`, no `error: while rendering`.
- `site-text-diff.py`: no page with missing text; remaining diffs classified.
- `site-asset-check.py CAND --links`: no broken references.
- Browser check of the five pages above at desktop and phone widths.
- `previews/2-publish-dev.sh` dry test builds a preview folder correctly (no push).
