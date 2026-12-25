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
- [x] `@phdthesis` citations have no venue. `Publication.of_entry` looks up
      `school` among the extra tags, but `bib` parses it as a typed field for
      `Bib.Phdthesis`. The wrong output is currently locked in `test/site.t`.
- [x] Cmarkit extensions: `Doc.of_string ~strict:false` (tables, footnotes,
      strikethrough) and `~heading_auto_ids:true` (heading anchors).
- [x] Accept plain dates (`2024-01-31`) as well as RFC 3339 in front matter.
- [x] `-v`/`-q` flags via `logs.cli` and `fmt.cli`; default to warnings
      instead of the hard-coded `Logs.Debug` in `Blog.init`.
- [x] Configurable output directory (`--output`), defaulting to something
      outside dune's `_build`, which `dune clean` deletes.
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

## Known bugs

- [ ] Symlinked sources pointing outside the project fail with "Invalid
      cross-device link" (Eio's sandboxed `cwd`). Either open the source root
      with `Eio.Stdenv.fs` or report a clear error.
- [ ] Config type errors don't name the field (`nav: not-a-list` gives "Was
      expecting 'list' but got a different type"). The message comes from
      `ppx_deriving_yaml`.
- [ ] Only the blog index and the publications page run their body through
      Jingoo; in other pages `{% ... %}` is output literally. Decide on one
      rule (probably: every page body is a template) and apply it everywhere.

## Phase 3: features

- [ ] `sitemap.xml`, canonical URLs and `og:url` (from `site.url`).
- [ ] Drafts: `draft: true`, only built with `--drafts`.
- [ ] Slugs and dates from filenames (`2024-01-31_title.md` gives date
      2024-01-31 and slug `title`), with an optional `slug:` override, and
      pretty URLs (`/blog/title/`).
- [ ] Tags or categories, with generated index pages and pagination.
- [ ] Table of contents from headings.

## Phase 4: developer experience

- [ ] `blogger serve`: watch, rebuild and live-reload. Bind to `127.0.0.1` by
      default; listening on other interfaces only with an explicit `--host`.
- [ ] CLI flags: `--source`, `--output`, `--base-url` (preview deploys under
      a sub-path).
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
