# citation - poetry chat components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

## citation (`poetry_citation`)

A numbered mark in a sentence that links a claim to its source.

Class: Poetry::Ui::Citation::Component - BEM block `poetry-ui-citation`.
- `href:` (string) - The source's address: the mark becomes a link to it. Only an http, https, mailto or tel address, or one on the host, is kept.
- `number:` (integer) - required - The source's number, as the sources list shows it.
- `title:` (string) - The source's title - the link's accessible name and its tooltip.
- PART `citation` - The mark itself, in the Badge's dress - a link (<a>) when href: holds an address the page may carry, else a <span>
- RULE: A source cited in a sentence is a poetry_citation(number:, href:, title:) - never a bracketed number typed into the text or a bare superscript link.
- RULE: title: is the source's title: it names the link for assistive tech ("Source 2: <title>"), so pass it whenever there is an href:.
- RULE: Numbers match the sources list under the reply (poetry_sources), in the order sources are first cited.
- RULE: In a reply rendered by poetry_markdown, pass it sources: and let it place the citations - do not render them by hand around Markdown.
