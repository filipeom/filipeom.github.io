---
layout: publications
page_title: Publications
---

<ul>
{% for pub in papers %}
<li>{% autoescape false %}{{ pub.citation }}{% endautoescape %}</li>
{% endfor %}
</ul>

<ul>
{% for pub in theses %}
<li>{% autoescape false %}{{ pub.citation }}{% endautoescape %}</li>
{% endfor %}
</ul>
