# scroll_progress - poetry motion effects

Contracts generated from the poetry-motion registry. Every effect renders
its finished state on the server; motion is enhancement, and reduced
motion leaves the finished state in place. No spring, pointer input,
scroll link or interruption means a CSS keyframe, not an effect.

## scroll_progress (`poetry_scroll_progress`)

A thin bar that fills as the reader scrolls the page or one long element.

Class: Poetry::Motion::ScrollProgress::Component - BEM block `poetry-motion-scroll_progress`.
- `position:` (symbol) - one of top|bottom|inline, default "top" - top or bottom pins the bar to the viewport edge; inline leaves it in place.
- `target:` (string) - The id of the element whose scroll the bar follows; the page when blank.
- PART `scroll-progress` - The bar; it fills from the start edge | states: data-position=top|bottom|inline (always - where the bar sits) | vars: --scroll-progress (how far the reader has scrolled, 0 to 1)
- WIRING root: `poetry--motion--scroll-progress` registers; values target_id (if)
- BEHAVIOR scroll_value (activated by its JS) - Progress from 0 to 1 tied to scrolling; the finished state under reduced motion.
- RULE: Use one scroll progress bar per page, for long reading; it is decorative and never the only sign of where the reader is.
