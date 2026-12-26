# reorderable_list - poetry data components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

## reorderable_list (`poetry_reorderable_list`)

A list a person puts in order, one move at a time, saved by the server.

Class: Poetry::Ui::ReorderableList::Component - BEM block `poetry-ui-reorderable_list`.
- `label:` (string) - required - The list's accessible name. Two lists of the same name on one page also take id:.
- `paged:` (boolean) - default false - The list is one page of a longer one: Top and Bottom stay on every row, since they move a row across pages.
- `param:` (string) - default "position" - The name of the field a move is sent in.
- `reorderable:` (boolean) - default true - false renders the rows with no grip and no move buttons.
Slots: items (One row per call: key: (the record or id a move names, required), url: (where the row's PATCH goes, required unless reorderable: false), label: (the row's name, required), classes:; the content block is the row.; many; with_item yields NOTHING to the block - no |param|, write content directly; with_item keywords: key:, label:, url:, classes: ONLY; with_item REQUIRES a content block (the row's content)).
- PART `reorderable-list` - The root - the controller rides here; the status line sits beside the list | states: data-busy (a move is waiting for the server's answer (aria-busy is its twin); written by the controller, and gone when the server's order is rendered); data-dragging (a row is held)
- PART `reorderable-list-items` - The ordered list, named by label:, with only the rows in it
- PART `reorderable-list-item` - One row: the grip, the content and the move buttons | states: data-key (always - the id a move names (the key's id for a record)); data-label (always - the row's name in what is announced); data-dragging (the row is held)
- PART `reorderable-list-grip` - What a pointer drags the row by: hidden from assistive technology, which moves rows with the buttons, and hidden when scripting is off
- PART `reorderable-list-content` - The row's own content
- PART `reorderable-list-form` - The row's form: a PATCH to its url: whose buttons each send one move
- PART `reorderable-list-field` - The hidden field a drag sends its move in, switched off otherwise
- PART `reorderable-list-status` - The line that says a move was refused, empty and hidden otherwise (the announcement reaches assistive technology)
- WIRING root (if reorderable): `poetry--core--reorderable-list` registers; values messages; actions submit on submit, submitEnd on turbo:submit-end
- WIRING items (if reorderable): `poetry--core--reorderable-list` targets list
- WIRING status (if reorderable): `poetry--core--reorderable-list` targets status
- WIRING grip: `poetry--core--reorderable-list` actions grab on pointerdown, drag on pointermove, drop on pointerup, cancel on pointercancel
- RULE: Give every row key: (the record), url: (where its PATCH goes, the record's own update route) and label: (its name in the buttons and in what is announced).
- RULE: A move names records, never an index: the field (param:, default position) is first, last, or JSON {"before":id} / {"after":id}, the positioning gem's own values, so the controller is @record.update!(position: params.expect(:position)).
- RULE: Answer a move sent by Turbo with a Turbo Stream, which is the answer, or with nothing to draw, after which the list asks for a refresh: 204 or a bare 200 for a move made, a bare 422 for one refused. A refusal may carry a Turbo Stream too, to say why in an element of your own, and no refresh follows it; never answer one with a page. The list's status line is its own (poetry.reorderable_list.messages.failed), the same for every refusal. Answer a form sent with no JavaScript with a 303 redirect back, and put turbo_refreshes_with method: :morph, scroll: :preserve in the layout so a refresh keeps the page.
- RULE: The four move buttons are the way for a keyboard, a switch and a row that belongs on another page: never hide them. On one page of a longer list pass paged: true, so Top and Bottom stay on every row.
- RULE: reorderable: false renders the same list with no grip and no buttons; the server still refuses a move the person may not make.
