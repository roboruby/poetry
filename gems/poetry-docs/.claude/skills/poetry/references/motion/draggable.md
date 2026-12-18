# draggable - poetry motion effects

Contracts generated from the poetry-motion registry. Every effect renders
its finished state on the server; motion is enhancement, and reduced
motion leaves the finished state in place. No spring, pointer input,
scroll link or interruption means a CSS keyframe, not an effect.

## draggable (`poetry_draggable`)

Content you can pick up and move, springing home on release or staying where it lands.

Class: Poetry::Motion::Draggable::Component - BEM block `poetry-motion-draggable`.
Content block REQUIRED (the content that drags) - a blockless call raises.
- `animate:` (boolean) - default true - Turns the motion off; the effect renders its finished state either way.
- `axis:` (symbol) - one of both|x|y, default "both" - both drags freely; x or y locks it to one axis.
- `bounded:` (boolean) - default false - Keeps the drag inside the parent's box.
- `snap_back:` (boolean) - default true - Springs home on release; false leaves it where it was dropped.
- `spring:` (any) - one of gentle|snappy|bouncy, default "snappy" - The spring: a token (gentle, snappy, bouncy), or its own numbers as { stiffness:, damping:, mass: } (stiffness and mass above 0, damping 0 or more, mass 1 when left out).
- PART `draggable` - The content that drags | states: data-dragging (a drag is under way) | vars: --motion-drag-x (the drag's x offset, in pixels); --motion-drag-y (the drag's y offset, in pixels)
- WIRING root: `poetry--motion--draggable` (if animate) registers; values axis (unless), bounded (if bounded), snap_back (unless snap_back), spring
- BEHAVIOR drag (activated by its JS) - Free dragging with an axis lock and bounds, springing back unless the effect keeps the position.
- RULE: Dragging is decoration or play here; never the only way to do something. A drag that reorders or chooses needs a keyboard and a button path too.
