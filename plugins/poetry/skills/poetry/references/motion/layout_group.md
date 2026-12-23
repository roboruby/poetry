# layout_group - poetry motion effects

Contracts generated from the poetry-motion registry. Every effect renders
its finished state on the server; motion is enhancement, and reduced
motion leaves the finished state in place. No spring, pointer input,
scroll link or interruption means a CSS keyframe, not an effect.

## layout_group (`poetry_layout_group`)

Elements that share a data-layout-id move as one thing between places, like an active-tab indicator.

Class: Poetry::Motion::LayoutGroup::Component - BEM block `poetry-motion-layout_group`.
Content block REQUIRED (the elements that carry data-layout-id) - a blockless call raises.
- `animate:` (boolean) - default true - Turns the motion off; the effect renders its finished state either way.
- `duration:` (any) - default "normal" - How long the motion runs: a duration token (fast, normal, slow) or milliseconds.
- `spring:` (any) - one of gentle|snappy|bouncy, default nil - The spring: a token (gentle, snappy, bouncy), or its own numbers as { stiffness:, damping:, mass: } (stiffness and mass above 0, damping 0 or more, mass 1 when left out).
- PART `layout-group` - The region whose data-layout-id elements move between places
- PART `layout-group-item` - One place a moving element can be; the visible one is current | states: data-layout-id (always - the id every place of one moving element shares)
- WIRING root: `poetry--motion--layout-group` (if animate) registers; values duration, spring (if)
- BEHAVIOR animate (activated by its JS) - One engine animation toward the element's server-rendered style; skipped under reduced motion and on return visits.
- RULE: Effects are decoration; the server-rendered content stands alone and reads right with motion off.
- RULE: No spring, pointer input, scroll link or interruption means a CSS keyframe, not poetry-motion.
- RULE: Animate toward the server-rendered state: the last keyframe is the element's own style.
- RULE: Show exactly one element per data-layout-id at a time; the group animates the newly visible one from the old one's box. Hide the others with display, never visibility or opacity.
