# Changelog

## [0.2.1] - 2026-12-31

### Added

- A module can decline: `mount` returning `null` keeps the shell, with no mounted mark, no event and nothing logged, for a module that cannot draw here (no WebGL2, reduced motion). Until now a `null` hid the shell over an empty root and dispatched `mount`, so a scene that drew nothing left a blank box, and a module had to paint a copy of the shell to avoid it.
- `mount` can return `ready`, a promise, beside `unmount` and `update`: the shell stays up until it resolves, and the mounted mark and the `mount` event wait for it. A module still loading what it draws shows the server render instead of a blank box; a Monaco editor fetched from a CDN left one for about 1.4 s on a cold load. A `ready` that rejects is a failed mount: the island is unmounted, the shell stays and `poetry--island--island:error` says so with `stage: "mount"`. An island that left the page before its `ready` settled does nothing when it does, and a morph refresh meanwhile still reaches `update`.

### Fixed

- A morph refresh reaches the shell of an island that is not up. The controller cancelled `turbo:before-morph-element` on its element whatever the island's state, so the shell of an island that declined, failed to load or mount, had its `ready` reject or had not mounted yet never took the server's new markup. It now cancels the morph only while an island is up or waiting on its `ready`, and hands that island the new props through `update` as before.

## [0.2.0] - 2026-12-15

### Added

- The committed component registry carries the component's `content` fact (poetry-core 0.2.0): whether it renders its content block.
- The gem: `poetry_island`, a bounded client mount inside server-rendered HTML for a widget whose state lives on the client (an editor, a canvas, a map, a 3D scene). The block is the shell the page shows before the module mounts and whenever it cannot; `import:` names an importmap specifier whose module exports `mount(element, props)` and returns `{ unmount, update? }`; `props:` serializes to a JSON script the module mounts with; `mode: :fill` paints the shell's box and `mode: :flow` takes its place; `name:` renders a hidden input inside the island (`props.input`) so the island's state submits with the form. One Stimulus controller handles the Turbo lifecycle for every island: mount on connect, unmount on disconnect, a morph refresh keeps the island and hands it the server's new props through `update`, a cached snapshot's dead root is cleared, a preview shows the shell, and a failed import or mount leaves the shell and dispatches `poetry--island--island:error`. No framework and no bundler ship with the gem: a plain module, a vendored kernel or a bundle built once all mount the same way.
