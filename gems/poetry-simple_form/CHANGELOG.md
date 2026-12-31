# Changelog

## [0.2.1] - 2026-12-31

### Changed

- Version bump with the family; no changes in this gem.

## [0.2.0] - 2026-12-15

### Changed

- The Composer is exempt from the bridge (`BRIDGE_EXEMPT`): it is a chat message form of its own, never a field inside a simple_form form.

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

- No file in this gem moved, but the builder it renders through did (poetry-ui 0.1.8): `label:` on an input is now the visible Field label for every input type, where a select, combobox, number or date input used to take it as an invisible accessible name; `label: false` drops the label. `false` and `0` reach the controls as values (a boolean select shows No), a virtual attribute with no reader renders empty, and `simple_form.labels`/`hints`/`placeholders` keys resolve after Rails' own `helpers.label` and `helpers.placeholder` keys.

## [0.1.7] - 2026-09-20

### Changed

- Version bump with the family; no changes in this gem.

## [0.1.6] - 2026-09-20

### Changed

- The gem is developed in the Poetry monorepo, roboruby/poetry, under `gems/poetry-simple_form`; the gemspec's source, changelog and issue links point there, and its file list no longer needs git on the machine (a path gem inside a slim image lists the same files).

## [0.1.5] - 2026-09-18

### Changed

- 1 method the reference already hid with `@api private` is Ruby-private now: each was called only by its own class or template, so the runtime enforces what the tag only stated. A host that reached one gets a NoMethodError instead of an internal that may change without notice. The tag remains on the internals the family shares between its gems and on whole internal classes.
- Every class, module and method carries a one-sentence description, private helpers included: `rake yard:coverage:all` measures the whole tree (a tag-only docstring counts as blank) and the committed floor now stands at zero.

## [0.1.4] - 2026-09-15

Lockstep release with the family; no changes in this gem.

## [0.1.3] - 2026-09-13

Lockstep release with the family; no changes in this gem.

## [0.1.2] - 2026-09-13

Lockstep release with the family; no changes in this gem.

## [0.1.1] - 2026-09-08

Lockstep release with the family; no changes in this gem.

## [0.1.0] - 2026-09-05

Initial public release. The family releases in lockstep; every gem pins its siblings at the same version.

- The migration bridge from simple_form to poetry: one initializer maps simple_form's input types onto classes that render whole poetry Fields through `Poetry::Ui::FormBuilder`, so existing `f.input` calls keep working.
- String, text, numeric, password, boolean, date and time, file, and collection inputs; existing `simple_form.*` translation keys keep resolving.
- The `poetry:simple_form:install` generator writes the initializer.
