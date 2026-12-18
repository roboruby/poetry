# sources - poetry chat components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

## sources (`poetry_sources`)

The sources a reply cites, numbered, in a disclosure under it.

Class: Poetry::Ui::Sources::Component - BEM block `poetry-ui-sources`.
Slot REQUIRED: with_source (at least one source (with_source(title, href:))) - a call without it raises.
- `label:` (string) - The control's text. Defaults to the locale's count, "3 sources".
- `open:` (boolean) - default false - Shows the list from the start.
Slots: sources (One source: its title (positional), href: (its address - the title links to it), and description: (the passage it was cited for).; many).
- PART `sources` - The root - the disclosure: its state rides here | states: data-open (the list is shown (server-rendered from open:; the controller flips the pair)); data-closed (the list is hidden)
- PART `sources-trigger` - The control that opens the list - the count, in the ghost Button's dress; mirrors aria-expanded
- PART `sources-content` - The panel the control opens (hidden while closed) | states: data-open (the panel is open or entering); data-closed (the panel is closed)
- PART `sources-list` - The numbered list (an <ol>) inside the panel
- PART `sources-item` - One source's row - its number, then its title, site and passage
- PART `sources-body` - The column beside the number - the heading line, then the passage
- PART `sources-heading` - The heading line - the title and the site
- PART `sources-title` - The source's title - a Link to its address, or plain text without one
- PART `sources-site` - The site the address is on (example.com), for a web address
- PART `sources-description` - The passage the source was cited for (description:)
- WIRING root: `poetry--core--state` registers
- WIRING trigger: `poetry--core--state` actions toggle on click; targets trigger
- WIRING content: `poetry--core--state` targets content
- RULE: The sources a reply cites are a poetry_sources under it, one with_source(title, href:, description:) each - never a hand-rolled list of links.
- RULE: Add sources in the order the reply first cites them: an entry's number is its position, and that is the number its citations carry.
- RULE: description: is the passage the source was cited for - a quote, not a summary of yours.
- RULE: open: true shows the list from the start; the count is always the control that opens it.
- RULE: A title or an address that came from a model or a tool is safe to pass: text is escaped, and only an http, https, mailto or tel address, or one on the host, becomes a link.
