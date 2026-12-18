# tooltip_content - poetry chart components

Contracts generated from the charts registry. Chart data is
server-rendered; the `poetry_chart(type, ...)` shorthand takes the
chart type as its one positional argument.

## tooltip_content (`poetry_tooltip_content`)

A chart tooltip's box: an optional label, then one row per series with its swatch, name and value.

Class: Poetry::Charts::TooltipContent::Component - BEM block `poetry-charts-tooltip_content`.
- `config:` (any) - required - The series config - key => { label:, color: } - resolving row names and colors.
- `hide_indicator:` (boolean) - default false - Hides the row swatches.
- `hide_label:` (boolean) - default false - Hides the category label.
- `indicator:` (symbol) - one of dot|line|dashed, default "dot" - The row swatch shape.
- `items:` (any) - required - The rows: [{ key:, name:, value:, color: }] hashes, one per series.
- `label:` (string) - The category label above the rows, resolved through the config.
- PART `chart-tooltip-content` - The tooltip box (<div>) - the styled chrome the chart's tooltip controller positions and text-swaps
- PART `chart-tooltip-label` - The category label (<div>) - above the rows, or nested inside the single row for line/dashed indicators
- PART `chart-tooltip-item` - One series row (<div>) - indicator + name + value | states: data-key (always - the series key the controller matches values by)
- PART `chart-tooltip-indicator` - The row's swatch (<div>) - dot/line/dashed per indicator:, hidden with hide_indicator | vars: --color-bg (the swatch fill - carries the row's series color (inline; polar charts retint it to the hovered slice's color at runtime)); --color-border (the swatch border - the same series color as the fill)
- PART `chart-tooltip-name` - The series name (<span>) - resolved through the chart config
- PART `chart-tooltip-value` - The formatted value (<span>) - the mono tabular column, numbers delimited
- RULE: Tooltip rows resolve names/colors through the chart config - pass key:, not a display string.
- RULE: indicator: :dot (default) | :line | :dashed matches the ported variants.
- RULE: Numeric values render delimited (1,234) in the mono tabular column automatically.
