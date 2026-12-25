Broken inputs are reported with their file, the remaining pages are still
built, and the build exits with an error.

  $ cp -RL fixture site && chmod -R u+w site && cd site
  $ blogger run 2> log
  [1]
  $ grep -E '\[(WARNING|ERROR)\]' log | sort
  blogger: [ERROR] blog/posts/bad-date.md: invalid date "yesterday": expected RFC 3339 datetime (e.g. 2024-01-31T12:00:00+00:00) or plain date (2024-01-31)
  blogger: [ERROR] build failed with 9 error(s)
  blogger: [ERROR] pages/bad-draft.md: front matter key "draft" must be a boolean
  blogger: [ERROR] pages/bad-page-template.md: templates/index.html: template error line 3, col 1, token
  blogger: [ERROR] pages/bad-yaml.md: invalid front matter: error calling parser: did not find expected ',' or ']' character 0 position 0 returned: 0
  blogger: [ERROR] pages/no-front-matter.md: missing front matter (a page must define a layout)
  blogger: [ERROR] pages/no-layout.md: a page must define a layout
  blogger: [ERROR] pages/not-a-mapping.md: front matter must be a YAML mapping
  blogger: [ERROR] pages/unknown-layout.md: templates/fancy.html: no such file
  blogger: [ERROR] pages/unterminated.md: unterminated front matter (missing closing "---")
  blogger: [WARNING] sitemap: site.url is not set, skipping sitemap

Pages without errors are generated, and the blog index only lists good posts:

  $ find _build/_html -type f | sort
  _build/_html/blog/good.html
  _build/_html/blog/index.html
  _build/_html/good.html
  _build/_html/publications.html
  $ cat _build/_html/blog/index.html
  <main><ul><li>Good post</li></ul>
  </main>

A missing or invalid config stops the build before anything is generated:

  $ rm -r _build
  $ printf 'nav: not-a-list\n' > _config.yaml
  $ blogger run 2> log
  [1]
  $ grep -E '\[(WARNING|ERROR)\]' log
  blogger: [ERROR] _config.yaml: Was expecting 'list' but got a different type

  $ rm _config.yaml
  $ blogger run 2> log
  [1]
  $ grep -E '\[(WARNING|ERROR)\]' log
  blogger: [ERROR] _config.yaml: no such file
  $ test -e _build || echo 'no output generated'
  no output generated
