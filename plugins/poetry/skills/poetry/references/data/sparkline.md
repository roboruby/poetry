# sparkline - poetry data components

Contracts generated from the registry. `RULE` lines are constraints,
not suggestions. Options are keywords; content is the block.

## sparkline (`poetry_sparkline`)

A trend at a glance: a small line through a series of numbers.

Class: Poetry::Ui::Sparkline::Component - BEM block `poetry-ui-sparkline`.
- `area:` (boolean) - default false - Set true to tint the area under the line.
- `label:` (string) - The accessible name. Without one the line is decorative (aria-hidden).
- `values:` (list) - required - The series, oldest first: two or more numbers.
- `variant:` (symbol) - one of default|success|warning|info|destructive, default "default" - The line's color by state; default is the theme's primary.
- PART `sparkline` - Root svg (role=img with the accessible name, or aria-hidden without label:) - the area and the line are drawn inside it | states: data-variant=default|success|warning|info|destructive (always - the resolved variant)
- PART `sparkline-area` - The tinted shape under the line - renders with area: true
- PART `sparkline-line` - The line through the series
In blocks: `dashboard` - for a screen, start from the block (MCP compose/describe_block, or `bin/rails g poetry:block`), not from scratch.
- RULE: values: is the series, oldest first: two or more numbers. The line scales to the series' own range, so it shows shape, never magnitude - the number itself belongs beside it (a Stat's value).
- RULE: The home for one is a Stat's media slot: stat.with_media { poetry_sparkline(values: ...) }, or a table cell beside the figure it explains.
- RULE: label: names it for assistive technology ("Velocity over five sprints"). Leave it out only where the text beside it already says how the number moved - then it is decorative.
- RULE: variant: colors the line by state (success / warning / info / destructive), Badge's status words: color follows what the movement means, not its direction - a falling error rate is success.
- RULE: A Sparkline has no axes, legend or tooltip. A chart that needs them is poetry-charts'.
