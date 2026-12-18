# magnetic - poetry motion effects

Contracts generated from the poetry-motion registry. Every effect renders
its finished state on the server; motion is enhancement, and reduced
motion leaves the finished state in place. No spring, pointer input,
scroll link or interruption means a CSS keyframe, not an effect.

## magnetic (`poetry_magnetic`)

A wrapper that pulls its control a few pixels toward the pointer and springs it home.

Class: Poetry::Motion::Magnetic::Component - BEM block `poetry-motion-magnetic`.
Content block REQUIRED (the control the pointer pulls) - a blockless call raises.
- `animate:` (boolean) - default true - Turns the motion off; the effect renders its finished state either way.
- `spring:` (any) - one of gentle|snappy|bouncy, default "snappy" - The spring: a token (gentle, snappy, bouncy), or its own numbers as { stiffness:, damping:, mass: } (stiffness and mass above 0, damping 0 or more, mass 1 when left out).
- `strength:` (integer) - default 8 - The farthest the content moves, in pixels.
- PART `magnetic` - The wrapper that catches the pointer; never moves itself
- PART `magnetic-layer` - The layer that moves | vars: --magnet-x (the pull along x, in pixels); --magnet-y (the pull along y, in pixels)
- WIRING root: `poetry--motion--magnetic` (if animate) registers; values strength, spring
- WIRING layer: `poetry--motion--magnetic` (if animate) targets layer
- BEHAVIOR pointer (activated by its JS) - The pointer's position over the element, once a frame; fine pointers only, inert under reduced motion.
- BEHAVIOR spring (activated by its JS) - A value that springs to each new target and is retargeted without a jump.
- RULE: Pointer effects never move focus and never carry information a keyboard user would miss.
- RULE: Wrap one control, a call to action; a page of magnetic controls is noise. The pull is decoration and never the only cue that something is interactive.
