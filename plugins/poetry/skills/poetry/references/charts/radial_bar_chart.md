# radial_bar_chart - poetry chart components

Contracts generated from the charts registry. Chart data is
server-rendered; the `poetry_chart(type, ...)` shorthand takes the
chart type as its one positional argument.

## radial_bar_chart (`poetry_radial_bar_chart`)

A radial bar chart with bars wrapped around a circular axis.

Class: Poetry::Charts::RadialBarChart::Component - BEM block `poetry-charts-radial_bar_chart`.
- `animate:` (boolean) - default true - Entrance animation switch - reduced-motion users always get the finished chart regardless.
- `animation_begin:` (integer) - default 0 - Pre-animation hold in milliseconds.
- `animation_duration:` (integer) - default 1500 - Entrance/morph duration in milliseconds.
- `animation_easing:` (symbol) - default "ease" - Animation easing keyword (see EASINGS).
- `config:` (any) - required - The series config - name => { label:, color: } - naming and coloring the rings.
- `data:` (any) - required - The rows to plot: an array of hashes, one ring per row.
- `end_angle:` (integer) - default 360 - Where the sweep ends - 180 makes a half gauge.
- `height:` (integer) - default 250 - ViewBox height in pixels.
- `id:` (string) - Explicit DOM id token, stable across renders; otherwise the chart gets a unique per-render id.
- `inner_radius:` (any) - default "20%" - The innermost ring edge: a percent string of the max radius, or pixels.
- `label:` (string) - Accessible name for the chart SVG; defaults to one built from the configured series.
- `margin:` (any) - Margin overrides ({ top:, right:, bottom:, left: }), merged over the slim polar default.
- `max_value:` (any) - The angle-axis maximum: nil = the largest single value, so the largest ring closes the full sweep EXACTLY (nicing it would leave a notch); stacked gauges pass the stack total when the segments should fill the span. A value over it stops at the end of the span (a half gauge never draws a whole ring).
- `name_key:` (string) - default "name" - The row key naming each ring.
- `outer_radius:` (any) - default "80%" - The outermost ring edge: a percent string of the max radius, or pixels.
- `start_angle:` (integer) - default 0 - Where the sweep starts, in degrees.
- `sync:` (string) - Sync-group id: charts given the same sync: show each other's active point.
- `width:` (integer) - default 250 - ViewBox width in pixels; the rendered chart scales to its container.
Slots: radial_bars (A radial series reading data_key: values. background: draws the muted track ring; bars sharing a stack: id share the ring and stack by angle; corner_radius: rounds the arc ends.; many; with_radial_bar keywords: data_key:, stack:, background:, corner_radius:, color_key:, labels:, label_key: ONLY), polar_grid (The disc track behind the rings: radii: places the circles (default: each ring's centerline), fills: tints them, and radial_lines: draws the faint value spokes that show through ring gaps and the open wedge (on by default; gauges turn them off).; with_polar_grid keywords: radii:, fills:, radial_lines: ONLY), center_label (The center text: a title line plus an optional subtitle. The default is the full gauge's big centered number; compact: shrinks it and sits it just above a half gauge's flat baseline.; with_center_label keywords: title:, subtitle:, compact: ONLY), legend (The legend row: align:, items:, and hide_icon:.), tooltip (The hover tooltip; the ring name carries the label, so hide_label defaults on.).
- PART `chart-svg` - The chart canvas (<svg>) - the aria-label surface, the tooltip's focus/keyboard surface (role=application when it attaches), and the motion rig's mount | states: data-animate (when animate (the default) - the entrance tier's flag the motion stylesheet and controller key off); data-motion=entrance|morph|settled (runtime, when animate - the motion engine's lifecycle stamp) | vars: --poetry-motion-delay (the motion rig's entrance delay (animation_begin)); --poetry-motion-duration (the motion rig's entrance duration (animation_duration)); --poetry-motion-easing (the motion rig's easing keyword (animation_easing))
- PART `chart-polar-grid` - The polar grid (<g>, aria-hidden) - ring and spoke linework behind the series
- PART `chart-radial-series` - One series' ring group (<g>) | states: data-key (always - the series key)
- PART `chart-radial-background` - The muted track ring (<path>) behind a bar, rendered when background: true
- PART `chart-radial-bar` - One angular bar (<path>) - a ring per data row, sweep proportional to value | states: data-key (always - the series key); data-index (on the first series' bars - the datum index the tooltip walks); data-active (the hovered/arrow-keyed bar - the tooltip controller reflects the active index here at runtime); data-motion-group (when animate - the motion rig's sweep group (one per ring)); data-motion-sector (when animate - the motion rig's server-computed sector params for the fan-out sweep)
- PART `chart-labels` - A series' value labels (<g> of <text>, aria-hidden), rendered when the series opts into labels | states: data-key (always - the series key)
- PART `chart-center-label` - The center text (<text>) - title tspan plus optional subtitle filling the chart's middle
- PART `chart-coordinates` - The embedded JSON payload (<script>) the tooltip controller reads - per-category anchors and pre-formatted values, zero chart math in the browser
- WIRING frame: `poetry--charts--tooltip` (if tooltip?) registers; values sync (if) | `poetry--charts--motion` (if animate?) registers
- WIRING svg: `poetry--charts--tooltip` (if tooltip?) actions move on pointermove, leave on pointerleave, focus on focus, blur on blur, keydown on keydown; targets svg | `poetry--charts--tooltip` (if tooltip?) actions enter on pointerover
- WIRING coordinates: `poetry--charts--tooltip` (if tooltip?) targets data
- WIRING tooltip_layer: `poetry--charts--tooltip` (if tooltip?) targets tooltip
- BEHAVIOR entrance_animation (on frame) - Animates the chart in toward its server-computed geometry; reduced motion shows it finished.
- RULE: One ring per data row; rows carry their color in a fill key (var(--color-<name>)).
- RULE: background: true draws the muted track ring behind each bar (the gauge look).
- RULE: Stack two radial bars with the same stack: id - they share the ring and stack by ANGLE.
- RULE: corner_radius rounds the arc ends (10 on a 10px ring = full pill caps).
- RULE: with_polar_grid(radii:, fills:) draws the shape/text blocks' disc track; with_center_label fills the middle.
- RULE: Entrance animation is on by default (source parity); animate: false for a static chart. Reduced-motion users always get the finished chart.
