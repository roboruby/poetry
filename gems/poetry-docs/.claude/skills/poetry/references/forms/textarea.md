# textarea - poetry forms components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

## textarea (`poetry_textarea`)

A form control for entering multiple lines of text.

Class: Poetry::Ui::Textarea::Component - BEM block `poetry-ui-textarea`.
- `disabled:` (boolean) - default false - Disables the control and forwards to the native element.
- `invalid:` (boolean) - default false - Marks the field errored (aria-invalid + the destructive ring); set by Field/FormBuilder from model errors.
- `name:` (string) - The submitted field name.
- `placeholder:` (string) - Hint text shown while empty - never a substitute for a label.
- `rows:` (integer) - The visual rows in a browser without CSS auto-grow. Under auto-grow (field-sizing: content) the field sizes to its text and rows sets no height: give it a floor with class: "min-h-24".
- `value:` (string) - The initial text, rendered as the element's content.
- PART `textarea` - The <textarea> element itself - value renders as content; auto-grow is the field-sizing-content CSS property, zero JS
- RULE: Wire through Field/FormBuilder (control_attributes) - never hand-write the aria plumbing.
- RULE: Placeholder is NOT a label - pair with Label/Field always.
- RULE: Use Textarea for free text; Input for single-line; do not bolt a JS autosizer on (auto-grow is CSS).
- RULE: Do not set native required - required flows as aria-required via Field.
- TROUBLE: `rows: 4` still renders a one-line field. FIX: The field grows with its text (CSS `field-sizing: content`), and under that `rows` sets no height. Give it a floor with a minimum height, `class: "min-h-24"`, and a ceiling with `max-h-*` when long text should scroll. `rows` still sizes the field in a browser without `field-sizing`.
