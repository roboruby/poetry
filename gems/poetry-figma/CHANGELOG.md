# Changelog

## [0.2.1] - 2026-12-31

### Changed

- Version bump with the family; no changes in this gem.

## [0.2.0] - 2026-12-15

### Added

- First release: your app's Poetry components in Figma, and a designer's work back as code. `bin/poetry figma push` renders each component's previews inside your app, with its own stylesheet and theme, reads them in headless Chrome and builds them in Figma as component sets: a variant for each combination of its style axes and states, its text, icons and slots as properties, its colors and sizes bound to variables named after your tokens. A push updates the library in place, so instances in other files keep their links, and a component a designer edited is kept and reported as waiting. `--dry-run` names what a push would change; `--mode dark` builds the dark library into a file of its own.
- `bin/poetry figma diff` lists a designer's edits (token values, edited variants, new variables, text pairs that fail WCAG AA) and writes nothing. `pull` turns them into proposals under `tmp/poetry-figma/` (a token file for `poetry:figma:import`, override rules with their declarations, change requests); `pull --apply` takes them into the app. `sync` takes the edits in and pushes in one run, and stops before writing anything on a value both sides changed. `capture /orders` places a page of the running app on the file's Screens page as instances of the library. `status` and `bridge` run the bridge on your machine that the plugin talks to.
- The Figma plugin, built inside the gem: import `plugin/manifest.json` as a development plugin. Its panel lets a designer review their changes and send them to the developer, sync the library or import a screen, and export a selected frame as `poetry_*` ERB with the gem's own writer, run in the panel as Ruby compiled to WebAssembly. Figma's free Starter plan is enough.
- With poetry-agent in the bundle, the MCP server an editor starts (`bundle exec poetry-agent`) takes six Figma tools: `figma_status`, `figma_push`, `figma_diff`, `figma_pull`, `figma_capture` and `figma_sync`. `figma_pull` with `apply`, and `figma_sync`, write the app's files.
