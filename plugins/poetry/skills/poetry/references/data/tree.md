# tree - poetry data components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

## tree (`poetry_tree`)

A hierarchical list of expandable, selectable nodes.

Class: Poetry::Ui::Tree::Component - BEM block `poetry-ui-tree`.
- `label:` (string) - required - The tree's accessible name. Required.
- PART `tree` - The treegrid container (role=treegrid, the accessible name) - roving focus, expansion keys, and typeahead ride here; rows are FLAT siblings
- PART `tree-item` - One row (role=row > gridcell) - hierarchy in aria-level/posinset/setsize, indentation via --poetry-tree-level; rows under a collapsed ancestor render hidden | states: data-expanded (the row's subtree is open (parents only; aria-expanded is the canonical twin)); data-disabled (the item is disabled (skipped by arrows and typeahead)); data-current (the item is the page being shown (current: true; its label carries aria-current="page")); data-current-ancestor (a row above the current one, so it holds the current page; without data-expanded it hides it); data-value (always - the toggle event's identity); data-level (always - the 1-based depth (aria-level's twin; --poetry-tree-level drives the indent)) | vars: --poetry-tree-level (the 1-based depth - indentation is calc((level - 1) * step) in the dictionary)
- PART `tree-item-toggle` - The chevron (parents only): tabindex -1, never steals focus, named by its aria-label (flips Expand/Collapse) and the row's label - "Collapse Documents" | states: data-expand-label (always - the localized Expand string the controller swaps in on collapse); data-collapse-label (always - the localized Collapse string the controller swaps in on expand)
- PART `tree-item-label` - The row's text - a link when href: is given; it names the row (aria-labelledby) and, after its word, the row's toggle; the current row's carries aria-current="page"
- WIRING root: `poetry--core--tree` registers; actions keydown on keydown, press on click
- WIRING toggle: `poetry--core--tree` actions pressStart on pointerdown, toggle on click
- RULE: Hierarchical expandable lists are a Tree - never hand-rolled nested <ul>s with click handlers; the treegrid semantics, expansion keys, and focus rules ride the controller.
- RULE: label: is REQUIRED (the treegrid's accessible name).
- RULE: Items: tree.with_item(text:, value:, expanded:, disabled:, href:, current:) with nesting via the block - the component flattens and computes aria-level/posinset/setsize.
- RULE: Expansion is client state; persist it by listening for poetry:tree:toggle and re-rendering with expanded: from your store.
- RULE: Navigation destinations take href: (the label renders as a link); a Tree is not a menu - actions belong to DropdownMenu, picking to Select/Combobox.
- RULE: Mark the page being shown with current: true on its item, never with a class: its label gets aria-current="page", its row data-current, every row above it data-current-ancestor (style a collapsed one with [data-current-ancestor]:not([data-expanded])), and it takes Tab.
