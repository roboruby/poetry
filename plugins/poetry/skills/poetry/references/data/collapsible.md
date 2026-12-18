# collapsible - poetry data components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

## collapsible (`poetry_collapsible`)

An interactive element that expands and collapses a section of content.

Class: Poetry::Ui::Collapsible::Component - BEM block `poetry-ui-collapsible`.
Content block REQUIRED (the disclosed panel body) - a blockless call raises.
Slot REQUIRED: with_trigger (the disclosure control) - a call without it raises.
- `content_class:` (string) - Class merge seam for the panel - e.g. the height animation over --collapsible-panel-height. Root-level class: styles the root, not the panel.
- `disabled:` (boolean) - default false - Locks the disclosure: the trigger is natively disabled, so the panel neither opens nor closes; data-disabled on the root and the trigger is the styling hook.
- `heading_level:` (symbol) - one of h2|h3|h4|h5|h6 - Wraps the trigger in a heading of this level (:h2 to :h6) so the disclosure joins the page outline, as an accordion's triggers do; no heading by default.
- `open:` (boolean) - default false - The server-rendered initial state; the trigger toggles it client-side.
Slots: trigger (The disclosure control - a composed Button (keywords are Button props), wired for you (aria-expanded, aria-controls).; takes poetry_button props, not a block; with_trigger yields NOTHING to the block - no |param|, write content directly).
- PART `collapsible` - The disclosure root - the state controller flips the pair here | states: data-open (expanded (server-rendered from open:; the controller flips the pair at runtime)); data-closed (collapsed (the server-rendered default)); data-disabled (disabled: true - the disclosure is locked (styling hook; the trigger carries the native disabled attribute))
- PART `collapsible-header` - The heading heading_level: wraps the trigger in (rendered only with heading_level:)
- PART `collapsible-trigger` - The disclosure button - a composed Button - mirrors aria-expanded | states: data-panel-open (its content is open (controller-written; absent while closed)); data-variant (always - the composed Button's variant axis); data-size (always - the composed Button's size axis); data-disabled (disabled: true - stamped beside the native disabled attribute)
- PART `collapsible-content` - The disclosure panel - a role=group named by its trigger; stays in the DOM when closed (hidden) and rides the presence helper on entry and exit | states: data-open (content is open or entering); data-closed (content is closed or animating out (hidden lands after the exit finishes)); data-starting-style (the first painted frame of an entry (controller-written)); data-ending-style (the whole exit, until hidden lands (controller-written)) | vars: --collapsible-panel-height (the measured panel height while it opens or closes, auto at rest (controller-written)); --collapsible-panel-width (the measured panel width while it opens or closes, auto at rest (controller-written))
- WIRING root: `poetry--core--state` registers
- WIRING trigger: `poetry--core--state` actions toggle on click; targets trigger
- WIRING content: `poetry--core--state` targets content
- RULE: with_trigger(compose: true) { |wiring| ... } composes YOUR control as the trigger: the block is yielded the trigger wiring (the Stimulus behavior the overlay needs; poppers add id/aria and their trigger slot, modals hand only the open action) - splat it onto a wiring-free control (poetry_sidebar_menu_button, a plain tag); without compose: the classic composed Button renders.
- RULE: The trigger is with_trigger { "label" } - a poetry Button (keywords are Button props: variant:, size:), wired for you (aria-expanded/controls).
- RULE: Server-render the initial state via open: - never toggle data-open/data-closed by hand.
- RULE: Content stays in the DOM when closed (hidden) - do not conditionally render it.
- RULE: For URL-controlled disclosure without JS, render open: from params - the same markup serves both.
- RULE: To animate the panel's height, pass content_class: "h-(--collapsible-panel-height) overflow-hidden transition-[height] data-starting-style:h-0 data-ending-style:h-0" - the controller measures the panel into --collapsible-panel-height while it opens or closes and sets it back to auto at rest.
- RULE: heading_level: wraps the trigger in a heading (:h2 to :h6) where the disclosure opens a section of the page; the open panel is a group named by its trigger.
- RULE: disabled: true locks the disclosure (a natively disabled trigger) - never disable the trigger alone or put disabled on the root by hand.
