# poetry-island

Poetry's client islands: a bounded mount inside server-rendered HTML for
the rare widget whose state lives on the client and changes many times a
second. An editor, a canvas, a map, a 3D scene. Everything else in a Poetry
page stays a component with a Stimulus behavior; this gem is the declared
exception, and the markup says so.

Documentation: https://poetryui.com/libraries/island

```erb
<%= poetry_island(import: "islands/map", props: { center: [lat, lng] }, class: "h-80") do %>
  <%= image_tag "office-map.png", alt: "The office, on a map" %>
<% end %>
```

- **The shell is the server render.** The block is what the page shows
  before the module mounts and whenever it cannot: in print, under a failed
  import, in a Turbo preview. Put the content a reader needs there.
- **A module is any file that exports `mount(element, props)`** and returns
  `{ unmount, update?, ready? }`. A plain script, a vendored kernel or a
  bundle built once all mount the same way; the gem ships no framework and
  no bundler. `import:` is an importmap specifier the host pins.
- **The shell stays until the island is ready.** `ready`, a promise, keeps
  the shell up until it resolves: a module still fetching its editor or
  its scene shows the server render, not a blank box. A `ready` that
  rejects is a failed mount, and the island is unmounted.
- **A module can decline.** One that cannot draw here (no WebGL2, reduced
  motion) returns `null` from `mount`: the shell stays, and nothing is
  reported.
- **One controller handles the Turbo lifecycle** for every island: mount on
  connect, unmount on disconnect, a morph refresh keeps an island that is up
  (or waiting on its `ready`) and hands it the server's new props, a cached
  snapshot's dead root is cleared. An island that declined, failed or has
  not mounted yet lets the morph through, so its shell takes the server's
  new markup.
- **State leaves through the form.** `name:` renders a hidden input inside
  the island, where a morph leaves it alone while the island is up; the
  module writes to `props.input`, and a submit carries it.

## Install

```ruby
gem "poetry-island"
```

```sh
bin/rails g poetry:install
```

The installer registers the island controller in
`app/javascript/controllers/index.js` and pins `app/javascript/islands/` as
`islands/*`, so `app/javascript/islands/map.js` is `import: "islands/map"`:

```ruby
pin_all_from "app/javascript/islands", under: "islands", preload: false
```

`preload: false` keeps the islands out of every page's preloads: a page
fetches an island's module when an island on it connects. The installer
rewrites the line 0.2.0 wrote, which preloaded them all on every page.

## Development

```sh
bundle exec rake   # Ruby tests, RuboCop, the registry gate, then npm test
npm run manifest   # regenerate config/controllers_manifest.json after changing the controller
```

## License

Available as open source under the terms of the [MIT License](https://opensource.org/licenses/MIT).
