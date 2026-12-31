# Changelog

## [0.2.1] - 2026-12-31

### Changed

- The README covers poetry-figma and the community items `poetry:add` copies into an app, counts 96 components, and says how the family is versioned until 1.0.

## [0.2.0] - 2026-12-15

### Added

- poetry-figma is released with the family: on RubyGems at the family version, with its Figma plugin built into the gem.

### Changed

- The README states the requirements, installs poetry-agent beside the umbrella for the agent workflow, has sections for poetry-motion and poetry-island, lists poetry-figma in the family, and counts 94 components and eleven blocks.

### Fixed

- The README's icon example names the icon as `name:`, which is how `poetry_icon` takes it: `poetry_icon(:"circle-check")` raised `ArgumentError`.

## [0.1.13] - 2026-10-13

### Changed

- Version bump with the family; no changes in this gem.

## [0.1.12] - 2026-10-07

### Changed

- Version bump with the family; no changes in this gem.

## [0.1.11] - 2026-10-05

### Changed

- Version bump with the family; no changes in this gem.

## [0.1.10] - 2026-10-03

### Changed

- Version bump with the family; no changes in this gem.

## [0.1.9] - 2026-09-30

### Changed

- Version bump with the family; no changes in this gem.

## [0.1.8] - 2026-09-22

### Changed

- Version bump with the family; no changes in this gem.

## [0.1.7] - 2026-09-20

### Changed

- Version bump with the family; no changes in this gem.

## [0.1.6] - 2026-09-20

### Changed

- The gem is developed in the Poetry monorepo, roboruby/poetry, at the repository root, with the seven gems under `gems/`; the gemspec ships a positive file list (`lib/` and the three root documents), so nothing below the root can enter the gem.
- The gem describes Poetry as the AI-native frontend framework for Rails.

## [0.1.5] - 2026-09-18

Lockstep release with the family; no changes in this gem.

## [0.1.4] - 2026-09-15

Lockstep release with the family; no changes in this gem.

## [0.1.3] - 2026-09-13

Lockstep release with the family; no changes in this gem.

## [0.1.2] - 2026-09-13

Lockstep release with the family; no changes in this gem.

## [0.1.1] - 2026-09-08

### Changed

- README: the docs site linked in the opening, and a Demo section for Poetry in Motion. Lockstep release with the family.

## [0.1.0] - 2026-09-05

Initial public release. The family releases in lockstep; every gem pins its siblings at the same version.

- The umbrella gem: `bundle add poetry` then `bin/rails g poetry:install` brings the engine (poetry-core), the components (poetry-ui), and the default icon set (poetry-lucide) at one version.
- Charts, theme extraction, the agent surfaces, and the simple_form bridge stay opt-in gems on the same version.
