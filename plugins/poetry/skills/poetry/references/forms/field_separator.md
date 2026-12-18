# field_separator - poetry forms components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

## field_separator (`poetry_field_separator`)

A rule between stacked fields, with an optional caption on it.

Class: Poetry::Ui::FieldSeparator::Component - BEM block `poetry-ui-field_separator`.
- PART `field-separator` - The divider row - a decorative Separator drawn across it | states: data-content=true|false (always - whether the inline caption renders)
- PART `field-separator-content` - The inline caption span (block content) - sits on the line, backed by the page background
- RULE: The labelled rule, anywhere: between stacked fields in a poetry_field_group, under a sign-in form ("Or continue with"), at a date break; poetry_separator is the bare rule.
- RULE: Pass a block for the inline caption form ("Or continue with") - the caption sits on the line, backed by the page background.
