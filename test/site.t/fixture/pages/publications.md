---
layout: publications
page_title: Publications
---

<ul>
{% for pub in data.papers.papers %}
<li>{% autoescape false %}{{ pub.citation }}{% endautoescape %}</li>
{% endfor %}
</ul>

<ul>
{% for pub in data.papers.theses %}
<li>{% autoescape false %}{{ pub.citation }}{% endautoescape %}</li>
{% endfor %}
</ul>
