For deterministic cmdliner outputs
  $ export NO_COLOR=1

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

--clean refuses to delete the source directory, an ancestor of it, or any
directory containing a _config.yaml:

  $ cp -RL ../fixture clean-test && chmod -R u+w clean-test && cd clean-test
  $ echo sentinel > keep.txt
  $ blogger run --clean -y --output . 2> log; echo "exit=$?"
  exit=1
  $ grep -E '\[(WARNING|ERROR)\]' log
  blogger: [ERROR] refusing to clean ".": it contains a _config.yaml
  $ test -f keep.txt && echo 'keep.txt survived'
  keep.txt survived

  $ echo sentinel > ../clean-sentinel.txt
  $ blogger run --clean -y --output .. 2> log; echo "exit=$?"
  exit=1
  $ grep -E '\[(WARNING|ERROR)\]' log
  blogger: [ERROR] refusing to clean "..": it is the source directory or contains it
  $ test -f ../clean-sentinel.txt && echo 'clean-sentinel.txt survived'
  clean-sentinel.txt survived

  $ mkdir elsewhere && echo sentinel > elsewhere/keep.txt
  $ printf 'x\n' > elsewhere/_config.yaml
  $ blogger run --clean -y --output elsewhere 2> log; echo "exit=$?"
  exit=1
  $ grep -E '\[(WARNING|ERROR)\]' log
  blogger: [ERROR] refusing to clean "elsewhere": it contains a _config.yaml
  $ test -f elsewhere/keep.txt && echo 'elsewhere/keep.txt survived'
  elsewhere/keep.txt survived

A relative --output that escapes the source directory is refused with a
clear message (use an absolute path to write elsewhere), while an absolute
sibling path is not refused (the build still fails on the fixture's own
errors, but the output directory is created):

  $ blogger run --clean -y --output ../sibling-out 2> log; echo "exit=$?"
  exit=1
  $ grep -E '\[(WARNING|ERROR)\]' log
  blogger: [ERROR] refusing to clean "../sibling-out": relative --output must stay within the source directory (use an absolute path to write elsewhere)

  $ blogger run --clean -y --output "$PWD/../sibling-out" 2> log; echo "exit=$?"
  exit=1
  $ grep -q refusing log || echo 'not refused'
  not refused
  $ test -d ../sibling-out && echo 'sibling-out created'
  sibling-out created

An empty --output is rejected at parse time, before anything runs:

  $ blogger run --output '' 2> log; echo "exit=$?"
  exit=124
  $ grep 'must not be empty' log
  blogger: option '--output': --output directory must not be empty
