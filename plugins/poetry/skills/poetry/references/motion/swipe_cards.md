# swipe_cards - poetry motion effects

Contracts generated from the poetry-motion registry. Every effect renders
its finished state on the server; motion is enhancement, and reduced
motion leaves the finished state in place. No spring, pointer input,
scroll link or interruption means a CSS keyframe, not an effect.

## swipe_cards (`poetry_swipe_cards`)

A stack of cards to swipe left or right, one decision each, with keyboard and button paths.

Class: Poetry::Motion::SwipeCards::Component - BEM block `poetry-motion-swipe_cards`.
Slot REQUIRED: with_actions (buttons wired to swipeLeft and swipeRight - a drag is never the only way) - a call without it raises.
- `label:` (string) - required - What the stack holds, for a screen reader.
- `threshold:` (integer) - default 100 - Pixels of drag that commit a swipe.
Slots: cards (One card; the first is on top. Options ride onto the card's element.; many; with_card yields NOTHING to the block - no |param|, write content directly), empty (What shows once every card is swiped away.), actions (Required: the buttons under the stack, wired to poetry--motion--swipe-cards#swipeLeft and #swipeRight, so a click does what a swipe does.).
- PART `swipe-cards` - The focusable stack; the arrow keys swipe its top card | states: data-empty (every card has been swiped)
- PART `swipe-cards-card` - One card | states: data-top (the card on top, the one that takes the pointer); data-dismissed=left|right (it was swiped, which way); data-dragging (the card is being dragged) | vars: --swipe-rotate (the tilt while it drags)
- PART `swipe-cards-deck` - The cell the cards share
- PART `swipe-cards-empty` - What shows once every card is gone
- PART `swipe-cards-actions` - The buttons under the stack
- WIRING root: `poetry--motion--swipe-cards` registers; values threshold
- WIRING card: `poetry--motion--swipe-cards` targets card
- BEHAVIOR drag (activated by its JS) - Free dragging with an axis lock and bounds, springing back unless the effect keeps the position.
- BEHAVIOR animate (activated by its JS) - One engine animation toward the element's server-rendered style; skipped under reduced motion and on return visits.
- RULE: Effects are decoration; the server-rendered content stands alone and reads right with motion off.
- RULE: No spring, pointer input, scroll link or interruption means a CSS keyframe, not poetry-motion.
- RULE: Animate toward the server-rendered state: the last keyframe is the element's own style.
- RULE: Swiping is one way to decide, never the only one: give the stack a label:, and with_actions is REQUIRED - its buttons are wired to poetry--motion--swipe-cards#swipeLeft and #swipeRight.
- RULE: The swipe event is the decision; persist it from the event. The cards themselves are not a form.
