# poetry forms components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

One line each: the helper, what it is for, and what a call must
give it. The full contract of each (options, slots, parts, wiring,
`RULE` and `TROUBLE` lines) is `references/forms/<name>.md`.

- autocomplete (`poetry_autocomplete`): An input that suggests options as you type - the text itself is the value. [requires: `name:`]
- button (`poetry_button`): Triggers an action or event, such as submitting a form or opening a dialog. [requires: one of a content block / with_leading / with_trailing / loading: (nothing visible renders without one - label: is only the accessible name)]
- button_group (`poetry_button_group`): Visually joins adjacent buttons and controls into one group. [requires: a content block]
- calendar (`poetry_calendar`): A month grid for selecting single dates or ranges.
- checkbox (`poetry_checkbox`): A control for toggling a single value on or off.
- combobox (`poetry_combobox`): A text input with an autocomplete popover for picking from a list. [requires: `with_item`]
- date_field (`poetry_date_field`): A segmented input for typing a date one part at a time. [requires: `name:`]
- date_picker (`poetry_date_picker`): A date field that opens a calendar popover for selection. [requires: `name:`]
- date_time_field (`poetry_date_time_field`): A segmented input for typing a date and a time one part at a time. [requires: `name:`]
- field (`poetry_field`): Wraps a form control with its label, hint, and validation message. [requires: `id:`]
- field_group (`poetry_field_group`): Stacks fields, fieldsets, and separators with the theme's spacing.
- field_separator (`poetry_field_separator`): A rule between stacked fields, with an optional caption on it.
- fieldset (`poetry_fieldset`): A named group of related fields, in a real fieldset and legend. [requires: `legend:`]
- file_input (`poetry_file_input`): A control for selecting, previewing, and removing files to upload.
- input (`poetry_input`): A form control for entering a single line of text.
- input_group (`poetry_input_group`): One bordered surface combining an input with buttons, icons, or add-ons. [requires: a content block]
- input_otp (`poetry_input_otp`): A fixed-length, segmented input for one-time passcodes. [requires: `length:`; `name:`]
- label (`poetry_label`): An accessible caption bound to a form control.
- native_select (`poetry_native_select`): A styled wrapper around the real native select control.
- number_field (`poetry_number_field`): A numeric input with increment and decrement steppers. [requires: `name:`]
- questionnaire (`poetry_questionnaire`): A one-question-at-a-time survey flow with choices, free answers, and validation. [requires: `url:`]
- radio_group (`poetry_radio_group`): A set of options where only one can be selected at a time. [requires: `name:`; `with_item`]
- search_field (`poetry_search_field`): A search input with clear and search affordances. [requires: `name:`]
- select (`poetry_select`): A dropdown for choosing one option from a list. [requires: `with_item`]
- sensitive_input (`poetry_sensitive_input`): A masked secret field with a reveal toggle and a copy button. [requires: `name:`]
- slider (`poetry_slider`): An input for selecting a value or range along a track. [requires: `name:`]
- switch (`poetry_switch`): A toggle for turning a setting on or off.
- textarea (`poetry_textarea`): A form control for entering multiple lines of text.
- time_field (`poetry_time_field`): A segmented input for typing a time one part at a time. [requires: `name:`]
- toggle (`poetry_toggle`): A two-state button that can be pressed on or off.
- toggle_group (`poetry_toggle_group`): A set of toggle buttons for single or multiple selection. [requires: `with_item`]
- form_builder: the form builder's rules for a model-bound form (`form_with(model:, builder:)`), its methods and the `f.input` `as:` values - read it before writing one
