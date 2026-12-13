# Blogger

A static site generator built with OCaml 5 and Eio, using direct-style fibers
for concurrent asset and page generation.

## Usage

```sh
dune exec -- blogger run
```

This reads `_config.yaml` (site identity, base URL, navigation), the Markdown
pages in `pages/`, the posts in `blog/posts/`, and the bibliography in
`data/papers.bib`, and writes the generated site to `_build/_html`.

- **Pages** have YAML front matter with a `layout` key (`base`, `index`,
  `post`, or `publications`).
- **Publications** are generated from `data/papers.bib`; the page body is a
  template loop over the `papers` and `theses` models.
- Set `site.base_url` in `_config.yaml` to a non-empty path (e.g. `/blog`) to
  deploy under a sub-path.
