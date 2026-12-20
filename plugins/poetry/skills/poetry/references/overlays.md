# poetry overlays components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

One line each: the helper, what it is for, and what a call must
give it. The full contract of each (options, slots, parts, wiring,
`RULE` and `TROUBLE` lines) is `references/overlays/<name>.md`.

- alert_dialog (`poetry_alert_dialog`): A modal dialog that interrupts the user and expects a response. [requires: `with_title`; `with_description`; `with_action`; `with_cancel`]
- command (`poetry_command`): A command palette for fast, keyboard-driven search and actions. [requires: one of id: / aria-label: / aria-labelledby: / aria: (the input's accessible name)]
- command_dialog (`poetry_command_dialog`): The command palette in a modal dialog, summonable from anywhere.
- context_menu (`poetry_context_menu`): A menu of actions revealed by right-clicking an element. [requires: `with_trigger`; `with_item`]
- dialog (`poetry_dialog`): A window overlaid on the page for content that requires attention. [requires: `with_title`]
- drawer (`poetry_drawer`): A gesture-driven panel that slides in from a screen edge. [requires: `with_title`]
- dropdown_menu (`poetry_dropdown_menu`): A menu of actions or options triggered by a button. [requires: `with_trigger`; `with_item`]
- hover_card (`poetry_hover_card`): A card that reveals preview content when its trigger is hovered. [requires: `with_trigger`]
- menubar (`poetry_menubar`): A horizontal bar of menus, like a desktop application menu. [requires: `label:`; `with_menu`]
- popover (`poetry_popover`): Rich floating content anchored to a trigger. [requires: `with_trigger`]
- sheet (`poetry_sheet`): A dialog that slides in from a screen edge. [requires: `with_title`]
- tooltip (`poetry_tooltip`): A floating label describing an element on hover or focus. [requires: `with_trigger`]
