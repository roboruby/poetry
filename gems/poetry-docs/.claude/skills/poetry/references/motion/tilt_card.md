# tilt_card - poetry motion effects

Contracts generated from the poetry-motion registry. Every effect renders
its finished state on the server; motion is enhancement, and reduced
motion leaves the finished state in place. No spring, pointer input,
scroll link or interruption means a CSS keyframe, not an effect.

## tilt_card (`poetry_tilt_card`)

A surface that leans toward a fine pointer and springs back flat.

Class: Poetry::Motion::TiltCard::Component - BEM block `poetry-motion-tilt_card`.
Content block REQUIRED (the surface that tilts, a card most often) - a blockless call raises.
- `animate:` (boolean) - default true - Turns the motion off; the effect renders its finished state either way.
- `max:` (integer) - default 8 - The largest lean, in degrees.
- `spring:` (any) - one of gentle|snappy|bouncy, default "snappy" - The spring: a token (gentle, snappy, bouncy), or its own numbers as { stiffness:, damping:, mass: } (stiffness and mass above 0, damping 0 or more, mass 1 when left out).
- PART `tilt-card` - The perspective wrapper; never transformed itself
- PART `tilt-card-layer` - The layer that leans | vars: --tilt-x (the lean around the vertical axis, in degrees); --tilt-y (the lean around the horizontal axis, in degrees)
- WIRING root: `poetry--motion--tilt-card` registers; values max, spring, animate (unless animate)
- WIRING layer: `poetry--motion--tilt-card` targets layer
- BEHAVIOR pointer (activated by its JS) - The pointer's position over the element, once a frame; fine pointers only, inert under reduced motion.
- BEHAVIOR spring (activated by its JS) - A value that springs to each new target and is retargeted without a jump.
- RULE: Pointer effects never move focus and never carry information a keyboard user would miss.
- RULE: Never put a popover, menu, select, combobox, tooltip or hover card trigger inside a tilt card: the tilted layer becomes the containing block for their fixed-position panels. poetry check flags it.
- RULE: The lean is decoration: nothing on the card may depend on it, and the card reads the same flat.
