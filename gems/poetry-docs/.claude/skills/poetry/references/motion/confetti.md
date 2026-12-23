# confetti - poetry motion effects

Contracts generated from the poetry-motion registry. Every effect renders
its finished state on the server; motion is enhancement, and reduced
motion leaves the finished state in place. No spring, pointer input,
scroll link or interruption means a CSS keyframe, not an effect.

## confetti (`poetry_confetti`)

A burst of confetti over the page from a click, or once when a success message renders.

Class: Poetry::Motion::Confetti::Component - BEM block `poetry-motion-confetti`.
- `angle:` (integer) - default 90 - The direction it bursts in, in degrees: 90 is up, 0 is right.
- `animate:` (boolean) - default true - Turns the motion off; the effect renders its finished state either way.
- `colors:` (list) - default [] - The pieces' colors, as hex; a bright mix when left out.
- `count:` (integer) - default 120 - How many pieces per burst.
- `origin:` (any) - Where every burst starts: :center for the middle of what it wraps, or { x:, y: } as fractions of the page from its top left. Left out, a click bursts from the pointer.
- `scalar:` (float) - default 1.0 - How large the pieces are, 1 their usual size.
- `shapes:` (list) - default [] - The pieces' shapes: square, circle, star; squares and circles when left out.
- `spread:` (integer) - default 70 - The burst's spread, in degrees.
- `trigger:` (symbol) - one of click|load, default "click" - When the motion starts: click, load.
- `z_index:` (integer) - The canvas's z-index, when the page has something above 50 to burst over.
- PART `confetti` - The control the burst comes from, or the moment it marks
- PART `confetti-canvas` - The full-viewport, aria-hidden canvas the pieces fly on
- WIRING root: `poetry--motion--confetti` (if animate) registers; values trigger, count, spread, angle, scalar, colors (if), shapes (if), origin (if), z_index (if)
- WIRING canvas: `poetry--motion--confetti` (if animate) targets canvas
- BEHAVIOR canvas (activated by its JS) - A canvas sized to its box at the pixel ratio, drawn every visible frame; one static frame under reduced motion.
- RULE: Confetti celebrates a moment the user caused - a finished task, a purchase. It never carries the message: say what happened in text, and let the confetti decorate it.
- RULE: colors: takes hex only, not a theme token or a CSS color name: the canvas cannot read them.
