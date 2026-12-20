# poetry layout components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

One line each: the helper, what it is for, and what a call must
give it. The full contract of each (options, slots, parts, wiring,
`RULE` and `TROUBLE` lines) is `references/layout/<name>.md`.

- aspect_ratio (`poetry_aspect_ratio`): Locks its content to a fixed width-to-height ratio. [requires: `ratio:`]
- resizable (`poetry_resizable`): Panels with draggable handles for resizing adjacent regions. [requires: `with_panel`]
- scroll_area (`poetry_scroll_area`): A bounded, keyboard-reachable scroll region with styled scrollbars. [requires: `label:`; a content block]
