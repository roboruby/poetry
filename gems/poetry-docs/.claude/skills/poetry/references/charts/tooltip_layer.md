# tooltip_layer - poetry chart components

Contracts generated from the charts registry. Chart data is
server-rendered; the `poetry_chart(type, ...)` shorthand takes the
chart type as its one positional argument.

## tooltip_layer (`poetry_tooltip_layer`)

The hidden tooltip box a chart renders for with_tooltip, which the tooltip controller places and fills; charts render it, views never compose it.

Class: Poetry::Charts::TooltipLayer::Component - BEM block `poetry-charts-tooltip_layer`.
- `config:` (any) - required - The series config - key => { label:, color: } - resolving row names and colors.
- `hide_indicator:` (boolean) - default false - Hides the row swatches.
- `hide_label:` (boolean) - default false - Hides the category label.
- `indicator:` (symbol) - default "dot" - The row swatch shape.
- `series_keys:` (any) - required - The series keys to pre-render rows for.
- WIRING root: `poetry--charts--tooltip` targets tooltip
