---
layout: base
page_title: Blog
---

<p><a class="feed-button" href="{{ site.base_url }}/blog/atom.xml">Subscribe</a></p>

<ul>
{% for post in posts %}
<li>{% if post.date %}{{ post.date }} — {% endif %}<a href="{{ post.url }}">{{ post.page_title }}</a></li>
{% endfor %}
</ul>

