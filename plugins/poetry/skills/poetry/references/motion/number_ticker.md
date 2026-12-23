# number_ticker - poetry motion effects

Contracts generated from the poetry-motion registry. Every effect renders
its finished state on the server; motion is enhancement, and reduced
motion leaves the finished state in place. No spring, pointer input,
scroll link or interruption means a CSS keyframe, not an effect.

## number_ticker (`poetry_number_ticker`)

A number that counts up to its server-rendered value when it comes into view.

Class: Poetry::Motion::NumberTicker::Component - BEM block `poetry-motion-number_ticker`.
- `animate:` (boolean) - default true - Turns the motion off; the effect renders its finished state either way.
- `delay:` (integer) - default 0 - Milliseconds to wait before the motion starts.
- `format:` (any) - Intl.NumberFormat options, camelCase keys (style, currency, minimumFractionDigits, maximumFractionDigits, notation).
- `from:` (float) - default 0 - Where the count starts.
- `locale:` (string) - The locale the number is formatted for; the request's when blank.
- `spring:` (any) - one of gentle|snappy|bouncy, default "gentle" - The spring: a token (gentle, snappy, bouncy), or its own numbers as { stiffness:, damping:, mass: } (stiffness and mass above 0, damping 0 or more, mass 1 when left out).
- `trigger:` (symbol) - one of load|in_view, default "in_view" - When the motion starts: load, in_view.
- `value:` (float) - required - The final number.
- PART `number-ticker` - The number; the count runs in the aria-hidden display
- PART `number-ticker-display` - The visible digits, counted up by the controller and restored to the server's text when the count lands
- WIRING root: `poetry--motion--number-ticker` registers; values value, from, locale (if), format (if), spring, trigger, delay (if), animate (unless animate)
- WIRING reader: `poetry--motion--number-ticker` targets reader
- WIRING display: `poetry--motion--number-ticker` targets display
- BEHAVIOR animate (activated by its JS) - One engine animation toward the element's server-rendered style; skipped under reduced motion and on return visits.
- BEHAVIOR spring (activated by its JS) - A value that springs to each new target and is retargeted without a jump.
- RULE: Effects are decoration; the server-rendered content stands alone and reads right with motion off.
- RULE: No spring, pointer input, scroll link or interruption means a CSS keyframe, not poetry-motion.
- RULE: Animate toward the server-rendered state: the last keyframe is the element's own style.
- RULE: The value is the real number, rendered by the server; never put a placeholder there and let the count fill it in.
- RULE: format: takes Intl.NumberFormat options (style, currency, minimumFractionDigits, ...); the server formats the same number the browser counts to.
- RULE: A number that changes while the page is open: render it again with a Turbo morph (a refresh, or a stream with method="morph") and the digits spring to the new value. A stream that replaces the element starts the count over from from:.
