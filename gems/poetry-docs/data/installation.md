# Installing Poetry in a Rails app - agent instructions

Concise, imperative setup for a coding agent adding Poetry to a Rails 8 app
(importmap + tailwindcss-rails). The human guide is at `/installation`; this
file is the copy-and-follow version.

## Requirements

- Ruby >= 3.4, Rails ~> 8.0
- Tailwind CSS v4 via `tailwindcss-rails` (standalone CLI; no Node required)
- Stimulus >= 3.2 (importmap is fine; no build step needed)

## 1. Add the gems

```ruby
# Gemfile
gem "poetry"               # the library: poetry-core + poetry-ui + poetry-lucide at one version
gem "poetry-agent"         # the agent surfaces: the MCP server, `bin/poetry check` and `start`, WebMCP, AG-UI, A2UI
# gem "poetry-charts"      # optional: server-rendered SVG charts (install with --charts)
# gem "poetry-motion"      # optional: animated effects (install with --motion)
# gem "poetry-island"      # optional: client islands for an editor, a map or a canvas
# gem "poetry-tabler"      # optional icon sets: poetry-tabler, -hugeicons, -phosphor, -heroicons, -simple_icons, -solar, -blode
# gem "poetry-figma"       # optional, for development: a Figma library from your components, designs back as ERB (/figma)
# gem "poetry-simple_form" # optional: the migration bridge from simple_form
# gem "poetry-extract"     # optional: extract a theme from a live site
# gem "poetry-jumpstart_pro", group: :development # optional: re-skin a Jumpstart Pro app (see below)
```

Then `bundle install`. The umbrella does not bring poetry-agent; keep it in
the Gemfile for the agent workflow. The MCP server and the `bin/poetry`
commands that read the catalog (`check`, `start`, `show`, `search` and the
rest) come from it. Without it, the check runs as `bin/rails poetry:check`.

The gems release in lockstep and pin each other to the same version, so an
update names every Poetry gem the Gemfile holds, icon sets included (see
Upgrading).

## 2. Run the installer (idempotent - it is also the upgrade path)

```bash
bin/rails g poetry:install --theme default   # themes: default vega nova mira rhea maia luma lyra sera
bin/rails tailwindcss:build                  # or bin/dev
```

It vendors the token/theme CSS under `app/assets/tailwind/poetry/`, injects
the Tailwind `@import` lines, registers the Stimulus controllers, mounts the
engine (`/poetry/llms.txt`), writes `bin/poetry` (the command line), and
writes the `AGENTS.md` section and the Claude Code skills. It also pins
`@rails/activestorage` and starts it when the app has Active Storage, adds
`.poetry/audit/` to `.gitignore`, and with poetry-agent bundled vendors
`poetry/agent.css` and registers its runtime.

- `--charts` wires poetry-charts and `--motion` wires poetry-motion (its
  tokens stylesheet and its controllers); each stops before writing anything
  when its gem is not in the bundle.
- poetry-island needs no flag: with the gem bundled, the installer registers
  its controller and pins `app/javascript/islands/` as `islands/*`.
- An icon set needs only its Gemfile line, and so does poetry-figma, a
  development tool the Figma guide (`/figma`) sets up.

Vendored files and the skills refresh on every run. The files it seeds for
the app to own (`base.css`, `typeset.css`, the initializer, `bin/poetry`,
`test/poetry_check_test.rb`, `config/poetry_components.yml`) are written once;
in the manifest the installer keeps only its `editors:` and `ci:` keys up to
date, and when one changes it writes that key's own lines again: a manifest
that holds comments keeps every other line as written, comments included,
and one with no comment in it is written again whole, as YAML. `poetry:add`
and `poetry:update` record what they copy in the same file and write it
whole each time, so a comment does not outlast them.

If `app/javascript/controllers/index.js` is absent, register the controllers
yourself (the lines for an optional gem only when it is bundled; importing a
gem that is not bundled breaks the whole entry point):

```js
import { registerPoetryControllers } from "@poetry/controllers"
registerPoetryControllers(application)

// with poetry-agent: WebMCP, rendered components' tools for the user's browser agent
import { registerPoetryAgent } from "@poetry/agent"
registerPoetryAgent(application)

// with poetry-charts
import { registerPoetryChartsControllers } from "@poetry/charts"
registerPoetryChartsControllers(application)

// with poetry-motion
import { registerPoetryMotionControllers } from "@poetry/motion"
registerPoetryMotionControllers(application)

// with poetry-island
import { registerPoetryIslandControllers } from "@poetry/island"
registerPoetryIslandControllers(application)
```

For pre-paint dark mode, put `poetry_color_scheme_script` in your layout
`<head>`.

### In a Jumpstart Pro app

Use the Jumpstart Pro installer instead of step 2. It runs `poetry:install`,
reconciles Jumpstart's stylesheets with Poetry's tokens and components, and
installs Poetry recreations of the app's screens as `app/views` overrides.
It needs Jumpstart Pro on Rails 8 authentication and a migrated development
database.

```bash
bin/rails db:prepare
bin/rails g poetry_jumpstart_pro:install   # every category; name some to install a subset
bin/rails tailwindcss:build
bin/rails poetry:check
```

The details, including upgrading and removing it, are at `/libraries/jumpstart-pro`.

## 3. Render a component

```erb
<%= poetry_button(variant: :default) { "Save" } %>
```

Every component has a `poetry_<name>` helper. Compose through helpers,
variants, and theme tokens - never hand-write `cn-*` classes or raw
hex/oklch (`bin/poetry check` flags it).

## 4. Own a component (optional)

```bash
bin/rails g poetry:add button dialog    # copies source into app/components; yours to edit
bin/rails g poetry:block app-shell      # a composed-screen starting point
```

Restart the server after `poetry:add` so the local copies take precedence.

## 5. Wire the agent surface

```bash
bin/rails g poetry:editor               # MCP configs + snippets + the check hook for your editors (see /editors)
```

Or add the MCP server by hand:

```json
{ "mcpServers": { "poetry": { "command": "bundle", "args": ["exec", "poetry-agent"] } } }
```

When composing with the MCP: call `compose` FIRST, build from primitives, and
run `check` LAST (a PASS verdict, not an eyeball). From a shell,
`bin/poetry check <the files you wrote>` lints them against the contracts
without booting the app; without poetry-agent in the bundle, or with no
`bin/poetry` yet, run `bin/rails poetry:check` (`poetry:install` adds the
`herb` gem it parses with, unless Rails brings it).

## 6. Bring a design in (optional)

```bash
bin/rails "poetry:figma:import[variables.json]"   # a Figma variables export -> AA-gated theme
bin/rails "poetry:paper:import[paper-theme.css]"  # a Paper "Copy theme"     -> AA-gated theme
```

Swatches that fail WCAG AA are dropped and reported, never shipped.

## Content Security Policy

A component writes a value that belongs to one instance (a Progress bar's
width, a chart's legend swatch) as a `style` attribute. If the app sends a
Content Security Policy, allow style attributes and nothing else:

```ruby
# config/initializers/content_security_policy.rb
Rails.application.configure do
  config.content_security_policy do |policy|
    # ...your policy...
    policy.style_src_attr :unsafe_inline   # style attributes, and nothing else
  end
end
```

- What Poetry writes inline carries the request's nonce: the two scripts
  (`poetry_color_scheme_script`, `poetry_id_integrity_script`) and the
  `<style>` block a chart writes for its series colors. Nothing to set.
- Keep the nonce in the session: Turbo keeps the first page's policy, and a
  nonce made new for every request stops matching on the next visit. Not with
  `request.session.id`, as Rails' file does: it is empty while a page renders
  for a visitor with no session cookie, so the first page's inline scripts
  (the import map among them) are refused. Store one instead:

  ```ruby
  # config/initializers/content_security_policy.rb, in place of Rails' generator
  config.content_security_policy_nonce_generator = lambda do |request|
    request.session[:csp_nonce] ||= SecureRandom.base64(16)
  end
  ```
- A chart rendered in a job has no nonce, so its series colors are refused:
  broadcast a refresh and let the page render the chart in a request.

## Upgrading

```bash
bundle update poetry poetry-agent poetry-charts poetry-motion   # every Poetry gem in the Gemfile, icon sets included
bin/rails g poetry:install     # refreshes the vendored CSS/safelist and the skills; your theme choice sticks
bin/poetry doctor              # what is still behind the gems, with the line that fixes each
bin/rails tailwindcss:build
bin/rails test
```

Every Poetry gem pins its siblings to its own version: a gem left out of the
`bundle update` keeps the whole family on the old version. Gem-owned code
upgrades with the update; the re-run refreshes what is vendored into the app.
`bin/rails g poetry:diff` reports where your copy-ins stand.

From 0.2.0 a helper refuses an inline script it is handed: an `on…` keyword
that is not one of its options (`onclick:`) and a `javascript:` address raise
in development and test. `bin/rails poetry:check` reports each one written in a
template as `inline-script`; move it to a Stimulus action, or pass your app's
own script in `trusted_attributes:` (the Stimulus guide, /stimulus#inline-scripts).
