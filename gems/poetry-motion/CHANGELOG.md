# Changelog

## [0.2.1] - 2026-12-31

### Added

- `poetry_dock` takes `reflow: true`: each item gets the room it grows into, so the row widens and the neighbours slide aside while the bar keeps its thickness. Without it an item scales in place, as before. `data-dock-magnification` on an item sets its own scale, and an item added to the page later joins in.
- `poetry_layout_group` takes `spring:` in place of its duration, and so does the `useLayout` behavior.
- `poetry_number_ticker` follows a value that changes while the page is open, by a Turbo morph or a script: the digits spring from the number they show to the new one, keeping their speed when they are still counting, and the screen reader's copy changes once.
- `poetry_scroll_progress` takes `container:`, the id of an element that scrolls inside the page, and `spring:`, on which the bar trails the scroll. Under reduced motion it follows exactly.
- `poetry_confetti` takes `colors:`, `shapes:`, `scalar:`, `angle:`, `origin:` and `z_index:`. `origin: :center` starts every burst from the middle of what it wraps.
- `poetry_word_rotate` takes words with markup, `with_word { ... }`, in place of `words:`. A screen reader hears the first one's text, or its `label:`.
- `useSpring` takes `restDelta`, how near its target the spring may stop.

### Changed

- A `poetry_separator` in a dock stays still while the items swell.

### Fixed

- `poetry_scroll_progress` with `target:` always fills forwards. Past an element shorter than the window it started full and emptied; it fills as such an element comes into view now. An id that is not on the page, in `target:` or `container:`, leaves the bar empty with a warning in the console, where the bar followed the page's scroll.
- `poetry_layout_group` keeps the corners' shape while the moving element is scaled, starts a change made in the middle of a move from where the element is, and draws the first move of a page at its starting place at once. It gives back inline styles the element had of its own.
- A settled spring's value no longer goes into Turbo's page cache, so a page restored from it shows no swollen dock item or leaning card.
- `poetry_typewriter` and `poetry_scramble` keep the text a live update (a Turbo morph) brings. When the server changed the text while the page was open, a screen reader heard the new text and the page went back to drawing the old one: at the end of the effect, and again as the page was left. The effect now plays the new text and ends on it. An update that repeats the text does not start the effect over, and under reduced motion the new text shows at once.
- Effects keep what they drew through a live update (a Turbo morph). An update that changed nothing blanked `poetry_particles`, `poetry_globe` and `poetry_confetti` or drew them at the wrong size, set `poetry_scroll_progress`, `poetry_text_reveal`, `poetry_parallax` and `poetry_spotlight_card` back to their start until the next scroll or move, and dropped a tilt, a magnet's pull, a dock's swell or a dragged element's place.
- `poetry_marquee` stays paused, or running, as a person left it through a live update, and `poetry_swipe_cards` does not bring back a card a person swiped away.
- `@poetry/motion`, the package an app with a bundler takes, asks for `@poetry/controllers` at exactly its own version, as the gem does of poetry-core. It asked for `>= 0.1.13` while it imports modules only this version has, so a bundler could be given a pair that does not build.
- `poetry_swipe_cards` takes cards the server adds or removes while the page is open, by a Turbo stream or a morph. An added card could not be swiped and was never the top one, and one put in front took the top from the card a person was on. An added card is now swiped like the others, one put in front comes next, the card on top stays until it is swiped or removed, and removing the last card empties the stack, which a new card fills again. A swiped card with no id stays away when an update puts another before it.
- `poetry_word_rotate` takes words the server adds or removes while the page is open. An added word never had its turn, an update could show two words at once, and removing the word showing left none. An added word now takes its turn, the word showing stays, and when it is removed the next shows at once. A rotation that has done its rounds stays on its word.
- An effect that has played does not play again because its element moved, as when a live update puts something else before it. `poetry_typewriter`, `poetry_scramble`, `poetry_word_rotate` and `poetry_number_ticker` started over, and `poetry_confetti` with `trigger: :load` burst again. One that is under way goes on from where it was, and a text or number that changed plays, as does an effect that is new to the page.

## [0.2.0] - 2026-12-15

### Added

- The released gem serves its JavaScript minified, as poetry-core does, from `dist/javascript` with a source map beside each file. The vendored kernels ship as they were built.
- Six more effects. Layout: `poetry_animated_list` (Turbo Stream changes run as layout transitions), `poetry_layout_group` (elements sharing a `data-layout-id` move between places, the active-tab indicator pattern) and `poetry_shared_element` (a morph across a Turbo visit). Pointer: `poetry_spotlight_card`, `poetry_magnetic` and `poetry_dock`.
- Three text effects: `poetry_typewriter`, `poetry_scramble` and `poetry_word_rotate`. Each renders the finished text for readers and the eye and animates an aria-hidden copy; the word rotate pauses on hover and focus and stops after its rounds on the first word.
- `poetry_background`: a decorative background in CSS alone, a grid or dot pattern with an aurora, meteors, a retro grid or ripples, faded at the edges. No script; every layer is aria-hidden and placed deterministically, and reduced motion stills the effect.
- Two scroll effects: `poetry_scroll_progress`, a reading bar for the page or one long element that keeps following under reduced motion since it is feedback on the reader's own scrolling, and `poetry_parallax`, content that drifts at its own pace and rests where the server put it under reduced motion. `useScrollValue` takes `follow: true` for scroll feedback.
- Three canvas effects: `poetry_particles` (drifting, optionally linked dots drawn by the canvas pattern, seeded so a still frame is the same every visit), `poetry_confetti` (a burst from a click, or once on render, on a server-rendered full-viewport canvas) and `poetry_globe` (a dotted, turning globe with markers). Confetti and the globe each load their own vendored kernel on demand: canvas-confetti 1.9.4 (ISC) and cobe 2.2.0 (MIT), recorded in THIRD_PARTY_NOTICES.
- Two drag effects: `poetry_draggable` (content you can pick up, bounded to its parent if you like, springing home or staying where dropped) and `poetry_swipe_cards` (a labelled, focusable stack: drag the top card past the threshold, press the arrow keys, or use the `with_actions` buttons; each swipe dispatches `poetry--motion--swipe-cards:swipe`). `useDrag` measures function bounds per drag and survives a lost pointer capture.
- A spring can be given as its own numbers: `spring: { stiffness: 100, damping: 60 }` on `poetry_number_ticker`, `poetry_tilt_card`, `poetry_magnetic`, `poetry_draggable` and `poetry_dock`, with a `mass:` of 1 when it is left out. Stiffness and mass are above 0 and damping 0 or more; numbers outside that raise an `ArgumentError` when the effect renders. The token names work as before, and an unknown one is still reported when the effect is built. The controller receives the numbers in a token's own shape ("100 60 1"), and the spring behavior takes them as well: `useSpring` (and `useAnimate`, `useStagger` and `useDrag`) accept `spring: { stiffness:, damping:, mass: }`.
- `poetry_word_rotate` marks the word leaving with `data-ending-style` from its turn until its transition has run, so a stylesheet can send it on its own path, and takes `direction:`. `:down` drops the next word in from above while the last one drops out below; `:up`, the default, turns as before. The root carries `data-direction`.
- The first four effects, each rendering its finished state on the server: `poetry_marquee` (a CSS loop with one readable copy, inert copies and a pause control), `poetry_text_reveal` (words brighten as the passage scrolls in), `poetry_number_ticker` (springs up to a server-rendered, formatted number) and `poetry_tilt_card` (a layer that leans toward a fine pointer). `motion_options` gives an effect `animate:` and the token-validated motion options it takes. The gem ships its registry, controllers manifest, previews, axe and visual baselines.
- The gem: a Rails engine with importmap pins, the vendored motion 14.1.0 engine loaded on demand through `loadEngine()`, the motion policy (reduced motion, tokens, the Turbo cache flush, the view-transition slot), the motion tokens stylesheet, and the `Poetry::Motion::Behaviors` namespace for behaviors. No effects yet.
- Ten behaviors over the per-connect scope, each undone by `teardown(this)`: `useAnimate`, `useSpring`, `useStagger`, `useScrollValue`, `usePointer`, `useFrame`, `useLayout`, `useDrag`, `useGesture` and `useCanvas`, imported from `@poetry/motion/behaviors/<name>`. Each follows the motion policy: reduced motion leaves elements at their own style (drag still drags, without the spring back), entrances skip cache previews and restore visits, and a running animation ends at its finished state when reduced motion turns on. Each has a Ruby declaration, `Poetry::Motion::Behaviors::<Name>`, that an effect uses with `use_behavior`, so the registry, llms.txt and the docs list it; `animate` carries the agent rules that effects are decoration, that motion without a spring, pointer, scroll link or interruption is a CSS keyframe, and that animations end at the server-rendered style.

### Changed

- `poetry_swipe_cards` requires `with_actions`: the buttons wired to `swipeLeft` and `swipeRight`, so a drag is never the only way to decide. A stack without them raises when it renders, and `poetry:check` reports the call (`missing-slot`). The arrow keys served a keyboard already; nothing served a pointer that cannot drag.
- The committed component registry carries each component's `content` fact (poetry-core 0.2.0): whether it renders its content block.
- The effect controllers register eagerly, as poetry-core's do: `registerPoetryMotionControllers` imports all nineteen (about 6 KB gzipped together) and registers them at once. A lazily imported controller lost the presses that dispatched while its module was in flight (five of eight first clicks on the marquee's pause and the confetti over a slow connection, measured on the docs host); the engine and the kernels still load on demand.
- An animation that finishes on its own now leaves the element its own style, as a teardown does; springs keep their value until teardown.
- Reduced motion stills page and layout view transitions too.
- The gentle and snappy spring tokens are critically damped (120 22 1 and 400 40 1), so they settle without passing their target; bouncy keeps its bounce.

### Fixed

- `useSpring` springs a value that has no unit. A bare number went to the engine as a string, which the engine cannot animate, so the property landed on its target in one frame: a Dock's items swelled at once. A number now goes as a number. `from:` says where the property rests before the first set, since the engine reads a property the element does not carry yet as 0; the Dock passes `from: 1`.
- NumberTicker with `format:` renders from a controller. Rails reads `format` off what it renders and takes the answer for the format of the template; the option's reader answered with its Hash, so `render Poetry::Motion::NumberTicker::Component.new(value:, format: ...)` in an action raised `Invalid formats`, on every Rails. A render in a view was not affected. The option keeps its name and the component leaves Rails with its default, as NumberField does. A test holds every component in the gem to the rule.
