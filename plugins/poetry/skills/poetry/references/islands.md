# poetry islands

Contracts generated from the poetry-island registry. An island is the
declared exception to "state lives on the server and the URL": a
bounded mount for a widget whose state changes many times a second
(an editor, a canvas, a map, a 3D scene). Everything else is a
component with a Stimulus behavior. The block is the shell the server
renders; the module is an importmap specifier exporting
mount(element, props), which returns { unmount, update?, ready? }
(the shell stays up until ready, a promise, resolves) or null (the
module declines, no WebGL2 or reduced motion, and the shell stays);
state that must outlive the page leaves through name:, a hidden
input inside the island. Reach for it last.

One line each: the helper, what it is for, and what a call must
give it. The full contract of each (options, slots, parts, wiring,
`RULE` and `TROUBLE` lines) is `references/islands/<name>.md`.

- island (`poetry_island`): A bounded client mount: a module from the importmap takes over a server-rendered shell, for a widget whose state lives on the client. [requires: `import:`]
