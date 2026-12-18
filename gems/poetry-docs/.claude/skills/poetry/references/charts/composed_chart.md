# composed_chart - poetry chart components

Contracts generated from the charts registry. Chart data is
server-rendered; the `poetry_chart(type, ...)` shorthand takes the
chart type as its one positional argument.

## composed_chart (`poetry_composed_chart`)

A composed chart layering bars, lines, and areas on shared axes.

Class: Poetry::Charts::ComposedChart::Component - BEM block `poetry-charts-composed_chart`.
- `animate:` (boolean) - default true - Entrance animation switch - reduced-motion users always get the finished chart regardless.
- `animation_begin:` (integer) - default 0 - Pre-animation hold in milliseconds.
- `animation_duration:` (integer) - default 1500 - Entrance/morph duration in milliseconds.
- `animation_easing:` (symbol) - default "ease" - Animation easing keyword (see EASINGS).
- `bar_category_gap:` (string) - default "10%" - Band trim on each side: a percent string of the band width, or a bare pixel number.
- `bar_gap:` (integer) - default 4 - Pixels between side-by-side bars inside one category band.
- `config:` (any) - required - The series config - key => { label:, color: } - naming and coloring every series.
- `data:` (any) - required - The rows to plot: an array of hashes, one per x category.
- `height:` (integer) - default 360 - ViewBox height in pixels.
- `id:` (string) - Explicit DOM id token, stable across renders; otherwise the chart gets a unique per-render id.
- `label:` (string) - Accessible name for the chart SVG; defaults to one built from the configured series.
- `margin:` (any) - Plot margin overrides ({ top:, right:, bottom:, left: }), merged over the defaults.
- `sync:` (string) - Sync-group id: charts given the same sync: show each other's active point.
- `width:` (integer) - default 640 - ViewBox width in pixels; the rendered chart scales to its container.
Slots: reference_lines (many; with_reference_line keywords: x:, y:, label:, stroke_dasharray: ONLY), reference_areas (many; with_reference_area keywords: x1:, x2:, y1:, y2:, label:, fill_opacity: ONLY), reference_dots (many; with_reference_dot keywords: x:, y:, r:, label: ONLY), areas (An area mark bound to data_key:; areas sharing a stack: id pile up (area stacks never join bar stacks).; many; with_area keywords: data_key:, stack:, curve:, fill_opacity:, gradient:, stroke_width: ONLY), bars (A bar mark bound to data_key:; radius: rounds corners; bars sharing a stack: id pile up within the bar marks.; many; with_bar keywords: data_key:, stack:, radius: ONLY), lines (A line mark bound to data_key:; dots: marks each point.; many; with_line keywords: data_key:, curve:, stroke_width:, dots:, dot_radius: ONLY), x_axis (with_x_axis keywords: data_key:, tick_formatter:, tick_margin: ONLY), y_axis (The value axis: tick_count: sets how many ticks show; tick_formatter: reshapes each label; tick_margin: pads it.; with_y_axis keywords: tick_count:, tick_formatter:, tick_margin: ONLY), grid (with_grid keywords: vertical:, horizontal: ONLY), legend, tooltip (The hover tooltip: indicator: (dot, line or dashed), hide_label:, hide_indicator:, cursor: (the hover rule or band, on by default) and follow_pointer: (true places the box beside the pointer as it moves; by default it sits beside the active category).).
- PART `chart-svg` - The chart canvas (<svg>) - server-computed geometry in a fixed viewBox; role=img, or the focusable role=application accessibilityLayer when the tooltip attaches | states: data-animate (present when animate (the default) - the motion stylesheet and controller key the entrance off it); data-motion=entrance|morph|settled (runtime - the motion rig stamps the animation lifecycle (entrance/morph, then settled)) | vars: --poetry-motion-duration (the entrance/morph duration (animation_duration, ms)); --poetry-motion-easing (the animation easing keyword (animation_easing)); --poetry-motion-delay (the pre-animation hold (animation_begin, ms))
- PART `chart-motion-reveal` - The entrance clipPath rect (the ported area reveal) - the motion stylesheet scales it 0 -> 1; only when animate
- PART `chart-grid` - The gridline group (with_grid) - horizontal and/or vertical rules across the plot
- PART `chart-cursor` - The hover cursor, hidden until the tooltip controller positions and reveals it at the active index - a vertical rule or a translucent band rect (bar charts)
- PART `chart-areas` - The area-mark group - a fill path plus top-curve stroke per series, clipped by the reveal rect while animating
- PART `chart-area` - One series' fill path (var(--color-<key>) or its gradient) | states: data-key (the series key)
- PART `chart-area-stroke` - One series' top-curve stroke path (the source strokes the curve, never the area outline) | states: data-key (the series key)
- PART `chart-bar-series` - One series' bar group | states: data-key (the series key)
- PART `chart-bar` - One bar cell (a per-corner rounded-rect path) | states: data-key (the series key); data-index (the datum index); data-active (runtime - the tooltip controller marks the hovered index); data-motion-origin=bottom|top (when animate - the zero edge the entrance grows from)
- PART `chart-lines` - The line-mark group - each series' curve plus its companion marks
- PART `chart-line` - One series' stroked curve - pathLength=1 when animating so the dash draw-in needs no measurement | states: data-key (the series key)
- PART `chart-dots` - One series' point-dot group (dots: true) | states: data-key (the series key)
- PART `chart-dot` - One point dot (<circle>)
- PART `chart-active-dots` - The hover-marker group (with_tooltip) - pre-rendered hidden circles for every series x index
- PART `chart-active-dot` - One hover marker - display=none until the tooltip controller reveals the active index's dot | states: data-key (the series key); data-index (the datum index); data-active (runtime - rides the marker while its index is the active one)
- PART `chart-x-axis` - The x-axis tick-label group (with_x_axis)
- PART `chart-coordinates` - The embedded per-index geometry payload (<script type=application/json>) the tooltip controller reads - zero chart math in the browser
- WIRING frame: `poetry--charts--tooltip` (if tooltip?) registers; values sync (if) | `poetry--charts--motion` (if animate?) registers | `poetry--charts--tooltip` (if tooltip?) values follow_pointer (if tooltip_follows_pointer?)
- WIRING svg: `poetry--charts--tooltip` (if tooltip?) actions move on pointermove, leave on pointerleave, focus on focus, blur on blur, keydown on keydown; targets svg
- WIRING coordinates: `poetry--charts--tooltip` (if tooltip?) targets data
- WIRING tooltip_layer: `poetry--charts--tooltip` (if tooltip?) targets tooltip
- BEHAVIOR entrance_animation (on frame) - Animates the chart in toward its server-computed geometry; reduced motion shows it finished.
- RULE: Mix marks freely: with_area / with_bar / with_line - declaration order is paint order.
- RULE: All marks share the x band and ONE y domain; lines and areas ride the band centers.
- RULE: stack: ids only combine within the same mark type (a bar stack never joins an area stack).
- RULE: Colors come from the config - never set fill/stroke on a mark directly.
- RULE: Entrance animation is on by default; each mark keeps its own reveal mechanism.
