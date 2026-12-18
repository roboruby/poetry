# area_chart - poetry chart components

Contracts generated from the charts registry. Chart data is
server-rendered; the `poetry_chart(type, ...)` shorthand takes the
chart type as its one positional argument.

## area_chart (`poetry_area_chart`)

An area chart for volume or cumulative totals over a continuous axis.

Class: Poetry::Charts::AreaChart::Component - BEM block `poetry-charts-area_chart`.
- `animate:` (boolean) - default true - Entrance animation switch - reduced-motion users always get the finished chart regardless.
- `animation_begin:` (integer) - default 0 - Pre-animation hold in milliseconds.
- `animation_duration:` (integer) - default 1500 - Entrance/morph duration in milliseconds.
- `animation_easing:` (symbol) - default "ease" - Animation easing keyword (see EASINGS).
- `config:` (any) - required - The series config - key => { label:, color: } - naming and coloring every series.
- `data:` (any) - required - The rows to plot: an array of hashes, one per x category.
- `fit:` (boolean) - default false - Lays the chart out again in the browser at the size its frame measures, when it connects and on every resize, so tick text stays 12px at any width; the server's chart is the first paint and what a page without JavaScript shows. The frame keeps 16:9 with a 200px floor, and the chart's class: lands on the frame to size it. Tick formatters and value labels work; error bars, reference marks, the brush and zoom raise.
- `height:` (integer) - default 360 - ViewBox height in pixels.
- `id:` (string) - Explicit DOM id token, stable across renders; otherwise the chart gets a unique per-render id.
- `label:` (string) - Accessible name for the chart SVG; defaults to one built from the configured series.
- `live:` (boolean) - default false - Embeds the {spec, frame} payload so the client renderer can recompute geometry when data changes without a server round-trip.
- `margin:` (any) - Plot margin overrides ({ top:, right:, bottom:, left: }), merged over the defaults.
- `offset:` (symbol) - one of none|expand, default "none" - Stack baseline mode - :expand normalizes each stack to percentages.
- `sync:` (string) - Sync-group id: charts given the same sync: show each other's active point.
- `width:` (integer) - default 640 - ViewBox width in pixels; the rendered chart scales to its container.
- `zoom:` (boolean) - default false - Drag-to-zoom on the plot, with zoom in, zoom out and show-everything buttons in its corner for a click or a key; slices the data client-side, so it needs live: true.
Slots: reference_lines (many; with_reference_line keywords: x:, y:, label:, stroke_dasharray: ONLY), reference_areas (many; with_reference_area keywords: x1:, x2:, y1:, y2:, label:, fill_opacity: ONLY), reference_dots (many; with_reference_dot keywords: x:, y:, r:, label: ONLY), brush (The brush strip below the x axis - drag its window to slice the visible range, press the track to bring the window there, or move it and its two handles with the arrow keys; needs live: true.; with_brush keywords: height: ONLY), areas (An area series bound to data_key:. Areas sharing a stack: id pile up; gradient: true fades the fill; curve: picks the interpolation.; many; with_area keywords: data_key:, stack:, curve:, fill_opacity:, gradient:, stroke_width: ONLY), x_axis (with_x_axis keywords: data_key:, tick_formatter:, tick_margin: ONLY), y_axis (The value axis: tick_count: sets how many ticks show; tick_formatter: reshapes each label; tick_margin: pads it.; with_y_axis keywords: tick_count:, tick_formatter:, tick_margin: ONLY), grid (with_grid keywords: vertical:, horizontal: ONLY), legend, tooltip (The hover tooltip: indicator: (dot, line or dashed), hide_label:, hide_indicator:, cursor: (the hover rule or band, on by default) and follow_pointer: (true places the box beside the pointer as it moves; by default it sits beside the active category).).
- PART `chart-brush` - The brush strip group (with_brush), named for a screen reader: track + window + two handles below the x axis
- PART `chart-brush-track` - The full-width brush rail; a press on it outside the window brings the window there
- PART `chart-brush-window` - The selected-range rect the drag moves - a slider: the arrows, Page Up, Page Down, Home and End shift the whole window
- PART `chart-brush-handle` - One window edge, dragged or moved by the same keys - a slider | states: data-edge=start|end (always - which edge)
- PART `chart-zoom-selection` - The zoom drag-selection overlay (zoom: true), hidden until a drag starts
- PART `chart-zoom-controls` - The zoom buttons (zoom: true), in the plot's top right corner: what a drag on the plot does, by a click or a key
- PART `chart-zoom-button` - One zoom button, drawn in the SVG and pressed by a click, Enter or Space | states: data-zoom=in|out|reset (always - what it does); data-disabled (it has nothing left to do: everything shows, or two points do (aria-disabled says so to a screen reader))
- PART `chart-zoom-button-box` - A zoom button's square
- PART `chart-zoom-button-icon` - A zoom button's drawing
- PART `chart-window-status` - The live region that says the range after a move made without a drag (a brush or zoom: true), read by a screen reader only
- PART `chart-live-payload` - The embedded {spec, frame} JSON the live renderer recomputes geometry from (live: true or fit: true)
- PART `chart-svg` - The chart canvas (<svg>) - server-computed geometry in a fixed viewBox (fit: true lays it out again at its measured size); role=img, or the focusable role=application accessibilityLayer when the tooltip attaches | states: data-animate (present when animate (the default) - the motion stylesheet and controller key the entrance off it); data-fit=pending|fitted (fit: true - pending as the server draws it; the fit controller stamps fitted at runtime once it has laid the chart out at the size it measures (the entrance waits for it)); data-motion=entrance|morph|settled (runtime - the motion rig stamps the animation lifecycle (entrance/morph, then settled)) | vars: --poetry-motion-duration (the entrance/morph duration (animation_duration, ms)); --poetry-motion-easing (the animation easing keyword (animation_easing)); --poetry-motion-delay (the pre-animation hold (animation_begin, ms))
- PART `chart-motion-reveal` - The entrance clipPath rect (the ported area reveal) - the motion stylesheet scales it 0 -> 1; only when animate
- PART `chart-grid` - The gridline group (with_grid) - horizontal and/or vertical rules across the plot
- PART `chart-cursor` - The hover cursor, hidden until the tooltip controller positions and reveals it at the active index - a vertical rule or a translucent band rect (bar charts)
- PART `chart-areas` - The area-mark group - a fill path plus top-curve stroke per series, clipped by the reveal rect while animating
- PART `chart-area` - One series' fill path (var(--color-<key>) or its gradient) | states: data-key (the series key)
- PART `chart-area-stroke` - One series' top-curve stroke path (the source strokes the curve, never the area outline) | states: data-key (the series key)
- PART `chart-active-dots` - The hover-marker group (with_tooltip) - pre-rendered hidden circles for every series x index
- PART `chart-active-dot` - One hover marker - display=none until the tooltip controller reveals the active index's dot | states: data-key (the series key); data-index (the datum index); data-active (runtime - rides the marker while its index is the active one)
- PART `chart-x-axis` - The x-axis tick-label group (with_x_axis)
- PART `chart-y-axis` - The y-axis tick-label group (with_y_axis)
- PART `chart-coordinates` - The embedded per-index geometry payload (<script type=application/json>) the tooltip controller reads - zero chart math in the browser
- WIRING frame: `poetry--charts--tooltip` (if tooltip?) registers; values sync (if) | `poetry--charts--motion` (if animate?) registers | `poetry--charts--live` (if live?) registers; actions receive on poetry-chart:update | `poetry--charts--tooltip` (if) actions refresh on poetry--charts--live:updated | `poetry--charts--window` (if window_features?) registers; values zoom, plot, brush (if), range_text, showing_text | `poetry--charts--fit` (if fit?) registers | `poetry--charts--tooltip` (if) actions refresh on poetry--charts--fit:fitted | `poetry--charts--motion` (if) actions fitted on poetry--charts--fit:fitted | `poetry--charts--tooltip` (if tooltip?) values follow_pointer (if tooltip_follows_pointer?)
- WIRING svg: `poetry--charts--tooltip` (if tooltip?) actions move on pointermove, leave on pointerleave, focus on focus, blur on blur, keydown on keydown; targets svg | `poetry--charts--window` (if zoom?) actions startZoom on pointerdown, reset on dblclick
- WIRING coordinates: `poetry--charts--tooltip` (if tooltip?) targets data
- WIRING tooltip_layer: `poetry--charts--tooltip` (if tooltip?) targets tooltip
- WIRING live_payload: `poetry--charts--live` (if live?) targets payload | `poetry--charts--fit` (if fit?) targets payload
- WIRING brush: `poetry--charts--window` (if) actions startBrush on pointerdown, brushKey on keydown
- WIRING zoom_button: `poetry--charts--window` (if zoom?) actions zoom on click, zoomKey on keydown
- BEHAVIOR entrance_animation (on frame) - Animates the chart in toward its server-computed geometry; reduced motion shows it finished.
- RULE: Compose from slots: with_grid / with_x_axis(data_key:) / with_area(data_key:) / with_legend.
- RULE: Stack areas by giving them the same stack: id; offset: :expand makes the stack percent-based.
- RULE: Colors come from the config - never set fill/stroke on an area directly.
- RULE: gradient: true on an area gets the source's 5%/95% fade fill.
- RULE: Charts render complete on the server; the tooltip layer attaches separately.
- RULE: Entrance animation is on by default (source parity); animate: false for a static chart. Reduced-motion users always get the finished chart.
- RULE: fit: true lays the chart out at its frame's measured size in the browser, so tick text stays 12px on a phone; class: then sizes the frame. Not with error bars, reference marks, with_brush or zoom:.
