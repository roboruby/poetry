# AGENTS.md — poetry-agent

The agent-interop gem: every surface through which an agent reaches the
component contract. Three ship:

- **The MCP server** — `exe/poetry-agent`, a boot-free, read-only stdio
  MCP server (JSON-RPC 2.0, no SDK dependency) over the registry and the
  llms surfaces, for coding agents (`lib/poetry/agent/mcp/`: server,
  bundled, http). It moved here from poetry-core; core keeps the `tool` DSL
  the server projects.
- **The command line's reading commands** — `lib/poetry/agent/cli.rb`:
  each is a tool of the MCP server reached from `bin/poetry` (the door
  is poetry-core's). A command's options are read from the roster
  (`mcp/tools.rb`) and it asks the same server, so the two cannot
  disagree; tests hold both. A command answers once and exits, so it
  loads the server alone, through `lib/poetry/agent/mcp_server.rb`: a
  file the server needs goes in that list (never only in `agent.rb`),
  and nothing a one-shot command does not need goes in it. The gems
  load standing alone (`poetry/core/standalone`), so nothing a command
  reaches may lean on Rails, ViewComponent or an ActiveSupport
  extension it did not require: a test runs each command that way and
  holds its answer to the one the whole framework gives. `check` is
  the one command with a run of its own (`lib/poetry/agent/cli/check.rb`):
  the library's sweep, never the server, with the catalog the server
  also holds (`MCP::Bundled.catalog`), so the command and the check
  tool cannot differ on a file.
- **The WebMCP runtime** — `registerPoetryAgent(application)` registers a
  rendered component's declared tools with the browser's
  `document.modelContext` (`app/javascript/poetry/agent/`: the adapter over
  the browser API, the webmcp and webmcp-form controllers), plus
  declarative forms, the origin-trial middleware
  (`lib/poetry/agent/webmcp/origin_trial.rb`), and opt-in registration.

## Gates

- `bundle exec rake` — the default chain: `test`, `rubocop`, `yard:verify`,
  `yard:coverage` (every public object documented; floors at 0).
- `npm test` — vitest over the controllers and the adapter (+ the
  controllers_manifest drift gate); `npm run manifest` regenerates
  `config/controllers_manifest.json` after any edit under `app/javascript`,
  comments included; the repository's pre-commit hook runs it for a commit
  that touches those paths.
- `test/poetry/agent/cli_fuzz_test.rb` runs with the suite: 600 generated
  command lines from a fixed seed, each held to what the command line
  promises (exit 0 or 1, one JSON document under `--json`, an error code
  from the list, never a Ruby exception's name). After changing a reading
  command, run it longer and from other seeds:
  `POETRY_FUZZ_RUNS=15000 POETRY_FUZZ_SEED=7 bundle exec ruby -Itest test/poetry/agent/cli_fuzz_test.rb`.
  A new command goes on its `READS` or its `NEVER` list; one that writes,
  boots the app, serves or opens a browser goes on `NEVER`.

## Conventions

- Tools are declared in the component gems with poetry-core's `tool` DSL
  (validated at class load against the controllers manifest); this gem
  never defines tools of its own — it registers, describes, and executes
  what the registry declares. A tool is executed only through its resolved
  Stimulus action.
- Registration is opt-in per rendered instance (the `webmcp:` payload); the
  registrar guards at runtime and `Poetry::Agent.config.registration_budget`
  (default 20; it writes through to poetry-core's
  `webmcp_registration_budget`, which the contract puts on each opted-in
  root) caps how many tools one page registers. Mutating tools carry
  their safety annotation; the MCP server is read-only.
- `Poetry::Agent::AGUI` is a CLIENT of AG-UI, never a server (Ruby has
  two). Every stream goes through one `Pipeline` per run, in the order
  AG-UI 1.0 fixes: compatibility boundary, middleware, enforcement,
  chunk expansion, verification. It is strict by default; lenient mode
  drops and warns, and never runs a damaged call. `Transcript` is the one
  fold of what a pipeline delivers (camelCase, expanded, verified; a raw
  chunk or retired THINKING_* event raises). `Relay` is view-free (the
  host renders rows; `append_render` wraps a first appearance in its list
  item) and holds a strict pipeline unless given `pipeline: nil` for
  events `Client#run` already verified. A tool result is a message of
  its own inside the Transcript (as the protocol has it) but never one of
  `messages`: its call's part reads the answer, and `ToolResults` pairs
  results with calls and puts them beside their calls in the next input.
  Encrypted reasoning never sits in parts. Client tool names are the
  registrar's `poetry.{instance}.{tool}`, so the bridge executes them
  in-page without `modelContext`.
- Enforcement walks `config/agui/contract-1.0.json`, generated from the
  vendored schema by `rake agui:contract` (rakelib/agui_contract.rb) and
  checked by `agui:verify` in the default task; never edit it by hand.
  The schema, per-definition fixtures, conformance corpus, reference
  vectors and real-producer captures live under `test/fixtures/agui/1.0`
  (provenance in its README) and never ship. `ConformanceTest`,
  `VectorsTest` and `ApplyVectorsTest` each keep a `DIVERGENCES` list of
  what Poetry answers differently on purpose, with the reason; a listed
  case that starts passing fails the suite, so the lists only shrink.
- `Poetry::Agent::A2UI::Catalog` follows the v1.0 catalog rules (the ten
  top-level keys, `$defs` = `anyComponent` + `anyFunction`, external refs
  into `common_types.json` only); the content-block heuristic is
  `requires_content` / `requires_any` content / an `elements` content cell.
- `Poetry::Agent::Workspace` is the strict half over that fail-soft
  renderer: a change is replayed on a copy and rendered once, and an
  error or an unknown component refuses all of it. It names no model
  library (RubyLLM appears only in poetry-ui's recipe) and draws charts
  through the view helpers, never `Poetry::Charts`, which `Archspec.rb`
  forbids. A component added to `Catalogs::Workspace` needs its
  `component` line (the prompt, the schema's enum and the required
  properties all come from it) and a `render_<name>`. Classes written in
  a catalog's Ruby reach an app's Tailwind build through
  `A2UI.class_candidates`, which reads plain double-quoted strings: write
  each class whole, never built from pieces.
- The A2UI renderer is server-side and fail-soft: `Session` applies the
  envelope (dangling child references are NOT errors - streaming delivers
  children later; cycles, bad ids, the reserved `Surface` name, and
  unknown surfaces are), `Renderer` never raises for an agent's mistake
  (unknown component, dangling id, a library refusal such as a nameless
  Slider or an unknown icon, an unsupported function) - it renders nothing
  for it and records `warnings`. A surface is a form: inputs are named
  `a2ui[values][<absolute pointer>]`, the action button is
  `a2ui[action]=<id>` (or `<id>@<scope>` inside a template), and only
  BOUND paths are writable from a submission (`Surface#inputs` is the
  allowlist, coerced per kind). Basic-catalog mapping lives in
  `Catalogs::Basic`; the native catalog renders from the registry with no
  hand mapping (`Catalogs::Native`) - never special-case a component there,
  fix the registry.
- A component's envelope keys are the dialect's, never literals: read
  them with `Dialect#envelope(component, "checks")` (v1.0 writes
  `@catalogId`, `@accessibility`, `@metadata`, `@checks`; v0.9 writes
  `accessibility` and `checks` bare and has no other). `Envelope` reads an
  incoming component once, in `Surface`: on v1.0 a bare key from the
  earlier drafts moves to its `@` key unless the component's schema
  declares a property of that name, both spellings of one are refused, and
  everything downstream sees one spelling. A function call's `catalogId`
  is bare in every version (`Surface#call_lookup`; a component's catalog
  is `Surface#lookup`), and a call in a `${}` block resolves in the
  catalog of the call around it.
- Functions: `Functions.basic` implements the spec's set from its
  descriptions (never copy another renderer's code); `required` treats a
  boolean false as present, as the spec says; `regex` runs under a
  match timeout. `Expression` parses `formatString`; only function
  ARGUMENTS interpolate `${}` strings, component properties stay literal.
  A function problem resolves to nil and warns - rendering never raises.
- Checks run twice: on the server (`Surface#failures` - a failing check
  makes `Session#action` invalid, and the renderer fills the control's
  error slot) and in the browser (`poetry--agent--a2ui-surface` evaluates
  the rendered program on every input; unknown functions PASS there,
  fail-open client / fail-closed server). Button checks disable the
  button in the browser; the server enforces them on the action.
- Every library component a surface renders gets a render-stable `key:`
  through `Renderer#component` (surface, component id, scope, suffix) and
  the render runs inside `StableId.with_seed`, so two renders are
  byte-identical and morph pairs elements. Repeated instances of one
  class under one A2UI component MUST pass a `suffix:`. Surface updates
  are `vreplace` with `method="morph"`; Poetry's morph guard in core
  (installed with the core controllers) keeps the local state the reader
  changed (tab selection, dialog open state, expanded popups, edited
  controls), and the runtime's own guard keeps an MCP App's frame - there
  is no per-slot list to extend.
- `Functions#define` takes `callers:` (`rendererOnly` default); only
  `agentOnly` / `rendererOrAgent` functions answer `callRendererFunction`
  (`Session#responses`).
- The registrar validates every call in code (required, unknown, type,
  enum) and answers problems as `Error: ...` strings; a result is the
  action's returned state (core's tool-bound actions return it) or a
  done marker. `adapter.js` is the only file that knows the browser's
  shape: Chrome 151 serializes `inputSchema` and parses only JSON-string
  arguments (spec issue #278) - the adapter normalizes both, so never call
  `document.modelContext` directly elsewhere.
- Tool names follow the WebMCP spec grammar (1–128 chars of
  `[A-Za-z0-9_.-]`; `poetry.{instance}.{action}`); `registerTool` rejects
  duplicate names, so instance ids must be stable and unique on the page.
- `config.origin_trial_tokens` feeds the origin-trial middleware; keep
  tokens out of the repo — they ride host configuration.
- `poetry check` (poetry-core's Check, run through poetry-ui's `rake poetry:check`)
  carries the WebMCP rules (`webmcp-autosubmit`, `webmcp-duplicate-name`, `webmcp-name`, `webmcp-without-tools`); the docs
  site's /webmcp page is the browser-verified reference.

## Standing rules

Releases: versions move in lockstep across the family, with poetry-core
pinned exactly (`= VERSION`); bumps happen only on the maintainer's
explicit go. Publishing runs only through the tag-triggered release
workflow (OIDC trusted publishing) — never `gem push` by hand. The
CHANGELOG stays bare until 0.1.0; commit messages carry the record.
Siblings ride local paths in the Gemfile only when checked out beside this
repo; the lockfile is not committed; the npm tooling files never ship.

Naming: "Poetry" is the product in prose; gem names, constants, the
`poetry-agent` executable, and identifiers stay as they are.

Third-party code: adapt only from MIT-compatible sources (MIT/ISC/BSD;
Apache-2.0 carries its notice). Copyleft (GPL/LGPL/AGPL), restricted-use,
and commercial sources are patterns-and-ideas only — never code. Every
adaptation notes "Adapted from an MIT-licensed source (source and
license in THIRD_PARTY_NOTICES.md)" in its class doc and gets a
THIRD_PARTY_NOTICES.md section — the source URL lives there, never in
code.
