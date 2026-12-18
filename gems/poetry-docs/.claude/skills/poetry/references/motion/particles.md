# particles - poetry motion effects

Contracts generated from the poetry-motion registry. Every effect renders
its finished state on the server; motion is enhancement, and reduced
motion leaves the finished state in place. No spring, pointer input,
scroll link or interruption means a CSS keyframe, not an effect.

## particles (`poetry_particles`)

A field of slow-drifting dots behind the content, optionally linked by faint lines.

Class: Poetry::Motion::Particles::Component - BEM block `poetry-motion-particles`.
- `animate:` (boolean) - default true - Turns the motion off; the effect renders its finished state either way.
- `count:` (integer) - default 60 - How many dots.
- `link:` (integer) - default 0 - Pixels within which two dots are linked by a line; 0 links none.
- `speed:` (integer) - default 12 - Drift speed, in pixels per second.
- PART `particles` - The region; the canvas sits behind its content
- PART `particles-canvas` - The aria-hidden canvas the dots are drawn on
- WIRING root: `poetry--motion--particles` (if animate) registers; values count, speed, link (if)
- WIRING canvas: `poetry--motion--particles` (if animate) targets canvas
- BEHAVIOR canvas (activated by its JS) - A canvas sized to its box at the pixel ratio, drawn every visible frame; one static frame under reduced motion.
- BEHAVIOR frame (activated by its JS) - A callback every frame, paused off screen and in hidden tabs; never runs under reduced motion.
- RULE: Particles are a background: the content stands on its own and keeps its contrast without them.
