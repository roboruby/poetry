# poetry-lucide

The default Poetry icon set: [Lucide](https://lucide.dev)'s 1,890 icons,
**vendored at a pinned upstream commit and sanitized at vendor time** —
render time never parses, never sanitizes, never touches the network.

Documentation: https://poetryui.com/icons/lucide

```ruby
# Gemfile
gem "poetry-lucide"
```

Requiring the gem registers the set with poetry-core's icon registry as
`:lucide`; poetry-ui's Icon component finds it as the default library
with no further wiring:

```erb
<%= poetry_icon(name: :plus) %>                      <%# decorative: aria-hidden %>
<%= poetry_icon(name: :search, label: "Search") %>   <%# standalone: role="img" + aria-label %>
```

Each file under `icons/` holds an icon's sanitized **inner markup** —
the Icon component owns the `<svg>` wrapper and the ARIA contract riding
on it. `poetry check` validates icon-name literals statically against
this set; a dynamic name that misses raises in dev/test (with a
did-you-mean) and renders the configured fallback in production.

## Renamed icons

Lucide renames icons now and then (`trash-2` became `trash` in 1.57.0). The
fetch reads each icon's upstream metadata and writes `icons/aliases.json`,
264 old names each mapped to the current one, so an old name keeps
rendering after an update. `bin/rails poetry:check` warns on an old name
and suggests the new one, `bin/rails poetry:rename` rewrites it, and
`Poetry::Lucide.aliases` returns the map.

## Finding an icon by meaning

`icons/tags.json` (`Poetry::Lucide.tags`) holds the words Lucide files
each icon under, so an icon can be asked for by what it should mean.
`bin/rails "poetry:icons[delete]"`, `Poetry::Core::Icons.find("delete")`
and the MCP server's `find_icon` tool answer with the icons that mean it,
best answer first.

Lucide draws no brand marks. When an unknown name has no close match
(a brand such as `:github`), the error points at poetry-simple_icons:
`poetry_icon(name: :github, library: :simple_icons)`.

## The pin

Icons vendor from lucide-icons/lucide at a **commit SHA, never a mutable
tag**. The SHA on disk is recorded in `icons/VENDORED_COMMIT` and exposed
as `Poetry::Lucide.vendored_commit`. Updating is deliberate: bump
`PINNED_COMMIT` in `script/fetch_icons.rb`, run it, review the diff.

```sh
bundle exec ruby script/fetch_icons.rb
```

The fetch pipeline strips `<script>`, `<foreignObject>`, `<use>`/`<image>`
with external hrefs, and every `on*` handler attribute from each SVG
before writing it — sanitization runs once at vendor time so the render
path can trust the files by construction. Never hand-edit `icons/`.

## License

Available as open source under the terms of the [MIT License](https://opensource.org/licenses/MIT).
The vendored Lucide icons remain under Lucide's ISC license — see
`LICENSE-LUCIDE.txt`, which ships in the gem beside them.
