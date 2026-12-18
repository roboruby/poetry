# animated_list - poetry motion effects

Contracts generated from the poetry-motion registry. Every effect renders
its finished state on the server; motion is enhancement, and reduced
motion leaves the finished state in place. No spring, pointer input,
scroll link or interruption means a CSS keyframe, not an effect.

## animated_list (`poetry_animated_list`)

A list whose Turbo Stream changes animate: new items fade in, removed ones fade out, the rest slide into place.

Class: Poetry::Motion::AnimatedList::Component - BEM block `poetry-motion-animated_list`.
Content block REQUIRED (the list's items) - a blockless call raises.
- `animate:` (boolean) - default true - Turns the motion off; the effect renders its finished state either way.
- `as:` (symbol) - one of ul|ol|div, default "ul" - The element the list renders as: ul, ol or div.
- `duration:` (any) - default "normal" - How long the motion runs: a duration token (fast, normal, slow) or milliseconds.
- PART `animated-list` - The list; its direct children are the items that enter, leave and move | states: data-animated-list (always - the list's own key, which names its items in the transition)
- WIRING root: `poetry--motion--animated-list` (if animate) registers; values duration
- BEHAVIOR layout (activated by its JS) - DOM changes animated as layout transitions, only when no Turbo visit holds the view-transition slot.
- RULE: Give the list an id: and target it (or its items) with Turbo Streams; the streams animate, the server-rendered list is the finished state.
- RULE: Each direct child is one item. Keep item elements stable across renders so survivors slide instead of fading out and back in.
