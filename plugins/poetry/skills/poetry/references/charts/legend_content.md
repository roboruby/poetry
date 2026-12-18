# legend_content - poetry chart components

Contracts generated from the charts registry. Chart data is
server-rendered; the `poetry_chart(type, ...)` shorthand takes the
chart type as its one positional argument.

## legend_content (`poetry_legend_content`)

A chart legend: a centered row of swatch and label pairs, from the config's series or the items you pass.

Class: Poetry::Charts::LegendContent::Component - BEM block `poetry-charts-legend_content`.
- `align:` (symbol) - one of top|bottom, default "bottom", required - Which chart edge the legend sits on: :top pads below it, :bottom (the default) pads above. A style axis, not an option - options silently drop the dictionary's variant classes.
- `config:` (any) - required - The series config - key => { label:, color: } - the default item source.
- `hide_icon:` (boolean) - default false - Hides the color swatches, leaving labels only.
- `items:` (any) - Explicit entries ([{ key:, name:, color: }]) overriding the config-derived list.
- `toggle:` (boolean) - default false - Interactive legend: items render as buttons that toggle their series through the live controller (the host chart guards that live: is on).
- PART `chart-legend-content` - The legend row (<div>) - centered swatch + label pairs
- PART `chart-legend-item` - One legend entry (<div>; a <button> in toggle mode) | states: data-key (in toggle mode - the series key the button toggles); data-hidden (in toggle mode - the item's series is toggled off (the live controller stamps it at runtime; the item dims))
- PART `chart-legend-swatch` - The color swatch (<div>) - inline background-color carries the entry's color; omitted with hide_icon or colorless entries
- RULE: The legend derives from the chart config by default - omit items: unless slices differ from series.
- RULE: align: :top pads below (pb-3), :bottom (default) pads above (pt-3) - matching the chart edge it sits on.
