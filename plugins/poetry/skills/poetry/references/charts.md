# poetry chart components

Contracts generated from the charts registry. Chart data is
server-rendered; the `poetry_chart(type, ...)` shorthand takes the
chart type as its one positional argument.

One line each: the helper, what it is for, and what a call must
give it. The full contract of each (options, slots, parts, wiring,
`RULE` and `TROUBLE` lines) is `references/charts/<name>.md`.

- adapter_chart (`poetry_adapter_chart`): The bring-your-own-engine path: a themed mount and chart-spec JSON for a client library (Chart.js, etc.) to draw, instead of poetry's server-side SVG. [requires: `config:`; `data:`; `engine:`; `series:`; `type:`]
- area_chart (`poetry_area_chart`): An area chart for volume or cumulative totals over a continuous axis. [requires: `config:`; `data:`]
- bar_chart (`poetry_bar_chart`): A bar chart for comparing values across categories. [requires: `config:`; `data:`]
- composed_chart (`poetry_composed_chart`): A composed chart layering bars, lines, and areas on shared axes. [requires: `config:`; `data:`]
- container (`poetry_container`): The frame every chart sits inside: it scopes the chart's id, sets each series' color from the config, and sizes the chart. [requires: `config:`]
- legend_content (`poetry_legend_content`): A chart legend: a centered row of swatch and label pairs, from the config's series or the items you pass. [requires: `config:`]
- line_chart (`poetry_line_chart`): A line chart for trends over a continuous axis. [requires: `config:`; `data:`]
- pie_chart (`poetry_pie_chart`): A pie chart for showing parts of a whole. [requires: `config:`]
- radar_chart (`poetry_radar_chart`): A radar chart for comparing several variables on radial axes. [requires: `config:`; `data:`]
- radial_bar_chart (`poetry_radial_bar_chart`): A radial bar chart with bars wrapped around a circular axis. [requires: `config:`; `data:`]
- scatter_chart (`poetry_scatter_chart`): A scatter chart for the relationship between two variables. [requires: `config:`]
- tooltip_content (`poetry_tooltip_content`): A chart tooltip's box: an optional label, then one row per series with its swatch, name and value. [requires: `config:`; `items:`]
- tooltip_layer (`poetry_tooltip_layer`): The hidden tooltip box a chart renders for with_tooltip, which the tooltip controller places and fills; charts render it, views never compose it. [requires: `config:`; `series_keys:`]
