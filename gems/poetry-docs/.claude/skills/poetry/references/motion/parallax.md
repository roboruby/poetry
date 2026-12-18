# parallax - poetry motion effects

Contracts generated from the poetry-motion registry. Every effect renders
its finished state on the server; motion is enhancement, and reduced
motion leaves the finished state in place. No spring, pointer input,
scroll link or interruption means a CSS keyframe, not an effect.

## parallax (`poetry_parallax`)

Content that drifts at its own pace as it scrolls through the viewport.

Class: Poetry::Motion::Parallax::Component - BEM block `poetry-motion-parallax`.
Content block REQUIRED (the content that drifts) - a blockless call raises.
- `animate:` (boolean) - default true - Turns the motion off; the effect renders its finished state either way.
- `distance:` (integer) - default 80 - Pixels of drift from entering the viewport to leaving it; negative drifts the other way.
- PART `parallax` - The drifting content | vars: --parallax-y (the current drift, in pixels; 0 when centered)
- WIRING root: `poetry--motion--parallax` (if animate) registers; values distance
- BEHAVIOR scroll_value (activated by its JS) - Progress from 0 to 1 tied to scrolling; the finished state under reduced motion.
- RULE: Parallax is for decoration and imagery, never for text a reader is reading; keep the distance small, and leave room so the drift never clips the content.
