# globe - poetry motion effects

Contracts generated from the poetry-motion registry. Every effect renders
its finished state on the server; motion is enhancement, and reduced
motion leaves the finished state in place. No spring, pointer input,
scroll link or interruption means a CSS keyframe, not an effect.

## globe (`poetry_globe`)

A dotted, slowly turning globe with markers at the places you give it.

Class: Poetry::Motion::Globe::Component - BEM block `poetry-motion-globe`.
- `animate:` (boolean) - default true - Turns the motion off; the effect renders its finished state either way.
- `label:` (string) - What the globe shows, for a screen reader.
- `markers:` (any) - default [] - [[latitude, longitude], ...]
- `speed:` (float) - default 0.3 - Radians per second it turns; 0 holds it still.
- PART `globe` - The square the globe fills
- PART `globe-canvas` - The canvas cobe draws on
- WIRING root: `poetry--motion--globe` (if animate) registers; values markers (if), speed
- WIRING canvas: `poetry--motion--globe` (if animate) targets canvas
- BEHAVIOR frame (activated by its JS) - A callback every frame, paused off screen and in hidden tabs; never runs under reduced motion.
- RULE: The globe is a picture: give it label: or put the places in text beside it; the markers are not readable on their own.
