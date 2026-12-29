# scroll_progress - poetry motion effects

Contracts generated from the poetry-motion registry. Every effect renders
its finished state on the server; motion is enhancement, and reduced
motion leaves the finished state in place. No spring, pointer input,
scroll link or interruption means a CSS keyframe, not an effect.

## scroll_progress (`poetry_scroll_progress`)

A thin bar that fills as the reader scrolls the page or one long element.

Class: Poetry::Motion::ScrollProgress::Component - BEM block `poetry-motion-scroll_progress`.
- `container:` (string) - The id of an element with a scroll of its own; the page when blank.
- `position:` (symbol) - one of top|bottom|inline, default "top" - top or bottom pins the bar to the viewport edge; inline leaves it in place.
- `spring:` (any) - one of gentle|snappy|bouncy, default nil - The spring: a token (gentle, snappy, bouncy), or its own numbers as { stiffness:, damping:, mass: } (stiffness and mass above 0, damping 0 or more, mass 1 when left out).
- `target:` (string) - The id of an element the page scrolls past, such as an article; the page when blank. The bar is full once the element's end is in view.
- PART `scroll-progress` - The bar; it fills from the start edge | states: data-position=top|bottom|inline (always - where the bar sits) | vars: --scroll-progress (how far the reader has scrolled, 0 to 1)
- WIRING root: `poetry--motion--scroll-progress` registers; values target_id (if), container_id (if), spring (if)
- BEHAVIOR scroll_value (activated by its JS) - Progress from 0 to 1 tied to scrolling; the finished state under reduced motion.
- BEHAVIOR spring (activated by its JS) - A value that springs to each new target and is retargeted without a jump.
- RULE: Use one scroll progress bar per page, for long reading; it is decorative and never the only sign of where the reader is.
- RULE: For an element that scrolls, pass its id as container: and place the bar beside it, not inside: position: :inline, with a class that pins it to the element's edge.
