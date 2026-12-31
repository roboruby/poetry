# poetry-agent

The agent-interop gem of the [Poetry](https://github.com/roboruby/poetry) component library: every surface through which an agent reaches the component contract, projected from the one registry the other gems build.

Documentation: https://poetryui.com/libraries/agent

Six surfaces ship:

- **MCP Apps, both sides** — `Poetry::Agent::Apps`: a Rails app's MCP server serves Poetry-rendered screens as `ui://` resources a host such as Claude shows in its chat, and tool results carry server-rendered fragments the `@poetry/agent/mcp_app` bridge applies by region. `Apps::Host` is the other side: a Rails page shows another server's app in a sandboxed frame, an AG-UI relay row among them.
- **The MCP server and `bin/poetry`** — `bin/poetry mcp` (or `bundle exec poetry-agent`), a boot-free stdio MCP server on the official `mcp` gem for coding agents (`bin/rails g poetry:editor` wires Claude Code, Cursor, VS Code, Codex, Gemini CLI and opencode, and prints the lines for the rest). Its thirteen tools are `compose`, `build_page`, `list_components`, `describe_component`, `check`, `list_blocks`, `describe_block`, `list_recipes`, `find_icon`, `get_skill`, `guidance`, `report_feedback` and `screenshot`. They describe or verify, except `screenshot`, which saves a picture of a page of the running app. Another gem can add its own (`MCP.add_tool`): poetry-figma adds six, and `figma_pull` and `figma_sync` write the app's files. The same server mounts over HTTP at a same-origin path (`mount Poetry::Agent::MCP::HTTP.new => "/mcp"`) for in-page bridges, with the twelve catalog tools: `screenshot` and the tools another gem adds stay on the local server an editor starts, and a call to one over the mount answers `Tool not found`. The same tools answer from a shell as `bin/poetry`'s reading commands, `bin/poetry check` among them.
- **The WebMCP runtime** — `registerPoetryAgent(application)` registers a rendered component's declared tools with the browser's `document.modelContext` when a call opts in (`poetry_tabs(webmcp: "sections")`), dispatching each call to the component's own Stimulus action (Combobox, Composer, Dialog, Drawer, Sheet and Tabs declare tools); declarative forms (`poetry_webmcp_form`) answer agent-invoked submits through `SubmitEvent.respondWith` and mark, report and announce the fill the browser reports through `toolactivated` and `toolcancel`; an `Origin-Trial` middleware serves trial tokens.
- **The AG-UI relay** — `Poetry::Agent::AGUI`: a Rails-side client of the Agent-User Interaction protocol, 1.0. `Client` runs an agent endpoint and yields its events once a `Pipeline` has checked them against the protocol, `Transcript` folds them into chat-shaped messages (text, reasoning, tool calls with state, activities), shared state (JSON Patch), interrupts, and the tool calls the browser must execute, and `Relay` renders every change as a versioned Turbo Stream through the host's own row partial, an MCP App's frame included when the page hosts its server. A rendered component's declared tools are advertised as the agent's frontend tools (`Poetry::Agent::AGUI.tool_descriptor`) and executed by the `poetry--agent--agui-client-tool` bridge through the same registrar WebMCP uses, with or without a WebMCP browser.
- **The A2UI catalog** — `Poetry::Agent::A2UI::Catalog.from_registry(root)` projects the component registry into an A2UI catalog document for v1.0 and for v0.9 (JSON Schema per component: style axes as enums, options as typed properties, slots as child references, the content block as `text` or `children`), so any A2UI agent generates against Poetry's vocabulary and a renderer validates against the same document.
- **The A2UI renderer** — `Poetry::Agent::A2UI::Session` folds the A2UI envelope, v0.9 and v1.0 side by side (each surface speaks the version of the message that created it), (`createSurface`, `updateComponents`, `updateDataModel`, `deleteSurface`) into surfaces and answers what it cannot honor with the spec's renderer-to-agent errors; `Renderer` renders a surface through the host's view context with a catalog binding — the spec's basic catalog mapped onto Poetry's components (`Catalogs::Basic`) or Poetry's own catalog rendered straight from the registry (`Catalogs::Native`); `Streams` delivers every change as a versioned Turbo Stream. A surface renders as a form: bound inputs are named by their data-model pointer, every agent action is a submit button, and `Session#action` turns the submitted form into the spec's `action` message (two-way binding syncs on the action, as the spec asks). The catalog's functions run on the server (`Functions.basic`: `formatString` interpolation through the `Expression` grammar, the formatters, the validators behind a component's checks (`@checks` in v1.0, `checks` in v0.9), the combinators, `openUrl`) and a failing check rejects the action with its failures rendered under their controls; the same rules run in the browser as the user types (`poetry--agent--a2ui-surface`), disabling a button whose checks fail. Every rendered component carries a render-stable key and updates arrive as morphing replaces, so typed text, a selected tab, and an open dialog survive the agent's next message. A function a catalog marks `agentOnly` or `rendererOrAgent` answers an agent's `callRendererFunction` with a response, and on a v1.0 surface a function no catalog implements is the agent's own (`callAgentFunction`), answered by a handler in the app or sent to the agent.
- **The workspace** — `Poetry::Agent::Workspace` holds the screens a model composes inside your own app, whichever library asks the model: it checks a component list, tries the change on a copy, and either refuses it in words the model can act on or returns the messages to store. `Catalogs::Workspace` is the vocabulary (stats, tables, charts through poetry-charts, forms) and writes the model's instructions; the `screen-workspace-ruby-llm` recipe is a working page on RubyLLM.

## Install

```ruby
gem "poetry-agent"
```

```js
// app/javascript/controllers/index.js
import { registerPoetryControllers } from "@poetry/controllers"
import { registerPoetryAgent } from "@poetry/agent"
registerPoetryControllers(application)
registerPoetryAgent(application)
```

`bin/rails g poetry:install` writes the two registrations when the gem is bundled. Loading the gem is the integration: the engine registers its controllers manifest with poetry-core (so `webmcp:` roots validate at render), pins `@poetry/agent` in the importmap, and mounts the origin-trial middleware.

```ruby
# config/initializers/poetry_agent.rb
Poetry::Agent.configure do |config|
  config.origin_trial_tokens = ENV.fetch("WEBMCP_ORIGIN_TRIAL_TOKENS", "").split(",")
  config.registration_budget = 20
end
```

## Safety by construction

Nothing registers until a rendered instance opts in. Tools are read-only unless declared `mutating: true`. `autosubmit` is GET-only. Registrations are budgeted per document, never repeated for an unchanged payload, never made under Turbo's cache preview. Every call is validated in code (required, unknown, and mistyped parameters, enum membership) and problems return as descriptive strings so an agent corrects its call; results carry the resulting state. An agent-invoked form answers through `respondWith`, then the page catches up with the answer (a Turbo visit for a GET, a rendered stream, the redirect target of a POST).

## Development

```bash
bin/setup && bundle exec rake   # tests, rubocop, yard gates
npm install && npm test         # the runtime's JS tests (vitest + jsdom)
npm run manifest                # regenerate config/controllers_manifest.json
```

## License

Available as open source under the terms of the [MIT License](https://opensource.org/licenses/MIT).
See `THIRD_PARTY_NOTICES.md` for adapted code.
