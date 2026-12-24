---
layout: publications
page_title: Publications
---

## Papers

<ul>
{% for pub in data.papers.papers %}
<li><p>{% autoescape false %}{{ pub.citation }}{% endautoescape %}</p></li>
{% endfor %}
</ul>

## Theses

<ul>
{% for pub in data.papers.theses %}
<li><p>{% autoescape false %}{{ pub.citation }}{% endautoescape %}</p></li>
{% endfor %}
</ul>
