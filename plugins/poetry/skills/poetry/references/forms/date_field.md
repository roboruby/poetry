# date_field - poetry forms components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

## date_field (`poetry_date_field`)

A segmented input for typing a date one part at a time.

Class: Poetry::Ui::DateField::Component - BEM block `poetry-ui-date_field`.
- `described_by:` (string) - Ids for aria-describedby (hint or error text).
- `disabled:` (boolean) - default false - Disables the field; the segment group dims and goes inert.
- `id:` (string) - The native input's DOM id - the Field label target.
- `invalid:` (boolean) - default false - Paints the destructive border/ring and sets aria-invalid.
- `label:` (string) - Standalone accessible name; inside a form the Field label wires ids instead. Segments announce it themselves.
- `locale:` (string) - Pins the field to a locale other than the page's.
- `max:` (any) - The latest allowed date (Date or ISO string) - rides native constraint validation.
- `min:` (any) - The earliest allowed date (Date or ISO string) - rides native constraint validation.
- `name:` (string) - required - The form field name - required; the value posts as ISO yyyy-mm-dd with or without JS.
- `placeholder_value:` (any) - What the first arrow press on an empty segment lands on; defaults to today.
- `readonly:` (boolean) - default false - The value shows but cannot be edited.
- `required:` (boolean) - default false - Marks the native input required.
- `value:` (any) - Date, or an ISO yyyy-mm-dd string; nil renders empty.
- PART `date-field` - Root - the controller and the enhanced/disabled surface ride here | states: data-enhanced (the controller connected and built segments (no JS = the native input, visible and styled)); data-disabled (disabled: is set); data-invalid (invalid: is set (the group wears the destructive ring))
- PART `date-field-group` - The bordered segment row (cn-input chrome, focus-within ring) - hidden until enhancement, then the editing surface the controller fills with segments; a role=group named by the field's label | states: data-disabled (disabled: is set (chrome dims, pointer events off)); data-invalid (invalid: is set (destructive border + ring))
- PART `date-field-input` - The native <input type=date> - THE form value in both modes; tabindex -1 + aria-hidden once segments exist
- WIRING root: `poetry--core--date-field` registers; values locale (if), placeholder, labels, placeholders
- WIRING group: `poetry--core--date-field` actions focusGap on click, settle on focusout; targets group
- WIRING input: `poetry--core--date-field` targets input
- RULE: Date entry is a DateField (poetry_date_field / form.date_field) - never a masked Input, three selects, or a bare input type=date when the design system is in play.
- RULE: The native input is the form value: params[<name>] is ISO (yyyy-mm-dd) with or without JS; min:/max: take Date or ISO strings and ride native validation.
- RULE: Pair with a Label/Field for the accessible name (label for= the input id); standalone use takes label: - segments announce it themselves.
- RULE: Locale drives segment order and numerals automatically; pass locale: only to pin a field to a different locale than the page.
