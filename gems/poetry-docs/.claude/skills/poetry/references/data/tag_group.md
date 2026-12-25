# tag_group - poetry data components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

## tag_group (`poetry_tag_group`)

A set of chips that can be removed or selected.

Class: Poetry::Ui::TagGroup::Component - BEM block `poetry-ui-tag_group`.
- `described_by:` (string) - Space-separated hint/error ids for the GRID (the labelled element) - a raw aria-describedby in html_attributes would land on the outer wrapper div, unassociated for AT.
- `label:` (string) - required - The grid's accessible name, rendered as a caption span. Required.
- `name:` (string) - Makes the group a form value: one hidden <name>[] input submits per tag.
- `selected:` (list) - default "dynamic" - The values of the tags rendered selected. :single reads the first. A value that names no tag, or names a link tag, selects nothing. ArgumentError with selection_mode: :none.
- `selection_mode:` (symbol) - one of none|single|multiple, default "none" - Whether a person can select tags: :none (they cannot), :single (at most one; pressing it again clears it) or :multiple (each tag toggles on its own). A click, Space or Enter toggles a tag; a link tag (href:) is never selected.
- `selection_name:` (string) - Posts the selection: each tag that can be selected carries a visually hidden native checkbox, checked while the tag is selected, named selection_name (:single) or selection_name[] (:multiple). Nothing posts while no tag is selected. A disabled tag's checkbox is disabled, so a disabled tag rendered selected shows selected and posts nothing. ArgumentError with selection_mode: :none.
Slots: empty (What the group shows while it holds no tag ("No topics yet"). Rendered whenever given and hidden while any tag remains, so it shows when the last tag is removed. Without it an empty group shows nothing.), tags (Declares one chip. value: is its identity (and form value); label: is the accessible name and the visible text when no block is given; removable: false drops the remove button, and Delete and Backspace then leave the tag; href: makes it a link tag (its text is the link, Enter on the tag follows it). In a group that selects, the group's selected: says which tags render selected; a link tag is never selected and a disabled tag cannot be toggled.; many; with_tag yields NOTHING to the block - no |param|, write content directly).
- PART `tag-group` - The labelled wrapper - caption span + grid stack here
- PART `tag-group-label` - The caption span (label:), wired via aria-labelledby (a grid is not a labelable form control - never a <label>)
- PART `tag-group-grid` - The tag collection (role=grid; role=group + the tab stop when empty) - roving focus, removal keys, the selection keys and click, and the focus-scoped live region ride here | states: data-empty (no tags remain (controller-kept after removals))
- PART `tag-group-tag` - One chip (role=row > gridcell): content, the remove button, in form mode the hidden name[] input, and with selection_name: the checkbox that posts its selection | states: data-disabled (the tag is disabled (skipped by arrows, removal and selection; aria-disabled is its twin for assistive technology)); data-selected (the tag is selected (bare presence; aria-selected is its twin for assistive technology) - in a group that selects); data-value (always - the tag's value (the remove and selection events' detail and the inputs' value))
- PART `tag-group-selection-input` - The visually hidden native checkbox that posts a tag's selection (selection_name: only) - checked while the tag is selected, disabled with its tag
- PART `tag-group-remove` - The per-tag remove button - tabbable (Tab steps from the row into it), removes exactly its own tag
- PART `tag-group-link` - A link tag's text (href:) - an <a> off the tab order: the tag is the stop and Enter on it follows the link; a disabled tag renders its text bare
- PART `tag-group-empty` - with_empty's content, inside the grid after the tags - hidden while the grid holds a tag (read from the rows with :has, so a removal or a streamed tag moves it)
- WIRING grid: `poetry--core--tag-group` registers; values selection_mode (if selectable?), selected_label (if selectable?); actions keydown on keydown, select on click (if selectable?) | `poetry--core--roving-focus` registers; values orientation, loop; actions keydown on keydown
- WIRING remove: `poetry--core--tag-group` actions remove on click
- BEHAVIOR roving_focus (on grid) - Arrow, Home and End keys move focus across the group's items.
- RULE: Removable chips are a TagGroup - never hand-rolled badges with x buttons; removal keyboard (Delete/Backspace), focus recovery, and the live region ride the controller.
- RULE: label: is REQUIRED (the grid's accessible name, rendered as a caption span).
- RULE: name: turns the group into a form value - one hidden <name>[] input per tag submits; removing a tag removes its input.
- RULE: Removal is cancelable: listen for poetry:tag-group:remove and preventDefault to own the removal server-side (Turbo re-render).
- RULE: selection_mode: :single or :multiple makes the tags selectable - a click, Space or Enter toggles a tag (:single keeps at most one, and pressing it again clears it), and selected: lists the values rendered selected. Never set data-selected on a tag by hand: nothing toggles it and assistive technology hears nothing.
- RULE: selection_name: posts the selection through one visually hidden native checkbox per tag (selection_name, or selection_name[] with :multiple); nothing posts while no tag is selected, and a disabled tag posts no selection. Without it the selection lives in the rows' data-selected and aria-selected, and the page hears poetry:tag-group:selection-change ({ values, selected, deselected }).
- RULE: A TagGroup's selection is a choice among items that exist, in a grid a screen reader walks, and it can post. A ToggleGroup is a row of pressed buttons that holds interface state and posts nothing; picking from a list that is not all on screen is still Combobox multiple.
- RULE: A tag that leads somewhere takes href: - its text renders as a link and Enter on the focused tag follows it; never wrap a tag's block in your own <a>. A link tag is never selected.
- RULE: with_empty is what the group shows with no tag (rendered always, shown only while no tag remains, so a removal that empties the group shows it).
