# AGENTS.md — poetry-core

The machinery gem: Stimulus controllers (overlay/focus/presence/popper and the
component machines), the token pipeline, the design interop (DESIGN.md
serialize/parse/import, DesignLint), and the shared contract infrastructure
(Registry, LlmsText, controllers manifest, the part/stimulus/agent-tool
contracts, `poetry check` internals) the component gems build on. The MCP
server lives in poetry-agent; core keeps the `tool` DSL it projects.

## Gates

- `bundle exec rake` — the default chain: `test`, `rubocop`, `tokens:verify`,
  `registry:verify`, `herb:compile`, `yard:verify`, `yard:coverage`. Green
  before every commit.
- `npm test` — vitest (controller behavior + the drift gates:
  controllers_manifest, state_vocabulary, events_declaration).
- `npm run manifest` — regenerate `config/controllers_manifest.json` +
  `config/state_vocabulary.json` after any edit under `app/javascript`,
  comments included (the JSDoc text is part of the manifest). The
  repository's pre-commit hook runs it for a commit that touches those
  paths (`.githooks/pre-commit`, installed by the root `bin/setup`).
- Generated artifacts regenerate with the matching task: `tokens:generate`
  (tokens/*.css + the DESIGN.md front matter), `registry:generate`.
- CI (`.github/workflows/main.yml`) adds `bundle-audit`, the Herb linter
  (`rake herb:lint`, rules pinned in `.herb.yml`), and the vitest suite.

## Cross-repo render surface

poetry-ui compiles its preview stylesheet and copies its controllers FROM
THIS REPO at run time. Changes under `tokens/*.css`, `vendor/**`, or
`app/javascript/poetry/core/**` move poetry-ui's golden pixels with no
poetry-ui commit — this repo's gates never run that visual suite (a
code_block single-spacing fix once went out this way and left three goldens
stale for four days). After touching any of those paths, run poetry-ui's
`bundle exec rake test:visual` (Chrome) in the same working session and
re-bless deliberately if pixels moved; poetry-ui's `goldens:verify_inputs`
default-gate check will catch the drift there regardless, by hashing these
files against the manifest stamped at last bless.

## Templates and documentation

- Templates must compile under `Herb::Engine` (`rake herb:compile`): no ERB
  output in an attribute NAME (`data-<%= state %>=""` → static names under
  control flow), no bare output in attribute position, and
  `<%= tag.attributes(...) %>` only as the last thing before `>`. Docs
  heredoc samples escape `<%` openers as well as closers. The gate hands
  the engine every validator it ships, each one fatal; the engine
  validates nothing it is not handed.
- Templates build every element through `element_tag`, never through
  `content_tag` or `tag.div`, and `tag.attributes` takes its hash as an
  argument, never as a splat (`TemplateElementsTest`). A host that compiles
  with Herb's slots resolves Action View's own tag helpers ahead of the
  render and drops what a splat carries; a tag name held in a variable
  stops the template compiling. `poetry check` holds a host's component
  templates to the same rule (`element-tag`, a warning).
- `poetry check` compiles a host's component templates in the posture of
  `bin/rails herb:check` (`Check::Compile`, finding `herb-compile`): that
  task walks the view paths and never reaches `app/components`. The
  severity follows the app, an error when it renders through Herb and a
  warning until then. The gems' own gate stays the strict posture.
- No component declares an option, a style or a slot named `format`:
  Rails reads that name off what it renders as the template's format,
  and a render from a controller raises on it. `poetry check` flags it
  (`renderable-reader`, `Check::RenderableReaders`); a class that defines
  `format` itself and reads the value under another name is the shape to
  copy (NumberField's `number_format`).
- Every public object is documented; the YARD floors are 0 and
  `yard:verify` fails on any warning. Declarations carry their own docs
  (`doc:` on `option`/`style` and on `renders_one`/`renders_many` - the
  `renders:` keyword takes the slot lambda so the doc reads first;
  `slot_doc` only for docs declared away from the declaration) and the
  registry projects them. Template-facing methods are `@api private`; the
  handler kit in `yard/poetry_yard.rb` parses the declarative surfaces.

## Design interop + slop rules

- `Poetry::Core::DesignMd` — DESIGN.md serialize/parse (front
  matter + canonical sections; round-trip byte-stable; foreign files via the
  tolerant section walker). `DesignMd::Import` plans token overrides with
  WCAG AA enforced on the merged set (nearest-AA = a deterministic OKLCH
  L-walk, chroma held) and DROP-not-fabricate for the rest.
- `Poetry::Core::DesignLint` — twenty-eight deterministic design-slop
  rules: twenty-four on the Herb AST (ERB or plain HTML, the motion floor
  and the craft floor among them), four on computed styles. Warnings name
  the fix; provenance cited per rule.
- `Poetry::Core::CLI` (`lib/poetry/core/cli.rb`, `exe/poetry`) — the
  command line's door: the registry of commands, how a line is read, the
  JSON envelope, the error codes, help and the manifest. It holds no
  command of its own beyond those; a gem adds its commands from
  `lib/poetry/<gem>/cli.rb` (listed in `CLI::EXTENSIONS`). The file is
  outside Zeitwerk and requires the standard library alone: keep it so,
  a test counts what the door loads. An error code that has shipped is
  never removed (the `SHIPPED` list in its test). A command never asks a
  question and never reads standard input. A new command states the
  question no existing command answers; a job that needs new logic gets
  it in the library, where the MCP tool gets it too.
- **The entry files** — `lib/poetry/core.rb` is `core/loader` (the
  Zeitwerk loader, the version, the errors) then `core/framework` (the
  option types, ViewComponent, the class merger, the engine).
  `core/standalone` is the loader alone, for a process that reads and
  never renders: required first, it keeps the framework out of every
  later `require "poetry/core"`. So a file under `lib/` that is
  reachable without the framework (the registries, the check, the
  icons, the manifests, the token and design readers) requires the
  piece of ActiveSupport or Action View it uses itself, and never
  names a component class at load. A test loads the gem that way.
- `Poetry::Core::Check::Sweep` (`lib/poetry/core/check/sweep.rb`) — one
  run of the check over an app. The rake task, `bin/poetry check` and
  the MCP check tool all make it; a finding added for one is added
  here. A whole-app finding a gem above core owns is handed in as a
  tier by the caller (poetry-ui's reset floor), never named here.
- `Poetry::Core::Audit` — the consumer-app audit's Rails-free analyzers:
  `Inventory` (components by call sites, every declared axis against the
  literal values passed, icons) over the check linter's call sink
  (`Check::Call`, `Linter#lint(calls:)`, `Runner#run(calls:)`), `Tokens`
  (raw colors, off-scale lengths, font sizes per template), `Edges` (link,
  form and redirect targets by kind, never inferred), `Health` (findings by
  severity and rule). poetry-ui's `poetry:audit` runs them.

## Contracts

- `use_stimulus` declares a component's wiring; `StimulusContract.verify`
  gates every declaration against the controllers manifest and the rendered
  previews (both component gems run it). The registry, agent surface, and
  docs all project from the declaration.
- `part` declares anatomy and states; `PartContract.verify` reconciles the
  declarations against rendered previews both ways. Ownership climbs to the
  nearest `data-component` root, with one exception: another component's
  root wearing a part the outer declares (an icon rendered as the indicator
  glyph) belongs to the outer.
- `tool` declares an agent-callable action in MCP `Tool` shape; `executes:`
  resolves through `stimulus_action` against the declared controllers and
  the manifest at CLASS LOAD, so declare `use_stimulus` before `tool`. The
  registry and llms-full list declared tools; `poetry check` carries the
  WebMCP rules; poetry-agent registers them at runtime.
- A behavior (`Poetry::Core::Behavior`) is a named piece of client behavior
  several components share, declared once: a module declares `behavior
  :name, "description"`, `agent_rule`, `troubleshoot`, `wiring` (a block run
  in the element DSL with the caller's options) and `contributes`. A
  component uses it with `behavior :name, **options` inside a `use_stimulus`
  element, where it lands in declaration order beside the element's own
  controllers, or at class level with `use_behavior :name` (a runtime
  behavior the JS activates when a layer opens; `on:` for a wired one). Its
  rules and known problems lead the component's own; the registry, llms.txt,
  the skills and `describe_component` list it. Core ships `roving_focus`,
  `popper`, `checked`, `file_drop`, `focus_scope` and `dismissable`; another
  gem adds its namespace to `Behavior.namespaces`, and a name two namespaces
  define raises. Poetry behaviors are not Herb's client behaviors, which
  follow elements the client adds and removes.
- `troubleshoot "symptom", "fix"` declares a problem a host can meet: the
  symptom as the person building the page sees it (what they typed, what
  the page did), then the fix, and the check that catches it when one
  does. The registry's `troubleshooting` fact carries them, a behavior's
  first; the component's docs page lists them under Troubleshooting, the
  /troubleshooting guide gathers them, and llms-full, the skill reference
  files and `describe_component` at `full` give each as a `TROUBLE:` line
  (never the default `show` answer). Write one only for a problem verified
  against the code, never a generic line.

## Controller conventions

- State vocabulary is Base UI: bare boolean data attributes via
  `helpers/state.js` `setState` — never write `data-state="open"` style pairs.
- `static events = [...]` declares every event a controller dispatches, FULL
  names as emitted. Component-facing events use the `poetry:<component>:<event>`
  namespace (`poetry:select:change`, `poetry:tabs:change`); layer/utility
  controllers (dismissable, focus-scope, roving-focus, hotkey) keep the
  identifier prefix (`poetry--core--dismissable:dismiss`).
  `test/javascript/events_declaration.test.js` scans the source and fails on
  any undeclared or non-literal dispatch. The manifest, registry, and
  llms-full all render from the declaration.
- Doc comments: file/class narration stays `//`; every PUBLIC method (and
  every exported helper function/constant) carries a JSDoc `/** ... */`
  block with `@param`/`@returns` - hard-private `#` members stay `//`.
  Because the events scan reads RAW SOURCE, no comment anywhere in a
  controller may quote a dispatch call or its option tokens - name events
  in prose instead ("dispatches poetry:select:change").
- Comments carry poetry's rules, never other libraries' names or
  anonymous "upstream" comparisons - attribution lives in
  THIRD_PARTY_NOTICES.md alone, and adapted files carry the generic
  pointer sentence.
- Subclasses (Drawer extends Dialog) get their statics merged up the class
  chain by the manifest — declare only what the subclass itself adds.
- Lifecycle work goes through the per-connect scope (`helpers/scope.js`)
  and the behaviors over it (`behaviors/`: `useListen`, `useEscape`,
  `useBeforeCache`, `usePresence`, `usePortal`, `useScrollLock`,
  `useAnnounce`, `useLayers`, `useTypeahead`, `useMobile`, `useMoves`,
  `useEdgeScroll`, and the effect
  behaviors `useInterval`, `useTimeout`, `useInView`, `useMeasure`,
  `useMutation`, `useClipboard`): set up in
  `connect()`, undone by the one line `teardown(this)` in `disconnect()`,
  never by a hand-rolled list of unsubscribes. A behavior returns a handle
  (an unlisten, a lock/unlock pair) and never assigns methods onto the
  controller; a subclass that overrides `disconnect()` calls
  `super.disconnect()`. `test/javascript/behaviors_teardown.test.js`
  scans the source and fails a scope user without the teardown line or a
  subclass override without the super call. Page-lifetime nets (the
  presence and portal cache nets, id_integrity, registration_guard,
  dismissable's static heal) stay outside the scope on purpose.
- State a controller writes lives on the element, through `setState` and
  the mirrors beside it (`aria-selected`, `aria-expanded`, `tabindex`,
  `hidden`, a dialog's `open`), and the morph guard
  (`helpers/morph_guard.js`, installed once by `registerPoetryControllers`)
  keeps what the client changed across a Turbo morph: per element and
  attribute, by observation, with form controls judged against their
  defaults as the morph reaches them, before it writes any. What mirrors
  a control that posts follows the control's rule and not its own
  (`checked`, `tag-group`: `releaseAttributes` or `claimAttributes` as
  the morph reaches it, the input written again once it has passed). A
  change the server made on purpose still lands on anything
  the client never touched; a controller never patches a morph itself.
  What is open does not stand where the server renders it, so
  `helpers/morph_panels.js` arranges the server's tree before each morph:
  the popup in its container, by the page's ids, with a mark at home. A
  controller that moves parts within its own root says where with
  `placeInMorphs` (the sidebar's sheet, the navigation menu's viewport),
  and one that listens to its content does it through `usePartListeners`
  or `useOverlay`'s `listen`, since a morph may replace a closed content.
  Overlays still close before Turbo caches a restoration snapshot, and a
  dialog closes on its own form's successful submission.
- A layered popup (a trigger, portaled content, focus-scope and
  dismissable tokens while open) composes `behaviors/overlay.js`
  (`useOverlay(this, { content, trigger, layers, eventPrefix, ... })`)
  and keeps only its policies as hooks; popover, menu, select and
  combobox are the four on it. The machine dispatches `open` and
  `closed` under the prefix it is handed, and the events gate counts
  them for the controller. Tooltip and hover card keep their own
  pointer-timed machines on purpose: no aria-expanded, no focus-scope,
  and the tooltip opens without an enter presence.
- Component DOM ids derive through `Poetry::Core::StableId` (`key:` →
  dom_id-first token, explicit `id:` wins) so Turbo morph pairs identity
  across renders and cached fragments stay composable — never mint bare
  random ids in components.
- `html_attributes` SETS the resolved class (the caller's classes merged
  once through the dictionary); never merge a class back over the caller's
  original.
- The dommy tier runs controllers on QuickJS + a real DOM: no layout, no
  matchMedia (reports desktop), no Intl — server-feed what needs those.

### The order inside a component class

Declarations first, then methods, and neither interrupts the other. The declarations run: identity (`internal_component!`, `helper`, `css_mode`), includes and constants, slots (`renders_one` / `renders_many`), `style` and `option` with their `validates`, `use_stimulus`, `tool`, `part`, `requires_content`, `troubleshoot`, and any `attr_*`. Then `initialize`, `before_render` or `call`; then the public methods, the instance-level agent hooks (`webmcp_tool_definition`) and a slot writer's override among them; then the attribute builders; then `private`. A method never sits between two declarations and a declaration never trails the methods. The one exception is a class-method hook an `include` consumes (BarChart's `value_axis_slot` before `CartesianFamily`), which must exist before that include and says so in its comment. `rake arch:order` checks this, `rake arch:check` runs the dependency rules in `Archspec.rb` (suppress a deliberate exception inline with `# archspec:disable-next-line <rule> -- reason`), and `rake arch:lint` runs the gem's Rubydex rules under `rubydex_linter/rules`; all three sit in the default task. `rake quality:report` prints the ten densest methods (flog) and the ten largest duplicates (flay), shipped code, tooling and templates apart; it is a report and a refactor queue, never a gate, so it stays out of the default task. `.mcp.json` runs the Rubydex MCP server (`bundle exec rdx mcp`) for an agent working in the checkout: exact declarations, references and descendants from the indexed workspace instead of a text search.

## Known traps

Traps that recur across controllers: value callbacks fire async
(reflect synchronously in mutators); programmatic `.focus()` fires no
`focusin` in dommy; presence exits need per-value bookkeeping.

Reduced motion is one rule in `tokens/aliases.css` over every element
with a `data-slot` (poetry-ui's `rake test:motion` holds what pages do
under it). It says `animation: none` and `transition: none`, never a zero
duration: `exitPresence` gives an animation that has a name and no
readable length a full second. It spares an element that wears
`animate-spin`, `animate-pulse`, `animate-caret-blink` or `scroll-fade-*`,
and it cannot reach an element with no `data-slot` or motion a controller
runs by script. A controller that moves something by script (a scroll it
asks to be smooth, an `animate()`, a sheet that follows the pointer past
its edge) asks `prefersReducedMotion()` in `helpers/motion.js` at the
moment it would move, and never reads `matchMedia` for it itself: the
helper reads `data-motion` on `<html>` first, both ways, as the rule does.

## Standing rules

Releases: versions move in lockstep across the family, with internal
dependencies pinned exactly (`= VERSION`); bumps happen only on the
maintainer's explicit go. Publishing runs only through the tag-triggered
release workflow (OIDC trusted publishing) — never `gem push` by hand. The
CHANGELOG stays bare until 0.1.0; commit messages carry the record.
Sibling gems ride local paths in the Gemfile only when checked out side by
side; the lockfile is not committed; the gemspec's dev-only list keeps
tooling, tests, docs, and the ledgers out of the gem.

Naming: "Poetry" is the product in prose; gem names, constants, and
identifiers stay as they are.

Third-party code: adapt or vendor only from MIT-compatible sources
(MIT/ISC/BSD; Apache-2.0 carries its notice). Copyleft (GPL/LGPL/AGPL),
restricted-use, and commercial sources are patterns-and-ideas only —
never code. Every adaptation notes "Adapted from an MIT-licensed source
(source and license in THIRD_PARTY_NOTICES.md)" in its class doc AND
gets a THIRD_PARTY_NOTICES.md section (upstream, license, adapted files,
full license text) — the source URL lives there, never in code; vendored
assets keep their LICENSE next to the code under vendor/. An adaptation
PR that doesn't touch THIRD_PARTY_NOTICES.md is incomplete.
