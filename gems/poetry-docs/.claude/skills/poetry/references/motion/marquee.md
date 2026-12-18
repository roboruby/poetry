# marquee - poetry motion effects

Contracts generated from the poetry-motion registry. Every effect renders
its finished state on the server; motion is enhancement, and reduced
motion leaves the finished state in place. No spring, pointer input,
scroll link or interruption means a CSS keyframe, not an effect.

## marquee (`poetry_marquee`)

Items that scroll in a loop, logos or testimonials, with a pause control; the loop is CSS.

Class: Poetry::Motion::Marquee::Component - BEM block `poetry-motion-marquee`.
Content block REQUIRED (the items that scroll) - a blockless call raises.
- `animate:` (boolean) - default true - Turns the motion off; the effect renders its finished state either way.
- `direction:` (symbol) - one of left|right|up|down, default "left" - Which way the items travel: left, right, up or down.
- `duration:` (integer) - default 40 - Seconds for one full loop.
- `label:` (string) - The region's accessible name, such as "Our customers".
- `pausable:` (boolean) - default true - Renders the pause control; required for a loop longer than five seconds.
- `pause_label:` (string) - default "Pause" - The pause control's text.
- `repeat:` (integer) - default 2 - How many copies make the loop, the readable one included.
- PART `marquee` - The looping region - pauses on hover, on focus inside, and while data-paused is set | states: data-direction=left|right|up|down (always - the travel direction); data-paused (the pause control holds the loop still) | vars: --marquee-duration (seconds per loop (duration:)); --marquee-gap (the space between items and between copies)
- PART `marquee-viewport` - The clipped window the copies travel through
- PART `marquee-track` - One copy of the items; every copy after the first is aria-hidden and inert
- PART `marquee-pause` - The pause control, a toggle button (aria-pressed) under the loop
- WIRING root: `poetry--motion--marquee` registers
- WIRING pause: `poetry--motion--marquee` actions toggle on click; targets pause
- RULE: Marquee items carry no ids and no focusable controls the reader needs: the loop copies them (aria-hidden and inert), and the readable first copy is what assistive tech gets.
- RULE: Keep pausable: true. A loop that moves for more than five seconds needs a pause control (WCAG 2.2.2); poetry check flags pausable: false.
