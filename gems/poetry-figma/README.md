# poetry-figma

Your app's Poetry components in Figma, and a designer's work back as code.

`bin/poetry figma push` renders your components inside your app, with its own
stylesheet, theme and overrides, reads them in headless Chrome and builds
them in Figma as real component sets: one variant for each combination of
style axes and states, text, icons and slots as properties, colors and sizes
bound to variables named after your tokens. A designer's edits come back as
token edits, override rules and `poetry_*` ERB that you review before they
reach the app. The designer works from the Poetry plugin's panel, which ships
inside the gem; the developer works from `bin/poetry figma`, or an agent
through poetry-agent's MCP server.

Documentation: https://poetryui.com/figma

## Requirements

- A Rails app with Poetry installed (`gem "poetry"` and
  `bin/rails g poetry:install`), on Ruby 3.4 or later. poetry-figma pins
  poetry-core to its own version, like every gem in the family.
- Chrome, and the cuprite gem in the bundle, for reading your components as
  the browser draws them.
- Figma's desktop app. The free Starter plan is enough; Code Connect and Dev
  Mode, which need a paid seat, are not used.
- poetry-agent, only for the MCP tools.

## Install

poetry-figma is a development tool: keep it out of production.

```ruby
# Gemfile
group :development do
  gem "poetry-figma"
end

group :development, :test do
  gem "cuprite" # Chrome, for the capture
end
```

```sh
bundle install
```

The capture and everything a command writes stay under your app's
`tmp/poetry-figma/`, except what `pull --apply` and `sync` take into the app.

## The plugin

The gem carries the plugin built. In Figma's desktop app choose Plugins >
Development > Import plugin from manifest, and pick `plugin/manifest.json`
in the gem's folder:

```sh
bundle info poetry-figma --path   # the gem's folder
```

Then, in a design file, run Poetry (development) from Plugins > Development.
The plugin talks to a bridge on your machine at `localhost:4141`, the one
address its manifest allows, so the bridge always uses port 4141, which must
be free. After you update the gem, import the manifest again from the new
version's folder.

## Commands

```sh
bin/poetry figma bridge                 # start the bridge the plugin talks to, in the background
bin/poetry figma bridge --stop          # stop the bridge this app started
bin/poetry figma status                 # the files the plugin is open in, and the library each holds
bin/poetry figma push --dry-run         # what a push would add or rebuild; Figma is not touched
bin/poetry figma push                   # your library into Figma
bin/poetry figma push button badge      # only these components
bin/poetry figma push --mode dark       # the dark library, into a file of its own
bin/poetry figma diff                   # a designer's edits in the file; writes nothing
bin/poetry figma pull                   # the edits as proposals under tmp/poetry-figma/
bin/poetry figma pull --apply           # the proposals into the app (--dry-run names the files)
bin/poetry figma sync                   # the edits into the app, then a push, in one run
bin/poetry figma capture /orders        # a page of the running app, as a screen in Figma
```

- **push** renders every component's previews inside your app, through its
  own `bin/rails`, and applies them to the file that holds your library. The
  library is named after your app's folder (`--name` changes it) and its
  mode; a first push goes into the one open file that holds no library and
  marks it. A push updates components in place, so instances in other files
  keep their links, and a component a designer edited is kept as they left
  it and reported as waiting. A whole library takes tens of minutes: push
  the components you changed. The capture runs in the test environment
  unless `RAILS_ENV` says otherwise.
- **diff** lists token edits, edited variants, new variables and any text
  pair that no longer meets WCAG AA.
- **pull** writes a token file for `poetry:figma:import`, the component
  edits as override rules with their declarations, and change requests for
  what a theme cannot carry. `--apply` takes them in: the tokens through the
  importer, which holds every pair to AA (`--force` ships failing ones), the
  rules as `app/assets/tailwind/figma-overrides.css`, imported after your
  theme, and each rule declared under `overrides:` in
  `config/poetry_components.yml`. An overrides file you changed since a
  pull last wrote it is refused unless you pass `--force`.
- **sync** stops before writing anything on a value both sides changed since
  the last push, and names each one; settle those with `pull` and `push`.
- **capture** reads the page in development, with your data, and places it on
  the file's Screens page as instances of your library. `--user` signs one of
  your users in, by id or email; `--width` sets the page's width. Push the
  library first.

## For agents

With poetry-agent in the same bundle, the MCP server an editor starts
(`bundle exec poetry-agent`) carries the same work as six tools:
`figma_status`, `figma_push`, `figma_diff`, `figma_pull`, `figma_capture` and
`figma_sync`. A push or a sync takes minutes, so `figma_push` and
`figma_sync` start it and answer at once, and `figma_status` says when it is
done. `figma_pull` with `apply`, and `figma_sync`, write your app's files.

## The designer's panel

- **Review.** Check for changes lists what the designer changed since Poetry
  last built the file. Send to developer hands it to the developer's bridge;
  Copy review copies it as a file to send.
- **Library and screens.** Sync library applies a library plan, and Import
  screen a captured screen, from a file the developer shared or from their
  bridge. The designer's own edits are kept, as on a push.
- **Export selection** writes the selected frame as `poetry_*` ERB. The gem's
  own ERB writer runs in the panel as Ruby compiled to WebAssembly, which the
  panel downloads from jsDelivr the first time; nothing of the design leaves
  the machine.

## How it works

1. **The compiler** (Ruby) reads every element's box and computed style in
   Chrome, and asks Chrome's DevTools protocol which declaration set each
   value, so `background-color: var(--primary)` binds the `primary` variable
   and `gap: calc(var(--spacing) * 2)` binds `spacing/2`. Each binding is
   checked against what Chrome drew before it is kept. The result is a build
   plan: deterministic JSON with a stable id and a hash on every object.
2. **The applier** (TypeScript, Figma's Plugin API) reconciles a file to the
   plan. It finds each object by its shared plugin data, skips it when the
   hash is unchanged, and updates it in place otherwise, keeping a
   component's own layers, so what a designer set on an instance survives a
   change in Poetry. A file holds one library and is marked with it
   (`orders·light`); a plan for another library is refused there.
3. **The reader and the ERB writer** take a frame back to code: each Poetry
   instance as its component, variant, text, swaps and slots, and frames as
   flex containers whose classes come from the spacing variables bound to
   them.
4. **The bridge** (the standard library, on localhost) lets the command line
   or an agent drive the running plugin.

Every variable the applier writes keeps the value Poetry last wrote, so a
designer's token edit is never overwritten by an unchanged plan; when code
and file both changed a token, the file's value is kept and the conflict
reported.

The lower-level `poetry-figma` executable is what `bin/poetry figma` runs:
`poetry-figma bridge`, `poetry-figma send <command>` (apply, export, read,
read-design, review, pull-tokens, pull-components, eval),
`poetry-figma erb`, `poetry-figma review` and `poetry-figma parity`.
`poetry-figma` with no arguments prints its usage.

## Limits

- Figma draws text its own way, so glyphs differ slightly from the browser's,
  and it rounds a label's width up to a whole pixel.
- Starter allows one variable mode per collection, so each theme and mode is
  a file of its own.
- The plugin is a development plugin, not on Figma Community, and has no
  update channel: designers sync from a plan the developer shares.

## Developing the gem

From a checkout of the repository: `bundle exec rake` runs the tests and
RuboCop, and `bundle exec rake plugin:test` typechecks and tests the plugin
(`npm ci` in `plugin/` first). `bundle exec rake plugin` builds it into
`plugin/dist/`, which git ignores; the family's release builds it into the
gem. AGENTS.md holds the rules and what was measured.

## License

MIT, per LICENSE.txt. THIRD_PARTY_NOTICES.md lists what the plugin's panel
bundles and downloads.
