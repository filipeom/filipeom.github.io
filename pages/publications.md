---
layout: base
page_title: Publications
---

## Papers

<ul>
{% for pub in data.papers %}{% if pub.type != 'phdthesis' and pub.type != 'mastersthesis' %}
<li><p><em>{{ pub.title }}</em>. {% for a in pub.authors %}{% if not loop.first %}{% if loop.last %} and {% else %}, {% endif %}{% endif %}{% if a == author.name %}<strong>{{ a }}</strong>{% else %}{{ a }}{% endif %}{% endfor %}{% if pub.venue %}. {% if pub.type == 'inproceedings' %}In {{ pub.venue }}{% if pub.abbr %} ({% if pub.year %}{{ pub.abbr }}'{% set y2 = pub.year % 100 %}{% if y2 < 10 %}0{% endif %}{{ y2 }}{% endif %}){% elif pub.year %} ({{ pub.year }}){% endif %}{% elif pub.type == 'article' %}{{ pub.venue }}{% if pub.year %} ({{ pub.year }}){% endif %}{% else %}{{ pub.venue }}{% endif %}.{% else %}.{% endif %}{% if pub.pdf %} [<a href="{{ pub.pdf_url }}">pdf</a>]{% endif %}{% if pub.code %} [<a href="{{ pub.code }}">code</a>]{% endif %}</p></li>
{% endif %}{% endfor %}
</ul>

## Theses

<ul>
{% for pub in data.papers %}{% if pub.type == 'phdthesis' or pub.type == 'mastersthesis' %}
<li><p><em>{{ pub.title }}</em>. {% for a in pub.authors %}{% if not loop.first %}{% if loop.last %} and {% else %}, {% endif %}{% endif %}{% if a == author.name %}<strong>{{ a }}</strong>{% else %}{{ a }}{% endif %}{% endfor %}{% if pub.venue %}. {% if pub.type == 'inproceedings' %}In {{ pub.venue }}{% if pub.abbr %} ({% if pub.year %}{{ pub.abbr }}'{% set y2 = pub.year % 100 %}{% if y2 < 10 %}0{% endif %}{{ y2 }}{% endif %}){% elif pub.year %} ({{ pub.year }}){% endif %}{% elif pub.type == 'article' %}{{ pub.venue }}{% if pub.year %} ({{ pub.year }}){% endif %}{% elif pub.type == 'phdthesis' %}PhD Thesis, {{ pub.venue }}{% if pub.year %} ({{ pub.year }}){% endif %}{% elif pub.type == 'mastersthesis' %}MSc Thesis, {{ pub.venue }}{% if pub.year %} ({{ pub.year }}){% endif %}{% else %}{{ pub.venue }}{% endif %}.{% else %}.{% endif %}{% if pub.pdf %} [<a href="{{ pub.pdf_url }}">pdf</a>]{% endif %}{% if pub.code %} [<a href="{{ pub.code }}">code</a>]{% endif %}</p></li>
{% endif %}{% endfor %}
</ul>
