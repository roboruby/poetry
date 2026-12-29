# date_time_field - poetry forms components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

## date_time_field (`poetry_date_time_field`)

A segmented input for typing a date and a time one part at a time.

Class: Poetry::Ui::DateTimeField::Component - BEM block `poetry-ui-date_time_field`.
- `described_by:` (string) - Ids for aria-describedby (hint or error text).
- `disabled:` (boolean) - default false - Disables the field; the segment group dims and goes inert.
- `hour_cycle:` (string) - Pins the hour cycle (h12/h23/h11/h24) instead of the locale's.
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
- `seconds:` (boolean) - default false - Adds the seconds segment; the wire format becomes YYYY-MM-DDTHH:MM:SS. Without it, seconds in the value are not shown and stay as they were. A Ruby time is written as far as the field shows; a string keeps the parts of a second too, posted and never shown (value: time.strftime("%FT%T.%L")).
- `value:` (any) - Date, or an ISO yyyy-mm-dd string; nil renders empty.
- PART `date-time-field` - Root - the controller and the enhanced/disabled surface ride here (segments inside share the date-field-* vocabulary) | states: data-enhanced (the controller connected and built segments (no JS = the native input, visible and styled)); data-disabled (disabled: is set); data-invalid (invalid: is set (the group wears the destructive ring))
- PART `date-time-field-group` - The bordered segment row - hidden until enhancement, then the editing surface (cn-input chrome, focus-within ring); a role=group named by the field's label | states: data-disabled (disabled: is set (chrome dims, pointer events off)); data-invalid (invalid: is set (destructive border + ring))
- PART `date-time-field-input` - The native <input type=datetime-local> - THE form value in both modes; tabindex -1 + aria-hidden once segments exist
- WIRING root: `poetry--core--date-field` registers; values locale (if), placeholder, labels, placeholders | `poetry--core--date-field` values seconds (if seconds), hour_cycle (if)
- WIRING group: `poetry--core--date-field` actions focusGap on click, settle on focusout; targets group
- WIRING input: `poetry--core--date-field` targets input
- RULE: Date-and-time entry is a DateTimeField (poetry_date_time_field / form.datetime_field) - never a DateField beside a TimeField, three selects, or a bare input type=datetime-local when the design system is in play; params[<name>] is YYYY-MM-DDTHH:MM (with :SS under seconds:), with or without JS.
- RULE: No zone rides the wire: the value is the wall time the user typed on their own clock - the app places it (Time.zone.parse in the controller, or the model's zone).
- RULE: 12- vs 24-hour follows the user's locale automatically (the dayPeriod segment appears only under twelve-hour cycles); hour_cycle: pins it when a product must.
