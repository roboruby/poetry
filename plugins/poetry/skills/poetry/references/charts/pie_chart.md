# pie_chart - poetry chart components

Contracts generated from the charts registry. Chart data is
server-rendered; the `poetry_chart(type, ...)` shorthand takes the
chart type as its one positional argument.

## pie_chart (`poetry_pie_chart`)

A pie chart for showing parts of a whole.

Class: Poetry::Charts::PieChart::Component - BEM block `poetry-charts-pie_chart`.
- `animate:` (boolean) - default true - Entrance animation switch - reduced-motion users always get the finished chart regardless.
- `animation_begin:` (integer) - default 400 - Pre-animation hold in milliseconds.
- `animation_duration:` (integer) - default 1500 - Entrance/morph duration in milliseconds.
- `animation_easing:` (symbol) - default "ease" - Animation easing keyword (see EASINGS).
- `config:` (any) - required - The series config - name => { label:, color: } - naming and coloring the slices.
- `data:` (any) - Default rows for pies that don't bring their own data: - one hash per slice.
- `height:` (integer) - default 250 - ViewBox height in pixels.
- `id:` (string) - Explicit DOM id token, stable across renders; otherwise the chart gets a unique per-render id.
- `label:` (string) - Accessible name for the chart SVG; defaults to one built from the configured series.
- `margin:` (any) - Margin overrides ({ top:, right:, bottom:, left: }), merged over the slim polar default.
- `sync:` (string) - Sync-group id: charts given the same sync: show each other's active point.
- `width:` (integer) - default 250 - ViewBox width in pixels; the rendered chart scales to its container.
Slots: pies (One ring of slices reading data_key: values and name_key: slice names. inner_radius: makes the donut; padding_angle: spaces the slices; active_index: pops one out by active_grow: pixels.; many; with_pie keywords: data_key:, data:, name_key:, inner_radius:, outer_radius:, padding_angle:, stroke_width:, color_key:, labels:, label_key:, active_index:, active_grow: ONLY), center_label (The donut-hole text: a title line plus an optional subtitle.; with_center_label keywords: title:, subtitle: ONLY), legend (The legend row: align:, items:, and hide_icon:.), tooltip (The hover tooltip; the slice name carries the label, so hide_label defaults on.).
- PART `chart-svg` - The chart canvas (<svg>) - the aria-label surface, the tooltip's focus/keyboard surface (role=application when it attaches), and the motion rig's mount | states: data-animate (when animate (the default) - the entrance tier's flag the motion stylesheet and controller key off); data-motion=entrance|morph|settled (runtime, when animate - the motion engine's lifecycle stamp) | vars: --poetry-motion-delay (the motion rig's entrance delay (animation_begin)); --poetry-motion-duration (the motion rig's entrance duration (animation_duration)); --poetry-motion-easing (the motion rig's easing keyword (animation_easing))
- PART `chart-pie` - One pie's slice group (<g>) - a ring per with_pie slot | states: data-key (always - the series key)
- PART `chart-pie-sector` - One slice (<path>) - fill from its row's color, popped out when active | states: data-key (always - the series key); data-index (on the first pie's slices - the datum index the tooltip walks); data-active (the active slice - server-rendered via active_index:, and reflected onto the hovered/arrow-keyed index by the tooltip controller at runtime); data-motion-group (when animate - the motion rig's sweep group (one per ring)); data-motion-sector (when animate - the motion rig's server-computed sector params for the fan-out sweep)
- PART `chart-labels` - A series' value labels (<g> of <text>, aria-hidden), rendered when the series opts into labels | states: data-key (always - the series key)
- PART `chart-center-label` - The center text (<text>) - title tspan plus optional subtitle filling the chart's middle
- PART `chart-coordinates` - The embedded JSON payload (<script>) the tooltip controller reads - per-category anchors and pre-formatted values, zero chart math in the browser
- WIRING frame: `poetry--charts--tooltip` (if tooltip?) registers; values sync (if) | `poetry--charts--motion` (if animate?) registers
- WIRING svg: `poetry--charts--tooltip` (if tooltip?) actions move on pointermove, leave on pointerleave, focus on focus, blur on blur, keydown on keydown; targets svg | `poetry--charts--tooltip` (if tooltip?) actions enter on pointerover
- WIRING coordinates: `poetry--charts--tooltip` (if tooltip?) targets data
- WIRING tooltip_layer: `poetry--charts--tooltip` (if tooltip?) targets tooltip
- BEHAVIOR entrance_animation (on frame) - Animates the chart in toward its server-computed geometry; reduced motion shows it finished.
- RULE: Rows carry their slice color in a fill key (var(--color-<name>)); the config maps names to labels.
- RULE: inner_radius: 60 makes the donut; with_center_label(title:, subtitle:) fills the hole.
- RULE: Stacked pies: two with_pie slots with their own data: and non-overlapping radii.
- RULE: active_index: pops one slice out by 10px (the donut-active look).
- RULE: The tooltip walks slices by hover AND arrow keys (role=application when attached).
- RULE: Entrance animation is on by default (source parity); animate: false for a static chart. Reduced-motion users always get the finished chart.
