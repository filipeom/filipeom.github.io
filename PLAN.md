# Plan: turning `blogger` into a general static site generator

Ordered roughly by priority. Each phase builds on the previous one. Add or
update a cram test (`test/*.t`) with every change, and `dune promote` only
intentional output changes.

## Done

- [x] Snapshot test of the generator output (`test/site.t`), run in CI.
- [x] Errors instead of crashes: each problem is reported with its file, the
      rest of the site still builds, and the exit code is 1 (`test/errors.t`).
- [x] Output directory is created up front; `assets/`, `pages/`, `blog/` and
      `blog/posts/` are optional.
- [x] Remove the leftover `yocaml` entry from `.gitignore`.
- [x] `@phdthesis` citations have no venue (`school` is a typed field for
      `Bib.Phdthesis`, not an extra tag).
- [x] Cmarkit extensions: `Doc.of_string ~strict:false` (tables, footnotes,
      strikethrough) and `~heading_auto_ids:true` (heading anchors).
- [x] Accept plain dates (`2024-01-31`) as well as RFC 3339 in front matter.
- [x] `-v`/`-q` flags via `logs.cli` and `fmt.cli`; default to warnings
      instead of the hard-coded `Logs.Debug` in `Blog.init`.
- [x] Configurable output directory (`--output`). The default stays
      `_build/_html` on purpose.
- [x] Clean the output directory before building, so deleted pages don't
      stay around.
- [x] Open layouts: `layout: foo` renders `templates/foo.html`, and all front
      matter is passed to the template as-is. Keep typed validation only for
      keys the generator itself uses (`date`, `draft`, ...). Replaces the
      closed `Page.t` variant and `Page.get_template`.
- [x] Free-form config: a `params:` map (or any unknown key) exposed to
      templates, instead of fixed `Config.author` fields like `orcid` and
      `scholar`. Move the site-specific JSON-LD into this site's templates.
- [x] Data files: load every file in `data/` (yaml, json, bib) into
      `data.<name>` for all templates, instead of special-casing
      `data/papers.bib` and the `publications` layout.
- [x] Collections: configurable directory, URL pattern and sort key, instead
      of hard-coded `blog/posts` and `/blog/` in `create_posts` and
      `create_blog_index`.
- [x] Recursive pages: `pages/foo/bar.md` builds `foo/bar.html`
      (`create_pages` only reads the top level).
- [x] Atom feed for collections.
- [x] Every page body is a Jingoo template (opt out with `template: false`).
      Code in a template page is still a problem; see the known bugs.
- [x] Drafts: `draft: true`, only built with `--drafts`.
- [x] `sitemap.xml`, canonical URLs and `og:url` (from `site.url`).
- [x] Table of contents from headings.
- [x] The notes collection uses the default date sort, but notes have no
      dates, so every build warns "post has no date". Set `sort: title` on it
      in `_config.yaml`.

## Known bugs

Most serious first.

- [ ] `--clean` can delete the whole project. `build` removes everything in
      the output directory without checking what it is, so
      `--clean -y --output .` (or an absolute path such as `--output ~`)
      wipes the sources and `.git`. Refuse to clean the source directory, any
      directory above it, and anything containing `_config.yaml`.
- [ ] Code containing `{{` or `{%` breaks the page. `render_body` runs Jingoo
      on the HTML Cmarkit produced, so inline code (`` `{{ x }}` ``), fenced
      blocks (Rust `println!("{{}}")`) and pygmentize output are parsed as
      template syntax, and the page fails with `template error`. Fix: write
      `{` as `&#123;` when rendering code spans, code blocks and pygmentize
      output, so code is never templated.
- [ ] Double quotes in template tags in Markdown prose fail
      (`{{ "hello" }}`): Cmarkit turns `"` into `&quot;` before Jingoo sees it.
      Document that template logic belongs in HTML blocks or uses single
      quotes.
- [ ] Whole numbers from YAML or JSON render as floats: `year: 2024` in
      `params`, `count: 7` in front matter, or `3` in `data/*.json` print as
      `2024.`, `7.` and `3.`. `Jingoo_build.Types.yaml` maps every number to
      `Tfloat`; emit `Tint` when the value is whole.
- [ ] Hidden files and folders are scanned. `Path.iter` doesn't skip
      dot-entries, so `notes/.github/bug.md` is built as a page (and fails
      with "missing front matter"), and assets copy files like `.DS_Store`.
      Skip names starting with `.` (and maybe `_`), and consider skipping
      `README.md` in collections (relevant for the notes submodule).
- [ ] Config variables override front matter with the same name. A post with
      `author: Guest Writer` renders `{{ author.name }}` as the config author;
      the same goes for `site`, `nav`, `params` and `data`. Expose page
      variables as `page.*` to avoid the clash.
- [ ] A collection with `feed: true` but no `index` silently produces no
      feed. Build the feed anyway, or warn.
- [ ] `--output ""` crashes with an uncaught exception (exit 125) from
      `Fpath.v ""`. Reject it with a clear error.
- [ ] The Atom feed has no `<link rel="self" href=".../atom.xml"/>`, which
      feed validators warn about.
- [ ] Canonical URLs and the sitemap use `/index.html` while the nav links to
      `/`. Emit directory URLs for `index.html` pages.
- [ ] Templates use the raw `site.url`, so a trailing slash in the config
      gives `//` in canonical and `og:url` links. Expose the normalized value
      (as `Config.site_url` already does for the feed and sitemap).
- [ ] Symlinked sources pointing outside the project fail with "Invalid
      cross-device link" (Eio's sandboxed `cwd`). Either open the source root
      with `Eio.Stdenv.fs` or report a clear error.
- [ ] Config type errors don't name the field (`nav: not-a-list` gives "Was
      expecting 'list' but got a different type"). The message comes from
      `ppx_deriving_yaml`.

## Site fixes (not generator bugs)

- [ ] In `assets/css/style.css`, the footnote rules were inserted between the
      "Below ~1180px" comment and the `@media` block it describes.

## Phase 3: features

- [ ] Slugs and dates from filenames (`2024-01-31_title.md` gives date
      2024-01-31 and slug `title`), with an optional `slug:` override, and
      pretty URLs (`/blog/title/`).
- [ ] Tags or categories, with generated index pages and pagination.

## Phase 4: developer experience

- [ ] `blogger serve`: watch, rebuild and live-reload. Bind to `127.0.0.1` by
      default; listening on other interfaces only with an explicit `--host`.
- [ ] CLI flags: `--source` and `--base-url` (preview deploys under a
      sub-path). `--output` is done.
- [ ] `blogger new post "Title"` to create a post with front matter.
- [ ] Caching: compiled templates (currently read from disk for every page)
      and pygmentize output keyed by a hash of the code (currently one
      process per code block).
- [ ] Broken-link check after the build (internal links and assets).
- [ ] Incremental rebuilds.

## Phase 5: packaging

- [ ] Move the generator to its own repository (`dune-project` already
      points at `filipeom/blogger`) and make this site depend on it.
- [ ] Ship default templates and an example site with the generator.
- [ ] Document the front matter keys, template variables and config format.
- [ ] Decide how to handle the Pygments version dependency in
      `test/site.t` (pin it in the flake, or test highlighting separately).
