# dock - poetry motion effects

Contracts generated from the poetry-motion registry. Every effect renders
its finished state on the server; motion is enhancement, and reduced
motion leaves the finished state in place. No spring, pointer input,
scroll link or interruption means a CSS keyframe, not an effect.

## dock (`poetry_dock`)

A row of links or buttons that swell toward the pointer, the nearest most, like a launcher.

Class: Poetry::Motion::Dock::Component - BEM block `poetry-motion-dock`.
Content block REQUIRED (the items, each a direct child) - a blockless call raises.
- `animate:` (boolean) - default true - Turns the motion off; the effect renders its finished state either way.
- `distance:` (integer) - default 120 - How far, in pixels, the swell reaches from the pointer.
- `label:` (string) - The navigation's accessible name.
- `magnification:` (float) - default 1.5 - The scale of the item right under the pointer.
- `orientation:` (symbol) - one of horizontal|vertical, default "horizontal" - Which way the dock runs.
- `spring:` (any) - one of gentle|snappy|bouncy, default "snappy" - The spring: a token (gentle, snappy, bouncy), or its own numbers as { stiffness:, damping:, mass: } (stiffness and mass above 0, damping 0 or more, mass 1 when left out).
- PART `dock` - The row of items; the swell reaches across it | states: data-orientation=horizontal|vertical (always - which way the dock runs)
- WIRING root: `poetry--motion--dock` (if animate) registers; values magnification, distance, spring
- BEHAVIOR pointer (activated by its JS) - The pointer's position over the element, once a frame; fine pointers only, inert under reduced motion.
- BEHAVIOR spring (activated by its JS) - A value that springs to each new target and is retargeted without a jump.
- RULE: Pointer effects never move focus and never carry information a keyboard user would miss.
- RULE: Each item is a real link or button with an accessible name; the swell is decoration and the dock works the same without it.
- RULE: Leave room around the dock for the swell: items scale past their box without moving others.
