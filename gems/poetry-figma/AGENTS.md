# AGENTS.md — poetry-figma

The Figma gem, at the S0 spike. Read the README first; the plan lives in the
Poetry notes (Components Library - Figma Integration Plan).

## Rules

- **Never delete and recreate a main component.** Update it in place (clear its
  children, rebuild, keep the node). Its key is what every instance in every
  other file links to.
- Every object the applier makes carries its plan id in shared plugin data
  (namespace `poetry`); lookups go by that id first, then by name.
- A binding is kept only when the token's value is what Chrome drew. Never bind
  by matching values alone, except where Chrome's protocol cannot trace a
  declaration (an input's `::placeholder`), and then only on an exact, unique
  match, marked `"matched": "value"`.
- The plugin must stay TypeScript (Figma requires JavaScript); everything that
  can run outside Figma is Ruby.
- A variable's value the file changed since its base (shared plugin data
  `base`, what Poetry last wrote, per mode) is a designer's edit: the applier
  keeps it until a pull brings it into code, and never writes over it without
  `--force` (`reconcile` in plugin/src/variables.ts). A token pull always
  hands the importer the host's whole override set, since the import rewrites
  `design-overrides.css` from what it is given.
- A variant whose fingerprint (shared plugin data `built`, from
  plugin/src/state.ts) no longer matches is a designer's edit: never rebuild
  it unless the plan now draws the same values (`matchesPlan`) or `--force`.
  Built nodes carry their plan path (`path`); `sources.json` maps each path's
  values to the theme rule behind them, so a capture must write it whenever
  the plan is meant to be pulled against.

## Figma behaviors measured here (2026-11-28, Starter plan)

- `networkAccess.allowedDomains` rejects IP addresses; list `http://localhost:4141`.
- A paint bound to a color variable takes the variable's alpha when first
  assigned; assign again with the opacity to keep it (`setPaints` in apply.ts).
  It is drawn at the paint's opacity, never the variable's alpha, so the
  compiler gives a bound paint the token's alpha times the element's opacity.
- A variant cannot read `componentPropertyDefinitions`; its set owns them.
- `createSlot()` names its property after the layer; rename after building. Renaming the
  property renames the slot layer too, so slots read back by their property name.
- Starter allows one mode per collection (`addMode` throws "Limited to 1 modes only").
- `new Function` runs in the plugin sandbox, so `eval` works on every plan.
- A slot inside a slot (Breadcrumb's separators, in its items) is accepted by
  `createSlot()`, but Figma later turns it into a plain frame on its own,
  leaving its property orphaned; the applier builds it as a frame from the
  start, named for its slot in plugin data.
- When a color variable's value changes, Figma puts every paint bound to it
  back to the variable's own alpha: a token edit turns each hover's
  primary at 90% solid. The applier (and every pull and review) restores
  those opacities from the variant's built state (`restoreBoundOpacity`).
- A variant the plan no longer has is removed at the next apply, unless a
  designer edited it (then it is kept and reported).
- An instance takes each bound paint at its variable's own alpha, not its
  main's opacity (a success badge at 10% comes out solid); `buildInstance`
  copies the main's opacities back (`matchMainOpacity`).
- In an instance: text properties, slots (`appendChild` into an instance's
  SLOT works on Starter), swaps, a sublayer's visibility, the root's fills,
  strokes and effects, and a text layer's fills can all be overridden. A
  hidden child of a Figma grid still holds its column's width: an absent
  slot is emptied, not hidden. A child set to fill vertically in a grid row
  that hugs collapses the row: a stretched grid item keeps Chrome's height.
- `size()` sets sizing modes only; an instance with a fixed size is resized
  first in `buildInstance`.
- Rebuilding a component keeps its slot nodes (`clear` sets them aside,
  `buildFrame` reuses them, `dropUnusedSlots` removes the rest): a slot
  made new is a new property, and every instance in every file would lose
  what a designer put in it. A kept slot back in a grid gets its spans
  reset before it is placed. Other per-layer overrides on instances (a
  text's color) are still lost when the main's children are rebuilt.
- After a rebuild the applier removes TEXT, BOOLEAN and INSTANCE_SWAP
  properties the plan no longer has.
- Figma reloads a development plugin's code only when the plugin is launched;
  send the applier with `--code` to iterate without a relaunch.
- `figma.root.name` is read-only to a plugin; assigning it is silently
  ignored. The applier marks the file's root instead (`library`, e.g.
  `vega·dark`, in the `poetry` shared plugin data) and names the page.

## Themes and color modes

Each theme and color mode is its own library file, since Starter keeps one
variable mode: `script/library/capture.rb --theme vega --mode dark` writes
`tmp/themes/vega-dark` (default light stays in `tmp/library`). The theme is
compiled after `Rails.application.eager_load!`; compiled lazily it misses
selectors. Before applying, make sure the plugin runs in the file holding
that library (its mark), or in a new empty file: applying into the wrong
file rewrites that file's components.

Right after a plugin closes, a command can be lost to the long-poll it left
open at the bridge (a 504 after the wait). `send apply` resends; ask a
read-only eval again. Close the plugin before moving to another tab: the
bridge cannot tell which file answers.

## Gates

`bundle exec rake` (tests + RuboCop) and `bundle exec rake plugin:test`.
