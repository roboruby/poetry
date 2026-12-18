# confetti - poetry motion effects

Contracts generated from the poetry-motion registry. Every effect renders
its finished state on the server; motion is enhancement, and reduced
motion leaves the finished state in place. No spring, pointer input,
scroll link or interruption means a CSS keyframe, not an effect.

## confetti (`poetry_confetti`)

A burst of confetti over the page from a click, or once when a success message renders.

Class: Poetry::Motion::Confetti::Component - BEM block `poetry-motion-confetti`.
- `animate:` (boolean) - default true - Turns the motion off; the effect renders its finished state either way.
- `count:` (integer) - default 120 - How many pieces per burst.
- `spread:` (integer) - default 70 - The burst's spread, in degrees.
- `trigger:` (symbol) - one of click|load, default "click" - When the motion starts: click, load.
- PART `confetti` - The control the burst comes from, or the moment it marks
- PART `confetti-canvas` - The full-viewport, aria-hidden canvas the pieces fly on
- WIRING root: `poetry--motion--confetti` (if animate) registers; values trigger, count, spread
- WIRING canvas: `poetry--motion--confetti` (if animate) targets canvas
- BEHAVIOR canvas (activated by its JS) - A canvas sized to its box at the pixel ratio, drawn every visible frame; one static frame under reduced motion.
- RULE: Confetti celebrates a moment the user caused - a finished task, a purchase. It never carries the message: say what happened in text, and let the confetti decorate it.
