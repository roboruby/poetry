# tree - poetry data components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

## tree (`poetry_tree`)

A hierarchical list of expandable, selectable nodes.

Class: Poetry::Ui::Tree::Component - BEM block `poetry-ui-tree`.
- `label:` (string) - required - The tree's accessible name. Required.
- `selected:` (list) - default "dynamic" - The values of the rows rendered selected - the posted list goes straight back (selected: params[:file_ids]). A value no row carries is ignored; in :single the first value that names a row wins. ArgumentError with selection_mode: :none.
- `selection_mode:` (symbol) - one of none|single|multiple, default "none" - Whether rows can be selected: :none, :single (one row at a time) or :multiple. A selecting tree renders a Checkbox in every row, a press on a row selects it, and only the chevron and the arrow keys open and close. Every item then needs a value: of its own.
- `selection_name:` (string) - default "selected" - The field the selected rows' values post under: selection_name in :single, selection_name[] in :multiple. Nothing selected posts nothing (add a hidden field of your own to tell none from not sent), and a disabled row never posts.
- PART `tree` - The treegrid container (role=treegrid, the accessible name) - roving focus, expansion keys, and typeahead ride here; rows are FLAT siblings, of the tree or of a group in it | states: data-selection-mode=single|multiple (a selecting tree (aria-multiselectable says so too in multiple))
- PART `tree-group` - A group of rows (with_group; role=rowgroup, named by its heading) - its heading row first, then its rows as flat siblings, counted from one within the group; a run of selected rows ends at its edge
- PART `tree-group-heading` - A group's heading row (role=row > rowheader, the group's name) - no row of the tree's: never a Tab stop, and no key or press lands on it
- PART `tree-item` - One row (role=row > gridcell) - hierarchy in aria-level/posinset/setsize, indentation via --poetry-tree-level; rows under a collapsed ancestor render hidden | states: data-expanded (the row's subtree is open (parents only; aria-expanded is the canonical twin)); data-disabled (the item is disabled (skipped by arrows and typeahead)); data-current (the item is the page being shown (current: true; its label carries aria-current="page")); data-current-ancestor (a row above the current one, so it holds the current page; without data-expanded it hides it); data-selected (the row is selected (selecting trees; aria-selected is the canonical twin and the row's checkbox the store)); data-selected-above (the row is selected and shows, and so does the row showing directly above it - join the two rows' corners on it); data-selected-below (the row is selected and shows, and so does the row showing directly below it); data-value (always - the toggle event's identity, and what a selected row posts); data-level (always - the 1-based depth (aria-level's twin; --poetry-tree-level drives the indent)) | vars: --poetry-tree-level (the 1-based depth - indentation is calc((level - 1) * step) in the dictionary)
- PART `tree-item-checkbox` - A row's selection box (selecting trees only): Poetry's Checkbox wearing this slot, first in the row, tabindex -1 (the tree is one tab stop; Space on the row presses it), named by its word and the row's label - "Select Documents" | states: data-checked (the row is selected (aria-checked in step; the controller mirrors it onto the row)); data-unchecked (the row is not selected)
- PART `checkbox-input` - A selection box's native input, beside its button in the row: the form value (selection_name, the row's value) and the store of the selection
- PART `tree-item-toggle` - The chevron (parents only): tabindex -1, never steals focus, named by its aria-label (flips Expand/Collapse) and the row's label - "Collapse Documents" | states: data-expand-label (always - the localized Expand string the controller swaps in on collapse); data-collapse-label (always - the localized Collapse string the controller swaps in on expand)
- PART `tree-item-label` - The row's text - a link when href: is given; it names the row (aria-labelledby) and, after its word, the row's toggle and its selection box; the current row's carries aria-current="page"
- WIRING root: `poetry--core--tree` registers; values selected_label (if multiple?); actions keydown on keydown, press on click, selected on poetry:checkbox:change (if selects?), refresh on turbo:morph-element (if selects?)
- WIRING checkbox: `poetry--core--tree` actions selectStart on pointerdown
- WIRING toggle: `poetry--core--tree` actions pressStart on pointerdown, toggle on click
- RULE: Hierarchical expandable lists are a Tree - never hand-rolled nested <ul>s with click handlers; the treegrid semantics, expansion keys, and focus rules ride the controller.
- RULE: label: is REQUIRED (the treegrid's accessible name).
- RULE: Items: tree.with_item(text:, value:, expanded:, disabled:, href:, current:) with nesting via the block - the component flattens and computes aria-level/posinset/setsize.
- RULE: Expansion is client state; persist it by listening for poetry:tree:toggle and re-rendering with expanded: from your store.
- RULE: Navigation destinations take href: (the label renders as a link); a Tree is not a menu - actions belong to DropdownMenu, picking to Select/Combobox.
- RULE: Mark the page being shown with current: true on its item, never with a class: its label gets aria-current="page", its row data-current, every row above it data-current-ancestor (style a collapsed one with [data-current-ancestor]:not([data-expanded])), and it takes Tab.
- RULE: Rows a person selects take selection_mode: :single or :multiple on the tree, never a checkbox of your own in a row or a hand-written data-selected: every row gets a Checkbox whose native input posts the row's value under selection_name: (selection_name[] in :multiple), and every item needs a value: of its own.
- RULE: Put a selection back with selected: on the tree, a list of values (selected: params[:file_ids]) - with_item takes no selected: keyword. Nothing selected posts nothing.
- RULE: In a selecting tree a press on a row selects it; only the chevron and the arrow keys open and close. Follow the selection with the form, or by listening for poetry:tree:selection-change ({ values, count }).
- RULE: Sections of one list are groups of one tree - tree.with_group(heading:) { |group| group.with_item(...) } - never a Tree per section under headings of your own: one tree is one Tab stop and its arrow keys cross from group to group. A group needs a heading: and at least one item.
