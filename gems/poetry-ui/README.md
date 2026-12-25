# poetry-ui

Server-rendered UI components for Rails — the shadcn/ui component set as
ViewComponents on Stimulus, with nine complete visual themes, a
machine-readable component registry, and a full agent surface (llms.txt,
MCP, Claude Code skills, `bin/poetry check`). Published on RubyGems as
`poetry-ui`; the `poetry` umbrella installs it with poetry-core and
poetry-lucide.

Documentation: https://poetryui.com/libraries/ui

## Install

Requirements: Ruby 3.4 or newer, Rails 8, Tailwind CSS v4 through
`tailwindcss-rails`, and Stimulus 3.2 or newer (importmap works; there is
no build step).

```ruby
# Gemfile
gem "poetry-core"
gem "poetry-ui"
gem "poetry-lucide"     # default icon set
gem "poetry-agent"      # the MCP server and bin/poetry check
# gem "poetry-charts"   # optional: charts (install with --charts)
# gem "poetry-motion"   # optional: animated effects (install with --motion)
# gem "poetry-island"   # optional: client islands
```

```bash
bundle install
bin/rails g poetry:install --theme default   # or vega, nova, mira, rhea, maia, luma, lyra, sera
```

The installer wires everything a host needs: the vendored token/theme CSS
set under `app/assets/tailwind/poetry/`, the Tailwind entry imports, the
class safelist, Stimulus controller registration, the engine mount
(llms.txt), `bin/poetry`, an `AGENTS.md` section, and the Claude Code
skills. Every step is idempotent — vendored files and the skills are
refreshed on every run, the files you own (`base.css`, `typeset.css`, the
initializer, `bin/poetry`, the check test, the components manifest) are
seeded once, injections append only missing lines, and the AGENTS.md
section refreshes in place.

Add `--charts` to wire poetry-charts and `--motion` to wire poetry-motion
(each requires its gem in the bundle). With poetry-island in the bundle
the installer registers its controller and pins `app/javascript/islands/`
as `islands/*`, no flag needed.

## Upgrade

**The install generator is the upgrade path, not a one-shot.** After
bumping the gems, re-run it:

```bash
bundle update poetry-core poetry-ui poetry-lucide poetry-agent   # every Poetry gem in your Gemfile
bin/rails g poetry:install     # your theme choice sticks; --theme switches
bin/poetry doctor              # what is still behind the gems, with the line that fixes each
bin/rails tailwindcss:build    # or your CSS build
bin/rails test                 # confirm the app still renders
```

Every Poetry gem pins its siblings to its own version, so the update names
each one the Gemfile holds, icon sets included; a gem left out holds the
rest back.

The re-run refreshes what only it can refresh: the vendored CSS files
(new components ship their theme rules there) and the safelist (new
classes would otherwise be purged), plus any new wiring lines, the
AGENTS.md section, and the skills. Gem-owned code — components, templates,
Stimulus controllers, the registry and MCP surface — upgrades with
`bundle update` alone.

Copied-in code is yours and is never rewritten. To see where your copies
stand against the gems you now have installed:

```bash
bin/rails g poetry:diff        # read-only drift report for copy-ins
bin/rails g poetry:update      # take a registry item's newer version, keeping your edits
bin/rails g poetry:add <name>  # adds newly-shipped files, never overwrites
```

Community items, the components, blocks and restyles listed at
[poetryui.com/community](https://poetryui.com/community), install the same
way by their address (`bin/rails g poetry:add @poetry/<name>`) and are
copy-ins like the rest: `poetry:update` takes a newer version and keeps
your edits.

And `rails g scaffold` itself can produce Poetry-composed views — a
DataTable index with sanitized URL state, forms on the Poetry form
builder, and a matching controller — by installing the app-owned template overrides once:

```bash
bin/rails g poetry:scaffold_templates
```

Three ownership tiers, three upgrade behaviors:

| Tier | Examples | Upgrades via |
|---|---|---|
| Gem-owned | components, controllers, registry, MCP | `bundle update` |
| Vendored into the app | `app/assets/tailwind/poetry/*`, safelist | re-run `poetry:install` |
| App-owned copy-ins | `poetry:add` components, blocks, community items, `base.css`, `typeset.css`, initializer | you — `poetry:diff` reports |

## Agent surface

`/poetry/llms.txt` and `/poetry/llms-full.txt` (engine routes), the
`poetry` MCP server (`bundle exec poetry-agent` from the poetry-agent gem, boot-free), `bin/poetry
check <the files you wrote>` (template verification — run it last; it comes
with poetry-agent, and `bin/rails poetry:check` runs the same check without
it), and the `poetry` /
`poetry-design` / `poetry-component` Claude Code skills. See the generated
`AGENTS.md` section in your app.

## License

Available as open source under the terms of the [MIT License](https://opensource.org/licenses/MIT).
See `THIRD_PARTY_NOTICES.md` for adapted code.
