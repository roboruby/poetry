# command - poetry overlays components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

## command (`poetry_command`)

A command palette for fast, keyboard-driven search and actions.

Class: Poetry::Ui::Command::Component - BEM block `poetry-ui-command`.
REQUIRED - one of id: / aria-label: / aria-labelledby: / aria: (the input's accessible name); a call satisfying none raises.
- `auto_highlight:` (symbol) - one of always|typing|never, default "always" - When the palette puts the highlight on an item by itself. :always: the first enabled item at rest and the best match after each keystroke. :typing: no item at rest, the best match once a query is typed, and none again when the query is emptied. :never: the highlight moves only by an arrow key or the pointer; typing keeps it on its item, and while the filter hides that item none is highlighted and Enter does nothing, until the query shows it again. value: seats the first highlight in all three, and an arrow key from no highlight starts at the first or the last item. A Turbo morph puts the highlight back where it was rendered: with no value:, :typing and :never are left with none.
- `disabled:` (boolean) - default false - Disables the filter input.
- `filter:` (boolean) - default true - Client-side filtering; false leaves the list server-driven.
- `highlight_on_hover:` (boolean) - default true - The pointer moves the highlight to the item under it. false leaves the highlight to the keyboard: a click still runs the item under the pointer, and how a hovered item looks is the caller's own class on the item (Poetry adds no hover style).
- `id:` (string) - The base DOM id; the input, list, and item ids derive from it.
- `list_label:` (string) - default "dynamic" - The listbox's accessible name.
- `loop:` (boolean) - default false - Wraps arrow-key highlight movement past either end of the list.
- `placeholder:` (string) - The filter input's placeholder text.
- `show_clear:` (boolean) - default false - Adds a clear button to the input row: it shows once text is typed, empties the input and puts focus back in it.
- `value:` (string) - Seats the initial highlight on the item with this value.
Slots: empty (Custom zero-results content (defaults to t('poetry.command.empty')).), loading (Custom pending content (a spinner); the HOST toggles visibility (Turbo frame events) - Command renders the part, never sets it.), items (The item UNION: item | group (heading + items) | separator - one ordered collection (interleaving preserved; items and groups are part COMPONENTS so id assignment follows render/DOM order).; many; types item|group|separator - one with_<type> setter each, options as keywords).
- PART `command` - Root of the palette - the input row over the listbox, carrying the engine controller
- PART `command-input-wrapper` - The input row - search icon + filter input above the list
- PART `command-search-icon` - Decorative search glyph beside the input
- PART `command-input` - The role=combobox filter input - real focus stays pinned here for the whole session; the highlight rides aria-activedescendant
- PART `command-clear` - The show_clear: button after the input - hidden while the input is empty, never a tab stop (select-all and delete is the keyboard path)
- PART `command-list` - The role=listbox holding empty/loading/items - the input's aria-controls target | states: data-empty (the filter pass left no visible item (controller-written; the empty part shows at the same moment))
- PART `command-empty` - Zero-matches message (a disabled role=option, the one child a listbox may hold besides a group) - rendered hidden; the controller unhides it when the filter pass leaves no visible items
- PART `command-loading` - Pending affordance (a disabled role=option, as the empty message is) - rendered hidden; the HOST toggles it (Turbo frame events), Command never does
- PART `command-group` - role=group labelled by its heading - hidden by the controller when every member item is filtered out | states: data-always-render (always_render: is set - the group survives every filter pass)
- PART `command-group-heading` - The group heading - styled, no ARIA role (the group points at it via aria-labelledby)
- PART `command-item` - One role=option action row - highlight, filtering, and disablement ride here (never aria-selected in a bare Command) | states: data-value (always - the item's unique value (its server-stable id follows registration order)); data-highlighted (the item holds the highlight (bare; the controller twin-writes it with the input's aria-activedescendant). Under auto_highlight: :never an item the filter hides keeps it, and the input names no item until that one shows again); data-disabled (disabled: is set (aria-disabled rides along)); data-keywords (keywords: given - extra filter terms beyond the label); data-always-render (always_render: is set - the item survives every filter pass); data-hidden (the filter scored the item zero (the controller pairs it with hidden; never rendered server-side))
- PART `command-item-text` - The item's label span - the filter/typematch text source (shortcuts and icons excluded)
- PART `command-shortcut` - Presentational keyboard hint - excluded from the filter text; Command never binds the hinted key
- PART `command-separator` - Decorative divider (aria-hidden) - hidden by the controller whenever the query is non-empty
- PART `command-status` - The sr-only polite result-count live region - the controller writes the debounced count from the localized templates | states: data-zero (always - the localized zero-results template); data-one (always - the localized one-result template); data-other (always - the localized many-results template (a literal count placeholder the controller interpolates))
- WIRING root: `poetry--core--command` registers; values filter, loop, auto_highlight (if quiet_highlight?)
- WIRING input: `poetry--core--command` actions filterInput on input, keydown on keydown
- WIRING clear: `poetry--core--command` actions holdFocus on pointerdown, clear on click
- WIRING item: `poetry--core--command` actions activate on click, pointerHighlight on pointermove (if highlight_on_hover)
- RULE: Use poetry_command - never hand-roll a filterable listbox with an input + a list and ad-hoc JS.
- RULE: Command items DO things; they carry no form value. Picking a value for a form is Combobox (which wraps this) - never bind a hidden input to a bare Command.
- RULE: Every item needs a unique value: (ArgumentError) and gets a server id - never strip item ids (aria-activedescendant depends on them).
- RULE: Never put tabindex or focus on options; never write aria-selected in a bare Command - highlight is data-highlighted + activedescendant only.
- RULE: Filtering is hide-only: never reorder, remove, or re-append items to 'sort' results - DOM order is the contract.
- RULE: The poetry:command:select event is the ONLY activation surface - act in a listener (or item data-action); don't patch the controller to navigate.
- RULE: Long/async data: filter: false + a Turbo frame (the recipe) - don't render 5,000 items and hope.
- RULE: Icon-rich labels: set filter_value:/keywords: rather than stuffing hidden text into items.
- RULE: The highlight is the palette's to place by default. auto_highlight: :typing leaves no item highlighted until a query is typed; :never leaves it to the arrow keys, the pointer and value:. highlight_on_hover: false keeps the pointer from moving it - never cancel pointermove or strip data-highlighted by hand to get either.
