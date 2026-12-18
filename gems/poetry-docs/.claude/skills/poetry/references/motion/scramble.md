# scramble - poetry motion effects

Contracts generated from the poetry-motion registry. Every effect renders
its finished state on the server; motion is enhancement, and reduced
motion leaves the finished state in place. No spring, pointer input,
scroll link or interruption means a CSS keyframe, not an effect.

## scramble (`poetry_scramble`)

Text that decodes from random glyphs into itself when it comes into view.

Class: Poetry::Motion::Scramble::Component - BEM block `poetry-motion-scramble`.
- `animate:` (boolean) - default true - Turns the motion off; the effect renders its finished state either way.
- `delay:` (integer) - default 0 - Milliseconds to wait before the motion starts.
- `duration:` (any) - default "slow" - How long the motion runs: a duration token (fast, normal, slow) or milliseconds.
- `text:` (string) - required - The text, plain.
- `trigger:` (symbol) - one of load|in_view, default "in_view" - When the motion starts: load, in_view.
- PART `scramble` - The text
- PART `scramble-display` - The aria-hidden copy that scrambles
- WIRING root: `poetry--motion--scramble` (if animate) registers; values duration, delay (if), trigger
- WIRING display: `poetry--motion--scramble` (if animate) targets display
- RULE: Scramble a short label or heading, ideally in a monospace face so the width holds; never text a reader needs mid-animation.
