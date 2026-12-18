# adapter_chart - poetry chart components

Contracts generated from the charts registry. Chart data is
server-rendered; the `poetry_chart(type, ...)` shorthand takes the
chart type as its one positional argument.

## adapter_chart (`poetry_adapter_chart`)

The bring-your-own-engine path: a themed mount and chart-spec JSON for a client library (Chart.js, etc.) to draw, instead of poetry's server-side SVG.

Class: Poetry::Charts::AdapterChart::Component - BEM block `poetry-charts-adapter_chart`.
- `axes:` (any) - The axis config ({ x:, y: } hashes), also spec-carried.
- `config:` (any) - required - The series config - key => { label:, color: } - naming and coloring every series.
- `data:` (any) - required - The rows to plot, serialized into the spec.
- `engine:` (string) - required - The registered adapter's name; the controller hands it the mount and the spec.
- `id:` (string) - Explicit DOM id token, stable across renders; otherwise the chart gets a unique per-render id.
- `label:` (string) - Accessible name for the mount; defaults to one built from the type and engine.
- `series:` (any) - required - The series list ({ data_key:, ... } hashes) - the closed spec's replacement for slots.
- `type:` (symbol) - one of area|bar|line|pie|radar|radial, required - The chart type carried in the spec (see Spec::TYPES).
- PART `chart-adapter-mount` - The engine's drawing surface (role=img carrying the accessible label) - the registered adapter renders into it
- PART `chart-spec` - The frozen chart-spec v1, served as JSON in an application/json script for the adapter to consume
- WIRING frame: `poetry--charts--adapter` registers; values engine
- WIRING mount: `poetry--charts--adapter` targets mount
- WIRING spec: `poetry--charts--adapter` targets spec
- RULE: The adapter path takes series:/axes: ARGUMENTS (the closed spec), not slots.
- RULE: The host must register the engine first: registerChartAdapter(name, adapter) - poetry ships createChartJsAdapter(Chart) as the reference.
- RULE: The Container contract still applies: config colors, --chart tokens, dark mode.
- RULE: Prefer the default engine; adapters are for engine-specific needs (e.g. >10k points on canvas).
