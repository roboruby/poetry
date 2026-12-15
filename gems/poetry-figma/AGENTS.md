# AGENTS.md — poetry-figma

The Figma gem, released with the family. Read the README first (what it
does for an app); this file holds the rules and what was measured, and its
last section the commands for working from a checkout.

## Rules

- **Never delete and recreate a main component, nor its layers.** Update it in
  place, keeping the node and restyling its children where they stand. Its
  key is what every instance in every other file links to, and its layers'
  ids are what every override on those instances is keyed to.
- **A screen's plan never rewrites the library's variables or text styles**
  (`owns` in apply.ts: only a plan with components writes them; a screen's
  only adds what the file lacks). Found the hard way: a page captured
  without its stylesheet probed every token as black, and applying it
  repainted the whole default light library black (restored by applying
  the library plan again). The page capture also refuses a page whose
  stylesheet defines no `--background`.
- **`exe/poetry-figma` reads UTF-8 under any locale.** Plans, readings and
  the files' names (`default·light`) hold non-ASCII text, and with no
  locale set (a cron job, a tool that starts it with an empty environment)
  Ruby read them as US-ASCII: `erb` stopped at the plan's first "·"
  (2026-12-11, as `poetry` and `poetry-agent` did before `264f6d38`). The
  executable sets the external encoding first, reads its words and
  `POETRY_FIGMA_FILE` as UTF-8, and refuses one that is not by name
  (`exe_test.rb` runs it under `LANG=C`).
- A page's capture runs in the host's process (`script/screens/capture_page.rb`
  through `bin/rails runner`) for the host's own data, its sign-in and the
  icon names. A worktree of a host needs its Tailwind build
  (`app/assets/builds` is ignored) and cuprite in its bundle; bundle it into
  `vendor/bundle` so a shared Ruby's gems are not touched.
- Real pages lay out in ways component previews never do (found on
  a host app's admin pages, each rule in compiler.rb and real_layout_test.rb):
  a column held by a max-width keeps its width though declared `w-full`; a
  block's gaps are measured between in-flow children only (a fixed toast
  region made a 48 px spacer); a frame that hugs an axis on which every
  child fills lets the children keep Chrome's size (Figma collapsed a menu
  to a pixel); inline-level children of a block flow in a row (two links in
  a cell); a table cell aligns by its `vertical-align`; `flow-end` and
  `safe` alignments map like `flex-end`; a sticky child drawn over an
  earlier sibling is placed where it is drawn, out of the flow (a pinned
  table column); an svg in a box of other proportions is fitted in a frame;
  an `<img>` of the same origin is carried as an image fill; an instance
  carries the page's text style, case and decoration where they differ
  (`textLooks`). Checkbox and Switch have a `checked` axis read from
  `aria-checked`. An element kept in place but not drawn (`visibility:
  hidden`, an unchecked box's check) is a hidden layer (`invisible` from
  the walker, where the hiding starts).
- What a page's components carry beyond their previews (a host app's admin
  pages): a select's shown option is a `Value` TEXT property (hint `to:
  "selected"`, back to ERB as `options: [value]`); a field's placeholder and
  value are read from its own control, wherever the component wraps it
  (Search Field); an icon slot a preview leaves empty (a text Button's
  `leading`) is filled at capture with a marked icon (`data-figma-optional`,
  hidden again before Chrome's picture), built as a hidden layer with a
  BOOLEAN property (`<Slot> icon`, the frame's `toggle`), and a page that
  shows one turns the boolean on (`toggles`) and swaps the icon in. The
  reader writes a swap only when its icon and every layer above it are
  visible. A select is as wide as its widest option, which no property
  carries: a page's select instance keeps Chrome's width. An absolute layer
  is pinned where Chrome drew it inside its parent (`constraints`: a
  select's chevron right and centered), so a resized instance keeps it there. Only
  `position: absolute` is pinned: a sticky cell is drawn against its scroller,
  and pinned to its row it slid across the job postings table.
- An underline is drawn as the page draws it: its color where it is not the
  text's (a link's muted line), its offset and thickness (`underline` on a
  text, and in an instance's `textLooks`), each set only when it differs.
  A bare text run in a flex row counts in the row's measured gaps: a
  margin between a label and its icon (a menu trigger's chevron) is kept.
- A component a main holds as an instance (a Dropdown Menu's or Sheet's trigger
  Button, rendered from `with_trigger(**options)`) is placed on a page in its
  own right: its variant, texts, icon and booleans go to the nested instance
  (`nested`, by layer name), and the outer instance no longer reads it as
  content. A placement that fails undoes what its nested ones recorded. On
  the way back the reader reads an instance's booleans and the components
  it holds (`nested`), and a slot whose part is a held component comes back
  as that component's call: `with_trigger(size: :icon, variant: :ghost,
  label: "...") { poetry_icon(name: :code) }` (`held_call`). An icon-only
  control's accessible name (`aria-label`) travels in its Label property,
  its text kept hidden. A slot that renders a component (`SLOT_RENDERS`:
  every Dialog-family trigger) gets a `held` hint naming the layer its
  instance becomes, so a Sheet's trigger (a layer named `button`) comes back
  too. A slot is held by the part named for it first (an alert dialog's
  `alert-dialog-action` and `alert-dialog-cancel`); the first such component
  in the part only when it is the component's one slot of its kind, so an
  alert dialog's trigger (a layer named `button`) is not held.
- `script/screens/recompile.rb <screen dir> <library plan>` compiles a
  captured page again from its `facts.json`, without the host app: the
  quick loop for compiler work on real pages.
- A screen's closed panels are read open by the walker (`hidden: true`, a
  `[hidden]` `*-content` part, opted into by `Capture#read(hidden: true)`)
  and built as hidden layers (`"visible": false`); the compiler lays out
  their parent from its shown children only. The library capture leaves
  them out: a component's preview draws what it draws.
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
- A nested instance's properties are part of its variant's fingerprint, so
  a main that gains a property (Button's "Leading icon", Checkbox's checked
  axis) made every variant holding one read as a designer's edit (43 in
  each library, 2026-11-30). When the fingerprint differs, the variant's
  kept state (`built-state`) decides (`matchesKept` in plugin/src/state.ts):
  a nested instance's properties count only where then and now both have
  them.
- Every variant of a set is read for edits before any of them is rebuilt
  (`editedAtStart` in `applyComponent`). Rebuilding one variant renames
  what the set shares for a moment: a slot property takes its layer's name
  while it is built, and Figma renames that slot's layer in every variant,
  until the set's slots are joined again. A sibling read then looked edited
  and was kept as a conflict (Select's four other variants, when its
  trigger changed; Mira's Combobox earlier), and nothing was left to pull
  once the apply finished.
- A variant whose fingerprint (shared plugin data `built`, from
  plugin/src/state.ts) no longer matches is a designer's edit: never rebuild
  it unless the plan now draws the same values (`matchesPlan`) or `--force`.
  Built nodes carry their plan path (`path`); `sources.json` maps each path's
  values to the theme rule behind them, so a capture must write it whenever
  the plan is meant to be pulled against.
- A component's record of its last build (`built`, `built-state`) goes
  before it is built again (`forgetBuild`), since its plan hash and
  fingerprint are written only once the build finishes. Figma can drop its
  connection partway through a call ("Unable to establish connection to
  Figma after 10 seconds"), and the bridge then sends the same call again:
  Markdown, cut off after its root took its layer's name and a fixed
  height, kept its old fingerprint, read as a designer's edit and was kept
  as a conflict (default dark and Mira light, 2026-12-07). A component with
  no record is not an edit (`readsAsEdited`) and is built again. To tell
  such a conflict from a real edit, look in the bridge's log for a failed
  result, then `connected`, then the conflict.

## bin/poetry figma (the developer's way in)

`lib/poetry/figma/cli.rb`, loaded by poetry-core's door (`EXTENSIONS`;
passed over where poetry-figma is not in the bundle), from 2026-12-11:

- `status` reads the bridge's `/health`: the files the plugin is open in,
  the library each holds, the app's last push. Never fails for a bridge
  that is down; it says how to start one.
- `bridge` starts `exe/poetry-figma bridge` in the background (the command
  line never waits on a server), its pid and log under
  `tmp/poetry-figma/`; `--stop` stops the one the app started.
- The bridge is always on `Bridge::PORT` (4141), which must be free: the
  plugin reaches `http://localhost:4141` alone (`plugin/manifest.json`
  `networkAccess`, `plugin/src/ui.ts` `BRIDGE`, fixed when the plugin is
  built), so a bridge on any other port is one it never reaches. No command
  or tool takes a port (2026-12-15); `exe/poetry-figma ... --port` is refused
  saying so. `Bridge.port` is what everything reads: the gem's tests move it
  with `POETRY_FIGMA_TEST_PORT` (`Bridge::TEST_PORT`) to bridges of their
  own, test_helper sets it to 1 so no test reaches a real bridge, and the
  commands a test starts inherit it. It is not a setting: keep it out of the
  README and the docs.
- `push [components...]` runs `script/library/capture.rb --host` through
  the app's own `bin/rails runner`, then applies the plan with `send apply
  --code` to the file marked `<name>·<mode>` (the name is the app's
  folder, or `--name`), else to the one open file with no library (the
  applier refuses a file holding another library, or an unmarked one).
  `--dry-run` captures and compiles, and names the components a push
  would add or rebuild against `tmp/poetry-figma/<library>.pushed.json`,
  the record of the last push (`PlanDiff`), leaving Figma alone.
- `diff`, `pull` and `capture` (2026-12-12) work on the file a push filled, and refuse until there is
  one. `diff` is `send review` (the summary saved beside the review), its
  edits listed, nothing written to the app. `pull` runs `Review` over the
  library as pushed and writes the proposals under
  `tmp/poetry-figma/<library>-pull/` (the token file for
  `poetry:figma:import`, `figma-overrides.css`, `overrides.yml`, change
  requests); the app changes only when the developer takes them. Each
  push merges its plan and sources into `<library>.plan.json` and
  `.sources.json` (`PlanDiff.merge`), so a push of named components
  leaves the others mapped. `capture <path>` runs
  `script/screens/capture_page.rb` in the app's development environment
  (its data, its sign-in: `--user`), compiled against that library, and
  applies the screen to the file's Screens page. Tried in the trial app:
  a primary color and the default Badge's radius edited in Figma came
  back as one token edit and one override rule
  (`.cn-badge.cn-badge-variant-default { border-radius: 2px }`), a push
  in between kept both edits waiting, and `/pointer` became a screen
  0.82% from Chrome's page.
- `pull --apply` takes the proposals into the app (2026-12-12): the token edits through
  `poetry:figma:import` (AA held at the door; `--force` ships failing
  pairs), the overrides as `app/assets/tailwind/figma-overrides.css`
  imported once at the end of the Tailwind entry, and each rule declared
  in `config/poetry_components.yml` (`Declarations`: only the
  `overrides:` list is written again, an earlier pull's entries give
  way, the app's own stay). An overrides file the app changed since a
  pull last wrote it (its digest in `<library>.applied.json`) is
  `ERR_CONFLICT` before anything is written; `--dry-run` names the
  files. The importer wires its own file into the same entry, so the
  overrides' changes are read again after it runs: read before, the
  entry written afterwards dropped the importer's import (found in the
  trial). In the trial app: the primary color and the Badge radius taken
  in, the next push updated 66 objects, and `diff` found no edit left in
  the file.
- `sync` goes both ways in one run (2026-12-13): capture, the file's review, then the designer's
  edits into the app as `pull --apply`, captured again when it took any,
  then a push, so the file is left with nothing waiting. A value both
  sides changed since the last push stops it before anything is written,
  named (`conflicts`, `ERR_CONFLICT`): a variant the designer edited whose
  hash when built is not its hash in this capture (a component the run did
  not capture is left alone), and a token the app's overrides and the file
  both moved (`TokenPull`'s `:conflict`; its `show` formats the value).
  It never settles one: `pull` and `push` do, by hand. Tried in the trial
  app: `primary` changed in Figma and in `design-overrides.css` was
  refused and named, nothing written; changed in Figma alone, a sync took
  it in and pushed, and `diff` found nothing left. Its MCP tool is
  `figma_sync` (below).
- The same commands are poetry-agent MCP tools when the bundle holds both
  gems (2026-12-12): `figma_status`,
  `figma_push`, `figma_diff`, `figma_pull`, `figma_capture`, `figma_sync`
  (`Poetry::Figma::Tools`, registered by `poetry/figma/mcp`, which
  poetry-agent's `MCP::EXTENSIONS` names). They answer with the command
  line's text; a refusal is a tool error with its suggestions. Every one
  is open world (Figma is outside the app). `figma_push` starts `bin/poetry
  figma push` in the background (a Ruby of its own, `-rbundler/setup`,
  the app's Gemfile) and answers at once: its pid and
  start in `job.json`, its answer in `job.result.json`, which
  `figma_status` reads (runs, is done, failed, or stopped with no answer,
  pointing at `job.log`); `figma_sync` starts `sync` the same way (2026-12-13), and one job waits for the other.
  `figma_pull` takes `apply`; it and `figma_sync` write
  the app's files, marked destructive. Tried through the trial app's MCP
  server: the five listed after poetry-agent's own, `figma_status`
  answered, and a dry-run push of Badge started, ran and was read back.
  A push of named components said it would set the variables though none
  changed: its size collection holds only those components' sizes, and the
  record kept one digest of them all. The record now keeps each variable's
  values by id, merged over the last push's as components are, and a push
  sets only the ones it carries whose values differ, named in a dry run
  (`changed_variables`,
  2026-12-13). The library a pull and a capture read keeps every
  collection's variables the same way (`PlanDiff.collections`): it had
  taken a partial push's collections whole, losing the sizes of the
  components left out. A record from before keeps one digest and reads as
  changed once. In the trial app a dry run of Badge alone now leaves the
  variables as they are.
- In host mode the capture renders the app's previews (ViewComponent's
  route, no layout), compiles the app's own Tailwind entry with Poetry's
  previews as sources (`HostStylesheet`: an app's build lacks the classes
  only previews use), and starts Poetry's controllers from the app's
  importmap (`HostPage`). In the trial host (a copy of a fresh Rails 8.1
  app with Poetry by path) Button's and Badge's 201 pictures matched the
  test host's capture, all but the destructive Badge, which the app's own
  copy of Poetry's theme draws solid (its install predates the pale one):
  the capture shows what the app shows.
- It runs in the app's test environment unless `RAILS_ENV` says
  otherwise. In development the app rendered Button's 892 previews in 140
  s against 4 (a reload check before each request, a log line for each
  render, templates annotated with their file); host mode turns those off
  too. Button and Badge: 452 s in development, 240 s in test, 107 s in
  poetry-ui's test host. Then (2026-12-13) two
  finds. In an app every preview had rendered inside the
  app's own layout (its `<main class="container ...">` around every cell):
  ViewComponent reads a default preview layout of `false` as none set, so
  host mode tells each preview class `layout(false)`; that was a third of
  the app's read (317 s to 238 s for Button). And nearly the whole capture,
  in an app or in the test host, is Chrome matching each element's rules
  (`CSS.getMatchedStylesForNode`, 140 to 200 ms an element, 1,080 on
  Button's page), which a tab does on one thread: the read now shares it
  with helper tabs on the same page (`Capture#read(helpers:)`,
  `POETRY_FIGMA_TABS`, four in all unless set), each in a browser context
  of its own (a second tab in the same one hides the first, whose animation
  frames stop, and its overlays were read unplaced). Four tabs matched 240
  elements in 12 s where one took 47, and a capture with four reads what
  one reads (facts and plan the same but for each render's made-up ids).
  Button and Badge pushed with `--dry-run` from the trial app: 147 s, the
  plan unchanged. The app's elements still cost about 45% more each than the
  test host's (its own CSS: a universal `* *` rule among others).
- The gem ships `script/library/`, `script/screens/`, the plugin's
  manifest and the built plugin (`plugin/dist/`, ignored by git, added to
  the gemspec's files); the plugin's sources and build tools stay out. The
  release builds the plugin from nothing into every build
  (`Releaser::Plugin` in tools/releaser, after `npm ci --ignore-scripts` in
  `plugin/`) and refuses a gem that does not carry it.
- A first push, into a new file (tried live on 2026-12-11): its first command marks the file, and from then on the
  plugin answers to the mark, not to the file with no library, so the
  rest of the push reached nothing. `first_apply` sends the variables,
  text styles and icons alone, waits for the bridge to list the mark,
  then sends the whole plan to it. A new file also lost Figma's
  connection on its first command, after the library's page was made
  and before the file was marked, and the file, holding a library with
  no mark, refused the command sent again: the applier now marks the
  file before it makes the page. Two files with no library both poll as
  "" and the bridge keeps both, so a first push wants the plugin closed
  in every other unmarked file. Button and Badge pushed from the trial
  app: 201 variants made, Figma's pictures 1.17% from the app's (median),
  as the default light library's file is.

## The designer's panel

The plugin's panel is the designer's way in (2026-12-12): Review (Check for changes, Send to developer, Copy review),
then three actions.

- **Sync library** applies a library plan, **Import screen** a screen
  plan, each from a file the designer picks (the developer shared what
  `bin/poetry figma push` or `capture` left) or from the developer's
  bridge: `GET /plans` lists the `<library>.plan.json` and
  `screens/<name>/plan.json` in the bridge's folder, the one marked for
  the file's library chosen first. Both go through the same apply a push
  makes, so a designer's edits stay waiting or kept as on a push. A plan
  of the other kind is refused by name.
- **Export selection** writes the selected frame as `poetry_*` ERB in the
  panel. A Poetry component selected where it is defined (a variant on the
  library page, or its whole set) is read as a copy of it placed with its
  defaults (`readMain` in read.ts: the variant's values, each property's
  default), so it comes out as its helper call, not as the layers it
  draws; a main icon has no color (black there, the text's color in
  code). The writer is the gem's own: `lib/poetry/figma/erb.rb`, built into
  the panel unchanged (`POETRY_ERB_WRITER`, build.mjs), run by Ruby
  compiled to WebAssembly (the main thread has none; the panel does). The
  runtime (`@ruby/3.4-wasm-wasi` 2.10.1's `ruby.wasm`, 16.7 MB, 3 to 5 MB
  as served) comes from jsDelivr the first time (the manifest allows that one
  domain) and is kept by the browser;
  the glue (`@ruby/wasm-wasi`) is bundled. A file holds no plan, so each
  apply leaves on every component what the writer reads of it
  (`erbRecord`: its code hints and each slot's layout, shared plugin data
  `erb`), and the export gathers those and the file's text styles into
  the writer's plan (`erbPlan`, the `selection` command). It finds the
  library's page without turning to it, so the designer stays put. The
  runtime has no standard library, so no JSON: the data goes in as Ruby
  literals, single-quoted (`toRuby`, checked against real Ruby in the
  plugin's tests). The bridge's `erb-selection` command asks a panel for
  its selection's ERB the same way. Tried in the trial file: the
  `/pointer` screen's ERB from the panel was native Ruby's with the full
  plan, byte for byte. Sync and Import's buttons were not clicked in the
  trial; their pieces are the bridge's tested `/plans` and the apply.
- THIRD_PARTY_NOTICES.md lists what the panel bundles and downloads.

## Figma behaviors measured here (2026-11-28, Starter plan)

- `networkAccess.allowedDomains` rejects IP addresses; list `http://localhost:4141`.
- Ruby runs in the plugin's panel (2026-12-12). The plugin's main thread has no WebAssembly; the panel, a
  browser frame, has it. ruby.wasm (the Ruby project's build, MIT:
  `@ruby/3.4-wasm-wasi` and `@ruby/wasm-wasi` 2.10.1, Ruby 3.4.1) ran the
  ERB writer, `lib/poetry/figma/erb.rb` unchanged, in the trial file's
  panel: the checkout fixture's ERB byte for byte, the runtime compiled
  in 33 ms, started in 156 ms, the writer loaded in 70 ms, a render in
  41 ms (4 ms warm). The build without the standard library is 16.7 MB
  (4.9 MB gzipped, 3.1 MB with brotli) and has no `json`: the panel hands
  Ruby its data as literal source (single-quoted strings). With the
  standard library it is 30.6 MB (9.0 MB gzipped). In Node both builds
  wrote the pricing screen's ERB as native Ruby does. The trial's
  scripts and its panel hook were never committed.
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
  designer edited it (then it is kept and reported). It goes before
  anything is built, and each variant kept takes its plan name first: a
  set whose variants differ in their properties is in error ("Component set
  has existing errors"), and Figma then reads none of its properties,
  which building a slot does. A new variant is named before it joins the
  set for the same reason. Until 2026-12-06 Collapsible's old `open=false`
  and `open=true` stayed beside the variants its `state` axis brought, its
  open variant's slot failed partway in every file, and each apply left
  one more half-built `open=true, state=default` (Mira dark held two).
  A variant answers to each name it had before its added axes existed
  (`Library#legacy_names`: `open=true, state=default` was `open=true`), so
  the next axis added renames the old nodes in place; the aliases are
  fixed at capture, so a recompile does not change them. The applier
  matches a variant's own id before its old names (`matchVariants`).
- An instance takes each bound paint at its variable's own alpha, not its
  main's opacity (a success badge at 10% comes out solid); `buildInstance`
  copies the main's opacities back (`matchMainOpacity`).
- In an instance: text properties, slots (`appendChild` into an instance's
  SLOT works on Starter), swaps, a sublayer's visibility, the root's fills,
  strokes and effects, and a text layer's fills can all be overridden. A
  hidden child of a Figma grid still holds its column's width: an absent
  slot is emptied, not hidden. A child set to fill vertically in a grid row
  that hugs collapses the row: a stretched grid item keeps Chrome's height.
  A grid of one row in a box of fixed height fills that row (a
  Questionnaire's actions, `min-h-11`): Chrome stretches it to the box,
  where a row that hugs shrinks to its tallest child in Figma and the
  child goes to the top (its Next button 8 px above where Chrome centres
  it).
- `size()` sets sizing modes only; an instance with a fixed size is resized
  first in `buildInstance`.
- A component built with paths is updated in place, never cleared
  (`updateRoot`, `reconcileChildren`, `update`): each kept layer, matched
  by its name and its place among same-named siblings (a slot by its slot),
  is restyled where it stands; new layers are built, the rest removed, and
  the order is the plan's. Figma keys an instance's overrides to the main's
  layer ids, so a layer made new loses every override a designer set on it
  in every file (a title's color, a hidden description, a slot's content).
  Measured on the pricing screen: in place keeps them all through a change
  to Card's padding, title style and layers; a fresh rebuild loses them.
  `--fresh` clears and builds from nothing, as before, as an escape hatch.
- Whatever an update sets must also be reset when the plan drops it: text
  case, decoration and the `property` plugin data are set every time, and
  a text that filled its row and no longer does lets go of FILL first. A
  frame's corners are set even when the plan has no radius (square), and a
  field the plan no longer binds (radius, gap, padding, size) lets go of its
  variable first (`release`): a library applied over another theme's kept
  the old theme's rounded corners on every square button.
- A kept text bound to a TEXT property is left to the property: setting its
  characters rewrites the default every variant of the set shares (the last
  variant updated won, and Field's other variants showed its description).
  `ensureProperty` sets the default back to the plan's when they differ.
- Setting a text's `textCase` at all, even to the value its style already
  has, unlinks the text from its style (measured; `textDecoration` set to
  the same value does not). Compare before setting either. The first
  library run in place set it unconditionally and left 847 of 850 texts
  unlinked with no visible difference: count linked texts after any
  change to `styleText`, since parity cannot see it.
- A kept grid's children still sit in their old cells, and Figma refuses a
  row or column count that would delete an occupied one: the counts are
  set where they can be, and `placeGrid` (which parks every child in a
  spare row, resets spans, then places them) sets the plan's counts last.
  Switching the grid out of GRID and back to free the cells loses its
  columns.
- Slots survive a fresh rebuild too (`clear` sets them aside, `buildFrame`
  reuses them, `dropUnusedSlots` removes the rest).
- After a rebuild the applier removes TEXT, BOOLEAN and INSTANCE_SWAP
  properties the plan no longer has.
- A text bound to a TEXT property has one decoration across its whole set:
  underlining it in one variant underlines it in every variant (measured,
  with `textDecoration` and with a range alike). Link's underline axis
  cannot show per variant; the set's default variant decides
  (`ctx.atDefault`), so the result no longer depends on which variant was
  applied last.
- Figma draws no tabular figures (the plugin API reads OpenType features
  but cannot set them): each digit of a run set in `tabular-nums` is made
  as wide as Chrome draws it with letter spacing (the walker's `figures`
  measures how much wider, per font; `figure_spacing` gives half after the
  character before and half after the digit, all after a digit that
  starts the text), and the line keeps Chrome's width
  (Citation's number), auto-resize NONE at its own line height (Chrome's
  run height is the glyphs' box, shorter, and rows shrank when it was
  used). Figma wraps a line its box cannot hold even so, a word too, and
  draws the rest below (measured 2026-12-10: Date Field's "dd" at
  Chrome's 17.39 was "d" in the field and "d" under it; Typeset's
  header "Cont" over "rol"). The plugin keeps Chrome's width unless the
  line wraps there, and then gives it the least width that holds it, to
  a hundredth (`oneLineWidth`; "Control", 56.36 in Chrome, holds from
  56.375). Figma's natural width, rounded up to a whole pixel, pushed
  Date Field's "/ yyyy" most of a pixel right (2026-12-11). Whether a text wraps at a width is read by resizing it
  in NONE and switching to HEIGHT: within HEIGHT a second resize leaves
  the height as it was set (a 40 px "Control" read one line).
- A box declared to fit its content (`w-fit`, or `max-content` /
  `min-content`) hugs under a block, a column that stretches its items and
  in a grid cell (`FITTED` in `sizing`). CSS stretches only a box whose
  width is auto; the compiler took `fit-content` for no width at all and
  stretched it, so every closed Select's trigger filled its 448px column
  where Chrome draws it 80px wide (vega·dark 5.8% to 0.5%). Light files
  hid it: a pale border on white barely counts as differing. Tabs' list,
  Field Separator's label and the date and time fields' groups were the
  same bug (vega·dark Tabs 11.9% to 2.5%).
- A single line whose box hugs it takes its alignment from where its
  parent sets the box, not from its CSS `text-align` (`hugging_align`). In
  Chrome such a box has no room to align in; Figma widens it to the next
  whole pixel, so the letters must sit on the side the parent sets the box
  against. A button that hugs its label starts it at its padding: left (a
  centred label started up to half a pixel right of Chrome's and every
  letter's edge differed; Mira's default-size buttons 9.1% to 4.0% from
  Chrome). A calendar's day is centred in its cell: centred. A Button
  instance stretched wider than it hugs (down a vertical toolbar, a
  full-width button) centres its label's box, but its main hugs and sets
  the label left: the instance carries `align` (`stretched_align`, both
  compilers) and the applier sets it on the hugging lines directly under
  its root (`alignLines`), or puts the main's back where the plan has
  none (setting them left made the vertical toolbar worse). Pinning
  the label to Chrome's width would also fix the button's width, but the
  label would stop growing when a designer edits it.
- That width is left as it is (2026-12-08). Figma's hugging label is its
  width rounded up (72.14 to 73), Chrome paints the button's fractional
  width on the CSS pixel (106.14 at 106), so a hugging button whose label
  ends in a fraction under a half is drawn a pixel wider: Mira's filled
  Buttons, 36 of 45 such labels two device pixels wider, none of 14 with
  a half or more. Measured in every file (a one-off script, not
  kept), 56 to 93 pictures have Figma's right edge 1 to 4 device pixels
  further right (Sera 11 to 13), mostly Buttons, then closed Sheet and
  Drawer triggers, date and time fields, Bubble, Stat, Breadcrumb; were
  every pixel at those edges right, a file's median would drop 0 to 0.17
  (Mira dark 2.93 to 2.76, light files under 0.02). Light files hide it,
  a pale border on white within the score's 32 levels: default dark's
  closed overlays, 0.25 worse since 12-05 when their outline triggers'
  opacity was set right, are this, not a drift. Each fix costs more: a cap
  on the button's width or a fixed label stops it growing with its label,
  and trimming the instance's padding reads as a code change on the way
  back.
- A row of hugging texts adds the same rounding up as it goes: Breadcrumb
  (Lyra 7.8%, Nova 10.2%) matches Chrome down the page to 0.2 device
  pixels, and each crumb sits further right ("Home" 33.47 drawn 34, the
  last crumb 1.19 CSS px on). Chrome also paints each chevron on the CSS
  pixel (39.47 at 39) where Figma's lands on the next (40), two device
  pixels apart. Left as the buttons are (2026-12-09). The icon strokes'
  +0.1 in Lyra's is this too: the thinner stroke, Chrome's weight, sits
  two device pixels off and differs a little more than the heavy one.
- Chrome draws light text on a dark fill heavier than Figma does, with or
  without `-webkit-font-smoothing: antialiased` on the capture page
  (measured on Mira's filled buttons, about 20% either way). Smoothing
  thins dark text on light (an outline button 3.9% to 1.0%) but left the
  median where it was, so the capture page keeps Chrome's default.
- Still the library's long tail: Field's setting variant shows another
  variant's description (a set's TEXT property has one default), Tag
  Group's tags wrap (their texts are a nested component's, rounded up to
  whole pixels), and Data Table and Pagination hold nested components
  whose content the library compiler carried only partly: a nested
  instance now takes its field's value or placeholder and its leading icon
  (swap and boolean) from its component's code hints (`nested_content`),
  and its trailing one: the capture fills `trailing` as it does `leading`,
  each mark naming its slot, which tells the two apart in their shared
  `icon` part (`slot_icon`, roles `icon:<part>:<slot>`), and an icon goes to
  the slot on its side of the text (`sided_icon`). An icon form holding
  text (a pager's page number) is carried too: the capture gives each
  icon-only variant the text form's label, hidden, with a "Text" boolean,
  and its icon an "Icon" boolean on by default (`give_icon_forms_text`); a
  page or nested instance holding text and no icon turns Text on, Icon off.
  The label is the one of the text form most like the variant (a ghost page
  number takes a ghost button's dark text, not the primary one's white),
  and a TEXT records its `toggle` as a frame does (`styleText`): until
  2026-12-01 only frames did, so the label was never bound to Text and
  every page number stayed hidden, though Pagination measured better for
  losing its icons.
- An icon a nested instance swaps in (a sort button's arrows) goes into the
  plan's icons (`swapped_icon`): an icon no variant draws itself was never
  in the file, so the swap failed and the slot kept its default, a gear.
  Seven swaps in the default library (Data Table, Composer, Number Field,
  Tooltip, Sidebar), more in themes with other icon sets (Pagination,
  Calendar, Carousel in nova, rhea and lyra). A variant's hash covers only
  its plan, so a fix in the applier, or an icon that was missing, reaches
  an unchanged variant only when it is marked stale or --force is used.
- A table's caption is written first and drawn below its rows: a block's
  gaps are measured in drawn order, as its children are stacked (they
  were measured in written order, so the caption's spacer was lost).
  Chrome's sheet gives it `text-align: -webkit-center` (now CENTER). A
  first or last child's margin that stays inside its box becomes a spacer
  at the stack's end (`edge_margins`, `add_edge_spacers`): the caption's
  `mb-4` within the table's border. A margin that collapses through its
  box measures nothing there. In the default library it reached Table,
  Data Table and Trace. An inline box (`inline-flex`, `inline-block`,
  `inline-grid`) first or last in a block sits on a line whose strut can
  reach past it, so all the space Chrome measured there counts, not only
  its margin (`on_line?`): Nova's Breadcrumb trigger, 20.28 px of 12.8 px
  text on a 20 px line of 14 px text, is drawn a pixel down, and Mira's
  Collapsible trigger 1.75 px down its heading. A table cell set middle or
  bottom places its box by that instead (a Data Table's sort button).
  2026-12-06: Mira's closed Collapsible 4.50 to 1.68% (dark) and 4.27 to
  1.45% (light), Nova's Breadcrumb 10.51 to 9.97%; no other file's plan
  changed.
- A component inside another shows its own content beyond its properties
  (Data Table's pager: Previous 1 2 3 Next, 2 current, where Pagination's
  main shows 1 … 3 4 5 … 10). The compiler keeps every component it has
  compiled (`Compiler#main`, leaves first), compiles the nested element as
  its component's own variant (`as_own`, which leaves the outer variant's
  state, sizes and text styles alone), and lays it over the main
  (`Overrides.between`): an instance's `at` lists layers by their place in
  the main (child indexes) and name, hidden, a component held there set
  (props, texts, toggles, swaps), a text's characters or fills (Data
  Table's typed filter value against Input's placeholder color). The
  alignment makes the fewest changes, so the current page lands on the
  main's current page and only numbers change. A text a property carries
  matches by its property and is never hidden (hidden, it would hide what
  a designer types into the property: Field's empty placeholder), an icon
  matches by type (a swap renames it), and a bare icon matches the main's
  box around one. Content the main has no layer for gives nil: the plain
  instance, and a warning ("draws content its main has no layer for":
  Date Picker's input group). The applier sets `at` on a new instance and
  on one rebuilt in place (`applyAt`), first putting back from the main
  what the last build changed (kept in the instance's `at` plugin data).
  Screens use it too: where a component draws content outside its
  properties that its main has layers for, the page places an instance
  with `at` instead of layers (a host app's pager on all three pages; their
  tables, with more rows than Table's main, and the avatar in the account
  menu's trigger stay layers). A held component also takes the page's
  `textLooks` and `textFills` (that pager's labels in bold capitals).
  An instance on a page also takes the page's corner radius where it differs
  from its main's (a host app's status badges are pills on a page, square in
  its theme, whose radius is zero), with the fills, strokes and shadow it
  already took.
  An image where a main draws an icon (a host app's account menu: an icon
  Button holding an avatar `<img>`) fills the icon's box as an override, at
  the page's size and corners, its icon hidden by place (`name` null: a swap
  renames it). The image takes the box's own size (16 px where Chrome draws
  24): Figma keeps an instance's layer at its main's size. Measured on the
  account menu's trigger: `resize` is ignored even with FIXED sizing, a
  minimum size is ignored, and padding came out erratic (12 px a side gave
  40 px, 4 px gave 16). Making Button's icon box FIXED in its main does not
  help either (tried in that app's file, 2026-12-02: a lone instance's box
  and the held trigger's both stayed 16 px after `resize(24, 24)`). A screen counts an image as content its instance must carry,
  and a held component (a menu's trigger) passes its `at` on. With it the
  account menu became an instance: that app's pages keep nothing as layers.
- Figma draws a shadow's spread (a focus ring: a 3 px spread, no blur) only
  on a frame that clips its content and has a fill: measured on the
  Popover's focused input, neither alone draws it. A frame with a spread
  shadow clips, and takes a 1% white fill if it has none; the library's
  median went from 3.27% to 2.39%.
- A variant the applier removes stays alive as a component with no parent
  (not marked removed), and instances elsewhere keep drawing it: Field held
  Checkbox's and Switch's variants from before their checked axis and read as
  edited. A variant holding an instance of a parentless component is rebuilt,
  with a warning, whatever else it holds (`holdsRemoved`).
- Redrawing an icon component (its children removed and drawn again from a
  new svg) drops every color its instances were given, since those
  overrides are keyed to the old shapes' ids: every icon-only Button's icon
  went black when a capture mark in the svg changed its hash (2026-11-30).
  The walker strips the capture's marks from svg markup; the applier keeps
  an icon whose new svg draws the same shapes (`drawing`), and marks every
  variant drawing an icon it does redraw as stale, to be rebuilt
  (`markUsersStale`). The mark lives on the variant, not in the apply: the
  `--code` route applies the icons in one call and each component in its
  own, so a set of icons redrawn in this apply was empty by the time a
  component's call ran, and nothing was rebuilt (2026-12-01).
- A screen's plan uses the library's icons as they are drawn and only adds
  the ones the file lacks, as it does variables and text styles. A page
  draws an icon at its own size (a host app's page drew its check at
  16px, the library at 14px); redrawing it on every screens apply turned
  every check and chevron in that app's library black, and the 12px chevron
  shrank Select's. A screen instance is resized from the library's drawing.
- Figma reloads a development plugin's code only when the plugin is launched;
  send the applier with `--code` to iterate without a relaunch.
- The plugin runs in every tab it is launched in, at once, and keeps working
  with Figma hidden or behind other windows (2026-12-05): Sera light applied
  in 145 s and exported 494 pictures in 21 s that way, every one the same as
  in front. So the plugin stays open in every file and each send names its
  file (`send --file vega·dark`, or `POETRY_FIGMA_FILE`): changing tabs means
  bringing Figma to the front to click its menus, which a round of 19 files
  did 19 times. A send that names no file is refused while the plugin is open
  in more than one; `--file ""` is the file with no library.
  - Figma holds six connections to the bridge at most (Chromium's limit for
    one host), shared by every plugin; with 19 files each holding a poll, ten
    one-line commands took over ten minutes. While a file has work, the bridge
    answers the others' polls at once with a wait (`BACK_OFF`).
  - A tab behind the others loses Figma's link to its servers after a while:
    a PNG export there fails after 10 s ("Unable to establish connection to
    Figma"), unhidden or not, and the link came back within minutes. An SVG
    export waits for it instead, so `send` makes one wait, then sends again.
  - A plugin can stop by itself in a tab behind the others (two of 19 in an
    hour, one during an apply). `send` stops at once when the file it names
    is no longer open; opening the plugin there again means Figma in front.
  - A plugin's window reports `document.visibilityState` "hidden" in every
    tab while Figma is behind another app's window, so which tab is in front
    cannot be told from it.
  - `figma.loadAllPagesAsync()` never settles in a hidden tab while one of
    the file's pages is not loaded yet, but `page.loadAsync()` on each page
    takes milliseconds there, so the plugin loads each page itself
    (`loadPages`). Before that, 17 files' applies stopped at their first step
    for over an hour and their plugins answered nothing. Rebuilding the
    plugin reloaded it in every tab, Figma still hidden, which freed them.
  - Chromium throttles timers in hidden tabs too: after five minutes hidden,
    a chain of timers runs six links at once and then one a minute (eight
    links took 117 s). Figma run with Chromium's switches has no such limit
    (eight links in 12 ms, hidden for six minutes):
    `open -a Figma --args --disable-background-timer-throttling
    --disable-renderer-backgrounding --disable-backgrounding-occluded-windows
    --disable-features=IntensiveWakeUpThrottling`. Figma reopens its tabs;
    the plugin then has to be opened in each again.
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

A change to the compiler needs no new pictures: Chrome's change only when a
component or the theme does. `capture.rb` saves what Chrome read
(`facts.json`) and the components as Chrome settled them (`capture.json`,
the variants a state never showed already dropped); `--recompile`, with
the same options, builds the plan again from those in seconds and leaves
`chrome/*.png` alone. `parity --cache rows.json` keeps the row of any
picture pair whose bytes have not changed, so a round compares again only
what it changed (decoding is the slow part: about 3 minutes for a whole
library). Measured 2026-12-02 on default light: a full capture took 399 s,
a recompile 2 s with a byte-identical plan, and a second Chrome reading
gave the same plan as the night before. The capture serves its pages from
files, with no charset, so the preview layout declares its own (`<meta
charset>`): until 2026-12-06 Chrome read them as Latin-1 and eight
components carried garbled text into every file (a placeholder's ellipsis
as three letters, a Sensitive Input's dots; Sensitive Input 11.08 to
2.26% in default dark).

Toast's capture failed now and then (NodeNotFoundError: Chrome lost its
nodes), and every time with three captures at once: a toast dismisses
itself after five seconds, mid-read on a busy machine, and a plan with no
Toast would remove it from the file. Under capture every toast stays
until closed (`PoetryFigmaToastStays`); its duration draws nothing. Check
a capture's "with errors:" line before applying its plan.

A component's content block put straight into its root (Table's sections
into its `<table>`, Typeset's prose, Fieldset's field group, Input Group's
addons and control, Aspect Ratio's child) becomes a Content slot on a
component with no style axes: the capture marks where the block lands with
a `pf-content` comment on each side (`PoetryFigmaContentMark`), the walker
gives the elements between them `data-figma-content`, the library records
the slot (`root_content`, with the parts it held) and the compiler gathers
those elements, with the spacers between them, into a frame that is the
slot (`wrap_content`; a component's top layer cannot be one). The root's
own markup stays outside (Fieldset's legend and hint). A page captured
without the marks fills the slot with the root's children of those parts
(all of them when the content had no named parts), as one frame laid out
as the page lays them out: as loose children they took the main's gap,
and a host app's 50-row tables lost the half pixel between header and body
(every row 1 px high at 2x, the pages 1.2 to 1.5 points worse). Re-parsing the block
to mark its elements was tried first and is wrong: an HTML5 fragment
drops a table's sections, which are not allowed loose, and Data Table's
table came out as its caption alone; comments change nothing (a capture
with the marks stripped gave a byte-identical plan).

Figma has no negative margin. Children that bleed past a stack's content box
across it (Data Table's sort buttons, -ml-3 in an 8 px padded header cell)
take the padding on that side as far as it gives (`bleed_into_padding`,
its spacing variable dropped); what it cannot give puts the one child of a
fixed box (a table cell) where Chrome drew it, out of auto layout
(`place_bleeding`). A box that hugs keeps the rest of the bleed (Carousel's
track, Sources' trigger). A child with no padding or border on a side,
whose own children all bleed past it alike there, reaches as far as they
do (`reach`): Code Block's lines, `-mx-3`, bleed through the code grid
into the padding of the `pre` around it, and that padding gives way.
A flex row's first or last child with a negative margin on its outer side
does the same at that end (`row_ends`, 2026-12-09): Tag Group's remove
button, `-mr-0.5`, had made every tag 2 px wider than Chrome's, and its
three tags wrapped onto a second line in all 19 files (the picture 152 px
tall for 96, failing the size check). They also needed `room_to_round`: Chrome sized
the group to its tags exactly, and Figma draws each hugging text a whole
pixel wide (0.16 px more in all), so a wrapping row Chrome laid on one line
with less slack than that widens by it, with each box it fills up to the
first fixed one (214.84 to 215; the export is 430 px either way). Only Tag
Group has such a row. Rebuilt in all 19 files, no conflicts: its picture
is Chrome's size again in 17 (1.83% light, 2.89% dark). Sera's two still
wrapped for another reason: the tags' texts are drawn with 0.6 px of letter
spacing their `text-xs/medium` style took from another text.
A stack's first or last child does the same down the column
(`column_ends`, 2026-12-10, for flex columns, one-column grids and blocks):
Nova's dialog footer, `-mb-4`, its tint reaching the bottom edge, had kept
the dialog's 16 px padding below it, and Dialog and Alert Dialog were 16 px
taller than Chrome's (a picture of another size fails the size check;
its pixels are compared only where the two overlap). Rebuilt in all 19
files, no conflicts: those six pictures are Chrome's size, their scores
within 0.03, because the overlap had not changed. Most of what was left in
them (66 to 75%) was the footer's `-mx-4`: the footer 32 px narrower, its
right-aligned buttons 16 px left of Chrome's. So a stack's first or last
child stretched past the content box on its sides, alone, takes the side
padding too (`hold_in`), and the children on the other side of it are
gathered into a frame the compiler makes, named `inset`, its padding what
was given, with that padding's spacing variables (`inset_frame`; a spacer
between them and the held child stays outside). A separator bleeding
mid-list (the menus' `-mx-1`) holds nothing in. Only Nova's dialogs reach
it: in both files their 6 pictures went from 5.0-8.1% to 2.8-3.9%, none
worse. The closed Sidebar's group label, slid up out
of sight (`-mt-8`, opacity 0), takes the group's 8 px top padding and 24 px
more it cannot give; that Sidebar is off-canvas but for a sliver, 0.01
worse in 14 files.

A text style is named by its classes: size, weight, then its leading and
its tracking when it has them (`text-xs/medium/tracking-widest`; the
tracking step from the spacing over the size, `tracking-[0.6px]` off the
scale), and the reverse writer gives each part back as a class. Named by
size, weight and leading alone, a style took the first text's spacing for
every text it named (`@text_styles[name] ||=`): in every file the menus'
and Command's shortcuts, `tracking-widest`, were drawn with none, and in
Sera's two 55 texts in 19 components with another's (its tags 0.6 px a
letter wider, so they wrapped; Marker, Timeline, Progress, Meter, Tabs).
About 370 texts in all (a one-off probe recorded
them from a recompile). A spaced style is renamed, so its variants
rebuild even where the spacing was right (Sera's 240 Buttons, which did
not move), and a style no text names any more stayed in the file, unused
(below).
Trial in Sera light (2026-12-09): Tag Group Chrome's size again (1.83%),
19 pictures better by 34.9 points (Marker 8.83 to 1.42, Breadcrumb 13.36
to 6.97, Progress 6.17 to 2.48), Marker's separator 0.03 worse, the
median 1.01 to 0.91. Rolled out to the other 18 the same day, no
conflicts: 77 pictures better in all 19, Sera dark's median 1.38 to 1.35,
Tag Group Chrome's size in every file, Sera dark's Marker separator 0.06
worse.

By 2026-12-11 those unused styles were 13 of 57 in default light and 27
of 58 in Sera light. A library's apply now deletes a style Poetry made
(it carries Poetry's id) that its plan no longer names, once no layer in
the file uses it (`removeLeftoverStyles`, `leftoverStyle` in
styles.ts). A designer's own style carries no id and
is never deleted, nor is an old Poetry style a layer still uses (a
screen drawn with an older plan). Applied to all 19 the same day: 111
styles deleted, none the plans name.

Capitals carry their case in their style (`…/uppercase`, `textCase` in
the plan; 2026-12-11), which the reverse
writer gives back as `uppercase`. Figma unlinks a text from its style
when its case is set (`styleText`), so 353 of the 881 texts in each Sera
file were drawn with their style's values and linked to none, and their
16 styles stood unused; no other theme sets a case. A text linked to a
style that has the case is left alone. In Sera light: 334 capitals
linked, 13 linked but for the one character a spacing range sits on
(`trim_hug`, tabular figures), and 6 not at all: single tabular digits,
their spacing over the whole text. Fieldset 2.65 to 1.82, and Context
Menu 1.24 to 1.27: its "BACK", linked in parts, Figma draws with "CK"
about a device pixel off at the same width (a forced rebuild of the
same plan measured 1.27 again); Data Table 0.02 better; the median
stays 0.86. Sera dark the same: 16 styles deleted, Fieldset 3.65 to 2.96,
Data Table 1.02 to 1.00, Context Menu 1.92 to 1.94, the median 1.30.

Monospace text (`font-mono`, `ui-monospace` first in its stack) is drawn
in Menlo (`MONO`, 2026-12-10) and its style is named with
`font-mono` last (`text-sm/regular/leading-relaxed/font-mono`), which the
reverse writer gives back as a class. Chrome draws `ui-monospace` in SF
Mono on a Mac, which Figma cannot load; Menlo, third in the stack and on
every Mac, is as wide a character (8.43 px at 14 px), so a line keeps
Chrome's length, and only the glyphs differ a little. Designers without
Menlo see a missing font. The plugin draws each style in its own family,
at the style nearest its weight as CSS matches one (`nearestStyle`: Menlo
has Regular and Bold alone, so Questionnaire's 500 is drawn Regular); a
family it lacks is drawn in Inter. Every style had been Inter, so Code
Block's code was proportional. Under `white-space: pre` the walker keeps
every space as written, and a run of spaces alone (a code line's indent,
the space between two tokens) where Chrome drew it; it had collapsed and
trimmed them, so each code line was a row of token layers with one gap,
its indent gone, some spaces doubled and some lost (`status: "settled"`).
A block under `pre` whose inline elements hold text is now one text
(`inline_run?`, `preserved?`), a range for each token's color. The
readings changed, not Chrome's pictures: a capture of only the components
that draw monospace text (Code Block, Markdown, Questionnaire, Trace,
Typeset) writes a facts.json of those alone, so it went to a folder of
its own and was merged into each file's readings
(by a one-off script). Clipboard Text's value, an
input in `font-mono`, moved to Menlo with them. With the glyphs right,
Code Block's lines showed 12 px right of Chrome's (the `pre`'s padding
kept under their bleed, see `reach`), worse than before (6.53 to 6.99%)
until that was fixed too. Trial in default light: Code Block 6.53 and
6.75% to 2.06 and 2.33, Clipboard Text 5.31 and 4.69 to 1.80 and 0.99,
Markdown 3.41 to 2.88, Trace 1.85 to 1.32, Typeset 2.43 to 2.37, none
worse, no Inter style rewritten; three Inter styles only monospace text
named stay in the file, unused. In all 19 files, no conflicts: Code
Block 6.01-6.77% to 1.92-2.45, Clipboard Text 2.97-6.91 to 0.32-4.21,
Markdown about half a point better, Trace 0.34-0.54, Typeset 0.06-0.07;
Questionnaire, whose 500 weight Menlo lacks, moved 0.01 either way.

A paragraph's runs keep their look within its one text (Typeset and
Markdown, 2026-12-10): a line under or through a run is drawn
on it, with its color, offset and thickness (`decoration`, a range's
`decoration` and `underline`; an element's line reaches all it holds, a
link's code too), and an italic run has a style of its own, named with
`italic` last, drawn in the family's nearest italic (`nearestStyle`).
Links in a paragraph had no underline, `del` no line, `em` no slant. An
inline box's margin, border and padding (inline code's `0.3em`) stand
between its text and the text beside it, and Figma's text has no boxes:
they are letter spacing after the character before the box and after its
last character (`box_spacing`; "Space only", no grey chip behind it,
which the score barely sees). Without it every word after inline code
sat left of Chrome's, and Markdown's paragraph broke at another word. A
list item's bullet or number, drawn by CSS outside the item with no
element, is read by the walker (`marker`: its text, the `::marker` look,
and its box, a number's ending at the item's border edge, a bullet's
starting two-thirds of its font's ascent and 8 px before it, as Chrome
lays one out) and drawn as a text out of auto layout in the list, named
`::marker`, which the reverse writer leaves to the list's CSS. What stays:
a table's figures (Chrome's tabular, Figma's proportional, a fifth of
what Markdown and Typeset differ by), and glyph drawing. In all 19
files, no conflicts: Markdown 2.79-3.43% to 2.18-2.89, Typeset 2.37-2.86
to 2.07-2.56, and Citation, in the two files where it moved (default
light and a host app's light library), focus 15.85 to 10.74 and 11.69 to 7.85, default
and hover 6.28 to 5.99. Date Field and Date Time Field lost 0.22 to 0.60
in 15 files: their "dd" no longer wraps, but at Figma's width, wider than
Chrome's, it pushes "/ yyyy" about a pixel right.

A line under a text can come from the element around it (2026-12-11): a link Button sets `hover:underline` on
the button, and its label is a span of its own, computed `none`. CSS
carries a line to the in-flow content of the box that sets it, not into
an inline block or a box out of the flow, and so does the compiler
(`decorator`, passed down as the context's `decorator`). And Figma gives
a text bound to a TEXT property one decoration across its set (set in
one variant, it is set in every one), which the plugin lets the default
variant decide: Link's underline, always or on hover, was never drawn.
Where a property's texts differ in their underline across a set, none
keeps it (`lined` says it had one, for a screen's instance), and each
underlined one has its line as a layer of its own, `::underline`
(`underline_layers`, run on each set by `script/library/compile.rb`):
the baseline (the text's box top plus Inter's ascent, rounded as Chrome
rounds it) plus the offset, the text's width, pinned to stretch with
its parent when a designer edits the label. Its x is where Figma lays
the row out (`laid_x`: a hidden icon takes no room there), and the
plugin sets it again once its parent has its size (`afterSizing`): a
frame is styled at Chrome's size and comes to hug only after its
children, and the line, stretching with it, lost the width of the icons
a Button hides. The line shows with its text and is bound to the same
boolean: an icon-only link Button hides its label, and the rollout drew
its line under the icon (0.08 to 0.73 worse on hover in 11 files until
fixed). The reverse writer leaves `::underline` to the text's
CSS. In default light: Link's four underlined pictures 10.72-10.82% to
6.55-6.78, the link Button on hover 1.65 to 3.48 points better, Hover
Card on hover 4.03 to 3.53; with the least width, Date Field 1.21 and
0.64 to 0.61 and 0.04, Date Time Field 4.02 and 3.36 to 3.58 and 2.91;
13 pictures better, none worse.

Questionnaire, studied on 2026-12-11: about 10.8k device pixels differ in
each picture. About two-thirds is glyph drawing, and the A/B badges are
SF Mono Medium in Chrome but Menlo in Figma; neither can be fixed. Two
fixes came out of it ("Input text 1 px low" and "Tabular
figures as spacing").

- Chrome draws a single-line input's text lower than Figma's centred
  line. It centres the line in the content box and the glyphs in the
  line, keeps the fractions, and draws the baseline on the CSS pixel,
  rounding half up, as it draws a box's edge. Inter 14 on 20, the box on
  a whole pixel: the baseline at 23.5 is drawn at 24, 0.91 under Figma's.
  The input's text box is taller by twice the difference, with its text
  at the bottom (`input_drop`; `minHeight` and `alignVertical` in the
  plan), so the input's padding and its variables are untouched.
- On a half pixel the box's edge rounds a half down and the baseline
  lands whole, where Figma sets it. The first rollout lowered every input
  a whole pixel, and Lyra's Questionnaire and Popover, their inputs at
  79.5 and 217.5, came out 0.2 to 0.3 worse; the drop is now worked out
  from the rounding. A Field nested in a Fieldset keeps the drop its own
  capture gave it (an instance cannot take another text box), so
  Fieldset is 0.5 better to 0.65 worse by where its Fields land.
- It applies only where the box holds the whole line, so it leaves
  Command's 16 px box for a 20 px line (Chrome's text half a pixel
  lower) and Combobox's 11 px box (no offset) alone. It also applies
  only in Inter (Clipboard Text's command, in SF Mono, was 2.4 points
  worse when lowered).
- The tabular "1" in "Question 1 of 3" is 2.24 px wider than Inter's own
  "1", which had moved " of 3" 2 px left of Chrome's.

In default light: Input 2.68 to 0.81, Autocomplete 2.83 to 0.87, Search
Field 1.20 to 0.33, Questionnaire 1.87 to 1.51, Stat 6.23 to 3.87,
Markdown 2.25 to 1.99, Popover, Fieldset and Input Group about 0.35
better. Trace was 0.02 worse: its "0.4s" now has Chrome's gaps between
glyphs, but the whole run was already half a CSS pixel right of Chrome's.

That half pixel is Figma's rounding (looked into on
2026-12-11). Figma rounds a text that hugs its width
up to a whole pixel and pushes what follows it in its row by the rest:
"Ran git status --short", 142.25 px in Chrome, is 143 in Figma.

- Spacing after a text's last character does not count toward its width
  (measured: -1.3 px left it at 143).
- Spacing before the last character does count: -0.25 makes it 142,
  since Figma's own width of it is 142.203.
- So where Chrome's width is less than half a pixel past a whole one,
  `hug_widths` draws the character before the last that much closer,
  plus `HUG_MARGIN` (0.06). The text still hugs and grows when edited.
- It skips a Button's label (left as it is, by decision), a row spread
  end to end, and a row that wraps:
  Meter's value is not placed by its label's width, and only the label
  moved.
- It does not take where Figma's own width runs past Chrome's by more
  than the margin: Navigation Menu's "Products" and Calendar's "2026".

In default light: Dropdown Menu 2.79 to 2.22, Breadcrumb 10.01 to 9.92,
Context Menu 1.72 to 1.65. Trace is 0.02 worse again (1.34 to 1.36):
its "0.4s" sits 1 device px left of Chrome's where it was 1 px right,
because a leading tabular figure cannot take the half of its spacing
that falls before it (rolled out as is).

The same trial found Meter's and Progress's value drawn against their
label (x 102 and 132), 317 and 288 px left of Chrome's. An auto margin
(`ml-auto`) in a wrapping row takes its line's spare room, and spacers
cannot hold it: they wrap with the layers they stand between. Figma
spreads each line of a wrapping row apart (SPACE_BETWEEN), with a lone
layer at the line's start. Where that puts every layer where Chrome
does, and some line is spread wider than the gap, `justified_lines`
spreads the row. In default light: Meter 2.26 to 1.03, Progress 2.54 to
1.29. With everything from the lines round on, 39 pictures are better
and Trace (1.32 to 1.36) is worse.

In all 19 files, against the pictures from before the round (with the
two fixes above, 2026-12-11): 739 pictures
better, 54 worse. Link's underlined pictures 10.65-13.04% to 6.49-8.98,
Input 2.41-5.04 to 0.72-3.59, Autocomplete 1.6 to 2.2 points better,
Stat 6.23-6.41 to 3.87-4.04, a link Button's underlined pictures 1.4 to
3.5 better, Meter and Progress about a point each. Worse: Trace by 0.03
to 0.05 in 17 files (above), Fieldset in Lyra and Sera by 0.49 to 0.65
(its nested Fields), and, not yet studied, Lyra's open Popover by 0.16
(the fixes took back half) and Sera's pressed Sources by 0.25 to 0.31;
the rest by 0.04 or less. Each file's median is 0.86% (Sera light) to
1.75% (Mira dark).

A box that clips is a window onto what it holds: one scrolled keeps its
height (`scrolled`; the walker notes `scroll` only when a box is scrolled
away from its start), and so does one that holds more than it shows,
unscrolled (`overflowing?`, 2026-12-10): a clipping box whose children's
margin boxes run past its content box. Command's list, `max-h-72`, holds
taller items in Sera, Luma and Maia, and Chrome cuts the last one through;
hugging, it showed the whole list, the picture 9 to 29 px taller, failing
the size check. Margin boxes, so a footer bleeding into its padding (Nova's dialog,
`-mb-4`) runs past nothing: that dialog is 16 px taller for the bleed it
loses, which is another fault. Scroll Area's viewport, under a root that
already clips, became the window it is in Chrome. In all 19 files Command's
12 pictures in those six came to Chrome's size and 28 pictures got better,
none worse.

A background clipped to the padding box (`bg-clip-padding` under a
transparent border: the filled buttons of every theme but default) stops
at the border in Chrome; Figma fills under its stroke, so a 20 px button
lost a 1 px ring all round (mira's icon buttons 20 to 30% off). The walker
reads `backgroundClip`; the compiler draws such a fill as an absolute
"background" layer inset by the border, with the border's inner corners,
stretched with the box (`inset_background`). A frame with a spread ring
keeps a 1% fill for it (a focus ring disappeared without), and that 1%
placeholder is never itself inset (a ghost button's focus state came out
2% white, up to 0.8 points worse). Tried first:
an outside stroke on a frame shrunk by the border, which Figma leaves out
of the export (36 px for 40). An icon instance resized smaller than its
master keeps its stroke weight, which Chrome scales with the svg: a 12 px
icon from a 16 px master drew strokes a third too heavy, Mira's 10 px
from 14 px about 40%. First measured on one picture where other faults
dominated (29.81 to 29.06%) and left; measured again on 2026-12-08, 84
to 219 icons a file are drawn so, nearly all in Buttons, and each
shape's stroke weight is now set from its master's times the scale
(`scaleStrokes`, in a build and in an update alike, so applying again
gives the same). The plan does not change, so the variants holding such
icons were marked stale (by a one-off script). In all
19 files 810 pictures better, the medians 0.10 to 1.13 lower (Mira light
2.60 to 1.47, Mira dark 2.94 to 1.88, Nova dark 2.33 to 1.70), Lyra's
Breadcrumb 0.1 worse. Select was held back: rebuilt today its trigger, a
slot that hugs a value set to fill, comes out 6 px narrow (Mira light's
has been so since at least 12-01; Mira dark's since this rebuild).

That trigger is `w-fit` and `justify-between`: it hugs what it spreads
apart. Chrome has no room to spread it and packs it with its gap; Figma
spreads with no gap at all (its "Auto" spacing, which its own panel
refuses on a hugging axis), so the chevron sat against the value. A box
that hugs along its main axis is packed instead (`packed`), which Chrome
draws the same, and the value, set to fill, still carries the chevron to
the end of a trigger a designer widens. Lyra's trigger only looked right
because its value kept a stale width 6 px wider than its plan; a rebuild
resizes every frame to its plan, so it would have narrowed too. Only
Select's trigger is such a box (4 or 5 variants a file). In all 19 files
22 pictures better and none worse: Mira dark's closed Select back to
0.72% (from 1.23), its chevron's strokes scaled, Mira light's 0.52 to
0.39; every trigger read back at its plan's width, its chevron 6 px
from its value.

A text bound to a TEXT property shows the property's one default in every
variant; a visible text Chrome drew with other characters is left unbound
(`unbind_other_texts`: an open drawer's Submit, bound by its part's name
to the trigger's Label, showed "Open drawer" once a rebuild set it). A text the
plan no longer binds is built afresh (`compatible`): released in place, its
capitals set again unlinked its text style, and sera's open Drawer drew
its SUBMIT without it (1.4 points worse). A file released in place is
repaired by one more in-place build, the text already unbound.
A layer a rebuilt main gains reaches its instances elsewhere at its
variable's alpha (mira dark's tooltip trigger: white at 4.5% came out
solid, 2 to 76% off); after a rebuild every instance of the rebuilt
variants takes its main's paint opacity again (`rematchInstances`).

A component at a fractional position on the capture page (a stack of
fractional heights above it) is drawn snapped to the device grid but was
shot by its fractional box: half a pixel off, every edge different.
Mira's buttons measured twice the other themes for it (median 8.51%,
4.04% once snapped). Before the closed variants are shot, each cell's
margin puts its component on a whole pixel (open overlay pages are left,
their panels anchored by script). Facts are read before, so plans do not
change. Ruled out on the way: the stroke weight of a resized icon (mira's
icon master is already 14 px) and the variant's position on the canvas
(an export ignores it).

Text sits up to a CSS pixel apart in the two renderers. Figma puts a
text's baseline the font's exact baseline (half the leading plus the
ascent) below its line's top, rounded to a whole CSS pixel, and the line's
top on the device pixel: measured with "H" for every style the plans use
(55 of size, line and weight) at 16 sub-pixel positions, hugging under a
cap or fixed at its line alike (2026-12-06). Chrome rounds the font's
ascent and descent and floors the half-leading to its layout unit, and
puts the line on that unit rounding half up. Under the capture's emulated
scale the unit is the CSS pixel; in Chrome launched at a real scale of 2,
as on a Retina screen, it is the device pixel. So against the capture the
two agree at whole pixels in every style but 12/16.5 (Figma's a pixel
lower), and Figma's text is a device pixel higher at a half (a Kbd or Badge
centred in 20 px with a 15 px line). Against Chrome at a real scale,
Figma draws 16/24, 16/28, 14/19.25, 14/21 and 12/16.5 half a pixel low;
aiming the placement at both rules there gained little (default dark
1.88 to 1.87%), so the capture stays emulated. Box edges follow the same
unit: under the emulated scale Chrome paints a box's edges on the CSS
pixel, rounding half up (a box at 82.5 from 83, at 199.59 from 200, at
40.25 from 40), never on the half device pixel: of the boxes in seven
files at positions the two rules tell apart, 187 read on the CSS pixel and
none on the device pixel (2026-12-06; the reader missed 21, buttons whose
fill sits inside a transparent border, which is on the CSS pixel too).
Measure a glyph by its stems' foot, not its densest rows: an H's crossbar
is denser than its stems. Moving glyphs without moving boxes takes
paddings or line heights the component does not have, which the way back
would read as code changes: left as it is. Figma also rounds an auto-sized
text's height up to a whole pixel (19.25 to 20, 16.5 to 17, 22.75 to 23),
so a title on a fractional line height pushed what follows down (Item and
Radio Group 0.75 px). One line on a fractional line height carries
`maxHeight`, its line, and the plugin caps the text there: it still hugs
its width and grows sideways as it is edited, in an instance too; a label
made to wrap shows its first line. A fixed-size text would also keep the
height but stops growing. The cap stays only where the text's height moves
another layer: a label centred in a fixed-height row (a Button's) keeps
Figma's rounded box, as there the exact one only moved it a quarter pixel
against how Chrome rounds text (Mira's small Buttons 4 points worse with
it). In a column the boxes go further and place the texts: each one-line
text's box is its line plus how far the next text must move to sit where
Chrome draws it (a description measured at 33.5 is drawn at 34, one at
36.25 at 36), and the last text's box gives the column back its height, a
cap when shorter than Figma's rounded box and a floor (`minHeight`) when
taller. A layer that is not such a text stays where it is, except an
instance that hugs with a layer after it: it carries a cap or a floor the
same way (the plugin sets it only where its parent is auto layout and it
hugs; otherwise the instance keeps its main's), so a Fieldset's second row
of Fields after a Field 71.5 px tall starts at 178, where Chrome draws it
(Sera's Fieldset 0.33 and 0.23 points better; no other file has such a
height). Mira's Items had come out 0.7 points worse with exact boxes, as
their description sat on a half pixel; placed, they and Vega's are better
than ever, and nothing got worse in the three files tried. Two more boxes
come from the same pass. A column centred in a row moves by half what its
height does, so its last box also places its first text (an Attachment's
name at 11.25, drawn at 11: its column takes 18 + 2 + 16 and centres at
11). A column ending a drawn box with nothing after it ends where Chrome
snaps that edge, on the whole pixel (a Bubble 40.75 px tall is drawn 41,
its border on whole rows). The pass runs down from the root, so a
section's last line places the section after it (a Fieldset's hint its
fields, a Popover's description its form, an Empty's description its
button). A layer that is not a one-line text sits where Chrome draws its
first text when nothing but texts comes after it, and where Chrome draws
its top edge when that edge is a box (its own, an instance's, or the one
at its top: an Empty's button at 127.5, drawn from 128) or when boxes come
after it, as it carries them (a Questionnaire's choices at 82.5, drawn
from 83, take its Next button to 261 where Chrome draws it). Until
2026-12-06 such a layer stayed where Chrome measured it, on the belief
that Chrome draws a box on the device pixel; the cap's exact text boxes
then left boxes half a pixel high (Questionnaire 3.85 to 5.56% in Mira
dark, Trace 2.35 to 4.09%). Aiming at the median of what a layer carries
was tried and lost (an open Dropdown Menu's group by its first text,
+0.17). Mira dark after these changes: 12 images better and 3 worse
(Markdown +0.20, its code block carrying a table and a quote that Chrome
draws from other fractions), 12.2 points in all, the median 3.39 to 3.22%,
and none worse than before the cap. After a box whose lines are fixed (a
Markdown's code block) no text box is left to hold, so a margin's spacer
before the next layer takes the difference and lands it where Chrome draws
it (Markdown's table at 268.34, drawn from 268, had sat at 268.75 under
the moved code block), unless that layer is its column's last and its end
cannot be held: a Table's caption, centred across it, moved that way and
ended the table 1.5 px lower than Chrome's. Markdown 3.67 to 3.41% in
default light and 4.09 to 3.92% in Mira dark (2026-12-07), nothing else
changed. A flex column's first and last child keep their outer margins
as spacers, as a block's do (`column_edges`), and a child stretched
across a column but held in from its sides by its margins sits in a
frame named "margin" whose padding is those margins, the child still
filling it (`wrap_side_margins`): Figma has no margin. Command's search
field is 4 px in from the top and both sides in every theme but default
and a host app's, and Trace's tree line 7 px in from the left; Command had
sat 4 px high with its field 8 px too wide. Vega light: Command 3.00
to 0.70%, its disabled 2.87 to 0.59%, Combobox open 5.06 to 1.51%
(2026-12-07). Chrome sizes an input by its font, not its line height
(Sera's Combobox search is 17 px tall under a 20 px line), so an input
whose text's line is taller than the room Chrome gave it keeps Chrome's
height, the line centred in it, instead of hugging the line: Sera's
Combobox open 4.73 to 2.53% light, 4.88 to 2.84% dark. A layer out
of the flow no longer stops a flex stack's margins from becoming
spacers, and a bare text run down a column is measured by its lines,
not its glyphs (Chrome's rect for 16 px text sits 2 px inside its 24 px
line, which read a Dialog's even gaps as 18). A Sheet's close button,
absolute in its panel, had dropped the footer's auto margin, so the
footer sat under the body: the open left and right Sheets 5.6 to 8.9%
down to 0.24 to 1.17% in all 19 files. The spacer is fixed at Chrome's
size, so a taller instance keeps the footer where it was captured.
That line starts the floored half-leading above its glyphs, as Chrome
lays it (Nova's 17 px glyphs on a 20 px line sit 1 px down, not 1.5):
centred, the gap read 15.5 while bound to 16 in Figma, and Nova and
Vega's Sheet footers landed 1.5 px low (1.1 to 0.24-0.32%). Several
lines whose height is not a whole pixel are capped at it like one line
(the plugin caps an auto-height text too): Sera's Sheet description, two
lines of 22.75, was 46 px in Figma and drew the footer button half a
pixel low (0.62 to 0.47% light, 0.68 to 0.51% dark). The body text after
it now sits a device pixel high, where the rounded box had put it on
Chrome's pixel by chance; placing it would take the text pass, which
skips panels the viewport places. A panel the viewport places
(`position: fixed`: a Dialog centred, a Sheet pinned) is not placed at
all, as its page position is not the whole pixel its top is measured from;
a panel laid over the rest keeps its height; a text box the pass aims at
nothing (a label in a fixed row, a grid cell) keeps the box it had. Over
four files 12 images came out better and one 0.08 worse. Inside a row, a
grid or a fixed frame, an end the pass moved goes back to its container's
place. A wrapping row's tallest hands no end up: its lines are placed in
turn, a line whose height is its one-line texts' held as tall as lands the
next line where Chrome draws it (a Meter's label and value at 20 over its
track at 32, where they were capped at 19.5 and the track sat at 31.5). A
row's tallest is a text's line, not its glyphs, and one-line texts tied
for a row's height are held alike (a Trace's title and time, the time
fixed in width by its tabular figures).

An instance takes a bound paint at its variable's alpha, not its main's
opacity, and Figma puts it back there on its own: after Figma restarted
(2026-12-04) the outline buttons inside five dark files' Button Groups,
Tooltips and Paginations were at 15% where their main is at 4.5%, 80%
of those pictures off, though nothing of theirs was rebuilt. Every apply
gives every instance its main's opacity again (`rematchInstances`), for
paints bound to the same variable only, so a look a page gives an
instance stays its own.
Exact geometry can still draw unlike Chrome, which snaps box edges and
text to the CSS pixel under the emulated scale (a 40.75 px Bubble's last
row, an Attachment's column centred at 11.25): in Vega light 16 images
came out better and 4 worse, the median 1.78 to 1.72.

Right after a plugin closes, a command can be lost to the long-poll it left
open at the bridge (a 504 after the wait). `send apply` resends; ask a
read-only eval again. Close the plugin before moving to another tab: the
bridge cannot tell which file answers.

A command whose caller got a 504 is dropped by the bridge, never handed to
a plugin later; a late result is dropped too. Found the hard way
(2026-11-30): a round's tab switch failed and left the plugin closed, the
next commands queued, and the plugin opened in another tab an hour later
ran them all there (setup slices renamed the first trial file's page,
marked it for a host app's library and added styles and icons). The same
week a page round, run without switching tabs, applied that app's pages
into the default light file and marked it with the app's library, after
which the app's library itself went there. The applier now refuses a plan whose library is not the file's
mark (`libraryRefusal` in plugin/src/files.ts); an unmarked file that
already holds a Poetry library takes one only with `--adopt`. A script
moving tabs checks `figma_tab`'s exit status and stops when it fails.

## From a checkout

The gem's own rig, from this repository; poetry-ui's test host stands in
for an app. `bin/poetry figma` runs the same scripts inside an app
(`--host`).

```bash
# Build the plugin (npm ci in plugin/ first) and start the bridge on a folder
bundle exec rake plugin
exe/poetry-figma bridge --dir tmp/library

# A library: every component through a theme, read in Chrome, compiled
cd ../poetry-ui && bundle exec ruby ../poetry-figma/script/library/capture.rb [--theme vega] [--mode dark]
cd ../poetry-figma && exe/poetry-figma send apply tmp/library/plan.json --code
exe/poetry-figma send export tmp/library/figma
exe/poetry-figma parity tmp/library/chrome tmp/library/figma

# A host's own design: its overrides after the theme, a library file named apart
cd ../poetry-ui && bundle exec ruby ../poetry-figma/script/library/capture.rb \
  --overrides path/to/app/app/assets/tailwind/poetry/design-overrides.css --name orders --out ../poetry-figma/tmp/app

# Tokens back: the file's edits as a token file, merged onto the host's overrides
exe/poetry-figma send pull-tokens tmp/figma-tokens.json --host path/to/app
# then, in the app: bin/rails "poetry:figma:import[tmp/figma-tokens.json]"

# Component edits back, as proposals; a review file from the panel, without Figma
exe/poetry-figma send pull-components tmp/edits --plan tmp/library/plan.json
exe/poetry-figma review tmp/figma-review-20261129-212045.json --host path/to/app --plan tmp/library/plan.json

# Screens: a Poetry block at a breakpoint, or a page of a running app (inside the app)
cd ../poetry-ui && bundle exec ruby ../poetry-figma/script/screens/capture.rb pricing --width 1440
cd path/to/app && bin/rails runner path/to/poetry-figma/script/screens/capture_page.rb /orders --name orders \
  [--user someone@example.com] [--width 1440] [--scheme dark] [--library plan.json]
exe/poetry-figma send apply tmp/screens/pricing-1440/plan.json --code
exe/poetry-figma send export-screens tmp/screens/figma

# A designed frame back to ERB
exe/poetry-figma send read-design "Pricing · 1440" tmp/pricing.json
exe/poetry-figma erb tmp/pricing.json tmp/library/plan.json > tmp/pricing.html.erb
```

`script/spike/` is the first rig, five components through the default
theme into `tmp/spike/` (`capture.rb`; `render_erb.rb` renders an emitted
view back through Chrome); it never ships.
`exe/poetry-figma` with no arguments lists every `send` command. A page's
capture needs `cuprite` in the host's bundle and its Tailwind build (a page
whose stylesheet defines no Poetry tokens is refused); `--user` signs in
through Warden's test mode in a Devise app, or a session row and its
signed `session_id` cookie on Rails' authentication generator.

## Gates

`bundle exec rake` (tests + RuboCop) and `bundle exec rake plugin:test`;
CI runs both (its ruby and javascript jobs).
