# AGENTS.md — poetry-ui

The component gem: the 96-component shadcn-parity catalog on ViewComponent +
Stimulus (machinery from poetry-core), themed by the cn-* layer — nine complete
visual fragments under `themes/`.

## Gates — run what your change touches, all of it before "done"

- `bundle exec rake` — the default chain: `test`, `test:dommy`,
  `vendor:stimulus:verify`, `rubocop`,
  `registry:verify`, `css:template_classes:verify`, `herb:compile`,
  `css:verify_compiled`, `css:verify_selected_bridge`,
  `css:verify_reduced_motion`, `css:verify_theme`, `css:verify_fidelity`,
  `css:verify_rendered`, `css:verify_hooks`, `css:verify_vars`,
  `design:verify`, `eval:verify`, `goldens:verify_inputs`, `yard:verify`,
  `yard:coverage`. Green before every commit. The unit suite also carries
  the part, stimulus, styled-state, and dictionary-fidelity contracts.
- `bundle exec rake test:reactionview` — the suite and the behaviour tier
  again in a host that compiles every template through ReActionView with
  nothing rescued: as the engine, then with slots in server and client
  mode (`POETRY_REACTIONVIEW_MODES=server` narrows the run). The suite
  compares with the slot markers off (`test/support/slot_markers_off.rb`);
  the behaviour tier keeps them in the page. Run it after any template
  change; CI runs each mode as its own job.
- `bundle exec rake test:rails_main` — the suite and the behaviour tier on
  Rails main (`gemfiles/rails_main.gemfile`, its own lock, never
  committed), in a host that compiles HTML templates through Herb the way
  an app on the next framework defaults does. It needs the network. CI
  runs it as a job that reports and never blocks. A test here never reads
  the Rails it happens to be loaded on: it runs on both.
- `bundle exec rake test:accessibility` — axe over every preview page,
  light then dark (Chrome). It and `test:testers` stay out of the default
  chain; CI runs both in its `browser` job, which counts toward All green.
  The census of motion rides it: on every page, before anything is done
  to it, nothing has moved by itself under the reduced motion the rig
  emulates but a spinner, a pulse, the caret's blink or a scroll fade
  (`tools/visual/running.rb`). An element that moves and is none of
  these fails the walk with its page: give it a part name, so Poetry's
  rule reaches it, or `motion-reduce:` classes of its own.
- `bundle exec rake test:content_security_policy` — every preview page
  and block again (Chrome), in a host that sends the Content Security
  Policy the docs tell an app to set (`test/dummy/config/content_security_policy.rb`:
  Rails' stock policy and `style_src_attr :unsafe_inline`). Anything the
  browser refuses fails it. A component may write a `style` attribute; a
  `<style>` or `<script>` block has to carry the request's nonce. Run it
  on its own: the host reads the switch as it boots. CI runs it in the
  `browser` job.
  The known-violation list in `rakelib/browser.rake` is empty: a contrast
  finding is closed in the component, as a recorded deviation, and a hold
  within a few hundredths of 4.5:1 is not a hold.
- `bundle exec rake test:drawer` — the drawer gate (Chrome): with motion
  on, a drawer comes in from outside the window on the edge it opens from,
  to its first snap point when it has them. Every other browser task
  emulates reduced motion, where an entry that never runs looks the same
  as one that does: a proof about motion turns motion on for itself
  (`with_motion` in `rakelib/support/drawer_proofs.rb`) and reads the
  page's frames and transition events, never a clock. Its backdrop fades
  in and out with it, by one transition as long as the drawer's own, and
  under a swipe it is one less the swipe's progress: let go past half way
  it fades out from where the swipe left it. A drawer opened
  from inside a sheet that rests at a snap point stands where it stands
  alone. What needs a sheet with controls of its own, or one drawer inside
  another, is proven on `/dgate`, the dummy host's page for it. CI runs it
  in the `browser` job.
- `bundle exec rake test:motion` — the motion gate (Chrome): what a person
  who asked for reduced motion gets, on a page that is as an app's is. One
  rule stills every part Poetry names (poetry-core's `tokens/aliases.css`,
  under the system's preference or `data-motion="reduce"` on `<html>`; not
  where `<html>` says `data-motion="full"`): no transition, and no
  animation but the kinds an element wears to say work is going on or to
  follow the scroll (`animate-spin`, `animate-pulse`,
  `animate-caret-blink`, `scroll-fade-*`). The gate is a table: each row
  is held under the preference (at rest on the first frame drawn without
  a starting style, no transition or animation event on a named part,
  never drawn once told to close), with motion on (the entry and the exit
  its row names run whole, for the length declared) and, where the row
  says so, in the two `data-motion` states. A backdrop is read as its
  dialog's `::backdrop` (`support/motion/backdrop.rb`): the fade it
  declares, in each state. The preview layout stills
  nothing: until December 2026 it switched every transition and animation
  off under reduced motion, for the pictures, and a component that ignored
  the preference looked the same there as one that honoured it. The gate
  still deletes such a rule from a page where it finds one, and stops on a
  page where an element with no part name is not free to move: there a row
  would prove nothing. A
  component that gains a part that moves gains a row, in the file of its
  family under `rakelib/support/motion` (`rakelib/support/motion_rows.rb`
  says what a row is and holds the judgement, which
  `test/poetry/ui/motion_rows_test.rb` tests without a browser).
  `POETRY_MOTION_ONLY=dialogs,Tooltip` runs the rows whose "family: name"
  holds one of the words. The rule finds a part by its `data-slot`: an
  element that moves and has none escapes it. It yields to any rule an
  app writes and loses to a `!` utility, so a dictionary or a theme never
  gives motion with one (`animate-none!`, which takes motion away, does
  no harm); and it says `animation: none`, never a zero duration, because
  the presence helper waits a full second on an animation that has a name
  and no length. `css:verify_reduced_motion`, in the default chain, holds
  the rule itself in a compiled stylesheet
  (`rakelib/support/motion_rule.rb`). CI runs the gate in the `browser`
  job.
- `bundle exec rake test:visual` — screenshot goldens for the default
  theme; `POETRY_THEME=<t>` walks a ported theme; `test:visual:all` walks
  all nine (Chrome, ~5 minutes per theme, one at a time). The differ passes
  at byte-equal OR ≤0.1% pixels, so a sub-tolerance geometry shift
  (a 2px nudge on three boxes) passes silently — after any deliberate
  geometry change, re-bless on purpose. A shot that fails is marked
  changed or text drift (it blurs away, as a Chrome update moves text;
  a light border added or removed does too), changed first. Review diffs with
  `bundle exec ruby script/visual_review.rb <theme>` (baseline | candidate |
  diff sheets in `tmp/visual_review`), then re-bless the named shots:
  `POETRY_THEME=<t> POETRY_VISUAL_ONLY=<a>,<b> VISUAL_REBASELINE=1 bundle
  exec rake test:visual`. A shot with no golden fails too (its candidate
  waits in `tmp/visual_diffs`); record it the same way, in every theme.
  A full walk fails on a golden no shot took (a renamed example's); delete it.
  Before each shot the walk cancels every animation and transition a
  stylesheet still runs, so a picture is the same whenever it is taken, and
  fails the shot on anything that moved since the page loaded (or since its
  last shot) but a spinner, a pulse, the caret's blink or a scroll fade: an
  entry that ran under the reduced motion the walk emulates is a defect,
  whatever the picture shows.
  The walk also fails any shot where a visible svg
  is more than 2px larger than its box (an unsized icon falls back to
  24px). The dialog family is shot opened as well as closed.
- `bundle exec rake poetry:check[<glob>]` — the consumer-markup linter
  (`POETRY_CHECK_DESIGN=1` adds the 28 design-slop rules); `design:lint`
  runs design-slop over the gem's own templates and previews.
- `bin/rails poetry:audit` (in a host) — the consumer-app audit
  (`Poetry::Ui::Audit` over `Poetry::Core::Audit`'s analyzers): components
  and declared axes used, raw colors, off-scale lengths, font sizes, icons,
  the check's and the design tier's findings, partials nothing renders
  (Herb's render analyzer), routes, pages and flow edges with unresolved
  targets recorded by kind. Writes `.poetry/audit/{summary,inventory,health,
  flows}.json` and `report.html` (Poetry components rendered through the
  app's own controller, the compiled stylesheet inlined); the report
  template under `app/views/poetry/ui/` is in the safelist scan.
- `bundle exec rake eval:verify` — the eval regression net (poetry arms fully
  green, every raw arm keeps its planted tell); `eval:scorecard` prints the
  card. The judged half (`eval:capture` + `eval:judge`) and the generated-arm
  benchmark (`eval:benchmark:*`) are on-demand, never CI — doctrine
  in `eval/README.md`.
- `bundle exec rake vendor:stimulus` — refresh the vendored Stimulus UMD test
  asset (`test/dummy/public/vendor`, the dommy tier's runtime when poetry-core
  is an installed gem) from the sibling's npm dist; `vendor:stimulus:verify`
  fails on drift side by side and skips against the released gem.
- CI (`.github/workflows/main.yml`) adds `bundle-audit` and the Herb
  linter (`rake herb:lint`, rules pinned in `.herb.yml`).

## The health check

`bin/poetry doctor` (`lib/poetry/ui/doctor.rb`, registered in
`lib/poetry/ui/cli.rb`) reads an install back against what this version
writes. It lives here because the generators do. A new file a generator
writes for agents or editors gets a check there, with an app that fails
it and an app that passes it in `test/poetry/ui/doctor_test.rb`. It never
writes and never boots the app: what needs the classes loaded is named as
left to `bin/rails poetry:verify`. The hook's names are shared with the
editor generator through `Poetry::Generators::CheckHook`.

## The writing commands

`bin/poetry add`, `install`, `editor` and the rest (`lib/poetry/ui/cli.rb`)
run this gem's generators and rake tasks through the app's `bin/rails`;
`Poetry::Ui::Jobs` is the one runner. It holds every job to a dry run, a
receipt read from the tree, and never a question. So: a generator that
writes a file says so with a status line, in a pretend run too (a write
with `verbose: false` is a file the dry run cannot name); a task that
writes a file honours `DRY_RUN=1` through `Poetry::Ui::DryRun`; and a
test that runs a stand-in `bin/rails` clears `RUBYOPT` and
`BUNDLE_LOCKFILE` first, or the child rewrites this gem's lockfile.

## The two fidelity ledgers

Every theme and every dictionary is held against the pinned source (a
tagged shadcn release; the pin lives in `lib/poetry/ui/themes.rb` and the
snapshot filenames):

- `config/theme_fidelity/` — each `themes/<t>.css` rule against the
  source's `style-<t>.css`; `css:verify_fidelity` holds
  `deviations.yml` and the actual diff in exact two-way agreement.
- `config/dictionary_fidelity/` — each Style dictionary's structural tokens
  against the source's classNames per `data-slot`, read from rendered
  previews; the gate is `test/poetry/ui/dictionary_fidelity_test.rb`
  (`rake css:verify_dictionary_fidelity` runs it with a report in
  `tmp/dictionary_fidelity/diffs.json`).

Change a theme rule or a dictionary token → reconcile the matching
`deviations.yml` in the same change, with a reason. An unrecorded
difference fails; a recorded one that no longer exists fails as stale.
Moving the pin is a ceremony (`css:upstream_delta OLD= NEW=`, then
`css:fidelity_snapshot` + `css:dictionary_snapshot` at the new commit,
`script/hook_coverage/refresh_snapshot.rb <clone> <pin>`, reconcile, walk
all nine themes).

## Layout

- `app/components/poetry/ui/<name>/` — component.rb + style.rb (the class
  dictionary) + preview sidecars.
- `themes/*.css` — the nine theme fragments; the default theme is the
  classic source translated onto the cn-* layer, the eight ports are the
  source's style stylesheets.
- `docs/design/*.design.md` — the nine DESIGN.md exports (`design:export_all`;
  committed, gated by `design:verify`, not shipped in the gem).
- the three-tier testing doctrine (wiring / behavior / browser) governs
  `test/` — the consumer-facing guide lives on the docs site.
- `eval/` — the harness: frozen arms + runner (mechanical), judge + captures
  + committed results (judged); `eval/README.md` is the doctrine.
- `lib/generators/poetry/` — the install surface (installer, per-adapter
  generators, the AGENTS/skills sections) and `block/templates/*.html.erb`,
  the canonical source of the nine blocks (docs previews render these
  files per request).
- `lib/poetry/ui/recipes.rb` — the recipes channel roster: registry
  items projected LIVE from gem-shipped sources
  (skills via the boot-free seams, scaffold .tt set, screen slices under
  `lib/generators/poetry/recipes/`). A recipe's files must be the same
  bytes a generator installs — never author recipe-only content except
  screen slices, and keep targets traversal-free (RecipeItems raises).
- `lib/poetry/ui/testing/` — the shipped interaction testers:
  `require "poetry/ui/testing"`, include `Poetry::Ui::Testing` in a Capybara
  system test, then drive components through their REAL keyboard/pointer
  contracts (`poetry_select("#plan").select_option("Pro", via: :keyboard)`;
  also `poetry_combobox`, `poetry_dropdown_menu`, `poetry_dialog`, `poetry_checkbox`,
  `poetry_composer`, `poetry_radio_group`, `poetry_tabs`, `poetry_tree`,
  `poetry_accordion`, `poetry_data_table`, `poetry_reorderable_list`). Write consumer
  tests THROUGH the testers, never with hand-rolled click sequences — they
  assert on the data-open/aria contract, and `bundle exec rake test:testers`
  proves them against the live preview pages (it needs Chrome, like the
  axe walk and the goldens; CI's `browser` job runs it).

## Component conventions

- Dictionaries carry mechanics; visual tokens live theme-side. A utility
  in a Ruby string beats every theme's rule at once (a classic sizing
  chain and a demo width once overrode nine themes) — the dictionary
  ledger now catches it, and two deliberate theme-side doctrines are
  protected by tests (the placeholder color rhea darkens for AA; the
  toggle's outline hover, which wins by rule order).
- Parts wear the source's `data-slot` vocabulary (the combobox's embedded
  engine is `combobox-*`, menus split `checkbox-item-indicator` /
  `radio-item-indicator`, the field's hint is `field-description`).
  `data-slot` is a public styling contract for host CSS — renaming one is
  a breaking change.
- An icon that is a part carries the part itself (`Icon::Component.new(name:,
  class: css(:part), data: { slot: … })`); never wrap an unsized icon in a
  span — it falls back to its 24px intrinsic box.
- Two ways to render a library component, chosen by who is authoring.
  Inside a component template (and its Ruby), render siblings by class —
  `render Poetry::Ui::Icon::Component.new(...)` — never through the
  `helpers` proxy: the `poetry_*` helpers are mixed into ActionView's
  base, not ViewComponent's, so `poetry_icon` is undefined here and
  `helpers.poetry_icon` couples the component to whatever view context
  is rendering (fine in a host page, wrong under an isolated render).
  The one sanctioned proxy use is a part that exists only as a helper
  (input-group addon/text/input, the table and sidebar parts, avatar
  and item groups). Host-side code — docs pages, previews, generated
  code, jumpstart overrides — uses the `poetry_*` helper: the registry,
  editor snippets, skills, and `poetry:check` key on helper names and
  do not parse `render Klass.new`. Instantiating a class in a host view
  is only for handing the instance to a sibling first (a Field's
  `control_attributes`).
- Stimulus wiring is declared in Ruby via the `use_stimulus` DSL (47
  components do); the StimulusContract gate verifies declarations against
  poetry-core's controllers manifest, and the registry / agent surface /
  docs all project from them — wire nothing by hand-writing `data-*`.
  Agent-callable actions are `tool` declarations after `use_stimulus`.
- `part` declares anatomy and every state a theme may style; the
  styled-state gate (`config/theme_states.yml`) fails a theme rule that
  styles a `data-*` state no part wearing that hook emits.
- DOM ids go through the StableId plumbing (`key:` derives dom_id-first,
  explicit `id:` wins); never mint bare random ids — keyed identity is
  what keeps Turbo morph and fragment caches honest (`poetry:check` warns
  on unkeyed components in loops and cache blocks).
- Utilities live where the harvest sees them: the template-class scan
  reads literal classes in templates, NOT strings interpolated from Ruby.
  Anything that must reach host safelists belongs in a Style dictionary
  element or a literal template attribute — an interpolated utility
  builds fine here and purges in every host.
- Templates must compile under `Herb::Engine` (`rake herb:compile`): no ERB
  output in an attribute NAME, no bare output in attribute position,
  `<%= tag.attributes(...) %>` only as the last thing before `>`.
- Templates build every element through `element_tag`, never through
  `content_tag` or `tag.div`, and `tag.attributes` takes its hash as an
  argument, never as a splat (`TemplateElementsTest`): a host that compiles
  with Herb's slots drops what a splat carries.
- Every public object is documented (YARD floors at 0, `yard:verify` fails
  on warnings); declarations carry their docs (`doc:` on `option`/`style`
  and on `renders_one`/`renders_many`, whose `renders:` keyword takes the
  slot lambda so the doc reads first; `slot_doc` only for docs declared
  away from the declaration); template-facing methods are `@api private`.

### The order inside a component class

Declarations first, then methods, and neither interrupts the other. The declarations run: identity (`internal_component!`, `helper`, `css_mode`), includes and constants, slots (`renders_one` / `renders_many`), `style` and `option` with their `validates`, `use_stimulus`, `tool`, `part`, `requires_content`, `troubleshoot`, and any `attr_*`. Then `initialize`, `before_render` or `call`; then the public methods, the instance-level agent hooks (`webmcp_tool_definition`) and a slot writer's override among them; then the attribute builders; then `private`. A method never sits between two declarations and a declaration never trails the methods. The one exception is a class-method hook an `include` consumes (BarChart's `value_axis_slot` before `CartesianFamily`), which must exist before that include and says so in its comment. `rake arch:order` checks this, `rake arch:check` runs the dependency rules in `Archspec.rb` (suppress a deliberate exception inline with `# archspec:disable-next-line <rule> -- reason`), and `rake arch:lint` runs the gem's Rubydex rules under `rubydex_linter/rules`; all three sit in the default task. `rake quality:report` prints the ten densest methods (flog) and the ten largest duplicates (flay), shipped code, tooling and templates apart; it is a report and a refactor queue, never a gate, so it stays out of the default task. `.mcp.json` runs the Rubydex MCP server (`bundle exec rdx mcp`) for an agent working in the checkout: exact declarations, references and descendants from the indexed workspace instead of a text search.

## Known traps

- Kill CSS transitions/animations before cross-style computed reads;
  double-rAF is NOT settled. Tailwind v4's `translate-*` is the `translate`
  property, not `transform`.
- Tailwind box-shadow never computes "none" while ring/shadow var plumbing is
  live — parse layers and filter transparent zeros.
- Preview sidecars are class-level; variant axes must be `style` attributes,
  not `option`s.
- `render SomeComponent.new(...) { "text" }` binds the block to `.new`, not
  `render` — the content silently vanishes and the element paints empty
  while DOM checks stay green. Use the `poetry_*` helpers (or parenthesize
  `render(Component.new(...)) { }`). The eval's `links_have_accessible_names`
  gate exists because the judge caught exactly this.
- A source rule's fixed-pixel offset only fits the text size it was tuned
  for (the questionnaire's 1.8px indicator nudge assumed 14px text; the
  text-xs themes needed 0.25px) — re-check offsets when a theme changes a
  row's type size.

## Standing rules

Releases: versions move in lockstep across the family, with internal
dependencies pinned exactly (`= VERSION`); bumps happen only on the
maintainer's explicit go. Publishing runs only through the tag-triggered
release workflow (OIDC trusted publishing) — never `gem push` by hand. The
CHANGELOG stays bare until 0.1.0; commit messages carry the record.
Sibling gems ride local paths in the Gemfile only when checked out side by
side; the lockfile is not committed; the gemspec's dev-only list keeps
tooling, tests, docs, scripts, and the ledgers out of the gem.

Commit per logical change; registry, safelist, and design-export artifacts
are generated — regenerate, don't edit.

Naming: "Poetry" is the product in prose; gem names, constants, and
identifiers stay as they are.

Third-party code: adapt only from MIT-compatible sources (MIT/ISC/BSD;
Apache-2.0 carries its notice). Copyleft (GPL/LGPL/AGPL), restricted-use,
and commercial sources are patterns-and-ideas only — never code. Every
adaptation: a THIRD_PARTY_NOTICES.md section (upstream, license, adapted
files, full license text) — that file is the canonical attribution; the
source URL lives there, and upstream is never named in code. An
adaptation change that doesn't touch THIRD_PARTY_NOTICES.md is
incomplete.
