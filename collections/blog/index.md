---
layout: base
page_title: Blog
---

<ul>
{% for post in collections.posts %}
<li>{% if post.date %}{{ post.date }} — {% endif %}<a href="{{ post.url }}">{{ post.page_title }}</a></li>
{% endfor %}
</ul>

