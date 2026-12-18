# spotlight_card - poetry motion effects

Contracts generated from the poetry-motion registry. Every effect renders
its finished state on the server; motion is enhancement, and reduced
motion leaves the finished state in place. No spring, pointer input,
scroll link or interruption means a CSS keyframe, not an effect.

## spotlight_card (`poetry_spotlight_card`)

A surface with a soft glow that follows the pointer across it.

Class: Poetry::Motion::SpotlightCard::Component - BEM block `poetry-motion-spotlight_card`.
Content block REQUIRED (the surface the glow follows the pointer across) - a blockless call raises.
- `animate:` (boolean) - default true - Turns the motion off; the effect renders its finished state either way.
- `size:` (integer) - default 320 - The glow's diameter in pixels.
- PART `spotlight-card` - The surface; ::before draws the glow | vars: --spotlight-x (the pointer's x within the card); --spotlight-y (the pointer's y within the card); --spotlight-opacity (1 while a fine pointer is over the card); --spotlight-size (the glow's diameter (size:))
- WIRING root: `poetry--motion--spotlight-card` (if animate) registers
- BEHAVIOR pointer (activated by its JS) - The pointer's position over the element, once a frame; fine pointers only, inert under reduced motion.
- RULE: Pointer effects never move focus and never carry information a keyboard user would miss.
- RULE: The glow is decoration: the surface reads the same without it, and it never carries state.
