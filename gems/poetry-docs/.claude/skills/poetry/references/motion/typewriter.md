# typewriter - poetry motion effects

Contracts generated from the poetry-motion registry. Every effect renders
its finished state on the server; motion is enhancement, and reduced
motion leaves the finished state in place. No spring, pointer input,
scroll link or interruption means a CSS keyframe, not an effect.

## typewriter (`poetry_typewriter`)

A line typed out a character at a time when it comes into view.

Class: Poetry::Motion::Typewriter::Component - BEM block `poetry-motion-typewriter`.
- `animate:` (boolean) - default true - Turns the motion off; the effect renders its finished state either way.
- `cursor:` (boolean) - default true - Shows a caret after the text while it types.
- `delay:` (integer) - default 0 - Milliseconds to wait before the motion starts.
- `speed:` (integer) - default 50 - Milliseconds per character.
- `text:` (string) - required - The line, plain text.
- `trigger:` (symbol) - one of load|in_view, default "in_view" - When the motion starts: load, in_view.
- PART `typewriter` - The line; a caret follows the text while it types | states: data-typing (the line is typing); data-cursor (the caret is on (cursor:))
- PART `typewriter-display` - The aria-hidden copy that types
- WIRING root: `poetry--motion--typewriter` (if animate) registers; values speed, delay (if), trigger
- WIRING display: `poetry--motion--typewriter` (if animate) targets display
- RULE: Type one short line, a headline or a prompt; never body copy or anything a reader must wait for. The line is complete in the page before it types.
