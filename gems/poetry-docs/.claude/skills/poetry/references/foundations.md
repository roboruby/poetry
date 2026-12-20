# poetry foundations components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

One line each: the helper, what it is for, and what a call must
give it. The full contract of each (options, slots, parts, wiring,
`RULE` and `TROUBLE` lines) is `references/foundations/<name>.md`.

- icon (`poetry_icon`): Renders an inline SVG icon from the icon set. [requires: `name:`]
- inbox_link (`poetry_inbox_link`): A link to the inbox an email just went to, with a line naming its sender. [requires: `email:`]
- kbd (`poetry_kbd`): Displays a keyboard key or shortcut. [requires: a content block]
- link (`poetry_link`): A styled navigational hyperlink. [requires: `href:`; a content block]
- marker (`poetry_marker`): A transcript divider or inline status marker for chat UIs. [requires: a content block]
- separator (`poetry_separator`): A thin divider between content, decorative or semantic.
