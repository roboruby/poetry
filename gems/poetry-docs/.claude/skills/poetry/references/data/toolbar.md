# toolbar - poetry data components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

## toolbar (`poetry_toolbar`)

A horizontal group of controls that acts as one keyboard tab stop - Tab passes over the group, Arrow keys move between its controls.

Class: Poetry::Ui::Toolbar::Component - BEM block `poetry-ui-toolbar`.
Slot REQUIRED: with_button (at least one control (with_button / with_input / with_toggle_group)) - a call without it raises.
- `orientation:` (symbol) - one of horizontal|vertical, default "horizontal" - The strip's axis; :vertical stacks the controls and flips the arrow keys.
- `label:` (string) - required - The toolbar's accessible name. Required.
- `loop:` (boolean) - default true - Whether arrow navigation wraps at the ends.
Slots: items (The control slots: with_button (a real Button - tag: :a makes it a link), with_input (search/filter), with_toggle_group (a ToggleGroup whose items join the strip's Tab stop and arrows, in the strip's orientation), with_separator (role=separator, its orientation flips automatically; decorative: true keeps a purely visual line, hidden from assistive technology).; many; types button|input|toggle_group|separator - one with_<type> setter each, options as keywords).
- PART `toolbar` - The role=toolbar root - one Tab stop; arrow keys rove across the slotted controls (roving-focus, with the caret guard protecting inputs) | states: data-orientation=horizontal|vertical (always - which arrows rove)
- WIRING `poetry--core--roving-focus`: values loop, manageTabindex, orientation; actions keydown; events poetry--core--roving-focus:entry
- RULE: A Toolbar is ONE Tab stop: arrows move between its controls - use it for grouped actions over a surface (table bulk actions, editor strips), never as page navigation.
- RULE: Compose through the typed slots: with_button (a real poetry Button - tag: :a makes it a link), with_input (search/filter - the caret keeps its arrow keys), with_toggle_group (a ToggleGroup), with_separator (announced as a separator between groups; orientation flips automatically). Only the slots render: markup in the block raises in development.
- RULE: label: is the toolbar's accessible name and is required - screen readers announce it on entry.
- RULE: A toggle group goes in with with_toggle_group: its items join the toolbar's one Tab stop and arrow order (arrows move, Space/Enter press) and it takes the toolbar's orientation. Give it label: and place it between separators so the seam reads as a group.
