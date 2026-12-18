# radar_chart - poetry chart components

Contracts generated from the charts registry. Chart data is
server-rendered; the `poetry_chart(type, ...)` shorthand takes the
chart type as its one positional argument.

## radar_chart (`poetry_radar_chart`)

A radar chart for comparing several variables on radial axes.

Class: Poetry::Charts::RadarChart::Component - BEM block `poetry-charts-radar_chart`.
- `animate:` (boolean) - default true - Entrance animation switch - reduced-motion users always get the finished chart regardless.
- `animation_begin:` (integer) - default 0 - Pre-animation hold in milliseconds.
- `animation_duration:` (integer) - default 1500 - Entrance/morph duration in milliseconds.
- `animation_easing:` (symbol) - default "ease" - Animation easing keyword (see EASINGS).
- `config:` (any) - required - The series config - key => { label:, color: } - naming and coloring every series.
- `data:` (any) - required - The rows to plot: an array of hashes, one per category.
- `height:` (integer) - default 250 - ViewBox height in pixels.
- `id:` (string) - Explicit DOM id token, stable across renders; otherwise the chart gets a unique per-render id.
- `label:` (string) - Accessible name for the chart SVG; defaults to one built from the configured series.
- `margin:` (any) - Margin overrides ({ top:, right:, bottom:, left: }), merged over the slim polar default.
- `outer_radius:` (any) - default "80%" - The rim radius: a percent string of the max radius, or pixels.
- `sync:` (string) - Sync-group id: charts given the same sync: show each other's active point.
- `width:` (integer) - default 250 - ViewBox width in pixels; the rendered chart scales to its container.
Slots: radars (A radar series bound to data_key:. fill_opacity: 0 with stroke_width: 2 draws lines only; dots: marks every vertex.; many; with_radar keywords: data_key:, fill_opacity:, stroke_width:, dots:, dot_radius: ONLY), angle_axis (The category labels around the rim: data_key: names the field; tick_formatter: reshapes each label.; with_angle_axis keywords: data_key:, tick_formatter: ONLY), grid (The polar grid: type: :circle swaps polygons for circles; radial_lines: false drops the spokes; fill: tints every ring with a series color at opacity:.; with_grid keywords: type:, radial_lines:, fill:, opacity: ONLY), legend (The legend row: align:, items:, and hide_icon:.), tooltip (The hover tooltip - multi-series rows under the category label.).
- PART `chart-svg` - The chart canvas (<svg>) - the aria-label surface, the tooltip's focus/keyboard surface (role=application when it attaches), and the motion rig's mount | states: data-animate (when animate (the default) - the entrance tier's flag the motion stylesheet and controller key off); data-motion=entrance|morph|settled (runtime, when animate - the motion engine's lifecycle stamp) | vars: --poetry-motion-delay (the motion rig's entrance delay (animation_begin)); --poetry-motion-duration (the motion rig's entrance duration (animation_duration)); --poetry-motion-easing (the motion rig's easing keyword (animation_easing)); --poetry-motion-center (the polar center the CSS entrance scales the series from)
- PART `chart-polar-grid` - The polar grid (<g>, aria-hidden) - ring and spoke linework behind the series
- PART `chart-radars` - The series layer (<g>) - every radar polygon renders here; the CSS entrance scales this group from the polar center
- PART `chart-radar` - One series' closed polygon (<path>) - config color, 0.6 fill by default | states: data-key (always - the series key)
- PART `chart-dots` - A series' vertex dots (<g>), rendered when dots: true | states: data-key (always - the series key)
- PART `chart-dot` - One vertex dot (<circle>) - solid, at the series color
- PART `chart-angle-axis` - The category labels around the rim (<g> of <text>)
- PART `chart-hit-wedges` - The tooltip's hit layer (<g>), rendered when the tooltip attaches
- PART `chart-hit-wedge` - One per-category hit wedge (<path>, transparent but painted so it hit-tests) - the tooltip's hover target | states: data-index (always - the datum index); data-active (the hovered/arrow-keyed category - the tooltip controller reflects the active index here at runtime)
- PART `chart-coordinates` - The embedded JSON payload (<script>) the tooltip controller reads - per-category anchors and pre-formatted values, zero chart math in the browser
- WIRING frame: `poetry--charts--tooltip` (if tooltip?) registers; values sync (if) | `poetry--charts--motion` (if animate?) registers
- WIRING svg: `poetry--charts--tooltip` (if tooltip?) actions move on pointermove, leave on pointerleave, focus on focus, blur on blur, keydown on keydown; targets svg | `poetry--charts--tooltip` (if tooltip?) actions enter on pointerover
- WIRING coordinates: `poetry--charts--tooltip` (if tooltip?) targets data
- WIRING tooltip_layer: `poetry--charts--tooltip` (if tooltip?) targets tooltip
- BEHAVIOR entrance_animation (on frame) - Animates the chart in toward its server-computed geometry; reduced motion shows it finished.
- RULE: Compose from slots: with_angle_axis(data_key:) / with_grid / with_radar(data_key:) / with_legend.
- RULE: Radars fill at 0.6 opacity by default; lines-only = fill_opacity: 0, stroke_width: 2.
- RULE: with_grid type: :circle swaps polygons for circles; fill: :desktop tints every grid ring (opacity 0.2, compounding toward the center - the grid-fill look).
- RULE: dots: true marks every vertex (r 4, solid).
- RULE: Colors come from the config - never set fill/stroke on a radar directly.
- RULE: Entrance animation is on by default (source parity); animate: false for a static chart. Reduced-motion users always get the finished chart.
