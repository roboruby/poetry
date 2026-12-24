# poetry data components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

One line each: the helper, what it is for, and what a call must
give it. The full contract of each (options, slots, parts, wiring,
`RULE` and `TROUBLE` lines) is `references/data/<name>.md`.

- accordion (`poetry_accordion`): A vertically stacked set of interactive headings that each reveal a section of content. [requires: `with_item`]
- avatar (`poetry_avatar`): A user's image with an initials fallback. [requires: a content block]
- badge (`poetry_badge`): A small count or status descriptor. [requires: a content block]
- card (`poetry_card`): A container that groups related content and actions.
- carousel (`poetry_carousel`): A slideshow for cycling through content, built on native scroll-snap. [requires: `label:`; `with_item`]
- clipboard_text (`poetry_clipboard_text`): A read-only value with a button to copy it to the clipboard. [requires: `value:`]
- code_block (`poetry_code_block`): A syntax-highlighted code panel with a copy button and optional line numbers. [requires: `code:`]
- collapsible (`poetry_collapsible`): An interactive element that expands and collapses a section of content. [requires: a content block; `with_trigger`]
- data_table (`poetry_data_table`): A table with sorting, row selection, and sticky headers. [requires: `with_column`]
- empty (`poetry_empty`): An empty-state placeholder with an icon, message, and actions.
- item (`poetry_item`): A generic list row with media, content, and actions.
- metadata_list (`poetry_metadata_list`): A key-value list for labeled attributes on detail pages. [requires: `with_item`]
- meter (`poetry_meter`): A gauge that shows a quantity within a known range. [requires: `label:`; `value:`]
- reorderable_list (`poetry_reorderable_list`): A list a person puts in order, one move at a time, saved by the server. [requires: `label:`]
- sparkline (`poetry_sparkline`): A trend at a glance: a small line through a series of numbers. [requires: `values:`]
- stat (`poetry_stat`): A single KPI: a muted label over a large metric value. [requires: `label:`; a content block]
- table (`poetry_table`): A semantic table for rows and columns of data. [requires: a content block]
- tag_group (`poetry_tag_group`): A set of chips that can be removed or selected. [requires: `label:`]
- timeline (`poetry_timeline`): A sequence of dated events as an ordered list. [requires: `with_item`]
- toolbar (`poetry_toolbar`): A horizontal group of controls that acts as one keyboard tab stop - Tab passes over the group, Arrow keys move between its controls. [requires: `label:`; `with_button`]
- tree (`poetry_tree`): A hierarchical list of expandable, selectable nodes. [requires: `label:`]
- typeset (`poetry_typeset`): Prose styling for long-form and rendered-markdown content. [requires: a content block]
