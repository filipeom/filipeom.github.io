---
layout: base
page_title: Projects
---

Here is a list of projects I contribute to or have contributed to.

## Small experiments

- [Wasm vs JS Interaction Benchmak](/wasm-dom)
- [Will you be my valentine?](/pedido)

## Open Source Projects

<ul>
{% for proj in data.projects.open_source %}
<li><a href="{{ proj.url }}">{{ proj.label }}</a></li>
{% endfor %}
</ul>
