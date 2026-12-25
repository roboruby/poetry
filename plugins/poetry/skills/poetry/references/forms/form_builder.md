# form_builder - poetry forms components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

## Form builder (model-bound forms)

Inside `form_with(model:, builder:)` forms the builder derives label, hint, error, and aria from the model; these `RULE` lines bind there.

- RULE: Model-bound forms use form_with(model:, builder: Poetry::Ui::FormBuilder) - inside them, ALWAYS the builder methods, never bare components (the builder derives label/value/error/required/aria from the object).
- RULE: f.input(:attribute) is the default call - the type is inferred (attachment -> file, AR enum -> select, column type, name heuristics); as: overrides it.
- RULE: f.association(:company) reflects the association - belongs_to renders a Combobox on the foreign key, has_many the select-all checkbox group on singular_ids.
- RULE: Validations become attributes: presence -> aria-required (NEVER native required), length -> maxlength/minlength, numericality -> min/max/step; f.input(required: true/false) overrides the presence inference (aria only). A decimal or float column's number field takes any fraction (step: :any) unless its validator allows integers only.
- RULE: Labels resolve from Rails' helpers.label.* i18n, then poetry_form.labels/simple_form.labels, then human_attribute_name (a model-less form humanizes the method); hints and placeholders from helpers.placeholder.*, then poetry_form.*/simple_form.*. Pass label:/hint:/placeholder: to override on any builder method, label: false to drop the visible label, aria_label: for an accessible name alone.
- RULE: Model-less forms work: form_with(url:, scope:) renders every builder method with labels from the scope's i18n or the method name and empty values; false and 0 survive as values on a model (a tristate select shows No).
- RULE: Every builder field renders a Field, so wiring tests assert on its parts: the label is data-slot=field-label, the hint data-slot=field-description, the error data-slot=field-error, with the control inside (never a bare hint or description slot).
- RULE: f.submit renders a poetry Button named commit with its label as the value (params[:commit], Rails' own name; f.button is named button); f.fieldset(legend:)/f.group lay out sections; boolean f.input, f.check_box and f.switch render the horizontal Field with the visible label (switch: true -> the setting row); f.file_input flips the form to multipart and seats its block beside the control (the preview).
- RULE: Apps on simple_form: add poetry-simple_form instead of rewriting views - Poetry::SimpleForm.activate! maps every simple_form type onto this builder (poetry-only controls via as: :switch/:slider/:otp/:sensitive/:tag_group/:date_picker/:calendar/:combobox/:autocomplete/:native_select; poetry: options merge last). The bridge is the migration path, form_with(builder:) the end state.

Methods:

- `input` - the inferred entrypoint: type from as:/attachments/enums/column/name
- `association` - reflection-derived: belongs_to -> Combobox(fk), has_many -> checkbox group(_ids)
- `field` - Field-wrapped Input/Textarea (as: :textarea; orientation:/hint_position: pass through)
- `check_box / switch` - toggles in the horizontal Field (Rails check_box arity; switch = role=switch)
- `radio_group` - collection_radio_buttons-equivalent on RadioGroup ([value, label] pairs, or a block of group.with_item calls for a description:, a disabled item or a choice card)
- `checkbox_group` - collection_check_boxes-equivalent on the select-all group (ONE clearing hidden; value_method:/label_method:/checked:; errors mark every box aria-invalid)
- `poetry_select / poetry_combobox` - the rich pickers (Rails choice shapes; multiple: takes a list - select joins the labels, combobox shows chips)
- `native_select` - the styled native <select> (zero JS)
- `slider / otp_field / number_field / date_field / time_field / file_input` - dedicated Field-wrapped controls (file_input: multipart form, block = the preview seat)
- `search_field / sensitive_input / autocomplete / tag_group / date_picker / calendar` - the poetry-only control mappings
- `submit / button` - poetry Buttons (type submit; submit is named commit; loading: opt-in)
- `fieldset / group` - layout frames yielding the builder

`f.input` `as:` values: string, search, password, text, number, date, time, file, sensitive, select, combobox, radio_group, autocomplete, tag_group, date_picker, calendar, slider, otp, native_select, datetime, email, url, tel, boolean, switch, enum
