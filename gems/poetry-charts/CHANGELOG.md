# Changelog

## [0.2.1] - 2026-12-31

### Fixed

- A chart follows `data-motion` on `<html>`, an app's own motion setting, before the system's, as every other part of Poetry does. It read the system alone. Under `data-motion="reduce"` a chart is there finished, with no entrance, and a live update or a re-render from the server lands at once. Under `data-motion="full"` charts enter and tween though the system asks for less. The setting can change while the page is open: an entrance the stylesheet draws ends at once, and the next update does as the page says by then. An app that says nothing gets what it had. An app gets the stylesheet's half with its next `poetry:install`.
- A chart drawn by Chart.js (`engine: "chartjs"`) follows the motion setting as the others do: `data-motion` on `<html>`, then the system's. It animated whatever either said, since no stylesheet reaches a canvas. Where motion is reduced its entrance, its updates, its hover and its tooltip are drawn at once; a setting that changes while the page is open is followed from then on, and an entrance under way ends where it was going. Elsewhere it moves as before, by Chart.js's own defaults. An adapter of your own can do the same: `render` is given `prefersReducedMotion()` beside `resolveColor`, and an optional `motionChanged(instance, spec, helpers)` is called when the answer changes.
- A chart drawn by another engine (`poetry_adapter_chart`, or whatever mounts the `adapter` controller) stays through a live update (a Turbo morph), and is drawn again when the update brings another spec or engine. Any live update took the drawing away and left an empty box.
- A vertical bar chart cuts each category label with an ellipsis to the band under its bar, so long names no longer run into each other or past the edges of the chart. The tooltip still names the category in full. A chart laid out again in the browser (`fit: true`, or a live update) cuts at the size it draws.
- A live update (a Turbo morph) keeps what a person did to a chart: the window they zoomed to and the series they hid stay, over the data the update brings. An open tooltip was emptied and hidden, and the window's sliders lost the words a screen reader says; both now stand.
- A chart keeps the words that say its window ("Showing February to June") through a live update (a Turbo morph), where the update emptied them. They are said again only when the window or its labels are others, and a drag, which says nothing, no longer leaves the words of the window before it.

## [0.2.0] - 2026-12-15

### Added

- A chart's window moves without a drag. The brush's window and its two handles are sliders: the arrow keys move one data point, Page Up and Page Down a tenth of the data, Home and End the ends, and each says its value as a category (`aria-valuetext`). A press on the brush strip outside the window brings the window there. `zoom: true` draws three buttons in the plot's top right corner, zoom in, zoom out and show everything, which a click, Enter or Space presses. A move made without a drag is said through a status region the chart renders (`chart-window-status`). The window controller gains the actions `brushKey`, `zoom` and `zoomKey` and the values `rangeText` and `showingText`; the parts are `chart-zoom-controls`, `chart-zoom-button` (`data-zoom`, `data-disabled`), `chart-zoom-button-box`, `chart-zoom-button-icon` and `chart-window-status`. The gem has its first locale file, `config/locales/en.yml`, for these words (`poetry.charts.window.*`).
- `with_tooltip(follow_pointer: true)` on the area, bar, line and composed charts lets the tooltip ride beside the pointer as it moves over the chart: 10 pixels below and to the right of it, flipped to the pointer's left or above it at the container's edges. The keyboard, focus and a synced chart still place it beside the active category, and without the option the box sits beside the hovered category as before. The tooltip controller gains the value `followPointer`, and the tooltip slot carries a description in the registry.
- `fit: true` on the area, bar and line charts lays the chart out again in the browser at the size its frame measures, when it connects and on every resize, so one SVG unit is one CSS pixel and tick text keeps its 12 pixels in a phone-width card, where a chart scaled to its frame draws it at about 6. The server draws the chart as before, the first paint and what a page without JavaScript keeps; the layout runs through the live renderer and its payload, and its numbers are the server's at that size, the value labels, the hover cursor, the area's reveal and the horizontal bar chart's category strip included. The text a `tick_formatter:` wrote rides the payload, so formatters and `labels: true` work under fit as they do not under `live:`. Error bars, reference marks, `with_brush` and `zoom:` raise an `ArgumentError` at render. A fit chart's frame keeps 16:9 over a 200 pixel floor, and its `class:` lands on the frame to size it. With `live: true` too, each update lands at the measured size. An animated chart waits unseen for its first layout and runs its entrance once, after it; a resize never replays it. The wait lasts 1.5 seconds at most, by CSS alone: a chart whose JavaScript never loads is then shown on the server's layout and runs its entrance there. The new `poetry--charts--fit` controller dispatches `fitted` (the tooltip re-reads its coordinates, the motion controller's new `fitted` action starts the entrance), the live controller gains `relayout`, and the chart SVG carries `data-fit` (`pending`, then `fitted`).
- A line chart's dots can be hollow: `with_line(dots: true, dot_style: :hollow)` draws each one as a ring of its colour, as wide as the line, around the page background (`var(--background)`). `dot_style: :filled`, the default, draws them solid as before, and a style that is neither raises an `ArgumentError`.

### Changed

- The engine is loaded wherever Rails' is (always, under `require "poetry/core"`), and not in a process that loads the gems standing alone (`poetry/core/standalone`), which reads this gem's registry and renders nothing.
- The brush strip is no longer hidden from assistive technology: it is a group named "Visible range" whose window and handles take focus.
- The committed component registry carries each component's `content` fact (poetry-core 0.2.0): whether it renders its content block.
- The released gem serves its JavaScript minified, as poetry-core does, from `dist/javascript` with a source map beside each file. The vendored d3 kernel ships as it was built.
- The animated chart families use the `entrance_animation` behavior for their frame's motion controller, from poetry-charts' own behavior namespace. The rendered HTML is unchanged.
- The vendored d3 kernel that live and fit charts lay out with is built from the d3 modules' latest patch releases: d3-array 3.2.5, d3-format 3.1.3, d3-interpolate 3.0.2, d3-scale 4.0.3, d3-shape 3.2.1, d3-time 3.1.1 and d3-time-format 4.1.1. Charts draw as before: the geometry fixtures the kernel and the Ruby engine are tested against come out of the new modules byte for byte the same. The kernel is about 30 KB gzipped, up from 26, because each module now ships as one file and the build can leave less of it out.

### Fixed

- A live chart's tooltip coordinates round as the server's do. The browser rounded a value whose hundredths fell on a half by the product its multiplication left, so 256.775 came out 256.77 where the server wrote 256.78.
- A chart keeps its series colors under a Content Security Policy. The frame writes those colors in a `<style>` block, and a policy with a nonce in its `style-src` (the one a new Rails app ships, once switched on) refused the block: every series drew black, and nothing was raised. The block now carries the request's nonce, from Rails' own helper. An app that sets no policy renders as before, with no `nonce` attribute. A chart rendered where there is no session to hold a nonce (a broadcast from a job) goes out without one, as it always did, and still renders. `rake test:content_security_policy` loads every chart preview under that policy in a browser and fails on anything refused; it found 62 refused blocks before the change and none after.
- `Poetry::Charts::Geometry::Scale::Linear#call` and `#invert` answer the same float as d3's linear scale, to the last digit. They blended the two ends of the range in another order of arithmetic, and about half of 4,000 random values came out one step of the last digit away, far below the three decimals a path is written with.
- `Poetry::Charts::Geometry::Area` given no `y1:` draws its top through each point's y, as its documentation says. It drew such an area flat along its baseline. The charts pass `y1:` and draw as before.
- A `:monotone_x` line or area through three points that share one x is drawn; it raised `ArgumentError`. A chart met this on a box no wider than its margins, where every point stands on one x.
- `Poetry::Charts::Geometry::Ticks.ticks` (and a linear scale's `ticks`) answers no ticks for an end that is infinite or not a number; it raised `RangeError`. `tick_increment` and `tick_step` answer what d3 answers when no ticks are asked for and when a run goes backwards: `Infinity` and `NaN`, where they answered `-Infinity` and `0`.
- `Poetry::Charts::Polar.tangent_circle` and `Poetry::Charts::Geometry::NiceTicks.calculate_step` divide whole numbers as decimals. Given whole numbers, the first answered a corner of no angle and the second, asked for one tick, raised `ZeroDivisionError`. The charts hand both floats and draw as before.
- A reference mark's label stays inside the plot, where the chart can show it. A reference line at a category (`with_reference_line(x:, label:)`) put its label 6 above the plot's top, and a reference line or dot near the top did the same: the chart's picture cuts off whatever lies outside its box, so the label was not seen. A category's rule is now named beside it, under the plot's top, on the side with more room; a rule or a dot with no room above it is named under it.
- A radial bar whose value is over `max_value:` stops at the end of the chart's span, as a stacked one already did. It swept on past it: on a half gauge such a bar was drawn as a whole ring.
- A scatter chart without `with_x_axis(data_key:)` or `with_y_axis(data_key:)` raises an `ArgumentError` saying it needs both, since each names the row key its points are plotted by. It raised `NoMethodError` from inside the chart.
- A pie whose config gives its slices themed colors (`theme: { light:, dark: }`) and whose rows carry no fill paints each slice in its own color, through the variable the chart writes for both themes, as its legend does. It painted every slice with the series' color variable, which the chart never writes, so the pie drew black.
- The docs' examples for `poetry_tooltip_content` and `poetry_tooltip_layer` pass the arguments those components require (`config:` with `items:`, and `config:` with `series_keys:`). As written they raised, and the layer's `chart_id:` is not one of its options.
- The end labels of a line or area chart's x axis are whole. The first and last categories sit on the plot's edges with their labels centred there, and within the default margin of 5 half of an end label hung past the chart's box and was cut off ("W8" lost its right half). A side left out of `margin:` now grows to hold half its end label, reckoned from the label's length at 9 units a character; a side given in `margin:` is kept as given, and a chart whose labels fit within 5 draws as before. A live chart reckons with its longest label at both ends, since a window or a zoom can bring any category there, and the browser's recompute reads the same margin. The scatter chart gives its last x tick the same room on the right.
- The docs the registry carries say what the code does: the scatter chart's two axis slots are required, a radial bar's value past `max_value:` stops at the end of the span, and `sync:` names the charts that show each other's active point. Container, Legend Content, Tooltip Content and Tooltip Layer have descriptions, so llms.txt and the MCP server describe them.

## [0.1.13] - 2026-10-13

### Changed

- Version bump with the family; no changes in this gem.

## [0.1.12] - 2026-10-07

### Changed

- Version bump with the family; no changes in this gem.

## [0.1.11] - 2026-10-05

### Changed

- Version bump with the family; no changes in this gem.

## [0.1.10] - 2026-10-03

### Changed

- Version bump with the family; no changes in this gem.

## [0.1.9] - 2026-09-30

### Changed

- Every chart template builds its elements through `element_tag`, so a chart renders the same in a host that compiles its templates with Herb's slots as in one that does not. What a chart renders without slots is unchanged: the suite and the 69 visual baselines hold.

## [0.1.8] - 2026-09-22

### Changed

- Version bump with the family; no changes in this gem.

## [0.1.7] - 2026-09-20

### Changed

- Version bump with the family; no changes in this gem.

## [0.1.6] - 2026-09-20

### Changed

- The gem is developed in the Poetry monorepo, roboruby/poetry, under `gems/poetry-charts`; the gemspec's source, changelog and issue links point there, and its file list no longer needs git on the machine (a path gem inside a slim image lists the same files).

## [0.1.5] - 2026-09-18

### Added

- The controllers manifest carries the prose beside each controller: its purpose (a JSDoc block above the class), the meaning of every value, and a summary of every action method, harvested when the manifest is generated; `rake stimulus:docs` holds the count of gaps at a committed floor, now zero.

### Changed

- The registry carries the gem's internal namespaces (`internals`), so `poetry check` can warn a host that names one.
- 9 methods the reference already hid with `@api private` are Ruby-private now: each was called only by its own class or template, so the runtime enforces what the tag only stated. A host that reached one gets a NoMethodError instead of an internal that may change without notice. The tag remains on the internals the family shares between its gems and on whole internal classes.
- Every class, module and method carries a one-sentence description, private helpers included: `rake yard:coverage:all` measures the whole tree (a tag-only docstring counts as blank) and the committed floor now stands at zero.
- The area, line and composed charts draw their gridlines through one `grid_svg` builder instead of three identical template blocks; every visual baseline still matches.
- The container, legend, tooltip and tooltip layer roots ride the core default `root_attributes`, passing only their own markup up; the rendered attributes are unchanged apart from their order on the element.

## [0.1.4] - 2026-09-15

### Changed

- A horizontal bar chart's category strip fits its labels. The reserved left strip held about eight characters at the tick size, so a merchant name or a title was cut at the SVG edge. The strip now grows through the left margin to fit the longest formatted label (estimated by character count, capped at forty percent of the width), labels past the cap end in an ellipsis, and a live chart's recompute prints the same. An explicit `margin: { left: }` is the caller's layout and keeps the reserved strip.

## [0.1.3] - 2026-09-13

Lockstep release with the family; no changes in this gem.

## [0.1.2] - 2026-09-13

### Changed

- The charts pin `css_mode :tailwind` for their namespace, like poetry-ui: a host's global `:bem` (for a kit of its own on the DSL) never reaches them.

## [0.1.1] - 2026-09-08

### Changed

- Theme headers reference the shadcn@4.21.0 pin; the chart rule is unchanged. Lockstep release with the family.

## [0.1.0] - 2026-09-05

Initial public release. The family releases in lockstep; every gem pins its siblings at the same version.

- Nine chart families as server-rendered SVG: area, bar, line, composed, pie, radar, radial bar, scatter, and an adapter mount for client-side engines. Ruby computes the geometry from data to paths.
- The chart container, tooltip layer, tooltip content, and legend content components, with live re-rendering, zoom, and brush on the cartesian families.
- A `poetry_<name>` helper for every component, plus the `poetry_chart` dispatcher; the `@poetry/charts` Stimulus controllers.
