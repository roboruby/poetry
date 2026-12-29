# AGENTS.md — poetry

This repository is the Poetry family: the umbrella gem at the root, the
published gems and the docs engine under `gems/`, and the release tooling
under `tools/releaser/`. Each gem keeps its own AGENTS.md, bundle,
tests and gates; read the gem's file before working in it.

## Layout

- `gems/poetry-core`, `poetry-lucide`, `poetry-charts`, `poetry-extract`,
  `poetry-ui`, `poetry-motion`, `poetry-island`, `poetry-agent`,
  `poetry-simple_form`, `poetry-jumpstart_pro`, and the icon sets
  `poetry-tabler`, `poetry-hugeicons`, `poetry-phosphor`, `poetry-heroicons`,
  `poetry-simple_icons`, `poetry-solar`, `poetry-blode`
  — one directory per gem;
  siblings resolve by relative path (`../poetry-core`) inside the tree.
- `gems/poetry-solar` — the one CC BY 4.0 member: 480 Design's icons, credited
  in every rendered svg (`Poetry::Solar::ATTRIBUTION`), `NOTICE` and
  `LICENSE-SOLAR.txt`; the gem's AGENTS.md has the rules. CC BY 4.0 has no
  ShareAlike term, so nothing else in the family changes license.
- `gems/poetry-docs` — the poetryui.com documentation as a mountable engine
  on the family from the tree, with its dummy host under `test/dummy`
  (`bin/dev` serves it on 4110). Versioned with the family, never published:
  a host takes it from this repository at a release tag.
- `gems/poetry-jumpstart_pro` — the Jumpstart Pro installer, in the family
  release from 0.1.12. Its drift, license and translation guards read a
  private Jumpstart Pro checkout from `JUMPSTART_PRO_PATH` and skip without
  one. Jumpstart Pro is commercial: never copy its markup, view code or
  comments into the tree (the gem's AGENTS.md has the rule).
- `gems/poetry-figma` — the Figma integration: `bin/poetry figma`, the
  compiler from rendered components to a Figma build plan, the TypeScript
  plugin that applies it (`plugin/`, built into the gem at release: its
  `dist/` is ignored by git), the local bridge and the MCP tools. In the
  family release; its gem's AGENTS.md has the rules.
- `tools/releaser/` — versions, changelog dates, notes, build, sign, verify,
  push; its own small bundle and tests. `rake build install_check` installs
  the built gems into a new Rails app, from the .gem files alone, runs
  `poetry:install` and renders a page in production, which loads every file;
  a file left out of a gem's file list fails it (tests run from the tree
  and never would). `INSTALL_CHECK_DIR` keeps the app.
- `tools/minifier/` — the release's JavaScript minifier (esbuild, pinned).
  The build turns each published gem's `app/javascript` into
  `dist/javascript`, one minified file and source map per source file, packs
  it, then deletes `dist/` (gitignored). `Poetry::Core.javascript_path`
  serves `dist/javascript` when a gem carries it, so released gems serve
  minified files and a checkout serves source. `rake minify:write` and
  `minify:clean` in `tools/releaser` produce and remove the trees locally.
- `tools/mutation/` — mutation testing for any gem, run by `bin/mutation`
  (see Gates). No gem's bundle names the tool.
- `tools/benchmark/` — what a change does to the speed of rendering, run by
  `bin/benchmark` (see Gates). Never a gate.
- `tools/gate/` — the gate a change passes before it lands, run by
  `bin/gate`, and the machine's pool of slots for heavy jobs, which
  `bin/heavy` takes for any command (see Gates). Plain Ruby that needs no
  bundle.
- The root: the umbrella gem (`poetry.gemspec`, `lib/`, `test/`) plus
  `VERSION`, the single source of truth for every gem in the family. One
  `gem "poetry"` installs core, ui and lucide as hard runtime dependencies,
  required outright in `lib/poetry.rb`; charts, agent, extract,
  simple_form and jumpstart_pro are opt-in gems a host adds itself.

## Gates

- In a gem directory, `bundle exec rake` runs its default chain. At the
  root, `bundle exec rake` runs the umbrella's own chain (`test`, `rubocop`
  by explicit file list, the YARD gates) and `bundle exec rake family` runs
  every gem's chain in publish order, then this one.
- Before a change lands, `bin/gate --since <ref>` runs what the change can
  reach and nothing else. Its units are `bundle exec rake` in each gem and
  at the root, and `npm test` in each package CI's `javascript` job lists.
  A changed file reaches its own gem and every gem whose bundle holds that
  gem (read from the gemspecs, the Gemfiles and the locks), a package is
  reached when its gem is, the root runs whenever anything changed, and a
  file of a kind the gate has no rule for reaches everything. `--plan`
  prints each unit with its reason and runs nothing; `--all` runs every
  unit; `bin/gate <unit>...` runs the ones named. A unit that passed on
  exactly this content (its gem's files, those of the gems in its bundle,
  its Ruby, its locked gems) is not run again: passes are kept in a store
  every checkout on the machine shares (`~/Library/Caches/poetry-gate`, or
  `POETRY_GATE_CACHE`), and the output always says which units ran now and
  which passed earlier, when and on which commit. `--fresh` runs them
  whatever is remembered. It runs two units at a time (`--jobs`), each to
  a log of its own under `tmp/gate/`, judges each by its exit status and
  exits 0 only when every unit reached passed. It installs nothing: a
  unit's bundle and packages are installed first, as for `bundle exec
  rake`. A new gem needs no entry. A gem whose chain forks workers, starts
  Node, drives a browser or reads a folder outside the tree says so in
  `tools/gate/units.rb`, and one whose chain reads a file outside its own
  folder and its bundle says so in `tools/gate/family.rb`;
  `test/gate_units_test.rb` and `test/gate_family_test.rb` hold both
  tables to the tree. The gate's own decisions are tested in
  `test/gate_*_test.rb`.
- Heavy jobs share the machine through one pool of slots, a slot for each
  processor (`HEAVY_SLOTS=<n>` names another count, `HEAVY_SLOTS=off`
  switches the pool off). `bin/gate` holds slots for each unit it runs,
  `bin/mutation` for the workers of a run given no `--jobs` (it asks for a
  slot a worker but never for the last quarter of the pool, so a gate
  started beside one long run finds slots free; it waits for half of what
  it asks for and tells mutineer the count it holds; a run given
  `-- --jobs N` takes none), and
  `bin/heavy [--want N] [--at-least N] -- <command>` runs any other
  command holding them, with `{slots}` in the command replaced by the
  count it was granted: `bin/heavy --want 4 -- bin/rails test` for a suite
  that forks workers. A job waits while fewer slots than it needs are
  free. One that needs more than one waits for them five minutes
  (`HEAVY_SLOTS_PATIENCE=<seconds>` names another wait), and jobs that fit
  in the free slots start past it meanwhile; after that it needs a single
  slot, as any other job does, and starts with the slots that are free
  then, so the count it is granted can be below the fewest it named. Jobs
  that wait on a full pool take its next slots in no fixed order. A job
  started by one that holds slots takes none of its own. A long job that
  holds most of the
  pool leaves the others little for hours: ask for what the job loads
  through most of its run. `bin/heavy --status` says who holds what. The
  pool is lock files under
  `~/Library/Caches/heavy-slots` (or `HEAVY_SLOTS_DIR`), so a job in
  another repository shares it by taking the same locks.
- CI (`.github/workflows/ci.yml`) runs every gem on Ruby 3.4 and 4.0 from
  its own directory, the JavaScript and Herb checks, `bundle-audit` per
  bundle, the docs engine's reference-data freshness check and the
  releaser's tests, its build and the install check of what it built;
  `all-green` is the one status for branch rules.
- Mutation testing is gated locally: a change runs what it owes
  (`bin/mutation --since <the last head>`) before it lands. The mutation
  workflow (`.github/workflows/mutation.yml`), apart from `all-green`,
  runs each gem's whole guard on `main` once a week and by hand, never on
  a pull request: a backstop for drift from new releases of the gems the
  tests use, read against each guard's floor. `tools/mutation/ci.rb` says
  which gems hold a guard and installs a gem's bundle.
- The commit regenerates the controller manifests. `.githooks/pre-commit`
  runs a gem's `npm run manifest` when the commit touches its JavaScript
  (`app/javascript`, `test/javascript/support`) and stages what it wrote;
  `bin/setup` points `core.hooksPath` at the directory, so run it once per
  clone. The JSDoc text is part of a manifest (the docs read it), so a
  comment edit is a surface change. Its test is `test/pre_commit_hook_test.rb`.
- RuboCop: there is deliberately no `.rubocop.yml` at the root. RuboCop
  merges a higher-level config's `Exclude` into every subproject, so a root
  exclusion silently empties the gems' lints. The umbrella lints from
  `.rubocop-umbrella.yml` by explicit paths.
- Pictures: poetry-charts, poetry-motion and poetry-ui keep a picture of
  every preview example in `test/visual_baselines` (each ported theme's
  set in a folder of its own), and `bundle exec rake test:visual`
  screenshots every example in Chrome and compares. A change to a gem's
  components, blocks, previews or styles runs that gem's walk before the
  commit: about 45 seconds in poetry-charts, 20 in poetry-motion and 10
  minutes in poetry-ui, where `POETRY_VISUAL_ONLY=<component>--<example>,...`
  walks only the examples the change touches (a dialog's `--opened` shot
  comes with its page). A picture that differs, or an example with none,
  fails the walk and leaves its candidate in `tmp/visual_diffs`. Each
  picture that differs is marked changed or text drift, the changed ones
  listed first: drift blurs away (`tools/visual/drift.rb`), as text drawn
  a fraction of a pixel apart does after a Chrome update, which can fail
  hundreds of pictures at once. A light one-pixel border added or removed
  blurs away too, so drift is still looked at. Look at each candidate,
  and when the change is meant, record it in the same commit: move the
  candidate into the set, or run again with `VISUAL_REBASELINE=1`, which
  re-records every picture the walk shoots (in poetry-ui, name the
  examples with the filter). A full walk also fails on a picture no
  example shot, left behind by an example renamed or removed: delete it.
  A new example records its picture in every theme's set too
  (`POETRY_THEME=<name>`), so each set stays complete. Nothing else runs
  the walk, CI included: a Linux runner draws text differently from the
  Mac that records the pictures. Every walk emulates reduced motion, and
  no preview layout stills a page for it: a layout may say what a picture
  needs (no caret, no layer of an element's own) and nothing about motion
  (`test/visual_running_test.rb` reads the three). Poetry's own rule stills
  its parts, as in an app, and a walk looks for the rest
  (`tools/visual/running.rb`): it keeps what a page starts from its first
  script, cancels what a stylesheet still runs before each shot, so a
  spinner is drawn at rest whenever the shot is taken, and fails the shot
  on anything that moved but a spinner, a pulse, the caret's blink or a
  scroll fade. Each gem's accessibility walk holds the same of every page
  before it audits it.
- Speed: `bin/benchmark [BASE] [HEAD]` renders poetry-ui's blocks in two
  trees, in turn, with YJIT off and on, and prints each block's time and
  objects side by side with the change. BASE is the last commit and HEAD
  the working tree unless named; a ref is checked out as a worktree
  outside the checkout, with this checkout's lockfiles, and removed after.
  Each side keeps its best of the rounds (`--rounds`, `--renders`,
  `--only`, `--no-yjit`, `--yjit-only`). It is never a gate: it exits 0
  whatever the numbers say. The time is CPU time, and still moves on a
  busy machine: the same code read up to 8% apart in all and 20% on one
  block at the default seven rounds. The objects hold to a few in ten
  thousand.
- Mutation testing: `bin/mutation <gem>` runs mutineer on a gem. It makes
  one small change inside one method (a mutant) and runs the tests that
  reach it; a mutant every test passes on has survived, which marks a gap
  in the tests. A whole gem is a report and never fails. `bin/mutation
  <gem> <file>` runs one file, `bin/mutation <gem> --since <ref>` judges
  only the lines changed since the ref and fails on a survivor, and
  `bin/mutation <gem> --guarded` runs the files the gem holds at no
  survivors.
  `bin/mutation --since <ref>`, with no gem, runs what a change owes in
  every gem: the changed lines of each gem whose Ruby sources changed,
  and the guard of each gem that holds some when one of its guarded
  files, a test of the gem or its settings changed (a test that changed
  may have stopped killing what it killed). The guard is narrowed to the
  guarded files the change reaches (`--guarded --narrow <ref>`): each
  guarded file that changed, and each one that a changed or removed test
  ran a line of in the coverage map of the gem's last whole guard. A new
  test, a new ignore entry and the pictures owe nothing. The whole guard
  runs instead when the narrowing cannot tell (a change under `test/`
  that is not a test file, to the settings' test map, or a removed
  ignore entry, or a map that does not match), once the map is a week
  old, and when a narrowed guard does not hold: it is given only some of
  the tests the whole guard would give, so what it kills the whole guard
  kills, but what survives it may not survive the whole guard. It ends
  with one line for each run, held or not, and exits with the worst
  status. Run it on your own commits before you report work on a gem's
  Ruby code or its tests as done, with the commit your work started from
  as the ref. It reads commits, not the working tree, and a whole guard
  takes minutes (poetry-ui's about half an hour; narrowed to one
  component, about three), so run it once, at the end.
  The moves of poetry-ui's testers (`Poetry::Ui::Testing`) are judged on
  live pages by a run of its own, never by the guard: `bin/mutation
  poetry-ui lib/poetry/ui/testing.rb lib/poetry/ui/testing/*.rb -- --jobs
  1 --test test/poetry/ui/testing_readers_test.rb --test
  test/poetry/ui/testing_driver_test.rb --test test/browser/testers`. It
  needs Chrome and `bundle exec rake browser:assets` once in the tree
  that runs it, takes about 25 minutes, and is given one job: a proof
  that times out on a loaded machine reads as a kill. Run it when a
  tester or its proofs change.
  Each guard has a floor under `floor:` in the gem's settings: its
  files and ignore entries exactly (a root test reads them on every
  rake), and the mutants a whole guard holds, one in a hundred under
  the measured count (the whole guard fails under it and says when it
  can be raised). A file or an ignore entry in or out changes the floor
  in the same commit; lowering it is a commit of its own that says why.
  Settle a survivor with a test that asserts behaviour through the public
  surface, never by reading an instance variable, and never edit the
  source only to make a mutant go away. A run happens in a clone of its
  own under the system's temporary folder, at HEAD: mutineer writes a
  hidden file beside each source while a mutant runs, and the linters of
  another session at work in this tree would read it. Each checkout has
  its own clone (`$TMPDIR/poetry-mutation-<8 hex of the checkout's
  path>`), so runs from two worktrees never share one, and
  `POETRY_MUTATION_TREE=<dir>` names another. A run holds its clone while
  it uses it: a second run into the same one stops at once, names the
  process that holds it, and says how to run beside it. `--here` runs in
  place and takes no lock. A run of changed lines or of guarded files
  that ends with mutants not killed judges just those again, alone (two
  jobs, only their files), before it fails: a loaded machine can let a
  mutant stand that its tests kill. Only a mutant that survives alone
  too fails the run, and the verdict says how many went each way; the
  report is then the two merged, with the first kept beside it as
  `.mutineer/first-report.json`. It needs
  `gem install mutineer -v 1.10.0` once (run it without
  `bundle exec`), and it is not part of any gem's chain or of CI. It
  mutates only code inside methods: a component's declarations, its
  templates and the JavaScript are outside it. A gem whose test files do
  not each pass when run alone is stopped before its first mutant, and a
  run is stopped when a test file took too long alone and was dropped
  from it (what only that file would kill would read as survived). A run
  is stopped too when it wrote the gem's `Gemfile.lock` again without
  some of its gems: a test started Bundler under the run's bundle, and
  a mutant judged after that may read as killed because nothing loaded.
  The lock is put back; make that test start no Bundler. A
  mutant is judged by the tests that run its line, and Ruby counts a line
  in the middle of a longer expression as run only when a new expression
  starts on it: a mutant there can stand though a test would fail on it.
  Give that value a statement of its own. A
  gem's own settings are in `tools/mutation/gems/<gem>.yml`: which tests
  may judge which sources, the mutants ignored (each with a reason a
  reviewer can check), the guarded files, and the files its generators
  copy into an app, which a run of the whole gem leaves out. mutineer
  joins the tests of every entry of the map a source matches, so an entry
  marked `rest: true` judges only what no other entry names.
  `tools/mutation/runner.rb`
  has the shared settings and why; the runner's own decisions are tested
  in `test/mutation_test.rb`, `test/mutation_settings_test.rb`,
  `test/mutation_reading_test.rb`, `test/mutation_owed_test.rb`,
  `test/mutation_tree_test.rb`, `test/mutation_alone_test.rb`,
  `test/mutation_merge_test.rb`, `test/mutation_narrow_test.rb`,
  `test/mutation_narrow_run_test.rb`, `test/mutation_parents_test.rb` and
  `test/mutation_workers_test.rb`.

## Releases

- `VERSION` at the root. `tools/releaser`'s `versions` task stamps every
  `version.rb`, `package.json` and `package-lock.json`, and the exact
  range a package asks for of another in the family
  (`test/package_peers_test.rb` holds the two together). `changelog:date`
  dates each gem's `## [X]` heading or inserts a no-changes section. The
  bump then runs the docs engine's `poetry_docs:refresh`, after the dating:
  the reference data carries the version, and the docs' changelog
  (`data/changelog.json`) takes the new release from its dated headings.
- The train tags `vX` (annotated) and opens a draft GitHub release with
  notes assembled from every gem's changelog; the docs engine is in the
  family for versions and notes and out of the publish list. Publishing that release is the
  word: `release.yml` builds every published gem reproducibly from the tag's commit
  time with their JavaScript minified and the Figma plugin built, signs each with sigstore, verifies, then exchanges one trusted
  publishing credential and pushes in order, idempotently (a version already
  on RubyGems with the same checksum is skipped, a different checksum stops
  the run). A manual dispatch of `release.yml` is always a dry run.
- Never `gem push` by hand. Never move or delete a `v*` tag.

## Standing rules

Versions move in lockstep on the maintainer's explicit go. Never add a
`rescue LoadError` around a sibling require; the umbrella is not a shell,
a missing dependency is a real failure. Changelogs follow Keep a Changelog:
in-progress notes head the next version's undated `## [X]` heading.

Naming: "Poetry" is the product in prose; gem names, constants, and
identifiers stay as they are.
