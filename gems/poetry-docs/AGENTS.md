# AGENTS.md — poetry-docs

The poetryui.com documentation as a mountable engine (`Poetry::Docs`,
mounted at the root of a host's docs hostname), and the family's standing
install proof: the engine consumes the poetry gems from `../` in this
repository and a dummy host under `test/dummy` serves and tests it. Gallery
+ Demos + the blocks catalog + `/theming` with the nine-theme switcher +
guide pages (installation, forms, pagination, typography, optimistic-forms,
editors) + the machine surfaces (registry, skills, MCP, llms.txt, OpenAPI).
Versioned with the family and never published: a host takes it from this
repository at a release tag (`gem "poetry-docs", github: "roboruby/poetry",
tag: "vX", glob: "gems/poetry-docs/*.gemspec"`).

## Commands

- `bundle exec rake` — the default chain: `test` (includes the
  whole-gallery gates: every catalog page must 200 AND carry ≥1 example),
  `rubocop`, `poetry_docs:vendored:verify` (every vendored copy of the
  gems' CSS matches the gems), `poetry_docs:css:verify` (the committed
  stylesheet matches a fresh build)
- `bundle exec rake poetry_docs:css` — REQUIRED after any change that
  affects scanned classes (new pages, new examples, gem fragment changes);
  the build is `app/assets/builds/poetry_docs.css`, committed
- `bundle exec rake poetry_docs:vendored` — REQUIRED after ANY change to a
  gem's theme, tokens, stylesheet or dictionary classes, then rebuild the
  stylesheet. The docs render from their own copies of the gems' CSS: the
  install slots under `tailwind/poetry` (the safelist among them) and the
  nine wrapped `.style-<name>` theme files under `tailwind/styles`. The
  task runs `ruby script/build_style_registry.rb` (everything but the
  safelist, no Rails needed; `--check` lists stale files and writes
  nothing) and regenerates the safelist from the loaded gems. Never edit a
  copy by hand, the safelist included
- `bundle exec rake poetry_docs:refresh` — the skills (`.claude/skills`),
  the API reference (`data/api`), the changelog (`data/changelog.json`),
  the search index (`data/search-index.json`),
  the vendored CSS and the stylesheet; CI's "Reference data is fresh" job runs it and fails
  on a diff, and the release train runs it at bump time
- `bundle exec rake poetry_docs:changelog` — `/changelog`, its feed and the
  New and Updated badges read `data/changelog.json`, built from every gem's
  CHANGELOG.md. Only a dated `## [X] - date` is a release, so the file
  changes when a release is dated or a released entry is edited, and the
  changelog test fails until it is written again. A release's catalog (what
  it added) is read from its `vX` tag once and then kept in the file; the
  release being dated, with no tag yet, takes the tree's catalog. Never edit
  the file by hand
- `bundle exec rake poetry_docs:previews` — REQUIRED after adding a component,
  chart, motion effect or block (`MISSING=1` takes only the new pictures), and
  after changing how one looks (`ONLY=components/button`): the gallery
  indexes (`/components`, `/charts`, `/motion`, `/blocks`) show a picture of
  each entry's first example, in light and in dark, committed under
  `app/assets/images/poetry_docs/previews`. The task starts the dummy app on
  a free port, drives the Chrome the screenshot tool finds and frames each
  shot with ImageMagick's `magick`, keeping a picture whose page looks the
  same, so a full run rewrites only what changed; the gallery
  test fails while an entry has no picture
- `bin/dev` — the dummy host on port 4110 (`PORT=` to change); it runs
  `rails server` from `test/dummy`, no watcher, so rebuild the stylesheet by
  hand. Headless sessions: `cd test/dummy && bundle exec rails server -p
  4110 -d` (pid in `test/dummy/tmp/pids/server.pid`)
- `bundle exec rake check` — `poetry:check` over the engine's templates and
  Ruby, on demand (not a gate: the check resolves a host's own helpers
  from the host root, so the docs' `poetry_pagy_nav` reads as unknown)

## Shape

- Controllers under `Poetry::Docs`, inheriting the engine's own
  `ApplicationController` (the docs layout, `stale_when_importmap_changes`,
  no host filters). Their templates live under `app/views/poetry/docs/`;
  the partial trees rendered by explicit path (`examples/`, `shared/`,
  `kaminari/`) stay at the top of `app/views/`. Explicit renders into the
  namespaced directories spell the prefix (`render "poetry/docs/docs/page"`).
- `app/lib/poetry/docs/*` holds the catalog, the markdown mirrors, the
  reference, the search index, the skill catalog and the demo scripts;
  views and tests name them in full (`Poetry::Docs::DocsCatalog`).
- Files on disk resolve from `Poetry::Docs.root`, never `Rails.root`: the
  example sources the Code tabs show, the data files, the skills.
- The layouts link `poetry_docs.css` and name `poetry_docs/application` as
  the importmap entry point, which starts the docs' own Stimulus
  application and registers the docs controllers (`app/javascript/
  poetry_docs/controllers`, bare identifiers) and the gems'. A host's
  JavaScript and stylesheet never load on a docs page. Icons and the hero
  media ride Propshaft under `poetry_docs/`; nothing is served from `public/`.
- The Tailwind sources live under `tailwind/` at the engine root, never
  under `app/assets/` (an `application.css` there would shadow the host's).
- The MCP mount and the skills pass `app_root: Poetry::Docs.root`, so a
  host's own components never reach poetryui.com's agent surfaces.
- Subscriptions read `Poetry::Docs.config.beehiiv_api_key` /
  `beehiiv_publication_id` (or the `BEEHIIV_*` environment); a host sets
  them in an initializer.

## Conventions

- Pages are registry-driven: add entries via DocsCatalog; the sidebar, ⌘K
  palette, and both whole-gallery gates pick new pages up automatically.
- Examples are self-contained partials riding the shared Preview/Code tabs
  (+ an "Open standalone" link per frame: /examples/:section/:slug/:name,
  and /examples/blocks/:slug for blocks - viewport-scale, no containment recipes
  renders just the partial in the bare `example` layout; the two
  data-dependent sets — pagination guide, interactive demo — share their
  prep via the ExampleData concern so it can't fork);
  the example frame is ITSELF a line-variant poetry_tabs — scope any
  automated queries to the demo's own group, never the first
  `.cn-tabs-trigger` on the page.
- Exactly ONE `style-<name>` class lives on `<html>` at all times
  (server-rendered `style-default`, pre-paint localStorage swap). Never ship
  an unscoped visual theme layer.
- The Chat Replay demo is the deterministic replay rig: Poetry::Ui::Chat frames stream
  as versioned vreplace Turbo Streams over SSE (ChatReplayController;
  the custom action @poetry/agent registers from the entry point applies only strictly-newer
  data-version frames). State is entirely URL params - streams must stay
  byte-identical per URL, and the closing batch must remove the
  turbo-stream-source (SSE reconnects replay otherwise).
- Every docs page serves a markdown mirror - append `.md` to its URL or
  send `Accept: text/markdown`. Controllers implement `markdown_mirror`
  (the MarkdownMirror concern serves it on either signal; a page without
  one answers 406, never a MissingTemplate 500). Discovery surfaces: root
  `/llms.txt` (DocsCatalog-generated, `/llms-full.txt` redirects into
  poetry-ui's engine), `/openapi.json` + `/.well-known/api-catalog`, skills at
  `/.well-known/skills/` (with an `agent-skills` alias); HTML pages
  advertise their twin via `<link rel="alternate">` + the HTTP `Link`
  header. robots.txt and `/sitemap.xml` are DYNAMIC (MachineController) -
  absolute URLs derive from the request host (poetryui.com in production,
  127.0.0.1 locally - nothing hardcodes a domain); robots carries
  Content-Signal + the sitemap pointer. A new machine endpoint gets an ENDPOINTS row in
  MachineController - the openapi test GETs every documented path, so the
  description can't drift into a document that lies.

## The one hard rule

**Never run `poetry:install` here, in the engine or in `test/dummy`.** It
would re-inject the `style-default.css` slot imports into the Tailwind
entry, and an unscoped visual layer leaks omitted-token defaults through
the scoped style registry (see the warning comment in
`tailwind/application.css`). To refresh the AGENTS.md pointer section
alone, run `rails g poetry:agents` from `test/dummy` with the destination
set to the engine root.

<!-- poetry:agents:begin -->
## Building UI with Poetry (130 components + 11 blocks)

- FIRST MOVE on any UI brief: call the poetry MCP `compose` tool with the
  task text, before writing any ERB. It routes to the matching vetted
  block (source included, adapt in place - the winning path for screens)
  or to the right components. No MCP? `bin/poetry start <the task>` gives
  the same answer from a shell, and `bin/poetry` lists what else it has
  (both come with the poetry-agent gem; with no `bin/poetry` in the app
  yet, or no poetry-agent in its bundle: `bin/rails g poetry:block --list`,
  and start from the closest block). Composing a screen from scratch when a
  block matched is the known losing path.
- Compose with the `poetry_*` helpers (and the app's own components through
  the helpers they declare with `helper :name`); never hand-write `cn-*`
  classes, raw hex/oklch colors, or off-scale arbitrary values - tokens and
  variants carry the design.
- An app component written on the DSL declares `helper :name`; that makes it
  first-class on check, llms.txt and the skill. `bin/rails poetry:registry`
  (commit the file) exposes it to the MCP server too; `poetry:verify` fails
  when that file is stale. The app's own Stimulus controllers join the same
  way: `bin/rails poetry:stimulus:manifest` (commit the file) makes them
  validate like Poetry's - `use_stimulus` by Symbol, template wiring in
  check, their API in the registry; generate the manifest BEFORE declaring
  a controller by Symbol (a Symbol not in the manifest fails at class load).
  A controller the reader cannot describe is named in the task output; an
  entry written by hand in the same file is kept across regenerations.
- Machine catalog: `/poetry/llms.txt` (index + blocks) and `/poetry/llms-full.txt`
  (full contracts + Stimulus wiring: targets / values / actions / events)
  for every component counted above: the charts, motion and island
  components follow poetry-ui's when those gems are bundled.
- Check comes LAST: `bin/poetry check <the files you wrote>` as the FINAL
  action, after the last edit (unknown components/slots/variants/wiring,
  icon names, enum values, typed-slot props, helper + setter arity,
  yield-less blocks, setter keywords, required content blocks,
  required slots, component templates Herb will not compile,
  did-you-mean, `--json` for JSON; it does not boot the app. No
  `bin/poetry` in the app yet, or no poetry-agent in its bundle:
  `bin/rails poetry:check`.
  `poetry:install` adds the `herb` gem it parses with, unless Rails
  brings it). An edit
  made after your last check is unverified markup - re-run it. Mailer
  templates (`*_mailer/`, the mailer layout) keep their inline colors:
  email has no tokens, so the raw-color rule is quiet there. Values that
  arrive from data meet a runtime tier: an off-list variant or a missing
  required option raises at construction in development and test.
- Faster: the `poetry` MCP server (`.mcp.json`: command `bundle`, args
  `["exec", "poetry-agent"]`, the poetry-agent gem) serves thirteen tools from the live registry
  with no app boot - `compose`, `build_page`, `list_components`,
  `describe_component`, `check`, `list_blocks`, `describe_block`,
  `list_recipes`, `find_icon` (which icon means this), `get_skill`, `guidance`,
  `report_feedback` (a link that reports what got in the way or could be better; nothing is
  sent), and
  `screenshot` (a picture of a page of the running app: look before you call a screen done);
  with poetry-figma bundled it adds six `figma_*` tools, nineteen in all.
  Prefer `compose` (or `build_page` for a
  whole screen) to start, and its `check` tool when iterating (pass `path:`
  for a file you wrote: one short call however long the page). Wire it
  into the editors in use with `bin/rails g poetry:editor` (MCP
  configs for VS Code / Cursor / Claude Code / Codex / Gemini CLI /
  OpenCode, a paste-block for Claude Desktop / Zed / Devin Desktop /
  RubyMine, plus registry-driven snippets).
- Browser agents (WebMCP): opt a rendered component into the user's own
  agent with `webmcp: "name"` on the helper call - Combobox, Composer,
  Dialog, Sheet, Drawer, and Tabs declare tools (`describe_component` at `full` lists them);
  declare a form as a tool with `poetry_webmcp_form(tool: { name:,
  description: })` (autosubmit is GET-only). Needs the poetry-agent gem and
  `registerPoetryAgent(application)`; `poetry:check` gates the opt-ins.
- One visual theme per app (chosen at install with `--theme`); components
  read tokens, never restate them.
- Component identity: pass `key:` (a record, or a literal string) on any
  Poetry component inside a collection loop, a fragment-cache block, or
  a broadcast partial - keyed ids follow the record across Turbo morph
  reorders and stay stable inside cached fragments, where random ids
  force replacement. `key: record` derives via dom_id (a host `to_key`
  override propagates); explicit `id:` wins outright; repeated NEW
  records need explicit keys. `poetry:check` warns on unkeyed
  components in cache blocks and loops. Full story: the Stable IDs guide on the Poetry docs site.
- Upgrading Poetry gems: after a `bundle update` that names every
  Poetry gem in the Gemfile (they pin each other to one version),
  re-run `bin/rails g poetry:install` - the vendored token/theme/safelist
  files refresh (the installed theme sticks; `--theme` switches;
  never `--force`: the files it seeds for the app to own - base.css,
  typeset.css, the initializer, `bin/poetry`, the check test, the
  components manifest - are left alone, but for the manifest's
  `editors:` and `ci:` keys),
  new wiring appends, this section and the skills regenerate. Then
  rebuild CSS and run the suite. `bin/rails g poetry:diff` reports
  where copied-in components drift from the installed gems.
- `bin/rails g poetry:scaffold_templates` retargets the STANDARD
  `rails g scaffold` to emit Poetry-composed views (DataTable index
  with URL state, forms on the Poetry form builder - one `f.input`
  per attribute) plus a matching controller - prefer scaffolding
  over hand-writing CRUD views.
- Claude Code skills: `poetry` (component contracts by family),
  `poetry-design` (theme / compose / audit / study / figma / paper -
  the taste layer), and `poetry-component` (anatomy / documentation /
  audit - the authoring layer) live under `.claude/skills/` - load
  `poetry` whenever writing ERB, `poetry-design` whenever composing a
  page or screen, BEFORE building (any page task is a design task,
  not only ones that mention design), and `poetry-component` whenever
  authoring or reviewing an app-owned component. Install/refresh:
  `bin/rails g poetry:skill`.
- Design interop: `bin/rails poetry:design:export` writes this app's
  DESIGN.md (tokens + treatment) for external design skills.
- Overriding the theme: token-level restyling goes through
  `poetry:design:import` (design-overrides.css) - which also ingests a
  Figma variables export (`bin/rails "poetry:figma:import[export.json]"`)
  or a Paper "Copy theme" (`bin/rails "poetry:paper:import[theme.css]"`),
  dropping any swatch that fails WCAG AA. Host CSS that targets
  theme-owned `cn-*` classes is allowed ONLY as a declared
  override - a dated, reasoned entry under `overrides:` in
  config/poetry_components.yml (`bin/rails poetry:design:overrides`
  reports drift and prints the paste-ready declaration). Declare
  only after the user confirms intent; never declare to skip a fix. A
  kit's own `cn-*` classes are the app's, not overrides - prefix them
  (`cn-acme-*`) and never declare them.
<!-- poetry:agents:end -->
