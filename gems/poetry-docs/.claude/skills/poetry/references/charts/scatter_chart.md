# scatter_chart - poetry chart components

Contracts generated from the charts registry. Chart data is
server-rendered; the `poetry_chart(type, ...)` shorthand takes the
chart type as its one positional argument.

## scatter_chart (`poetry_scatter_chart`)

A scatter chart for the relationship between two variables.

Class: Poetry::Charts::ScatterChart::Component - BEM block `poetry-charts-scatter_chart`.
- `animate:` (boolean) - default true - Entrance animation switch - reduced-motion users always get the finished chart regardless.
- `animation_begin:` (integer) - default 0 - Pre-animation hold in milliseconds.
- `animation_duration:` (integer) - default 400 - Entrance/morph duration in milliseconds.
- `animation_easing:` (symbol) - default "linear" - Animation easing keyword (see EASINGS).
- `config:` (any) - required - The series config - key => { label:, color: } - naming and coloring every series.
- `data:` (any) - Default rows for series that don't bring their own data: - one hash per point.
- `height:` (integer) - default 360 - ViewBox height in pixels.
- `id:` (string) - Explicit DOM id token, stable across renders; otherwise the chart gets a unique per-render id.
- `label:` (string) - Accessible name for the chart SVG; defaults to one built from the configured series.
- `margin:` (any) - Plot margin overrides ({ top:, right:, bottom:, left: }), merged over the defaults.
- `sync:` (string) - Sync-group id: charts given the same sync: show each other's active point.
- `width:` (integer) - default 640 - ViewBox width in pixels; the rendered chart scales to its container.
Slots: reference_lines (many; with_reference_line keywords: x:, y:, label:, stroke_dasharray: ONLY), reference_areas (many; with_reference_area keywords: x1:, x2:, y1:, y2:, label:, fill_opacity: ONLY), reference_dots (many; with_reference_dot keywords: x:, y:, r:, label: ONLY), scatters (A point series colored by key:. data: gives it its own rows; error_key: adds error whiskers.; many; with_scatter keywords: key:, data:, error_key:, error_width: ONLY), x_axis (Required. The numeric x axis: data_key: names the row key to plot; name: labels its tooltip row. A scatter chart without both axes raises ArgumentError.; with_x_axis keywords: data_key:, tick_count:, tick_margin:, name: ONLY), y_axis (Required. The numeric y axis: data_key: names the row key to plot; name: labels its tooltip row. A scatter chart without both axes raises ArgumentError.; with_y_axis keywords: data_key:, tick_count:, tick_margin:, name: ONLY), z_axis (A third dimension sizing the markers: range: is marker AREA in px2 mapped linearly from the data_key: values.; with_z_axis keywords: data_key:, range: ONLY), grid (The gridlines: both directions by default.; with_grid keywords: vertical:, horizontal: ONLY), legend (The legend row: align:, items:, and hide_icon:.), tooltip (The hover tooltip - per-point x/y(/z) rows under the series name.).
- PART `chart-svg` - The chart canvas (<svg>) - server-computed geometry in a fixed viewBox; role=img, or the focusable role=application accessibilityLayer when the tooltip attaches | states: data-animate (present when animate (the default) - the motion stylesheet and controller key the entrance off it); data-motion=entrance|morph|settled (runtime - the motion rig stamps the animation lifecycle (entrance/morph, then settled)) | vars: --poetry-motion-duration (the entrance/morph duration (animation_duration, ms)); --poetry-motion-easing (the animation easing keyword (animation_easing)); --poetry-motion-delay (the pre-animation hold (animation_begin, ms))
- PART `chart-grid` - The gridline group (with_grid) - horizontal and/or vertical rules across the plot
- PART `chart-scatters` - The scatter-mark group - every series' points flattened with a global index
- PART `chart-scatter-point` - One data point (<circle>) - r carries the z-axis area sizing | states: data-key (the series key); data-index (the point's global index across every series); data-active (runtime - the tooltip controller marks the hovered point)
- PART `chart-error-bars` - One series' error-whisker group (error_key:) - cap-stem-cap paths in the foreground color | states: data-key (the series key)
- PART `chart-reference` - The reference-mark group (with_reference_line/_area/_dot), painted above the series
- PART `chart-x-axis` - The x-axis tick-label group (with_x_axis)
- PART `chart-y-axis` - The y-axis tick-label group (with_y_axis)
- PART `chart-coordinates` - The embedded per-index geometry payload (<script type=application/json>) the tooltip controller reads - zero chart math in the browser
- WIRING frame: `poetry--charts--tooltip` (if tooltip?) registers; values sync (if) | `poetry--charts--motion` (if animate?) registers
- WIRING svg: `poetry--charts--tooltip` (if tooltip?) actions move on pointermove, leave on pointerleave, focus on focus, blur on blur, keydown on keydown; targets svg | `poetry--charts--tooltip` (if tooltip?) actions enter on pointerover
- WIRING coordinates: `poetry--charts--tooltip` (if tooltip?) targets data
- WIRING tooltip_layer: `poetry--charts--tooltip` (if tooltip?) targets tooltip
- BEHAVIOR entrance_animation (on frame) - Animates the chart in toward its server-computed geometry; reduced motion shows it finished.
- RULE: Both axes are numeric: with_x_axis(data_key:) / with_y_axis(data_key:) name the row keys to plot.
- RULE: with_scatter(key:) colors points var(--color-<key>); data: gives a series its own rows.
- RULE: with_z_axis(data_key:, range: [64, 144]) sizes points by a third dimension - the range is marker AREA in px2 (the source's z-axis contract).
- RULE: The tooltip hits per point and shows the x/y(/z) values with the series color.
- RULE: Entrance animation is on by default (400ms linear, source-exact); animate: false for a static chart.
