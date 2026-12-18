# bar_chart - poetry chart components

Contracts generated from the charts registry. Chart data is
server-rendered; the `poetry_chart(type, ...)` shorthand takes the
chart type as its one positional argument.

## bar_chart (`poetry_bar_chart`)

A bar chart for comparing values across categories.

Class: Poetry::Charts::BarChart::Component - BEM block `poetry-charts-bar_chart`.
- `animate:` (boolean) - default true - Entrance animation switch - reduced-motion users always get the finished chart regardless.
- `animation_begin:` (integer) - default 0 - Pre-animation hold in milliseconds.
- `animation_duration:` (integer) - default 400 - Entrance/morph duration in milliseconds.
- `animation_easing:` (symbol) - default "ease" - Animation easing keyword (see EASINGS).
- `bar_category_gap:` (string) - default "10%" - Band trim on each side: a percent string of the band width, or a bare pixel number.
- `bar_gap:` (integer) - default 4 - Pixels between side-by-side bars inside one category band.
- `config:` (any) - required - The series config - key => { label:, color: } - naming and coloring every series.
- `data:` (any) - required - The rows to plot: an array of hashes, one per category.
- `fit:` (boolean) - default false - Lays the chart out again in the browser at the size its frame measures, when it connects and on every resize, so tick text stays 12px at any width; the server's chart is the first paint and what a page without JavaScript shows. The frame keeps 16:9 with a 200px floor, and the chart's class: lands on the frame to size it. Tick formatters and value labels work; error bars, reference marks, the brush and zoom raise.
- `height:` (integer) - default 360 - ViewBox height in pixels.
- `id:` (string) - Explicit DOM id token, stable across renders; otherwise the chart gets a unique per-render id.
- `label:` (string) - Accessible name for the chart SVG; defaults to one built from the configured series.
- `live:` (boolean) - default false - Embeds the {spec, frame} payload so the client renderer can recompute geometry when data changes without a server round-trip.
- `margin:` (any) - Plot margin overrides ({ top:, right:, bottom:, left: }), merged over the defaults.
- `offset:` (symbol) - one of none|expand, default "none" - Stack baseline mode - :expand normalizes each stack to percentages.
- `orientation:` (symbol) - one of vertical|horizontal, default "vertical" - :vertical = columns (the default); :horizontal = bars growing rightward - the category axis moves to the Y side (with_y_axis data_key:) and the numeric axis hides. The category strip widens to fit the longest label (up to 40% of the width; longer labels end in an ellipsis) unless margin: sets left: yourself.
- `sync:` (string) - Sync-group id: charts given the same sync: show each other's active point.
- `width:` (integer) - default 640 - ViewBox width in pixels; the rendered chart scales to its container.
- `zoom:` (boolean) - default false - Drag-to-zoom on the plot, with zoom in, zoom out and show-everything buttons in its corner for a click or a key; slices the data client-side, so it needs live: true.
Slots: reference_lines (many; with_reference_line keywords: x:, y:, label:, stroke_dasharray: ONLY), reference_areas (many; with_reference_area keywords: x1:, x2:, y1:, y2:, label:, fill_opacity: ONLY), reference_dots (many; with_reference_dot keywords: x:, y:, r:, label: ONLY), brush (The brush strip below the x axis - drag its window to slice the visible range, press the track to bring the window there, or move it and its two handles with the arrow keys; needs live: true.; with_brush keywords: height: ONLY), bars (A bar series bound to data_key:. Bars sharing a stack: id pile up; radius: rounds corners; labels:/label_key: stamp values; color_key:/cell_fill: color per cell; active_index: highlights one bar; error_key: adds whiskers.; many; with_bar keywords: data_key:, stack:, radius:, labels:, label_key:, color_key:, cell_fill:, active_index:, stroke_width:, error_key:, error_width: ONLY), x_axis (with_x_axis keywords: data_key:, tick_formatter:, tick_margin: ONLY), y_axis (The y axis: data_key: makes it the category axis (horizontal orientation); tick_count:/tick_formatter:/tick_margin: as on the x axis.; with_y_axis keywords: data_key:, tick_count:, tick_formatter:, tick_margin: ONLY), grid (with_grid keywords: vertical:, horizontal: ONLY), legend, tooltip (The hover tooltip: indicator: (dot, line or dashed), hide_label:, hide_indicator:, cursor: (the hover rule or band, on by default) and follow_pointer: (true places the box beside the pointer as it moves; by default it sits beside the active category).).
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
- PART `chart-grid` - The gridline group (with_grid) - horizontal and/or vertical rules across the plot
- PART `chart-cursor` - The hover cursor, hidden until the tooltip controller positions and reveals it at the active index - a vertical rule or a translucent band rect (bar charts)
- PART `chart-bars` - The bar-mark group wrapping every series
- PART `chart-bar-series` - One series' bar group | states: data-key (the series key)
- PART `chart-bar` - One bar cell (a per-corner rounded-rect path) | states: data-key (the series key); data-index (the datum index); data-active (the highlighted cell - server-rendered from active_index:, and the tooltip controller marks the hovered index at runtime); data-motion-origin=bottom|top|left|right (when animate - the zero edge the entrance grows from)
- PART `chart-labels` - One series' value-label group (labels: true) | states: data-key (the series key)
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
- RULE: Compose from slots: with_grid / with_x_axis(data_key:) / with_bar(data_key:) / with_legend.
- RULE: radius: 8 rounds all corners; stacked bars use arrays - [0,0,4,4] bottom bar, [4,4,0,0] top bar.
- RULE: Stack bars with the same stack: id; negatives automatically drop below the zero line.
- RULE: cell_fill: ->(row, value) { ... } colors bars per datum (validated CSS-safe); color_key: reads a row key.
- RULE: active_index: highlights one bar (fill-opacity 0.8 + dashed stroke - the active block look).
- RULE: Entrance animation is on by default (source parity); animate: false for a static chart. Reduced-motion users always get the finished chart.
- RULE: fit: true lays the chart out at its frame's measured size in the browser, so tick text stays 12px on a phone; class: then sizes the frame. Not with error bars, reference marks, with_brush or zoom:.
