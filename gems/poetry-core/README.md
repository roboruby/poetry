# poetry-core

The Rails engine, component DSL, and primitives that power **[Poetry](https://github.com/roboruby/poetry)** — the AI-native, Rails-first component library. This gem is the *framework* layer (the engine, the `Component` base class plus the Styles/Options DSL, the Stimulus integration, the preview infrastructure). The components themselves live in `poetry-ui`.

> **Status: released.** Until 1.0, a minor version can carry breaking changes; the CHANGELOG marks each one BREAKING, with what to change.

Documentation: https://poetryui.com/libraries/core

## Installation

Most users should depend on the umbrella **`poetry`** gem rather than `poetry-core` directly. It needs Ruby 3.4 or newer and Rails 8.

```bash
bundle add poetry-core
```

## Development

After checking out the repo, run `bin/setup` to install dependencies, then `bundle exec rake` to run the tests and RuboCop. `bin/console` gives an interactive prompt.

## Release

Poetry's gems release together, from the family repository and at one version: `VERSION` at the repository root is every gem's version, and the release tooling under `tools/releaser` stamps each `version.rb` and `package.json`, dates the changelogs, then builds, signs and publishes every gem to [RubyGems.org](https://rubygems.org) through trusted publishing (no API keys) once the GitHub release is published. This gem is never bumped or tagged on its own; `rake version:verify` in the default chain fails when its version and its package.json drift apart. The repository's AGENTS.md has the steps.

## License

Available as open source under the terms of the [MIT License](https://opensource.org/licenses/MIT).
See `THIRD_PARTY_NOTICES.md` for adapted code.
