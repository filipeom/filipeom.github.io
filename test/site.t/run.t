Copy the fixture with symlinks resolved: dune's sandbox symlinks dependencies,
and Eio's [cwd] refuses to follow symlinks that leave it.

  $ cp -RL fixture site && chmod -R u+w site && cd site

With [--clean -y], stale output from a previous build is removed first
([-y] skips the confirmation prompt):

  $ mkdir -p _build/_html/old && echo stale > _build/_html/stale.html && echo stale > _build/_html/old/stale.html
  $ mkdir -p _build/_html/.old && echo stale > _build/_html/.old/stale.html && echo stale > _build/_html/.DS_Store

Hidden entries are not scanned: the page without front matter under a hidden
directory, the hidden collection post, the collection README, the hidden
assets and the invalid hidden data file would each error, appear in the
output, or be listed as a post if they were picked up.

  $ mkdir -p pages/.github blog/posts/.hidden
  $ printf 'no front matter\n' > pages/.github/bug.md
  $ printf 'no front matter\n' > blog/posts/.hidden/bad.md
  $ printf 'not a post\n' > blog/posts/README.md
  $ printf 'junk\n' > assets/.DS_Store
  $ printf 'junk\n' > assets/img/.hidden.svg
  $ printf 'not: [valid yaml\n' > data/.hidden.yaml

Build the fixture site:

  $ blogger run --clean -y 2> log

Warnings and errors (debug output is ignored, and sorted because pages are
built concurrently):

  $ grep -E '\[(WARNING|ERROR)\]' log | sort
  blogger: [WARNING] blog/posts/undated.md: post has no date

Generated files:

  $ find _build/_html -type f | sort
  _build/_html/about.html
  _build/_html/blog/2024-01-01_older.html
  _build/_html/blog/2024-06-01_newer.html
  _build/_html/blog/atom.xml
  _build/_html/blog/index.html
  _build/_html/blog/undated.html
  _build/_html/css/style.css
  _build/_html/foo/bar.html
  _build/_html/img/icons/dot.svg
  _build/_html/index.html
  _build/_html/literal.html
  _build/_html/publications.html
  _build/_html/robots.txt
  _build/_html/sitemap.xml

Pages:

  $ cat _build/_html/index.html
  <!DOCTYPE html>
  <html lang="en">
  <head>
  <title>Home | Test Site</title>
  <meta name="description" content="The home page">
  <meta name="author" content="Jane Doe">
  <link rel="canonical" href="https://example.com/index.html">
  <meta property="og:url" content="https://example.com/index.html">
  <meta name="custom" content="Custom Value">
  <meta name="x-data" content="Extra Title true">
  <link rel="stylesheet" href="/css/style.css">
  </head>
  <body>
  <nav><a href="/">Home</a><a href="/blog/index.html">Blog</a></nav>
  
  <main><h1>Home</h1><img src="/img/me.png"><p>Hello, I'm <em>Jane</em>.</p>
  </main>
  </body>
  </html>


  $ cat _build/_html/about.html
  <!DOCTYPE html>
  <html lang="en">
  <head>
  <title>About | Test Site</title>
  <meta name="description" content="">
  <meta name="author" content="Jane Doe">
  <link rel="canonical" href="https://example.com/about.html">
  <meta property="og:url" content="https://example.com/about.html">
  <meta name="custom" content="Custom Value">
  <meta name="x-data" content="Extra Title true">
  <link rel="stylesheet" href="/css/style.css">
  </head>
  <body>
  <nav><a href="/">Home</a><a href="/blog/index.html">Blog</a></nav>
  
  <main><h1>About</h1><p>Above the rule.</p>
  <hr>
  <p>Below the rule.</p>
  <p>Page title: About.</p>
  <h2 id="a-section-heading"><a class="anchor" aria-hidden="true" href="#a-section-heading"></a>A Section Heading</h2>
  <p><del>struck</del></p>
  <div role="region"><table>
  <tr>
  <th>A</th>
  <th>B</th>
  </tr>
  <tr>
  <td>1</td>
  <td>2</td>
  </tr>
  </table></div><p>A note.<sup><a href="#fn-1" id="ref-1-fn-1" role="doc-noteref" class="fn-label">[1]</a></sup></p>
  <p><a href="foo.html">Relative md</a> <a href="foo/bar.html#head">anchored md</a> <a href="https://example.com/x.md">external</a> <a href="/rooted.md">absolute</a> <a href="ref.html" title="Ref Title">reference</a></p>
  <section role="doc-endnotes"><ol>
  <li id="fn-1">
  <p>The footnote.</p>
  <span><a href="#ref-1-fn-1" role="doc-backlink" class="fn-label">↩︎︎</a></span></li></ol></section>
  </main>
  </body>
  </html>


  $ cat _build/_html/literal.html
  <!DOCTYPE html>
  <html lang="en">
  <head>
  <title>Literal | Test Site</title>
  <meta name="description" content="">
  <meta name="author" content="Jane Doe">
  <link rel="canonical" href="https://example.com/literal.html">
  <meta property="og:url" content="https://example.com/literal.html">
  <meta name="custom" content="Custom Value">
  <meta name="x-data" content="Extra Title true">
  <link rel="stylesheet" href="/css/style.css">
  </head>
  <body>
  <nav><a href="/">Home</a><a href="/blog/index.html">Blog</a></nav>
  
  <main><h1>Literal</h1><p>Literal {{ page_title }} braces.</p>
  </main>
  </body>
  </html>

  $ cat _build/_html/publications.html
  <!DOCTYPE html>
  <html lang="en">
  <head>
  <title>Publications | Test Site</title>
  <meta name="description" content="">
  <meta name="author" content="Jane Doe">
  <link rel="canonical" href="https://example.com/publications.html">
  <meta property="og:url" content="https://example.com/publications.html">
  <meta name="custom" content="Custom Value">
  <meta name="x-data" content="Extra Title true">
  <link rel="stylesheet" href="/css/style.css">
  </head>
  <body>
  <nav><a href="/">Home</a><a href="/blog/index.html">Blog</a></nav>
  
  <main><h1>Publications</h1><ul>
  
  <li><em>A Conference Paper</em>. <strong>Jane Doe</strong> and João André. In Proceedings of a Conference (CONF'24). [<a href="/pdf/doe24.pdf">pdf</a>] [<a href="https://example.com/code">code</a>]</li>
  
  <li><em>A Journal Paper</em>. Hans Müller and <strong>Jane Doe</strong>. Some Journal (2023). [<a href="https://example.com/paper.pdf">pdf</a>]</li>
  
  </ul>
  <ul>
  
  <li><em>A Thesis</em>. <strong>Jane Doe</strong>. PhD Thesis, Some University (2025).</li>
  
  </ul>
  </main>
  </body>
  </html>







Blog index, newest first and undated posts last:

  $ cat _build/_html/blog/index.html
  <!DOCTYPE html>
  <html lang="en">
  <head>
  <title>Blog | Test Site</title>
  <meta name="description" content="">
  <meta name="author" content="Jane Doe">
  <link rel="canonical" href="https://example.com/blog/index.html">
  <meta property="og:url" content="https://example.com/blog/index.html">
  <meta name="custom" content="Custom Value">
  <meta name="x-data" content="Extra Title true">
  <link rel="stylesheet" href="/css/style.css">
  </head>
  <body>
  <nav><a href="/">Home</a><a href="/blog/index.html">Blog</a></nav>
  
  <main><h1>Blog</h1><ul>
  
  <li>2024-06-01 <a href="/blog/2024-06-01_newer.html">Newer Post</a></li>
  
  <li>2024-01-01 <a href="/blog/2024-01-01_older.html">Older Post</a></li>
  
  <li><a href="/blog/undated.html">Undated Post</a></li>
  
  </ul>
  </main>
  </body>
  </html>






Atom feed (dated entries only, newest first):

  $ cat _build/_html/blog/atom.xml
  <?xml version="1.0" encoding="utf-8"?>
  <feed xmlns="http://www.w3.org/2005/Atom">
  <title>Test Site</title>
  <id>https://example.com/blog/</id>
  <link href="https://example.com/blog/"/>
  <updated>2024-06-01T10:00:00Z</updated>
  <author><name>Jane Doe</name></author>
  <entry>
  <title>Newer Post</title>
  <id>https://example.com/blog/2024-06-01_newer.html</id>
  <link href="https://example.com/blog/2024-06-01_newer.html"/>
  <published>2024-06-01T10:00:00Z</published>
  <updated>2024-06-01T10:00:00Z</updated>
  <content type="html">&lt;p&gt;A &lt;a href=&quot;https://example.com&quot;&gt;link&lt;/a&gt;.&lt;/p&gt;
  </content>
  </entry>
  <entry>
  <title>Older Post</title>
  <id>https://example.com/blog/2024-01-01_older.html</id>
  <link href="https://example.com/blog/2024-01-01_older.html"/>
  <published>2024-01-01T00:00:00Z</published>
  <updated>2024-01-01T00:00:00Z</updated>
  <summary>The first post.</summary>
  <content type="html">&lt;div class=&quot;highlight&quot;&gt;&lt;pre&gt;&lt;span&gt;&lt;/span&gt;&lt;span class=&quot;k&quot;&gt;let&lt;/span&gt; &lt;span class=&quot;n&quot;&gt;x&lt;/span&gt; &lt;span class=&quot;o&quot;&gt;=&lt;/span&gt; &lt;span class=&quot;mi&quot;&gt;1&lt;/span&gt;
  &lt;/pre&gt;&lt;/div&gt;
  
  &lt;pre&gt;&lt;code&gt;plain block
  &lt;/code&gt;&lt;/pre&gt;
  &lt;h2 id=&quot;notes&quot;&gt;&lt;a class=&quot;anchor&quot; aria-hidden=&quot;true&quot; href=&quot;#notes&quot;&gt;&lt;/a&gt;Notes&lt;/h2&gt;
  &lt;p&gt;Some notes.&lt;/p&gt;
  </content>
  </entry>
  </feed>

Sitemap (every built page, sorted):

  $ cat _build/_html/sitemap.xml
  <?xml version="1.0" encoding="UTF-8"?>
  <urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
  <url><loc>https://example.com/about.html</loc></url>
  <url><loc>https://example.com/blog/2024-01-01_older.html</loc></url>
  <url><loc>https://example.com/blog/2024-06-01_newer.html</loc></url>
  <url><loc>https://example.com/blog/index.html</loc></url>
  <url><loc>https://example.com/blog/undated.html</loc></url>
  <url><loc>https://example.com/foo/bar.html</loc></url>
  <url><loc>https://example.com/index.html</loc></url>
  <url><loc>https://example.com/literal.html</loc></url>
  <url><loc>https://example.com/publications.html</loc></url>
  </urlset>

Posts:

  $ cat _build/_html/blog/2024-01-01_older.html
  <!DOCTYPE html>
  <html lang="en">
  <head>
  <title>Older Post | Test Site</title>
  <meta name="description" content="">
  <meta name="author" content="Jane Doe">
  <link rel="canonical" href="https://example.com/blog/2024-01-01_older.html">
  <meta property="og:url" content="https://example.com/blog/2024-01-01_older.html">
  <meta name="custom" content="Custom Value">
  <meta name="x-data" content="Extra Title true">
  <link rel="stylesheet" href="/css/style.css">
  </head>
  <body>
  <nav><a href="/">Home</a><a href="/blog/index.html">Blog</a></nav>
  
  <main><h1>Older Post</h1><time>2024-01-01</time><p class="summary">The first post.</p><div class="highlight"><pre><span></span><span class="k">let</span> <span class="n">x</span> <span class="o">=</span> <span class="mi">1</span>
  </pre></div>
  
  <pre><code>plain block
  </code></pre>
  <h2 id="notes"><a class="anchor" aria-hidden="true" href="#notes"></a>Notes</h2>
  <p>Some notes.</p>
  </main>
  </body>
  </html>



  $ cat _build/_html/blog/2024-06-01_newer.html
  <!DOCTYPE html>
  <html lang="en">
  <head>
  <title>Newer Post | Test Site</title>
  <meta name="description" content="">
  <meta name="author" content="Jane Doe">
  <link rel="canonical" href="https://example.com/blog/2024-06-01_newer.html">
  <meta property="og:url" content="https://example.com/blog/2024-06-01_newer.html">
  <meta name="custom" content="Custom Value">
  <meta name="x-data" content="Extra Title true">
  <link rel="stylesheet" href="/css/style.css">
  </head>
  <body>
  <nav><a href="/">Home</a><a href="/blog/index.html">Blog</a></nav>
  
  <main><h1>Newer Post</h1><time>2024-06-01</time><p>A <a href="https://example.com">link</a>.</p>
  </main>
  </body>
  </html>


  $ cat _build/_html/blog/undated.html
  <!DOCTYPE html>
  <html lang="en">
  <head>
  <title>Undated Post | Test Site</title>
  <meta name="description" content="">
  <meta name="author" content="Jane Doe">
  <link rel="canonical" href="https://example.com/blog/undated.html">
  <meta property="og:url" content="https://example.com/blog/undated.html">
  <meta name="custom" content="Custom Value">
  <meta name="x-data" content="Extra Title true">
  <link rel="stylesheet" href="/css/style.css">
  </head>
  <body>
  <nav><a href="/">Home</a><a href="/blog/index.html">Blog</a></nav>
  
  <main><h1>Undated Post</h1><nav class="toc"><ul>
  <li class="toc-1"><a href="#top-heading">Top Heading</a></li>
  <li class="toc-2"><a href="#details">Details</a></li>
  <li class="toc-2"><a href="#details-1">Details</a></li>
  </ul></nav><p>No date here.</p>
  <h1 id="top-heading"><a class="anchor" aria-hidden="true" href="#top-heading"></a>Top Heading</h1>
  <h2 id="details"><a class="anchor" aria-hidden="true" href="#details"></a>Details</h2>
  <p>Some details.</p>
  <h2 id="details-1"><a class="anchor" aria-hidden="true" href="#details-1"></a>Details</h2>
  <p>More details.</p>
  </main>
  </body>
  </html>

Drafts ([draft: true] pages and posts above) are skipped by default: they are
absent from the file list, blog index and feed. With [--drafts] they are built
and listed, but drafts still never appear in the feed:

  $ blogger run --drafts 2> log
  $ find _build/_html -type f | sort
  _build/_html/about.html
  _build/_html/blog/2024-01-01_older.html
  _build/_html/blog/2024-06-01_newer.html
  _build/_html/blog/atom.xml
  _build/_html/blog/draft.html
  _build/_html/blog/index.html
  _build/_html/blog/undated.html
  _build/_html/css/style.css
  _build/_html/draft.html
  _build/_html/foo/bar.html
  _build/_html/img/icons/dot.svg
  _build/_html/index.html
  _build/_html/literal.html
  _build/_html/publications.html
  _build/_html/robots.txt
  _build/_html/sitemap.xml
  $ grep -q 'Draft Post' _build/_html/blog/atom.xml || echo 'draft post not in feed'
  draft post not in feed
  $ grep -q 'blog/draft' _build/_html/sitemap.xml || echo 'draft post not in sitemap'
  draft post not in sitemap
  $ cat _build/_html/blog/index.html
  <!DOCTYPE html>
  <html lang="en">
  <head>
  <title>Blog | Test Site</title>
  <meta name="description" content="">
  <meta name="author" content="Jane Doe">
  <link rel="canonical" href="https://example.com/blog/index.html">
  <meta property="og:url" content="https://example.com/blog/index.html">
  <meta name="custom" content="Custom Value">
  <meta name="x-data" content="Extra Title true">
  <link rel="stylesheet" href="/css/style.css">
  </head>
  <body>
  <nav><a href="/">Home</a><a href="/blog/index.html">Blog</a></nav>
  
  <main><h1>Blog</h1><ul>
  
  <li>2024-07-01 <a href="/blog/draft.html">Draft Post</a></li>
  
  <li>2024-06-01 <a href="/blog/2024-06-01_newer.html">Newer Post</a></li>
  
  <li>2024-01-01 <a href="/blog/2024-01-01_older.html">Older Post</a></li>
  
  <li><a href="/blog/undated.html">Undated Post</a></li>
  
  </ul>
  </main>
  </body>
  </html>

