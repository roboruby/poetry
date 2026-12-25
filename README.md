# poetry

The AI-native frontend framework for Rails — a shadcn/ui-parity design system and component library built on ViewComponent, Hotwire, and Tailwind, designed so coding agents compose UI inside a constrained design system.

Documentation, live component previews, and guides are at [poetryui.com](https://poetryui.com).

This is the umbrella gem. One line installs the library proper: the engine, the components, and the default icon set. Everything else in the ecosystem is opt-in and listed below.

## Repository layout

This repository holds the whole family. Each gem keeps its own bundle, tests and gates, and resolves its siblings from the tree beside it.

- `gems/` — poetry-core, poetry-lucide, poetry-charts, poetry-motion, poetry-island, poetry-extract, poetry-ui, poetry-agent, poetry-simple_form, poetry-jumpstart_pro, poetry-figma and seven more icon sets, one directory each, and poetry-docs, the poetryui.com documentation as an engine that documents and tests the family from the tree (versioned with the family, not published)
- `tools/releaser/` — the release tooling; `VERSION` at the root is the single source of truth for every gem in the family
- this directory — the umbrella gem

Work inside a gem's directory: `bundle install`, then `bundle exec rake` runs its default chain. At the root, `bundle exec rake family` runs every gem's chain in publish order, then the umbrella's. Before a change lands, `bin/gate --since <ref>` runs only the chains the change can reach and takes the ones that already passed on the same files from its store; `--plan` shows what it would run and why.

## What the umbrella installs

### [poetry-core](https://github.com/roboruby/poetry/tree/main/gems/poetry-core) — the engine and the component DSL

The framework layer every other gem builds on. It ships the Rails engine, the `Component` base class, and the DSL that gives a component its vocabulary: style axes with variants, typed options, named parts, and slots, each of which projects into the machine-readable registry. The Stimulus integration lives here too, with the `use_stimulus` declarations that wire controllers, targets, values, and actions from Ruby, plus the vendored positioning engine the overlays share.

Core also owns the design-token foundation: the semantic token set, the Tailwind theme layer built from it, and the `DESIGN.md` interop that lets a theme round-trip as a document. The preview and testing infrastructure, the registry builder, and the agent-text generators (the `llms.txt` projection and the installable skills) are shared here so every gem in the family speaks with one voice.

### [poetry-ui](https://github.com/roboruby/poetry/tree/main/gems/poetry-ui) — the components

The component library itself: 96 components covering forms, overlays, data display, feedback, navigation, chat, and layout, built entirely on poetry-core's public DSL and exposed to views as `poetry_*` helpers. Every component is accessible by construction, themeable through the token layer, and legible to agents through the registry that the helpers, the docs, and the MCP tools all read.

Beyond components it carries nine complete visual themes, a model-bound form builder that derives labels, hints, errors, and aria from the model (`form_with(model:, builder: Poetry::Ui::FormBuilder)`), eleven vetted blocks for whole screens (app shell, top nav, page header, data index, section card, stepper, action bar, destructive panel, chat, dashboard, pricing), and the agent surface: the `poetry:install` generator that writes the Claude Code skills, `bin/rails poetry:check` for verifying composed markup, and the registry served for `poetry:add`.

### [poetry-lucide](https://github.com/roboruby/poetry/tree/main/gems/poetry-lucide) — the default icon set

Lucide's 1,890 icons, with its 264 renamed names kept as aliases, vendored at a pinned upstream commit and sanitized at vendor time, so rendering an icon never parses SVG, never sanitizes, and never touches the network. The set registers with poetry-core's icon registry, which is what `poetry_icon(name: :"circle-check")` and every icon-bearing component resolve against. A wrong name raises in development with a did-you-mean suggestion, `bin/rails poetry:check` catches literal names before that, and in production a configured fallback glyph renders instead of a 500.

## Installation

Poetry needs Ruby 3.4 or newer, Rails 8, Tailwind CSS v4 through `tailwindcss-rails`, and Stimulus 3.2 or newer (importmap works; there is no build step).

```ruby
# Gemfile
gem "poetry"
gem "poetry-agent"   # the agent surfaces: the MCP server and `bin/poetry check`
```

```bash
bundle install
bin/rails generate poetry:install
```

The generator wires the Tailwind entry point, registers the Stimulus controllers, mounts the engine, writes `bin/poetry`, and writes the agent skills into `.claude/skills/`. From there, `poetry_button`, `poetry_dialog`, `poetry_data_table` and the rest are available in every view.

The umbrella does not bring poetry-agent, and the agent workflow needs it: the MCP server and the `bin/poetry` commands that read the catalog (`check` and `start` among them) come from it. Without it, the check runs as `bin/rails poetry:check`. The [installation guide](https://poetryui.com/installation) covers themes, the optional gems and upgrades.

### In Claude Code, before there is an app

The same skills ship as a Claude Code plugin from this repository, for a session that has no Rails app in front of it yet:

```
/plugin install poetry --marketplace roboruby/poetry
```

On a Claude Code older than 2.1.275, add the marketplace first: `/plugin marketplace add roboruby/poetry`, then `/plugin install poetry@poetry`. The plugin carries the three skills the generator writes (`poetry`, `poetry-design`, `poetry-component`) and one for reading the documentation site. Inside an app, prefer the generator's copies: they are written from the versions in your bundle.

## Additional ecosystem gems

Add what you use; nothing here is pulled in by the umbrella. The family releases in lockstep, and every gem pins its siblings to its own version, so add these without version constraints and Bundler resolves them to the umbrella's release.

### [poetry-charts](https://github.com/roboruby/poetry/tree/main/gems/poetry-charts) — server-rendered SVG charts

Eight chart types (area, bar, line, pie, radar, radial bar, scatter, composed) whose geometry is computed in Ruby: data to domains to scales to ticks to points to paths, with d3-scale and d3-shape semantics and recharts' nice ticks. The finished chart ships in the initial HTML, so it is valid with JavaScript disabled, in print, in PDFs, and in email, and it is themed by CSS variables so dark mode flips without a re-render.

A small Stimulus layer adds tooltips, legends, and active states by reading coordinates the server embedded, with zero client-side chart math. Engines stay swappable behind a closed, versioned chart spec, with a Chart.js adapter as the reference. Install with `bin/rails generate poetry:install --charts`.

```ruby
gem "poetry-charts"
```

### [poetry-motion](https://github.com/roboruby/poetry/tree/main/gems/poetry-motion) — animated effects

Twenty-one effects whose finished state the server renders, so a page reads right before any script runs, in print, and for a reader who asked for less motion: layout transitions, pointer effects such as the magnetic button and the tilt card, text effects, scroll-linked values, canvas effects, drag, a marquee and animated backgrounds. The animation engine loads only when an element asks for it, and one motion policy handles reduced motion and the Turbo cache for every effect. Install with `bin/rails generate poetry:install --motion`.

```ruby
gem "poetry-motion"
```

### [poetry-island](https://github.com/roboruby/poetry/tree/main/gems/poetry-island) — client islands

The declared exception for state that lives on the client and changes many times a second: an editor, a map, a canvas. `poetry_island(import: "islands/map", props: { ... })` mounts a module from the importmap over a server-rendered shell, one controller handles the Turbo lifecycle, and the state leaves through a form field. With the gem in the bundle, `bin/rails generate poetry:install` registers the controller and pins `app/javascript/islands/` as `islands/*`.

```ruby
gem "poetry-island"
```

### Icon sets beyond Lucide

[poetry-tabler](https://github.com/roboruby/poetry/tree/main/gems/poetry-tabler), [poetry-hugeicons](https://github.com/roboruby/poetry/tree/main/gems/poetry-hugeicons), [poetry-phosphor](https://github.com/roboruby/poetry/tree/main/gems/poetry-phosphor), [poetry-heroicons](https://github.com/roboruby/poetry/tree/main/gems/poetry-heroicons), [poetry-simple_icons](https://github.com/roboruby/poetry/tree/main/gems/poetry-simple_icons), [poetry-solar](https://github.com/roboruby/poetry/tree/main/gems/poetry-solar) and [poetry-blode](https://github.com/roboruby/poetry/tree/main/gems/poetry-blode) vendor seven more sets the way poetry-lucide vendors Lucide: pinned to an upstream commit, sanitized at vendor time, each style one packed file registered under its own library key. `poetry_icon(name: :house, library: :phosphor_bold)` names the style per icon, `bin/rails poetry:check` validates the name against that library, and Simple Icons' brand logos carry their brand colors through `Poetry::SimpleIcons.brand`. Solar's icons are 480 Design's, under CC BY 4.0: every one renders with its credit inside the svg, and the rest of Poetry keeps its own license. Each set is its own gem, added with its Gemfile line alone, and has a page on poetryui.com, such as [Tabler](https://poetryui.com/icons/tabler).

### [poetry-agent](https://github.com/roboruby/poetry/tree/main/gems/poetry-agent) — the agent surfaces

Every surface through which an agent reaches the component contract, projected from the same registry the other gems build: the boot-free `poetry-agent` MCP server for coding agents (`compose`, `build_page`, `describe_component`, `check`, `get_skill`, and friends over stdio, with an HTTP mount for hosted agents) and the `bin/poetry` commands that give the same answers from a shell (`check`, `start`, `show` and the rest); the WebMCP runtime, which registers a rendered component's declared tools with the browser's agent when a call opts in; the AG-UI relay, a Rails client of the Agent-User Interaction protocol that runs an agent and renders its events as Turbo Streams; the A2UI catalog, which projects the registry into an A2UI catalog document; the A2UI renderer, which folds an agent's surface messages into rendered Poetry components; and MCP Apps in both directions, the app's own screens inside a chat and other servers' apps inside a page.

Loading the gem is the integration: it registers its controllers with poetry-core, pins its JavaScript, and adds the origin-trial middleware, which stays inert until tokens are configured. Its only runtime dependency is poetry-core.

```ruby
gem "poetry-agent"
```

### [poetry-extract](https://github.com/roboruby/poetry/tree/main/gems/poetry-extract) — domain in, theme out

Point it at a public website and get back a `DESIGN.md` document plus deterministic design tokens, ready for Poetry's AA-gated theme importer. It fetches the site's styleguide, brand, screenshot, and homepage markdown, composes the `DESIGN.md` in one Claude call, derives a Tailwind v4 theme and CSS `:root` tokens deterministically from it, and hands the result to the importer that refuses any theme failing the contrast gate.

```ruby
gem "poetry-extract"
```

```bash
bin/rails "poetry:design:extract[stripe.com]"
```

### [poetry-figma](https://github.com/roboruby/poetry/tree/main/gems/poetry-figma) — your components in Figma

`bin/poetry figma push` renders the app's own components, with its stylesheet, theme and overrides, reads them in headless Chrome and builds them in Figma as real component sets: a variant for each combination of style axes and states, text, icons and slots as properties, and colors and sizes bound to variables named after the app's tokens. A designer's edits come back as token edits, override rules and `poetry_*` ERB that you review before they reach the app. The Figma plugin ships built inside the gem. It needs Figma's desktop app (the free plan is enough), Chrome and the cuprite gem; the [Figma guide](https://poetryui.com/figma) covers the bridge and the round trip.

```ruby
gem "poetry-figma", group: :development
```

### [poetry-simple_form](https://github.com/roboruby/poetry/tree/main/gems/poetry-simple_form) — the migration bridge

For apps already on simple_form. One initializer re-maps every simple_form input type onto classes that render whole Poetry fields through the form builder, so existing `f.input` and `f.association` calls keep working, now with label, hint, error, and aria derived from the model exactly as the native builder does. The controls simple_form never had are one `as:` away, `simple_form.*` i18n keys keep resolving, and removing the initializer restores stock rendering instantly. The bridge exists so views can migrate to the native builder at their own pace.

```ruby
gem "poetry-simple_form"
```

```bash
bin/rails generate poetry:simple_form:install
```

### [poetry-jumpstart_pro](https://github.com/roboruby/poetry/tree/main/gems/poetry-jumpstart_pro) — the Jumpstart Pro installer

For apps built on Jumpstart Pro. One generator installs Poetry recreations of the app's screens as `app/views` overrides, which Rails resolves ahead of the Jumpstart engine's originals: sign in and sign up, the app shell, accounts and teams, API tokens, notifications, announcements, billing and pricing, the checkout page, the public pages, the error pages and the admin dashboard. It runs `poetry:install` when the app needs it, reconciles Jumpstart's stylesheets with Poetry's tokens and components, and updates the selectors in Jumpstart's own tests that assert on the replaced markup. The gem ships only Poetry views, never Jumpstart's source; delete an override to fall back to Jumpstart's view.

```ruby
gem "poetry-jumpstart_pro", group: :development
```

```bash
bin/rails generate poetry_jumpstart_pro:install
```

## Community items

Components, blocks and restyles the gems do not ship, many of them adapted from other libraries, are listed at [poetryui.com/community](https://poetryui.com/community) with a screenshot and a page each, and kept in [roboruby/poetry-registry](https://github.com/roboruby/poetry-registry). `bin/rails g poetry:add @poetry/<name>` copies one into the app, where its files are yours to edit, and an item adapted from another library brings that library's license notice into the app's `THIRD_PARTY_NOTICES.md`. The guides cover [installing](https://poetryui.com/community-items) an item and [updating](https://poetryui.com/community-updates) it.

## Demo

### [Poetry in Motion](https://github.com/roboruby/poetry_in_motion) — generative UI on Rails

A Rails app whose screens are composed while you talk. You ask an operations analyst about a synthetic bank (50,000 customers, a million transactions) and the analyst answers through [RubyLLM](https://rubyllm.com) by building the workspace around the conversation out of Poetry components: KPI rows, tables, charts, customer cards, filter forms, and buttons that ask the next question for you. Surfaces talk back, so a button or a filter inside one becomes the next turn, and follow-ups update the surface in place rather than adding a duplicate.

It is the reference implementation for Poetry's RubyLLM installer, what `rails g ruby_llm:chat_ui` scaffolds rebuilt on Poetry's chat components, and it runs the umbrella together with poetry-charts and poetry-agent, so it is the quickest way to see the library, the charts, and the agent surfaces working in one app. Clone it, add an OpenRouter key, and `bin/setup` imports the bundled dataset in about thirty seconds.

## Status

Released, and in use: every gem in the family is on RubyGems, released together at one version, and [poetryui.com](https://poetryui.com) runs on it. Until 1.0, a minor version can carry breaking changes; each one is marked BREAKING in its gem's CHANGELOG, with what to change.

## License

Available as open source under the terms of the [MIT License](https://opensource.org/licenses/MIT).
