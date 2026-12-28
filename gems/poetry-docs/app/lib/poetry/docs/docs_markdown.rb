# frozen_string_literal: true

# Markdown mirrors for the docs pages (the append-.md contract, extended
# site-wide) plus the root llms.txt index. Everything composes from the
# same disk sources the HTML pages render - DocsCatalog entries, the
# example partials, the gem block templates - so the mirrors cannot say
# anything the site doesn't.
#
# @example A gallery page's markdown twin
#   DocsMarkdown.example_page(DocsCatalog.find("charts", "line"))
module Poetry
  module Docs
    class DocsMarkdown
      class << self
        # The generic gallery mirror: header + install note + every example as
        # fenced ERB, read from the same partials the Preview/Code tabs render.
        def example_page(entry)
          sections = [ header(entry), install_note(entry) ]
          examples_for(entry).each do |name, source|
            sections << "## #{name.tr('_', ' ').capitalize}\n\n```erb\n#{source}\n```"
          end
          sections.compact.join("\n\n") + "\n"
        end

        # The block mirror: what `describe_block` returns and `poetry:block`
        # copies in - the exact gem template plus its composition roster.
        def block(entry)
          meta = DocsCatalog.block_meta(entry.slug)
          recipes = Poetry::Ui.recipe_items.summaries.select { |recipe| recipe["registryDependencies"].include?(entry.slug) }
          built_on = recipes.map { |recipe| "`#{recipe['name']}` (#{recipe['title']})" }.join(", ")
          <<~MD
            #{header(entry)}

            Copy-in: `bin/rails g poetry:block #{entry.slug}` - the source below is exactly what the generator writes. Composes: #{meta.fetch('components').join(', ')}.#{" Recipes built on it, each a working slice with its controller and tests (`bin/rails g poetry:add <name>`, see /recipes): #{built_on}." if recipes.any?}

            ## Template

            ```erb
            #{block_source(meta)}
            ```
          MD
        end

        # The real gem template for a block, banner comment stripped - shared
        # by the HTML block page and the markdown mirror.
        def block_source(meta)
          Poetry::Ui.root.join(meta.fetch("template")).read
                    .sub(/\A<%#\s*poetry:block[^%]*%>\n?/, "").strip
        end

        # The theming guide's mirror: prose plus the live theme roster read
        # from the gem, so a new theme appears here the moment it ships.
        def theming(entry)
          themes = Poetry::Ui.root.join("themes").glob("*.css").map { |f| f.basename(".css").to_s }.sort
          <<~MD
            #{header(entry)}

            Themes ship as complete visual fragments in poetry-ui (`themes/*.css`); an app runs exactly one, chosen at install time with `bin/rails g poetry:install --theme <name>` (re-runs are theme-sticky; `--theme` switches). Components read tokens and never restate them, so switching themes restyles the whole catalog.

            Available themes: #{themes.join(', ')}.

            Token-level restyling goes through `poetry:design:import` (design-overrides.css), which also ingests Figma variable exports and Paper themes and drops any swatch failing WCAG AA. The theme builder (/themes, its twin /themes.md) writes the DESIGN.md from a base theme, a neutral palette, a primary color and a radius, and shows the overrides the import writes for it.

            Status colors as text: `--success`, `--warning` and `--info` are fills and tints, each with a text-safe companion (`--success-strong`, `--warning-strong`, `--info-strong`: the role at 0.85 of its lightness in light mode, the role itself in dark), derived from the role so a theme that sets `--success` gets the companion for free, and held to AA by the contrast gate on the page, on muted and on the role's tint. `text-success`, `text-warning` and `text-info` paint the companion while `bg-`, `border-` and `ring-` keep the role; write the plain class for status text. Dark mode: `poetry_color_scheme_script` in `<head>` applies the stored or OS mode before first paint and installs `Poetry.colorScheme`; a component refuses an inline handler passed to it, so a toggle marks its own as the app's with `trusted_attributes:` (`poetry_button(label: "Toggle dark mode", trusted_attributes: { onclick: "Poetry.colorScheme.toggle()" })`).
          MD
        end

        # The installation guide's mirror: the curated agent instructions in
        # data/installation.md, then the prompts the page hands a human.
        def installation
          prompts = Prompts::TO_TRY.map { |entry| "**#{entry.title}**\n\n```text\n#{entry.text}\n```" }
          <<~MD
            #{Poetry::Docs.root.join("data/installation.md").read.rstrip}

            ## Hand it to an assistant

            `bin/rails poetry:prompt | pbcopy` copies the cold-start prompt for an assistant that has none of Poetry's surfaces in front of it yet (no AGENTS.md section, no skill, no MCP server); paste it as the first message:

            ```text
            #{Prompts.cold_start.rstrip}
            ```

            ### Prompts to try

            Four task prompts that teach the workflow by example: start from what the app already has, compose with the helpers, check last. Edit the paths to your own. In an app without poetry-agent, or with no `bin/poetry` yet, the last step is `bin/rails poetry:check`.

            #{prompts.join("\n\n")}
          MD
        end

        # The editors guide's mirror.
        def editors(entry)
          <<~MD
            #{header(entry)}

            `bin/rails g poetry:editor` wires Poetry's MCP server and registry-driven snippets into the editors in use (VS Code, Cursor, Claude Code, Codex, Gemini CLI, OpenCode; a paste-block for Claude Desktop, Zed, Devin Desktop and RubyMine, which name the app's `bin/poetry mcp` by its full path): safe MCP-config upserts (`.mcp.json`: command `bundle`, args `["exec", "poetry-agent"]`), per-editor snippet formats, and the Figma / Paper design-tool token bridges. `--editor` takes `claude`, `cursor`, `vscode`, `codex`, `gemini`, `opencode`, `all` or `none`; with no flag the generator wires the editors it wired before, then the ones it can see. The MCP server serves thirteen tools from the live registry with no app boot - `compose`, `build_page`, `list_components`, `describe_component`, `check`, `list_blocks`, `describe_block`, `list_recipes`, `find_icon`, `get_skill`, `guidance`, `report_feedback`, and `screenshot`; they describe or verify and none edits the app (`screenshot` saves a picture to the system's temporary folder). A gem in the same bundle adds its tools after them: poetry-figma adds six (nineteen in all), and `figma_pull` and `figma_sync` write the app's files; each tool's hints say whether it writes.

            Rails 8.2 made Herb its ERB engine and Poetry's templates are gated to parse and compile under it, so the Herb toolchain works on a Poetry app: the language server (VS Code Herb LSP, Zed's Ruby extension, `@herb-tools/language-server` for Neovim; Stimulus LSP runs on the same language service and resolves your controllers, while `poetry:editor` lists Poetry's identifiers in `.stimulus-lsp/config.json` so hand-written `poetry--...` descriptors are never "invalid controllers" - `bin/rails poetry:check` validates those, `data:` keywords on Poetry helpers included), `npx --yes @herb-tools/linter app` in CI, and `bundle exec herb actionview check .` for the render graph. `poetry:editor` also writes `.herb.yml` (kept if you have one): `framework: actionview`, a pinned linter `version`, and one rule off until the upstream fix lands - `html-no-nested-forms`, which reads a form inside a block helper as a form nested in another form (marcoroth/herb#2708). The formatter is an upstream preview; Poetry's own templates are not run through it because it rewraps the inline one-liners the components depend on. What Poetry guarantees under Herb, ReActionView and slots is in the Herb and ReActionView guide (/herb).
          MD
        end

        def testing(entry)
          <<~MD
            #{header(entry)}

            Poetry apps test at the cheapest tier that can catch the bug, so a failing test names the fix. Lint first: `bin/rails poetry:check` validates ERB against the component registry and controllers manifest without rendering - components, options, variants, and Stimulus controllers, actions, targets, and typed values, hand-written or through a Poetry helper's `data:` keywords, raw color classes (each with the token to write), a component heading that skips a level (`heading-skip`), a control inside a slot that is already a button (`nested-control`), markup escaped inside a block's string (`escaped-markup`), an inline script or `javascript:` address on a helper (`inline-script`), a retired option or renamed icon (`deprecated-option`, `renamed-icon`; `poetry:rename` rewrites both), an icon library that is not installed, and template Ruby that cannot compile (`bin/rails "poetry:check[app/views/a.html.erb,app/views/b.html.erb]"` checks several files, `POETRY_CHECK_JSON=1` for CI, `POETRY_CHECK_DESIGN=1` adds design warnings; `bin/rails poetry:audit` inventories the whole app into `.poetry/audit/`: declared axes used, raw colors and font sizes, findings, partials nothing renders, routes and edges, with an HTML report; `DRY_RUN=1` names the files and writes none). It also compiles the templates beside your components under Herb, which `bin/rails herb:check` never reaches: Rails checks views, Poetry checks components (`herb-compile`, an error when the app renders through Herb and a warning until then). Wiring tests render a view and assert `data-slot` parts, ARIA, form participants, and Stimulus wiring, never Tailwind classes. For real interaction, `include Poetry::Ui::Testing` in a system test: `poetry_select`, `poetry_combobox`, `poetry_dropdown_menu`, `poetry_dialog`, `poetry_checkbox`, `poetry_composer`, `poetry_radio_group`, `poetry_tabs`, `poetry_tree`, `poetry_accordion`, and `poetry_data_table` drive components through real keyboard and pointer sequences (`via: :keyboard` or `:mouse`) and assert the public attribute contract; `assert_poetry_controllers_registered` guards the page: every Poetry controller present must be registered on the Stimulus application, since Stimulus never errors on an unknown identifier and one failed import silently takes the whole graph down. Refresh the safelist before any browser pass. In an application that compiles with Herb's slots, `Poetry::Core::SlotMarkers.strip(html)` returns the markup the template wrote, without the markers and the parked branches (the Herb and ReActionView guide, /herb).
          MD
        end

        # The Stimulus guide's mirror.
        def stimulus(entry)
          counts = DocsCatalog.core_controller_counts
          <<~MD
            #{header(entry)}

            Poetry's behavior is Stimulus, declared per component through `use_stimulus`, so yours composes with it. 1. Attach: every helper and slot setter takes `data:` (`class:`, `id:`, `aria:` too) and the root merges it - Stimulus keys concatenate, never replace - so `poetry_dialog(data: { controller: "cart", action: "keydown.esc->cart#log", cart_sku_value: "A1" })` renders `data-controller="cart poetry--core--dialog"` with your action and value beside Poetry's; a wrapper `<div data-controller="cart">` works as plain Stimulus scope. A helper writes no inline script: an `on...` keyword that is not an option (`onclick:`) or a `javascript:` address in `href`, `src`, `action` or `formaction` raises in development and test and is left out (and logged) in production - wire an action instead, or pass the app's own script in `trusted_attributes: { onclick: "track()" }`; `poetry:check` reports a literal one as `inline-script`. 2. Listen: #{counts[:dispatching]} of #{counts[:total]} controllers dispatch namespaced events (`poetry:tabs:change`, `poetry:combobox:select`, `poetry:calendar:change`, ...) on the root or any ancestor; portaled overlay content still reaches the original position through the portal bridge; Dialog dispatches nothing of its own (state is `data-open`, plus the native `cancel`/`close`). 3. Drive: any element inside a component's scope may call its actions (`data: { action: "click->poetry--core--dialog#close" }` on a Cancel button); from outside use the trigger slot or WebMCP; an action added to a composed trigger (`with_trigger(data: { action: ... })`) runs after the component's own toggle, so it reads the state the toggle leaves. 4. Declare: subclass the component and `use_stimulus { on :root, extend: true { controller("cart") { register; action :log, on: "keydown.esc"; value :sku } } }` - Symbols resolve against the manifest (validated at class load), Strings are yours verbatim, `extend: true` appends, redeclaring replaces; `stimulus_attributes("cart") { |cart| ... }` is the escape hatch for dynamic wiring. 4b. Compose a Poetry behavior: in Ruby, `behavior :roving_focus, orientation: :vertical, loop: true` on an element of your own `use_stimulus` block gives your list the arrow-key focus Tabs and Menubar carry (the same controller, values, events and agent rules; the registry, llms.txt and your component's page list it), and your controller beside it reacts with `action :run, on: event(:roving_focus, :entry)`; core ships `roving_focus`, `popper`, `checked`, `file_drop`, `focus_scope` and `dismissable` (poetry-charts and poetry-motion add their own), `behavior :file_drop, paste: true, if: :attachments` wires one only when the condition holds, and `use_behavior :dismissable` at class level records one the component's JavaScript turns on itself (the component skill's behaviors reference, /.well-known/skills/poetry-component/references/behaviors.md, lists them all); in JavaScript, the functions under `@poetry/controllers/behaviors` (`useEscape`, `useListen`, `usePortal`, `useInterval`, `useScrollLock`, `useMeasure`, `useInView`, ...) are what Poetry's controllers are built from - set up in `connect()`, undone newest first by the one line `teardown(this)` (from `@poetry/controllers/helpers/scope`) in `disconnect()`; a behavior returns a handle and never assigns methods onto your controller. Poetry behaviors are not Herb's client behaviors, which follow elements the client adds and removes. 5. Extend: `import DialogController from "@poetry/controllers/dialog_controller"`, subclass it, and `application.register("poetry--core--dialog", Subclass)` after `registerPoetryControllers` - the later registration wins; the manifest still describes the base (a new action name on the same identifier reads as unknown to `poetry:check`), a `disconnect()` of your own calls `super.disconnect()` (the base tears its per-connect scope down there), and you own the upgrade drift. Every rung is checked: `bin/rails poetry:check` validates identifiers, actions, targets, and typed values in attributes and `data:` keywords; the registrar warns once per unregistered Poetry identifier; `assert_poetry_controllers_registered` (Poetry::Ui::Testing) asserts it; `poetry:editor` lists Poetry's identifiers for the Stimulus language server so it keeps checking yours. Under a morph refresh, Poetry's morph guard keeps what your controller writes in the state vocabulary (`data-open`, `data-checked`, `aria-expanded`, `aria-pressed`, `hidden`, `tabindex` and the rest) as it keeps Poetry's own; any other attribute, a `data-*` of your own included, follows the server's render (Where State Lives, /where-state-lives). Beside Herb's reactive templates: a controller of yours can read and write template state with `useState` from `reactionview`, any `data-herb-*` action goes through `data:` on a Poetry helper, and Poetry's own controllers do not call `useState` (the Herb and ReActionView guide, /herb).
          MD
        end

        # The Where State Lives guide's mirror.
        def where_state_lives(entry)
          <<~MD
            #{header(entry)}

            Poetry has no `useState`: every state a component shows lives where the server, `poetry:check`, your CSS and the back button can see it, and how long it must last picks the place. Durable: the record and the form - a component renders the row, and `name:` makes any component a form participant through a real native control (Calendar's hidden input held to the ISO date, Checkbox's visually hidden native checkbox, RadioGroup's one native radio per item), so what a test reads is what the server receives and the page after the submit renders from the record again. Addressable: the URL - DataTable's `q`, `sort`, `dir` and `page` are query parameters (`State.from_params(params, sortable:)` holds the sort to a whitelist) inside a `<turbo-frame data-turbo-action="advance">`, so each change is a history entry; Collapsible renders `open:` from params and the same markup serves with and without JavaScript, and a dialog the address means open follows the same rule (`poetry_dialog(open: params[:edit].present?)`; Alert Dialog, Sheet and Drawer take `open:` too). Preference: a cookie the server reads (Sidebar persists `sidebar_state`; pass `open: cookies[:sidebar_state] != "false"` so the first paint matches) or localStorage read before first paint (`poetry_color_scheme_script` in `<head>` applies `.dark` from `poetry-color-scheme`, or the OS setting, before the stylesheets) - a preference the server renders is a cookie, one only the browser applies is localStorage. Template state, on a ReActionView host: a template declares a state, the server renders its default and the browser owns it for the life of the page; a Poetry component is rendered by the server, so a state read inside a component's block does not follow the state and a row built from components cannot be painted before the server answers (the Herb and ReActionView guide, /herb). Transient: attributes on the element - one vocabulary of bare boolean attributes (`data-open`, never a `data-state="open"` pair) written by `setState(element, key)`, which removes the counterparts and dispatches `poetry:state-change`; the server renders the first one (`open:`, `checked:`), the controller flips it, your CSS styles off it, `poetry:check` validates it, a test reads it; what a controller needs between two calls and nobody else sees is a Stimulus value; whichever layer wrote an attribute owns it. Why no `useState`: a value held in a controller's memory cannot be rendered on the first paint, validated statically, shared by a link, or found by the back button, so Poetry's controllers hold nothing that is not on the element - Herb's `useState` (from `reactionview`, for your controllers on a ReActionView host) included, for the same reason; yours may call it. A refresh under `turbo-refresh-method="morph"` keeps the nodes the new page also has and syncs their attributes and form values to what the server rendered: the durable, addressable and preference tiers come back exactly, template state survives in the browser, and transient state survives through Poetry's morph guard - a state attribute the client changed since the render is client-owned until the next full render and the morph leaves exactly that attribute alone (the selected tab, the open dialog, the expanded collapsible, a form control whose value differs from the rendered one), while everything the client never touched follows the server; a dialog whose own form submits successfully closes first, overlays still close before a restoration snapshot, a component without a stable id is replaced with its state, and `data-turbo-permanent` with an id remains the answer for a subtree a morph must not touch.
          MD
        end

        def accessibility(entry)
          <<~MD
            #{header(entry)}

            Poetry guarantees a floor by construction: dialogs will not render without an accessible name, the field chain wires `aria-describedby` and `aria-invalid`, form components serialize through real native controls, overlays ride the native dialog element for focus trapping and return, and the token importer drops swatches failing WCAG AA. Automated scanners catch roughly a third of WCAG issues, so verify your app manually: VoiceOver or NVDA, keyboard only, light and dark, 200% zoom, reduced motion on - the page carries a universal checklist plus per-pattern checklists for forms, overlays, menus, navigation, data, and streaming surfaces. In CI, run `bin/rails poetry:check` and an axe scan (WCAG 2.0 A and AA) against key pages per shipped theme; the check catches a mistyped option, stranded Stimulus wiring, a raw color, a heading that skips a level (a Card or Empty title left at its default `h3` under an `h1`, with the `title_tag:` to pass) and a button or link inside a trigger slot that is already a button, and with the design tier a symbol or emoji standing in for an icon (`glyph-icon`). Trees are a treegrid (one tab stop, rows with their level and position; Enter on a link row follows the link); an open select, combobox or autocomplete list is named by the field's label; a chart's brush window and handles are sliders and `zoom: true` adds zoom buttons, so a range never needs a drag.
          MD
        end

        def caching(entry)
          <<~MD
            #{header(entry)}

            Rails template digests cannot see Poetry - helpers are never discovered as dependencies and gem templates resolve outside the host's view paths - so an unkeyed cached fragment silently serves stale UI across component upgrades. The recipe: version-keyed cache keys (`cache [@post, Poetry::Ui::VERSION]`; `Poetry::Charts::VERSION` for charts) so each upgrade misses once. Components inside a cache block take `key:` or `id:` so replayed HTML never collides or defeats morph pairing; `poetry:check` warns (`stable-identity/cache`) and `poetry_id_integrity_script` audits the composed page. Copy-ins add `Template Dependency` comments; keep CSRF-bearing form tags outside cached fragments.
          MD
        end

        # The Uploads guide's mirror.
        def uploads(entry)
          <<~MD
            #{header(entry)}

            FileInput's dropzone (`variant: :dropzone`) takes files by drop, the native picker and, with `paste: true`, a paste; `overlay: true` makes the whole page the target behind a fixed drop surface, `directory: true` walks dropped folders, `camera: :environment` opens a camera on mobile. Limits are options the zone enforces at intake, each refusal carrying a rejection code (`file-invalid-type`, `file-too-large`, `file-too-small`, `too-many-files`) and a translated message under a `role=alert` list: `accept:`, `max_size:`, `min_size:` (bytes) and `max_files:`; with active_storage_validations loaded, `form.file_input` reads the attribute's validators for them. Every selected file is an Attachment chip cloned from a server-rendered template, with `preview: true` showing image thumbnails.

            Direct uploads: `direct_upload: true` puts Rails' endpoint on the input (`direct_upload_url:` names another, an authenticated subclass's route). The default `upload: :on_submit` is Rails' own flow - `@rails/activestorage` uploads at submit and the chips follow its `direct-upload:*` events; `upload: :immediate` uploads each file as it lands through the `direct_upload` behavior, with real progress, cancel, retry and remove, the form posting the signed ids the uploads leave as hidden inputs and holding its submit while anything is in flight. Both load `@rails/activestorage` through the importmap: `poetry:install` adds the pin and `ActiveStorage.start()` when Active Storage is in the app, and `poetry:check` warns (`direct-upload-unpinned`) when the pin is missing and errors (`upload-immediate-without-direct-upload`) on an immediate zone with no endpoint.

            Rendering attachments: `poetry_attachment_for(attachment, variant: :thumb, download: true)` and `poetry_attachments_for(record.photos)` render Active Storage attachments as chips through their lifecycle, reading only public API - `processing` until the blob is analyzed and the variant processed (`processed?`, public from Rails 8.2; earlier Rails processes lazily on request), `done` with the representation as the media or an icon by content type, `error` when an image was analyzed without dimensions, which is what an unprocessable file leaves behind, with Hot Cell and without it. `Poetry::Ui::AttachmentBroadcasts` opts a model in (`broadcasts_attachment_updates_for :photos, variant: :thumb`) and replaces a chip over Turbo Streams when the attachment is created, its blob's analysis lands or a variant record is written; the page subscribes with `turbo_stream_from record, :attachments`.

            Hot Cell: Basecamp's sidecar runs Active Storage's analyzers, transformers and previewers outside the app (Rails 8.2, `config.active_storage.variant_processor` as a class). Nothing in Poetry processes a byte, so the chips need no change; the cell's permanent failure records an analysis without dimensions, which the chip shows as the error state, and its transient failures retry while the chip shows processing. Render variants through `process: :later` (8.2) or `preprocessed: true` so the cell's round trip never sits inside a request, and map the cell's failure classes in `config.action_dispatch.rescue_responses` for lazily processed representation requests.

            Security: a direct-upload blob keeps the client's content type until it is attached, so `accept` and the size limits are advisory; validate on the model (active_storage_validations, with `spoofing_protection` for byte-level checks), keep Rails' direct uploads route off with `config.active_storage.draw_direct_upload_route = false` (Rails 8.2) unless a form needs it, authenticate a `DirectUploadsController` subclass and point `direct_upload_url:` at it, and purge unattached blobs on a schedule. Turbo: the queue aborts in-flight uploads when its controller disconnects; Hotwire Native presents the native picker and has no drag and drop, so `camera:` is the mobile affordance.
          MD
        end

        # The Herb and ReActionView guide's mirror.
        def herb(entry)
          <<~MD
            #{header(entry)}

            Rails 8.2 compiles HTML templates through Herb under its framework defaults (`config.action_view.erb_implementation = :herb`), and Action View depends on the `herb` gem, so `poetry:install` adds no line for it there; the `:erubi` switch is also the answer where Herb's extension cannot load (ruby.wasm, a bundled runtime without compiled extensions), and Poetry's templates compile under both engines. Poetry guarantees, each as a gate in its own pipeline: every template the gems ship compiles with every validator Herb ships, each one fatal, and the compiled Ruby checked; the unit suite and the behaviour tier pass on Rails main in a host that compiles through Herb; they pass three more times under ReActionView with nothing rescued (as the engine, with slots in server mode, with slots in client mode); a component renders the same markup, with the slot markers added when slots are on. Versions: Herb 0.11.2, ReActionView 0.6.1. Reactive templates are experimental upstream.

            Your components: Rails checks views, Poetry checks components. `bin/rails herb:check` walks the view paths and never reaches a template under `app/components`; `bin/rails poetry:check` compiles those the same way (`herb-compile`, an error when the app renders through Herb, a warning until then). Build elements through `element_tag(root_tag, **root_attributes)` and hand `tag.attributes` its hash as an argument, never a splat: with slots on, Action View's own tag helpers are resolved ahead of the render, a splat's attributes are dropped and a tag name held in a variable stops the template compiling (`element-tag` warning). Keep `format` off a component's options, styles and slots: Rails reads that name off what it renders as the template's format, and a render from a controller raises on it (`renderable-reader`, a warning; a class that defines `format` itself and reads the value under another name is fine).

            ReActionView settings: `intercept_erb`, `external_template_mode` (`:fallback`, `:skip`, `:compile`) and `slots` all leave Poetry components rendering the same; `slots` compiles templates from gems too. `debug_mode` wraps what your own templates output in a `display: contents` span, which breaks sibling selectors such as `peer-*` in a component of yours; Poetry's templates are not wrapped. In a test that compares markup under slots, `Poetry::Core::SlotMarkers.strip(html)` takes the markers off.

            Reactive templates with Poetry components: a Poetry component is rendered by the server, so the browser cannot build one and cannot change what a component's block reads. A form with `data-herb-into` takes Poetry components (`poetry_input`, `poetry_button`, in a plain form or `form_with`); declare at least one state in its template; keep what a new row shows at once, and any branch that follows a state, in plain markup; a partial inside `form_with` needs Herb 0.11.2 (ReActionView 0.6.1). Any `data-herb-*` action goes through `data:` on a Poetry helper; read the state beside the component, not inside its block. A change the server may refuse is not put back by a reactive template: use `poetry_optimistic_form`, which answers a refusal with a refresh. Poetry's controllers do not call `useState`; yours can.

            Upstream on 2026-11-09. Open: herb 2737 and 2738 (fixes proposed), 2772, 2773 and 1111; reactionview 185, 180 and 188; view_component 2717. Fixed: herb 2708 in Herb 0.11.1, reactionview 179 in Herb 0.11.2 (ReActionView 0.6.1).
          MD
        end

        # The I18n guide's mirror.
        def i18n(entry)
          <<~MD
            #{header(entry)}

            Poetry splits translation duty: the library's interface strings (accessible names like Close and Clear selection, empty and loading states, screen-reader counts) resolve through I18n under `poetry.<component>.<key>`, shipped in each gem's `config/locales/en.yml` (poetry-ui's for the components, poetry-charts' for `poetry.charts.window.*`, the brush and zoom names and announcements) - together the complete `poetry.*` key list, loaded by engine convention, with standard pluralization and `%{}` interpolation. Host locale files load after the engine's, so redefining a key overrides it per key; add a language by shipping the `poetry.*` keys for that locale, and set `config.i18n.fallbacks = [:en]` so a key you have not translated yet reads the shipped English instead of rendering a translation-missing marker. Visible copy is never a library key: `label:`, `placeholder:`, `empty_text:`, and `filter_label:` are options with English zero-config defaults (DatePicker's "Pick a date") - pass `t(".key")` translations at call sites; components you author on `Poetry::Core::Component` get relative `t(".key")` lookup scoped by class name, reshaped by assigning ViewComponent's own `self.virtual_path=`. The FormBuilder derives labels from `human_attribute_name` (the `activerecord.attributes.*` keys you already maintain), validation messages ride Active Model's own I18n chain, and hints/placeholders resolve from `poetry_form.{hints,placeholders}.<model>.<attribute>` (then a `defaults` rung) with the same keys under `simple_form.*` as a fallback - a migrating app's locale files keep working - and `hint:`/`placeholder:` arguments override both. DateField and TimeField segment names and placeholders live under `poetry.date_field.*`; Calendar is locale-aware end to end - the weekday header derives from `date.abbr_day_names` (one letter with `weekday_format: :narrow`) and names each column by its full `date.day_names` entry, the caption and month dropdown read `date.month_names` (the names ride a Stimulus value, so client-side navigation stays localized), and the screen-reader text lives at `poetry.calendar.*`: the dropdown labels, each day's full name (`day_label`, a strftime-style format, `"%A, %B %-d, %Y"` in English) and range mode's description of the chosen range (`selected_range`).
          MD
        end

        def engines(entry)
          <<~MD
            #{header(entry)}

            The recipe: the engine declares `spec.add_dependency "poetry-ui"`, renders in the host's chrome (`layout "application"` - in an isolated engine the bare name resolves to the host's layout), and composes views from the helpers, shipping no CSS, tokens, or theme. Helpers and Stimulus registration are host-global, and the host safelist emits every component class without scanning gems, so engine markup renders styled with zero build integration. The one wiring step covers the engine's own page-level utilities: the engine ships `app/assets/tailwind/<engine_name>/engine.css` containing `@source "../../../views";`, the host runs `bin/rails tailwindcss:engines` and adds `@import "../builds/tailwind/<engine_name>";`. Retheme = `bin/rails g poetry:install --theme <name>` + a CSS rebuild in the host; every mounted engine follows. Component customization is the subclass pair (`Billing::StatusAlert::Component < Poetry::Ui::Alert::Component` with sibling `Style` - the dictionary copies down and extends); there is no per-render style-class parameter. Doctrine: engines never ship visual CSS - one theme contract is what keeps the one-command retheme true across engines.
          MD
        end

        def stable_ids(entry)
          <<~MD
            #{header(entry)}

            Poetry components mint DOM ids for ARIA and pairing wiring by a precedence ladder: explicit `id:` (internals derive as `<id>-trigger` and friends), semantic `key:` (records via `dom_id`), form-builder ids, then a random per-render fallback that deliberately over-replaces under a Turbo morph. Identity is mandatory in collections, fragment-cache blocks, morph-destined broadcast partials, and repeated new-record forms. The table, sidebar and plain wrapper part helpers mint no ids, so the check never asks for `key:` on them in a loop. `poetry:check` warns statically; `poetry_id_integrity_script` scans the composed page for duplicates after every load, morph, and stream insertion. Override `to_key`/`to_param` to keep primary keys out of the DOM; an opt-in sequence mode gives byte-stable pages with documented hazards.
          MD
        end

        def data_table(entry)
          <<~MD
            #{header(entry)}

            `Poetry::Ui::DataTable::State.from_params(params, sortable: %w[...])` sanitizes at the door - `sort` survives only the whitelist, `dir` only asc/desc - so `state.order_clause` is injection-safe by construction; the controller owns the scope and passes `total:` as a page count. In the view, `poetry_data_table(rows:, state:, total:, path:)` declares columns with `table.with_column("Title", key: :title, sortable: true) { |row| ... }`; a sortable key missing from the whitelist raises at render. `sticky_header: true` needs a `container_class:` height cap; `selectable:` adds a checkbox column posting `selected_ids[]` (the boxes are Poetry Checkboxes), and `select_on_row_click: true` lets a click anywhere on a row toggle its box while links and controls in the row keep their own job; `frame:` scopes Turbo round trips while the URL advances. `children:` (a lambda from a row to the rows under it) gives the table rows that open: every row is rendered, the rows under a closed parent hidden, and a chevron button in the first column shows or hides them in the browser, indented by depth, while `expanded:` (a lambda from a row to true or false) says which parents render open. Nothing posts; each press sends `poetry:data-table:toggle` with `id`, `value`, `expanded` and `values` (every open row), and a host that stores `values` answers `expanded:` from it. A row's value is the `selectable:` id, else a record's `dom_id`, else its place (`"2-1"`). It stays a table: the chevron says expanded or collapsed and is named by its row, and depth is not announced. `resizable: true` (on the table for every column, or on a column; `resizable: false` keeps one out) puts a handle at the end edge of a column's header: a drag, or Left and Right on it, sizes the column between `min_size:` and `max_size:` (pixels), Home and End go to those bounds, and Enter or a double click puts the column's own width back. The column takes the width and the table scrolls sideways; once a column is sized the columns are fixed and a cell cuts text that no longer fits. Widths live in the browser: `poetry:table:resize` carries `column`, `width` and `widths`, and a morphing refresh keeps them. A pointer that cannot drag has the keys. Sort affordances are real links with `aria-sort`; the filter is a labelled GET form.
          MD
        end

        # The Command Line page's mirror.
        def cli(entry)
          design_rules = Poetry::Core::DesignLint::RULES.filter_map { |rule, (tier, _)| "`#{rule}`" if tier == :ast }.join(", ")
          <<~MD
            #{header(entry)}

            `bin/poetry` is one front door to what Poetry answers from a terminal. `bin/rails g poetry:install` writes it into the app beside `bin/rails`; it runs the version of Poetry the bundle holds. Run it as `bin/poetry`: a bare `poetry` on the path may be another program of that name. `bin/rails g poetry:editor` writes it too, in an app that has none.

            Each gem in the bundle brings its own commands: the reading commands (and `search`) come with poetry-agent, so without that gem `bin/poetry check` is not a command and `bin/rails poetry:check` makes the same run; the commands that write and `doctor` come with poetry-ui; another gem adds its own (poetry-figma's `bin/poetry figma`, for one); `bin/poetry` in an app lists exactly what its bundle has. The reading commands are the tools of the MCP server asked from a shell (`start`, `build`, `list`, `show`, `icons`, `guide`, `check`, `feedback`, `screenshot`): the same server answers, so an answer is the same either way, and a command's options are its tool's inputs. Where an agent has the MCP tools they are the better route, since one process serves the whole session. `bin/poetry search <words>` is the one command no tool answers: one list over the components, blocks, recipes, written guidance and icons, best first, each line led by the command that reads the result; a word from elsewhere finds its name here (modal, snackbar, navbar), a word nothing holds is read as the name nearest it, the list holds ten unless `--limit` says otherwise and a cut list says how many there were, and `--kind` lists one kind alone. `bin/poetry show` takes several names in one call, prints what a call needs (what the component requires, its options with their values, its slots), ends with the line that prints the rest of each (rules, known problems, parts, wiring) with how much that is, and refuses a name that is none with the names it most likely meant. `bin/poetry check` is the run `bin/rails poetry:check` makes without booting the app, over named files or the whole app, with `--since`, `--changed` and `--design` for the task's environment switches and `--boot` for the run the app makes itself; `--design` adds the design tier's warnings, each read from a template (#{design_rules}), and a whole-app sweep also warns when a DESIGN.md of your own waits to be applied (`stock-theme-nudge`). `bin/poetry doctor` reads an install and says what is broken or behind the gems (gems of two versions, a committed registry or controllers manifest behind the app's files, an MCP server that does not answer, a check hook, agents' text or skills from an earlier version, a check hook registered in a bundle without poetry-agent, a Content Security Policy that refuses style attributes, optimistic forms without morphing refreshes), one line each with the line that fixes it; it writes nothing and exits 1 only on a failure. `bin/poetry mcp` starts that server, and by its full path it does so from any folder. The commands that write (`add`, `update`, `install`, `editor`, `rename`, `registry`, `audit`, `design`) each run a generator or a rake task through `bin/rails` (`registry` writes both files you commit, the component registry and the controllers manifest), with `--dry-run` naming the files and writing none (through Rails, `DRY_RUN=1` on `poetry:registry`, `poetry:stimulus:manifest`, `poetry:design:export`, `poetry:audit` and `poetry:rename`), a receipt of the files that changed, and never a question: a file you changed that a generator would overwrite is a refusal (`ERR_CONFLICT`) before anything is written, and `--force` overwrites. A few jobs have no command yet; `bin/poetry` lists each with the line that runs it.

            For a script: `--json` on any command answers with one JSON document, `{poetry, type, data, meta}` for an answer and `{poetry, error, code, suggestions}` for a refusal. The exit status is 0 or 1, the same with and without `--json`, and 1 also for a failing verdict. An error's code keeps its meaning and is never removed. `bin/poetry manifest --json` is the whole command line as data. It never asks a question, never reads standard input, and prints the same bytes to a terminal and to a pipe.
          MD
        end

        # The Figma page's mirror.
        def figma(entry)
          <<~MD
            #{header(entry)}

            Add `gem "poetry-figma"` to the development group of your Gemfile, with `cuprite` (Chrome) in development and test: it is a development tool, so keep it out of production. The gem is on RubyGems, released with the rest of the family at the same version. The plugin is not on Figma Community: it ships built inside the gem. Import `plugin/manifest.json` from the gem's folder (`bundle info poetry-figma --path`) in Figma's desktop app (Plugins > Development > Import plugin from manifest), and again after you update the gem. Figma's Starter plan is enough; each file holds one library in one color mode.

            `bin/poetry figma bridge` starts the bridge the plugin talks to, at `localhost:4141`, the one address the plugin's manifest allows, so the bridge always uses port 4141, which must be free (`bridge --stop` stops it); `status` lists the files the plugin is open in and the library each holds. `push` renders your components' previews inside your app with its own stylesheet, reads them in Chrome and applies them to the file marked for your library (named after the app's folder, or `--name`; `--mode dark` for dark), or to the one open file with no library. Name components to push only those; `--dry-run` names what would be added or rebuilt and leaves Figma alone. A designer's edits are kept by a push and reported as waiting.

            `diff` lists a designer's edits (tokens, edited variants, new variables, text pairs failing AA) and writes nothing. `pull` writes proposals under `tmp/poetry-figma/` (a token file for `poetry:figma:import`, override rules with their declarations, change requests). `pull --apply` takes them in: the tokens through the importer (AA held; `--force` ships failing pairs), the rules as `app/assets/tailwind/figma-overrides.css` imported after the theme, each declared under `overrides:` in `config/poetry_components.yml`; an overrides file you changed since the last pull is refused unless `--force`. `sync` does both in one run, the edits into the app and then a push, and stops before writing anything on a value both sides changed since the last push (a variant edited in Figma and changed in code, a token moved in both). `capture /orders` places a page of the running app on the file's Screens page as instances (`--user` signs a user in, `--width` sets the width).

            The plugin's panel is the designer's way in: Review (Check for changes, Send to developer, Copy review), Sync library and Import screen (from a plan file the developer shared, or from their bridge), and Export selection, which writes the selected frame (or a component picked on the library page, as its helper call) as `poetry_*` ERB with Poetry's own writer running in the panel as Ruby compiled to WebAssembly (downloaded once from jsDelivr; nothing of the design leaves the machine).

            With `poetry-agent` in the bundle, the MCP server your editor starts (`bundle exec poetry-agent`, set up on the Editors page) carries the same work: `figma_status`, `figma_push` (started in the background; `figma_status` reports it), `figma_diff`, `figma_pull` (with `apply`, it writes the app's files), `figma_capture` and `figma_sync` (started in the background like a push; it writes the app's files). The Figma tools belong to that local server; a server your app mounts over HTTP (`Poetry::Agent::MCP::HTTP`) serves Poetry's own tools and none that another gem adds. Everything else a command writes stays under `tmp/poetry-figma/`.
          MD
        end

        def mcp(entry)
          <<~MD
            #{header(entry)}

            Poetry's agent surface is a standard stdio MCP server on the official `mcp` gem, `bundle exec poetry-agent`: boot-free (it reads the committed registries and controllers manifests, never boots Rails, and reads them again when they change, so a component `bin/rails poetry:registry` adds mid-session is listed with no restart); the gem speaks JSON-RPC, negotiates the protocol version and validates every call's arguments against the tool's schema. Poetry's own thirteen tools describe or verify and none edits your app; each is served with hints that say so: twelve only read the app's own committed files, and `screenshot` says it writes, since it saves a picture to the system's temporary folder. Another gem in the bundle can add tools after Poetry's, with hints of their own, and those may write: poetry-figma adds six (nineteen in all), and `figma_pull` (with `apply`) and `figma_sync` write the app's files; the local server an editor starts serves them, the HTTP mount does not. A client is told how to use the tools when it connects: the server's `instructions` are the guidance the install writes into AGENTS.md (a local server whose app already holds that section sends one line pointing at it). The thirteen close a verify loop: `compose` routes any brief to a vetted block or the matching components, `build_page` runs a five-step guided workflow for whole screens (its plan step asks for sample data holding at least one item in each state it lists), `list_components`/`describe_component` disclose contracts at `brief|detailed|full` depth (a deprecated option marked with what replaces it, one line per behavior the component uses, and at `full` its known problems with their fixes), and `check` returns a line-numbered PASS/FAIL verdict for markup (`source:`) or the app's files (`path:` or `paths:`) - the same linter as `bin/rails poetry:check`, its icon names read against the set the app's configuration names (or the bundled set a call names with `library:`), a renamed Lucide icon answered with its current name as a warning. `list_blocks`/`describe_block` serve the composed-screen catalog with full ERB source, `list_recipes` surfaces the multi-file payloads, `find_icon` answers which icon means a thing, `describe_component` and `describe_block` answer a name that is none with the names it may mean (`modal` is `alert_dialog`, `dialog` or `sheet`), `report_feedback` writes up what got in the way or could be better (something the library lacks, a bug, a wrong check finding, a confusing answer, an idea) as a link to a prefilled issue (nothing is sent), `get_skill`/`guidance` serve the installed skill text at runtime, and `screenshot` photographs a page of the app you are running (start it first; `POETRY_APP_URL`, else localhost on `PORT`, else 3000) through the Chrome, Chromium or Edge on the machine (`POETRY_CHROME` names another), this machine's addresses only, the window 1024 by 768 unless `width:` and `height:` say otherwise (`bin/poetry screenshot /orders --height 2000` from a shell). Every request is a `request.poetry_agent` ActiveSupport::Notifications event (method, tool, client, error; never a tool's arguments), and every run of `poetry:check` a `check.poetry` event; nothing is sent unless you subscribe. The same registry projects `/poetry/llms.txt` and `/poetry/llms-full.txt`, so no surface can drift. The server also answers POST JSON-RPC over HTTP, the gem's Streamable HTTP transport in its stateless JSON mode (`mount Poetry::Agent::MCP::HTTP.new => "/mcp"` - this site serves it at /mcp; a client sends `Accept: application/json`, a browser's `*/*` passes, one request per POST since batches are refused; `allowed_origins:` admits other origins), for in-page bridges, with the twelve catalog tools (`screenshot` and the tools another gem adds stay on the local server an editor starts, `bin/poetry mcp`, so nothing the mount serves writes; a call to one over the mount answers `Tool not found`, and the mount's guidance names the tools it leaves out); the server the mount builds sends the connect-time guidance whole, since a remote client cannot read the app's files (`Poetry::Agent::MCP::Bundled.server(local: false)` for one you build). `Poetry::Agent::MCP::Server#mcp` is the gem's server, open to a host's own tools. With `auth:` (a `Poetry::Agent::MCP::Auth`) the mount is a protected resource under MCP's authorization specification (the MCP Apps guide, Per-user authorization). Editor configuration lives on the Editors page.
          MD
        end

        def webmcp(entry)
          <<~MD
            #{header(entry)}

            WebMCP is the browser standard (`document.modelContext`, origin trials from Chrome 149 and Edge 150, supported by ChatGPT Desktop) that lets a page register typed tools for the user's own agent instead of leaving it to scrape the DOM. Poetry components DECLARE their tools in Ruby beside their Stimulus wiring (`tool :set_value, params: { value: { type: "string", required: true } }, executes: :set_value, mutating: true`), the registry projects them (the MCP server's `describe_component` lists them), and a rendered instance opts in with one keyword: `poetry_tabs(webmcp: "sections")`, `poetry_dialog(webmcp: "settings")`, `poetry_combobox(webmcp: "country")` (Combobox, Composer, Dialog, Drawer, Sheet and Tabs declare tools; a Composer's `send` is consequential, so an agent confirms before it sends a message for the person). poetry-agent's registrar controller registers `poetry.{name}.{tool}` on connect and unregisters on disconnect, dispatching each call to the component's own controller action; results and errors come back as descriptive strings. Forms take the declarative path with no JavaScript: `poetry_webmcp_form(tool: { name:, description:, autosubmit: true })` puts `toolname`/`tooldescription` on the `<form>`, the browser synthesizes the parameter schema from the controls and their labels, and `autosubmit` is GET-only by construction - a mutating form keeps the user's Submit. Everything is off until an instance opts in; tools are read-only unless declared `mutating: true`, and `consequential: true`, `untrusted_content: true` and `debugging: true` carry the spec's other three hints (an effect worth confirming, an answer carrying user-authored content, a developer tool); a tool may declare `output_schema:`, registered as its `outputSchema`; a per-document budget caps registrations. Setup: `gem "poetry-agent"`, then `bin/rails g poetry:install`, which writes `registerPoetryAgent(application)` beside `registerPoetryControllers` in `app/javascript/controllers/index.js` when the gem is bundled (and vendors the agent-focus stylesheet to `app/assets/tailwind/poetry/agent.css`), and `Poetry::Agent.configure { |c| c.origin_trial_tokens = [...] }` for production browsers during the trial (local development uses `chrome://flags/#enable-webmcp-testing`).

            Every call is validated in code - a missing, unknown, or mistyped parameter, or a value outside the rendered options, answers with a message naming what the tool takes - and results carry the resulting state (the active tab, the committed value, open or closed); a form's `respondWith` answer is followed by the page catching up (a Turbo visit for a GET, a rendered stream, a POST's redirect target). Declarative form tools carry no annotations (an open spec issue), so a `readOnlyHint` audit cannot tell a search form from a mutation - the GET-only autosubmit rule is the guarantee. The declarative-form controller listens for the browser's `toolactivated` and `toolcancel` events for the form's own tool: the form carries `data-webmcp-agent="active"` while an agent's fill is pending (until the cancel, the person's submit, or the delivered answer of an agent's own submit), `poetry:webmcp:tool-activated` and `poetry:webmcp:tool-cancelled` fire on it, and screen-reader users hear the fill and any cancel in the words of the `poetry.webmcp.form` locale keys. Host constraints: never send `Origin-Agent-Cluster: ?0` or set `document.domain`; imperative tools register when the module graph runs, after the parser registered the forms, and once the runtime runs it asks the browser to wait while an instance's tools register (the standard's tool-readiness signal, where the browser has it), so an agent is not handed half a list; never parse HTML carrying the tool attributes into an inert document (`DOMParser`, `createHTMLDocument`) - Chrome 151 crashes the renderer on such a form, so the form runtime strips them from a fetched answer before reading it. Tooling: the Model Context Tool Inspector, the nekuda WebMCP Workbench, and Google's `webmcp-evals` (`bin/rails webmcp:smoke` runs this site's committed suite in a real Chrome).
          MD
        end

    # The umbrella library page's mirror.
    def library_poetry(entry)
      <<~MD
        #{header(entry)}

        The umbrella gem: `gem "poetry"` installs the library proper - poetry-core (the Rails engine, the component DSL, the Stimulus integration and the design-token foundation), poetry-ui (#{DocsCatalog.components.size} accessible, themeable components as `poetry_*` helpers, nine themes, the form builder, the blocks and the agent surface) and poetry-lucide (the default icon set, vendored and sanitized at a pinned commit). `bin/rails generate poetry:install` wires the Tailwind entry point, registers the Stimulus controllers, mounts the engine and writes the agent skills into the app. The ecosystem gems stay opt-in and resolve to the umbrella's release without version constraints: [poetry-charts](/libraries/charts) (server-rendered SVG charts), [poetry-motion](/libraries/motion) (animated effects whose finished state the server renders), [poetry-island](/libraries/island) (a bounded client mount for an editor, a map or a canvas), seven more icon sets beside Lucide, each its own gem (from [poetry-tabler](/icons/tabler) to poetry-solar), [poetry-figma](/figma) (a Figma library built from your components and designs brought back as ERB, in the development group), [poetry-agent](/libraries/agent) (the MCP server, `bin/poetry check`, WebMCP, AG-UI, A2UI and MCP Apps), [poetry-extract](/libraries/extract), [poetry-simple_form](/libraries/simple-form) and [poetry-jumpstart_pro](/libraries/jumpstart-pro). Code: https://github.com/roboruby/poetry - gems: https://rubygems.org/gems/poetry.
      MD
    end

        # The AG-UI Relay guide's mirror.
        def agui(entry)
          <<~MD
            #{header(entry)}

            AG-UI is the event protocol between an agent backend and a user-facing application: a run streams `RUN_STARTED`, text and reasoning deltas, tool calls with their arguments and results, shared state (`STATE_SNAPSHOT` / `STATE_DELTA`, RFC 6902), activities, and `RUN_FINISHED` - which may carry an interrupt the user answers before the next run. poetry-agent is the Rails CLIENT of that protocol (`Poetry::Agent::AGUI`): `Client.new(url:, headers:).run(input, pipeline:) { |event| ... }` runs an agent endpoint and yields its events once a `Pipeline` has checked them against AG-UI 1.0 (it answers the pipeline); `RunInput.build` declares `protocolVersion: "1.0"` (`protocol_version: nil` leaves it out for an agent that predates the field) and takes messages whose content is text or a list of content parts (text, image, audio, video, document); `Transcript.new(client_tools: [...])` folds the events into chat-shaped messages (a reasoning message is its own message, role `reasoning`) whose `parts` are `{ kind: :text | :reasoning | :tool | :media | :activity }` (tool parts carry `:loading`, `:awaiting_client`, `:done`, `:error`, `:denied`, and read their answer as `output`; text and reasoning parts carry `:streaming` until they close, then `:done`), plus `state` (`state=` seeds the state the host sends), `interrupts`, `runs` (every run on the stream, a cancelled one `:cancelled`, one the host stopped reading `:truncated` through `transcript.truncate`; each with `usage` and `pending_tool_call_ids`), `subagents` / `subagent(id)` (name, parent, status `:running` / `:finished` / `:suspended` / `:error`, outcome), `pending_client_tools`, and `messages_for_input` for the next run (everything but activity messages, tool arguments as they streamed, each tool result right after the call it answers, metadata, and encrypted reasoning returned unmodified to the agent that issued it). A tool result is a message of its own in the transcript but not among the `messages` a page renders; metadata merges into what each event builds (`Message#metadata`, a tool part's `metadata`), key by key, the last write winning; a message a subagent built carries `Message#subagent_run_id`; a `MESSAGES_SNAPSHOT` reconciles by id (a message it carries replaces the copy with that id in place, a new one is appended, one it leaves out is dropped, except activity and reasoning messages, which a snapshot carrying none of that role keeps); `Relay.new(transcript:, render:, container:, append_render:, morph: true, remove_targets:)` turns every change into a Turbo Stream (a remove when a snapshot renames or drops a row the page shows) - an append into your MessageScroller on a message's first appearance, a versioned morphing replace (`vreplace`, `data-version`) after, so an out-of-order SSE delivery never paints an older frame over a newer one.

            What the client checks: `Poetry::Agent::AGUI::Pipeline.new(mode: :strict, on_warning:, middleware: [], max_protocol_version: nil)` runs every event through the order AG-UI 1.0 fixes - retired shapes from older agents converted with a warning, your `middleware:` (callables taking an event and answering a list of events), anything the protocol does not describe stripped with a warning, a string outside a closed set it names (a message role, an encrypted value's subtype) included, the event or entry going where that field is required (a malformed known field, a value of the wrong type among them, fails the run), chunk events expanded to their start/content/end form, then the run lifecycle verified (nothing continued that never opened, nothing open at `RUN_FINISHED`, no run inside a run). `Transcript#apply` takes only what a pipeline delivers and raises `ArgumentError` naming the pipeline for a chunk or retired event. `Client#run` holds a strict pipeline unless given one and answers it, enforces the outgoing input before sending (`pipeline.outgoing(input)`, which a transport of your own sends too), and fails the run on a frame that is not JSON; a `Relay` fed by the client takes `pipeline: nil`, one fed from anywhere else keeps the strict pipeline it holds by default. A rejection raises `ProtocolError` (`stage` :input from `RunInput.build`, :transport, :enforcement, :expansion or :verification; `kind`; `events`, what the same push delivered before it, which the client and relay hand on first). Warnings are `ProtocolWarning` (`kind`, `message`), never silent: `on_warning:` or `pipeline.warnings`; a state or activity patch that does not apply leaves things as they were and lands in `transcript.warnings` (`Transcript.new(on_warning:)` reports each as it happens). `pipeline.truncated?` reads true for a stream that broke off without `RUN_FINISHED`, which is never invented: stop reading a run by leaving `client.run`'s block (`break`, an exception, or `Thread#raise` for a quiet agent), which closes the connection, then `transcript.truncate` (a relay with its own pipeline does it in `finish`); a run the agent cancels finishes with the cancelled outcome instead. `mode: :lenient` (development against a non-conformant agent) drops the offending event with a warning, admits a well-formed run boundary over what the run left open, reads snake_case keys with a warning, and never runs a damaged call (a tool call that lost an event never finishes). `max_protocol_version: "0.0.57"` (or "0.0.39") installs that era's conversions both ways and leaves `protocolVersion` out of the input, each loss named in a warning; nil treats the agent as current.

            The host recipe: an `ActionController::Live` action sets `Content-Type: text/event-stream`, records the user's turn with `transcript.add_message(RunInput.user_message(text))`, builds `RunInput.build(thread_id:, messages: transcript.messages_for_input, tools:)`, runs the client with a pipeline whose `on_warning:` logs, feeds each verified event to a `Relay.new(..., pipeline: nil)`, and writes `TurboStream.sse(html)` for each stream `relay.apply(event)` returns; the page holds `poetry_message_scroller` plus a `<turbo-stream-source src=...>` pointing at that action; a row partial renders `message.parts`: text in a `poetry_bubble`, each run of reasoning and tool parts as one `poetry_trace` (a step per part, the part's state its `status:` and its words, the output in a `poetry_code_block(size: :sm)`; in a run that is `:cancelled` or `:truncated` a call still `:loading` or `:awaiting_client` reads as stopped), and each run of `:media` parts (`part[:part]`, the AG-UI content part with its `source`) as `poetry_attachment`s in a `poetry_attachment_group`. Frontend tools: a rendered component's declared WebMCP tools become the agent's tools through `Poetry::Agent::AGUI.tool_descriptor("sections", definition)` (names like `poetry.sections.set_value`); when the agent calls one, `relay.client_tool_streams(continue_url:)` appends a bridge element and the `poetry--agent--agui-client-tool` controller executes the call through the registrar (no WebMCP browser needed) and POSTs `{ toolCallId, name, content, error }` to your continue endpoint, which calls `transcript.resolve_client_tool(id, content)` and starts the next run from `transcript.messages_for_input`. A tool with consequences asks the person first: declare it `{ name:, confirm: true }` in `client_tools:` and pass `client_tool_streams(approval: ->(pending) { html })`, a prompt whose buttons carry `data-action="poetry--agent--agui-client-tool#approve"` and `...#deny`; Deny posts `{ toolCallId, name, declined: true }`, answered with `transcript.decline_client_tool(id)`, so the agent hears it was declined and the part reads `:denied`. A call runs once: the browser remembers the calls it answered by id, tool and arguments, so an answered call rendered again (a live update, a page left and come back to) stays answered, one whose arguments you change is another call, and every call needs an id of its own. Interrupts: `transcript.interrupted?` and `transcript.interrupts` (id, reason, message) render a decision form; the next run carries `RunInput.build(..., interrupts: transcript.interrupts, resume: [RunInput.resume_entry(id, status: "resolved", payload: { "approved" => true })])` (AG-UI 1.0 has two statuses: `resolved`, the answer in the payload, and `cancelled`; any other status raises; with `interrupts:` given, `build` raises `ProtocolError` for an open interrupt the list leaves out - omission is not cancellation - and for an answer to one whose `expiresAt` has passed, which can only be cancelled; `RunInput.expired?(interrupt)` says which). An integration that signals an interrupt the pre-1.0 way (a `CUSTOM` `on_interrupt` event beside a plain finish) gets a named warning: configure it to end the run with the interrupt outcome. A2UI surfaces arrive inside the stream as `ACTIVITY_SNAPSHOT` events with `activityType: "a2ui-surface"`: `Poetry::Agent::A2UI::Session.new.apply_activity(part[:content])` folds them and the renderer draws them as forms whose action feeds the next run as `forwarded_props:` (see the A2UI Surfaces guide). AG-UI's MCP Apps middleware sends a tool's app the same way, as an `mcp-apps` activity (the tool's MCP result, the app's `resourceUri`, the server and the input), which `Poetry::Agent::Apps::Activity.from(part[:content])` reads; when the page hosts the app's server (a `Poetry::Agent::Apps::Host` that knows `activity.server_id`), the row renders the app itself, `tag.div(data: host.frame_data(Poetry::Agent::Apps::Host::Call.new(server:, tool:, input: activity.tool_input, result: activity.result, resource_uri: activity.resource_uri)))`, the frame the `poetry--agent--mcp-app-host` controller fills and the runtime keeps through the relay's morphs (see the MCP Apps guide); otherwise the fallback renders `activity.text` in a `poetry_trace` step that says the app was not shown (the model read that same text). Script the agent during development (the AG-UI Relay demo's `AguiReplay`) so every stream replays the same, with a new id for each run of a frontend tool's call; `relay.mark_seen(ids)` tells the relay which rows the page already rendered. Upgrading from 0.1: `RunInput.resume_entry` takes `status: "resolved"` (the answer in the payload; 0.1's `"approved"`) or `"cancelled"` (0.1's `"rejected"`) and raises on any other; `client.run` answers its `Pipeline` instead of the SSE parser, and a frame that is not JSON fails the run (stage `:transport`); `Transcript#apply` takes only checked events, so push hand-fed events through `Pipeline#push` first, and `unknown_events` is gone (`transcript.warnings`); a relay the client feeds takes `pipeline: nil`, or each event is checked twice; a snapshot message without a `role`, or an outcome whose `type` is null, now fails the run (stage `:enforcement`). Setup: `gem "poetry-agent"` and `registerPoetryAgent(application)` beside `registerPoetryControllers` (`bin/rails g poetry:install` writes both when the gem is bundled) - the same runtime installs the versioned replace action and the MCP App frame guard, and Poetry's morph guard in core keeps the state the reader changed across a morph.
          MD
        end

        def mcp_apps(entry)
          <<~MD
            #{header(entry)}

            MCP Apps is the MCP extension (SEP-1865, `io.modelcontextprotocol/ui`) through which a tool ships its own page, which a host such as Claude, ChatGPT, VS Code or Cursor shows in a sandboxed frame inside its chat. Poetry ships both sides on the official `mcp` gem: your app's screens in a chat (`Poetry::Agent::Apps`), and other servers' apps in your page (`Poetry::Agent::Apps::Host`). A `Document` is one `ui://` resource - `Document.new(uri: "ui://shop/plans", name: "plans", template: "apps/plans", origin: "https://shop.example")` renders the template through a controller's renderer (Action Controller's base one by default, with Poetry's helpers; `Poetry::Agent::Apps.renderer = ApplicationController` or `renderer:` per document names your own) inside the engine's layout, a complete page whose head links your stylesheets and importmap from `origin` (declared in the resource's `_meta.ui.csp` lists, so the asset pipeline and Poetry's controllers run inside the host's sandbox unchanged) or, with `assets: :inline`, carries the compiled stylesheet and the bridge in the page; `origin: :request` reads the origin of the request being served. Wire the server with the gem: `MCP::Server.new(capabilities: Poetry::Agent::Apps.capabilities, resources: [document.resource])`, `server.resources_read_handler(&Poetry::Agent::Apps.reader(document))`, and `define_tool(name:, meta: document.tool_meta)` for the model's tools (`document.tool_meta(visibility: ["app"])` for one only the page may call); `Poetry::Agent::MCP::Server#apps(document)` serves documents beside Poetry's own coding-agent roster. A tool answers with `Poetry::Agent::Apps.result(text:, data:, fragments:)`: the text block for the model, `data` as `structuredContent` (what Claude's model reads), and fragments in `_meta` - `Apps.fragment("plans", partial: "apps/plans/table", locals: {...})` renders a partial for the element whose `data-mcp-region` is `plans` (actions replace, append, prepend, remove) - which the bridge applies and which stay out of the model's context. The page is a template: render its regions once with a skeleton, and let each result fill them. The host's panel is narrow and the host owns its width: few columns, prose cells that wrap (the theme's table cells do not), and no card of the page's own when the document asks the host for a border with `prefers_border: true`. The bridge, `@poetry/agent/mcp_app`, is written from the specification with no SDK: `ui/initialize`, the tool's input and result, `tools/call` from `data-mcp-tool` buttons and forms (`data-mcp-args` or the form's fields), `ui/message` from `data-mcp-message`, `ui/open-link` from `data-mcp-link`, a display-mode request from `data-mcp-display-mode`, size reports, the host's theme as `.dark`, and the host's style variables mapped onto Poetry's tokens (`host_styles: :structural` by default - backgrounds, text, borders, fonts, with Poetry's accents kept - or `:all` or `:none`); a script of your own reaches the same bridge and hears its results (the @poetry/agent controllers reference lists both). Try it on the MCP App demo (a host simulator over this site's own `/mcp`), or in Claude Desktop through `mcp-remote` against `/mcp`. Poetry's tests hold every document, tool `_meta` and result to the vendored MCP Apps wire schema; in the Poetry repository (not part of the gem) `rake mcp_apps:verify` holds the vendored specification and schema to their manifest, and `rake upstream:watch` reports what moved upstream since the pins (the AG-UI repository's schema, corpus and middlewares, the vendored A2UI and MCP Apps material, the WebMCP specification, the `mcp` gem), a report rather than a gate. When an AG-UI agent reaches your server through AG-UI's MCP Apps middleware, a tool's result arrives in the stream as an `mcp-apps` activity, which `Poetry::Agent::Apps::Activity` reads: a page that hosts the app's server renders the app's frame in the relay's row, and one that does not falls back to a Trace step with the result's text. Per-user authorization: `Poetry::Agent::MCP::Auth.new(resource:, authorization_servers:, scopes:, verifier:)` wires the resource server on the gem's stack (the protected resource metadata, served at `auth.well_known_path` by `auth.metadata_app`; the 401 challenge naming it; the token's verification by a callable over your own tokens answering `{ subject:, scopes:, expires_at: }` or nil, or by the gem's verifiers as `{ jwt: { jwks_uri: } }` or `{ introspection: { ... } }`), `HTTP.new(server, auth:)` takes it, and `Auth.current` is the request's token in tools and templates; Poetry issues no tokens. Lazy authorization: `protected_tools:` names the tools that need the person, and the mount answers the handshake, the list and the other tools without a token, challenging only a protected tool's call (401 with the document's address, 403 for a narrow token) so Claude signs the person in there and retries; the challenge is the HTTP status, never a tool error inside a 200. The authorization server is your app or an identity provider: every host needs PKCE S256, RFC 8414 or OpenID Connect discovery, and a client id by dynamic client registration or a client ID metadata document, so Doorkeeper needs two small controllers (the metadata, the registration) beside `force_pkce`. The host side: `Poetry::Agent::Apps::Host.new(servers:, origin:, sandbox_origin:)` knows its servers (a URL and headers each; `lifecycle: :auto` by default asks a server which protocol revisions it speaks and opens it without a handshake on 2026-07-28 or with `initialize` on an older one, `:modern` or `:legacy` holds it to one), reads their tools and app resources through the `mcp` gem's client (cached; `http_client_customizer:` takes a Faraday adapter or middleware, `Host::InProcess.customizer(Rails.application)` for a server in the same process), calls a tool for the page (`host.call(server, tool, arguments)`), answers an app's own requests (`host.rpc`, or `host.rpc_app` mounted same-origin) through the allowlist and the declared visibility, and serves the sandbox proxy page (`host.sandbox_app` on a second origin under a host constraint, the resource's policy as a header, signed tokens) or runs an inline mode without one; `tag.div(data: host.frame_data(call))` renders the frame the `poetry--agent--mcp-app-host` controller fills (the bridge's host half from the spec: initialize with the page's theme and tokens, input and result, the app's requests, resizing, links confirmed, page events for messages and model context), and the runtime keeps the frame through the relay's morphs. Three display modes (inline, fullscreen, pip): the frame stays put so the app never reloads; a document declares what it handles (`display_modes:`), the page what it offers (`display-modes-value`), and either side may ask (a `data-mcp-display-mode` button in the app, the host controller on the page; the page may change the mode on `poetry:mcp-app-host:display-mode`). Per-user credentials: a server's `credentials:` turns the `context:` a call passes (the signed-in person) into headers - a callable of your own, or `Poetry::Agent::Apps::Host::OAuth`, the `mcp` gem's OAuth client (discovery, a client ID metadata document or dynamic registration, PKCE, refresh) over a storage your app supplies per person and server (the gem's storage interface; an ActiveRecord row); the first call raises `AuthorizationRequired` with the URL, `host.frame_data(call, context:)` reads the app's resource as that person too (its policy travels in the sandbox token), `host.finish_authorization(server, context:, params:)` in the callback finishes it, `RpcApp.new(host, context:)` learns the person from the request, and the frame announces an authorization the endpoint asks for as `poetry:mcp-app-host:authorize`. The AG-UI relay renders the frame for an `mcp-apps` activity when the host knows the server.
          MD
        end

        def a2ui(entry)
          <<~MD
            #{header(entry)}

            A2UI is the declarative generative-UI format: an agent emits a flat component list against a catalog the client owns, and the client renders it with its own components. Poetry ships both halves. The catalog: `Poetry::Agent::A2UI::Catalog.from_registry(Poetry::Ui.root)` projects the component registry into an A2UI catalog document per version (`to_h(version: "1.0")` or `to_h(version: "v0.9")` for a JSON endpoint, `inline(version:)` for a middleware) - this site serves them at /a2ui/v1_0/catalog.json and /a2ui/v0_9/catalog.json - and the spec's basic catalog is mapped onto the library too (Text as a Markdown subset, a v0.9 Text's `h1`-`h5` variant as a heading, Row / Column / List as flex, a v0.9 List's `listStyle` `ordered` or `unordered` as a numbered or bulleted list, Card, Tabs, Modal as Dialog, Button, TextField as Field + Input (a v0.9 `validationRegexp` as the input's `pattern`, through the regex dialect like a `regex` check, so a refused pattern gives no `pattern`), CheckBox, ChoicePicker as a radio group / checkboxes / a Combobox when filterable, Slider, DateTimeInput, Image, Icon, Video, AudioPlayer, Divider as Separator). The renderer: `Session.new` folds the envelope (`createSurface`, `updateComponents`, `updateDataModel`, `deleteSurface`; `apply(message)` returns the changed surface ids, `session.errors` the renderer-to-agent messages to send back - a dangling child reference is not one, streaming delivers children later); `Renderer.new(surface, view: view_context, action_url:).call` renders a surface as a form whose bound inputs are named `a2ui[values][<pointer>]` and whose agent actions are submit buttons (no `action_url` renders a plain container; `renderer.warnings` lists what could not render - an agent's mistake never raises); `Streams.new(session:, container:, render:)` delivers every change as a Turbo Stream - append on first appearance, a morphing versioned replace after, remove on delete - for an `ActionController::Live` action behind a `<turbo-stream-source>`. Versions: v0.9 and v1.0 run side by side, each surface speaking the version of the message that created it, and every message names its version (v1.0's is the bare `"1.0"`, its earlier `"v1.0"` accepted); v1.0 binds with `{ "@path" }` and calls with `{ "@call" }` (a plain `path` key is data there, a literal `@` key is doubled), v0.9 with `path` and `call`, and what the session sends carries the surface's version. A component's envelope differs too: v1.0 writes `@checks`, `@accessibility`, `@metadata` and `@catalogId`, leaving the bare names to a catalog's own properties; v0.9 writes `checks` and `accessibility` bare and refuses the `@` keys; a v1.0 surface still reads a bare key from v1.0's earlier drafts when the component's catalog declares no property of that name, and refuses a component that gives both spellings, so in Ruby a v1.0 component's checks are `surface.component(id)["@checks"]` whichever spelling arrived (`["checks"]` on v0.9). A log written before 0.2.0 names no version and is in neither dialect: give each message a version, and for `"1.0"` respell bindings `@path` / `@call`, for `"v0.9"` move the components and data model into an `updateComponents` and an `updateDataModel` after the `createSurface` (a v0.9 `createSurface` carrying either is refused). Catalogs bind per version (the basic catalog under its v1.0 and v0.9 ids, Poetry's under `Catalog::DEFAULT_ID` and `Catalog::V0_9_ID`); a surface naming a catalog the session does not hold is refused unless `Session.new(fallback_catalog:)` names one, and on v1.0 a component (`@catalogId`) or a call (`catalogId`) may name its own; a call written in a string's `${}` block runs in the catalog of the call the string is an argument of. A catalog's composition rules (`allowedParents`, `allowedChildren`) hold in every mode, and `allow_orphans: false` or `allow_dangling_references: false` refuse outside strict mode what streaming would otherwise leave incomplete. `Session.new(strict: true)` refuses an update whole unless the surface keeps its root, references only components it holds and reaches each from the root, within the spec's nesting limits, with pointer paths, identifier ids and function names, declared functions, and holds every message to its version's schema (the specification's own) with the surface's catalogs plugged in, a binding of your own taking part through `document`; leave it off for streaming agents. A catalog binding of your own (`Session.new(catalogs: Poetry::Agent::A2UI.catalogs.merge(id => binding))`) answers `id`, `dialect` (v1.0 when it answers none), `functions`, `references`, `reference_fields`, `inputs`, `render`, and `document` for strict validation; read a component's envelope through `dialect.envelope_key` / `envelope`. `session.capabilities` lists the catalogs held per version (`inline: true` adds their definitions), `session.renderer_data_model(version:)` the models of surfaces that send theirs, and `session.status` the AG-UI middleware's building status (a failed build: `{ "status" => "failed", "error" => ..., "errors" => [...] }`). The renderer maps a component's accessibility envelope to `aria-label`, `aria-description`, `aria-live` (polite or assertive) and `aria-hidden`.

            Actions: the endpoint calls `session.action(surface_id:, source:, values:)` with the submitted `a2ui` params; a valid action carries the spec's `action` message (`to_h`) and its AG-UI placement (`forwarded_props`, with the data model when the surface asked for `sendDataModel`), an invalid one carries `errors` by component key - re-render the surface with `errors:` and answer 422 as a Turbo Stream; a `functionCall` action runs on the renderer instead (`action.local?`, its result `action.value`), nothing goes to the agent and the surface's data may have changed, so re-render it (`streams.stream_for(action.surface.id)`); an action that waits on the agent's functions is `pending?` until their answers are applied. An event's `userMessage` is resolved like its context and must be a string (`INVALID_ACTION`); a refused function ends the action as an `EXPRESSION_ERROR`, one that raised as an `EXECUTION_ERROR`, an unresolved catalog as a `CATALOG_ERROR`. A v1.0 action's `metadata:` becomes its `metadata.extensions`, each key an identifier, and a component's `@metadata` and a v1.0 `createSurface`'s `metadata` are held to the same rule. Checks run twice: `Surface#failures` on the server (the failures render under their controls) and the `poetry--agent--a2ui-surface` controller in the browser as the user types (a button whose own checks fail is disabled from the start; an input's message and invalid state appear once the user has edited it, a button's reason once any input is edited; until then the server's rendering stands, including the failures of a rejected action, and a failure on a function the browser does not know stands until the server judges it again; a streamed re-render keeps the edited inputs and judges them again after the morph). Functions: `Functions.basic` implements the basic catalog's set - `formatString` interpolation (`${/path}`, `${name(arg: value)}`, nested blocks), `formatNumber`, `formatCurrency`, `formatDate` (TR35 patterns, or `"ISO"` for an ISO 8601 UTC instant), `pluralize`, the validators `required` / `regex` / `length` / `numeric` / `email`, `and` / `or` / `not`, `openUrl` (http, https, mailto: and tel: only, from a user's gesture) - and `@index` inside templates; `regex` reads the A2UI regex dialect (a portable ECMAScript subset; `\\p{...}`, `\\A` and `\\z` refused) behind the protocol's safety check, a refusal naming its token (`UNSUPPORTED_SYNTAX`, `PATTERN_TOO_LONG`, `NESTED_QUANTIFIER`, `OVERLAPPING_ALTERNATION`, `ADJACENT_OVERLAP`); `Functions.basic.define(name, description:, returns:, params:, required:, callers:) { |args, evaluator| ... }` adds your own, and a function declared `callers: "rendererOrAgent"` answers an agent's `callRendererFunction` (`session.responses`) in the surface the call names, or in an isolated empty model when it names none; `Functions.basic.define` changes the set every bundled catalog shares (and the catalog document you serve), so for a set of its own define on `Functions.basic.dup` and return it from a catalog binding's `functions`; and pass `session.apply(message, user_activated: true)` when a message answers the user's gesture. On a v1.0 surface a function no catalog implements is the agent's (`callAgentFunction`): `Session.new(agent_functions: { name => handler })` answers each call in this process (a two-argument handler also receives the call; a value with no JSON form fails as `EXECUTION_ERROR`), and `agent_functions: true` gathers the calls in `session.agent_calls` for you to send and apply the agent's `agentFunctionResponse`; `session.expire_agent_calls` times out a call past `agent_call_timeout` (30 s), `session.cancel_agent_calls(surface_id)` drops a surface's waiting calls, `session.dispose_agent_calls` ends them all (later calls fail `DISPOSED`), and `session.call_agent_function(surface_id:, catalog_id:, name:, args:)` calls one outside any surface. State survives updates: every rendered component carries a render-stable key, replaces morph, and Poetry's morph guard (installed by `registerPoetryControllers`) keeps the tab selection, dialog state and expanded popups the reader changed and the controls they edited; pass `morph: false` to swap instead. Transports: over AG-UI the messages arrive as `a2ui-surface` activities (`session.apply_activity(content)`); over HTTP they are whatever your agent returns; over MCP they sit inside an `application/a2ui+json` resource - extract and `apply_all`. Setup: `gem "poetry-agent"`, then `registerPoetryControllers(application)` and `registerPoetryAgent(application)` (`bin/rails g poetry:install` writes both when the gem is bundled, and vendors `agent.css` with the rules a surface's chips need; run it again after upgrading).
          MD
        end

        def library_agent(entry)
          <<~MD
            #{header(entry)}

            poetry-agent is the agent-interop gem: every surface through which an agent reaches the component contract, projected from the one registry the other gems build. All of them read the committed registries; none is a second source.

            For coding agents, `Poetry::Agent::MCP::Server` is the boot-free `bundle exec poetry-agent` stdio MCP server on the official `mcp` gem, with thirteen tools that query and verify against what your app actually ships (compose, build_page, list_components, describe_component, check, list_blocks, describe_block, list_recipes, find_icon, get_skill, guidance, report_feedback, screenshot), wired into your editors by `bin/rails g poetry:editor`; `Poetry::Agent::MCP.add_tool` takes the tools another gem in the bundle adds (poetry-figma's six, two of which write the app's files), served by the local server. `Poetry::Agent::MCP::HTTP` serves the same server as a Rack app in the gem's stateless Streamable HTTP mode, with the twelve catalog tools (`screenshot` and added tools stay local), and `Poetry::Agent::MCP::Auth` makes that mount a protected resource. `Poetry::Agent::CLI` is `bin/poetry`'s reading commands (start, build, list, show, search, icons, guide, check, feedback, screenshot, mcp): the server's tools asked from a shell; without poetry-agent in the bundle there is no `bin/poetry check`. `Poetry::Agent::FeedbackReport` is `report_feedback`'s prefilled issue link.

            For the person's own browser agent, the WebMCP runtime: `bin/rails g poetry:install` writes `registerPoetryAgent(application)` beside `registerPoetryControllers` when the gem is bundled, and the registrar controller registers an opted-in component instance's declared tools with `document.modelContext`; the declarative-form controller answers an agent-invoked submit through `SubmitEvent.respondWith` and marks the form `data-webmcp-agent="active"` between the browser's `toolactivated` and the answer; `Poetry::Agent::WebMCP::OriginTrial` serves origin-trial tokens.

            For agents inside your app, the AG-UI relay `Poetry::Agent::AGUI`: `Client` runs an agent endpoint and yields its events once a `Pipeline` has checked them against AG-UI 1.0 (strict or lenient, `on_warning:`, `middleware:`, `max_protocol_version:`; rejections raise `ProtocolError`, warnings are `ProtocolWarning`), `Transcript` folds them into chat-shaped messages, and `Relay` renders every change as a versioned Turbo Stream, with a component's declared tools advertised as the agent's frontend tools and executed in the browser. And A2UI: `Poetry::Agent::A2UI::Catalog` projects the registry as an A2UI catalog in v1.0's form or v0.9's (this site serves /a2ui/v1_0/catalog.json and /a2ui/v0_9/catalog.json), and the renderer (`Session`, `Renderer`, `Streams`, `Functions`, `Dialect` for each version's spelling, `AgentCalls` for the agent's own functions, `RegexSubset` and `@poetry/agent/a2ui_regex` for the protocol's regex dialect) draws surfaces on the server as forms delivered as morphing versioned Turbo Streams, with the catalog's functions and checks run on the server and again in the browser.

            MCP Apps in both directions, `Poetry::Agent::Apps`: your screens in a chat (`Document`, a `ui://` resource rendered through your views, and tool results whose fragments fill the page's regions, through `@poetry/agent/mcp_app`), and other servers' apps in your page (`Host`, the sandbox, the RPC endpoint, the `poetry--agent--mcp-app-host` frame, three display modes, per-user credentials through `Host::OAuth`).

            Install: `gem "poetry-agent"`; the engine registers its controllers manifest with poetry-core, pins `@poetry/agent` in the importmap and mounts the origin-trial middleware.
          MD
        end

        # The Core library page's mirror.
        def library_core(entry)
          controllers = DocsCatalog.core_controller_counts[:total]
          <<~MD
            #{header(entry)}

            poetry-core is the engine gem: subclass `Poetry::Core::Component` and declare the whole public surface at class level - `style :variant, default:, variants:, doc:` for visual axes (closed vocabularies become inclusion validations and registry facts), `option :count, :integer` for typed attributes, `renders_one`/`renders_many` slots documented with `slot_doc`, `part` for the DOM-verified anatomy contract, and `use_stimulus` to wire the #{controllers} shipped Stimulus behavior controllers, validated against the controllers manifest at class load. `option ..., deprecated: { use:, since:, note: }` retires an option without breaking callers (the check warns and names the replacement; `poetry:rename` rewrites call sites); an option named after a rendering method (`capture`, `content`, `render`, ...) raises at class load; `style_attributes` and `option_attributes` come back frozen; `checks_its_addresses :href` leaves an option's addresses to a component that vets them itself, past the guard that refuses inline scripts and `javascript:` addresses. A sidecar `Style` dictionary (`base`/`element`/`variant`/`compound`) maps style values to CSS classes; `css_mode :tailwind` (default) resolves Tailwind utilities through a conflict-aware merger, while `css_mode :bem` emits a stable derived class vocabulary (`my-kit-pill--variant-danger`) for bring-your-own-CSS hosts, styled against a `Poetry::Core::CSS::BemReference` skeleton whose capsule digest detects dictionary drift. Design tokens generate from one DTCG source into contrast-gated CSS custom properties (the status roles carry `-strong` text companions that `text-success`, `text-warning` and `text-info` paint), `Poetry::Core::Registry` builds the committed machine-readable index from introspection, and `Poetry::Core::Check` lints consumer ERB against it statically (`bin/rails poetry:check`, the MCP `check` tool).
          MD
        end

        # The UI library page's mirror.
        def library_ui(entry)
          <<~MD
            #{header(entry)}

            poetry-ui is the component catalog: #{DocsCatalog.components.size} components rendered server-side through #{Poetry::Ui.helper_names.size} `poetry_*` helpers (composites yield `with_*` slot builders), installed by the idempotent `bin/rails g poetry:install --theme <name>` and indexed by the committed registry at `config/component_registry.yml`. Nine complete themes ship in the gem (default, vega, nova, mira, rhea, maia, luma, lyra, sera); switching restyles the whole catalog. Model-bound forms hand off to `form_with(model:, builder: Poetry::Ui::FormBuilder)` - `f.input` infers the component from the attribute type, `f.association` reflects associations. Components are gem-owned until you want them: `bin/rails g poetry:add button` copies source into `app/components` where autoload precedence shadows the gem (never overwritten; `poetry:diff` reports drift; remote registry addresses install too, and `poetry:update` brings them to the registry's current version, keeping the files you edited). #{DocsCatalog.blocks.size} blocks (#{DocsCatalog.blocks.map(&:slug).join(', ')}) and multi-file recipes sit above the components. The agent surface: `/poetry/llms.txt`, the thirteen-tool MCP server (`bundle exec poetry-agent`), the poetry/poetry-design/poetry-component skills, and `bin/poetry check` on the files you wrote as the last step (`bin/rails poetry:check` without poetry-agent). `include Poetry::Ui::Testing` drives Select, Combobox, Dropdown menu, Dialog, Checkbox, Radio Group, Tabs, Tree, Accordion, Data Table and Composer through real keyboard/pointer contracts in system tests.
          MD
        end

        def library_charts(entry)
          <<~MD
            #{header(entry)}

            poetry-charts computes chart geometry in Ruby - data to domains, scales, ticks, and paths - and ships the finished chart as SVG in the initial HTML; the browser needs no chart engine to draw it, so charts stay valid with JavaScript disabled, in print, PDF, and email. Nine families ship in the gallery: area, bar, line, pie, radar, radial bar, scatter, and composed, plus the adapter mount; `poetry_area_chart`, `poetry_line_chart`, and `poetry_bar_chart` are dedicated helpers and `poetry_chart(:pie, ...)` dispatches every family, composed from slots (`with_grid`, `with_x_axis`, `with_area`, `with_tooltip`, `with_legend`). Install with `gem "poetry-charts"` plus `bin/rails g poetry:install --charts`. The cartesian trio takes `live: true` for data that cannot round-trip: the chart embeds its spec plus a client renderer proven byte-equal to the Ruby engine and redraws in place, and live mode unlocks the client-side brush and zoom window; neither needs a drag (the brush's window and handles answer the arrow keys, Page Up and Page Down, Home and End, and `zoom: true` adds zoom in, zoom out and show-everything buttons). `fit: true` on the same trio lays the server's chart out again in the browser at the size its frame measures, on connect and on every resize, so tick text keeps its 12px in a phone-width card; the frame keeps 16:9 over a 200px floor and the chart's `class:` sizes it, tick formatters and value labels work, and error bars, reference marks, the brush and zoom raise; an animated fit chart stays hidden until its first layout (1.5 seconds at most) and then runs its entrance once, and `animate: false` shows the server's layout at once. `with_tooltip(follow_pointer: true)` on area, bar, line and composed charts rides the tooltip beside the pointer; `with_line(dots: true, dot_style: :hollow)` draws ring dots; on line and area charts, a side left out of `margin:` grows to hold half its end label. Every chart also compiles to a frozen chart-spec v1; `engine:` routes the same call to a registered adapter (`series:`/`axes:` arguments instead of slots) for bring-your-own engines. Colors ride the theme's `--chart-1` through `--chart-5` ramp with a per-series `--color-<key>` variable, so theme and dark-mode flips restyle every chart with zero re-render; a series can name a color per mode (`theme: { light:, dark: }`), and a pie whose rows carry no `fill:` paints each slice from its config. Install the chart stylesheet (`poetry-charts.css`) with the controllers, and translate `poetry.charts.window.*` from the gem's own `config/locales/en.yml`.
          MD
        end


        def library_motion(entry)
          <<~MD
            #{header(entry)}

            poetry-motion adds #{DocsCatalog.motion.size} animated effects on top of Poetry: #{DocsCatalog.motion.map { |e| e.title.downcase }.join(", ")}. The server renders every effect's finished state, so the page reads right before any script runs, in print and under reduced motion; motion is enhancement on top. The animation engine (the framework-free `motion` package, about 28 KB gzipped) is pinned without preload and loads only when an element asks for it, so a page without motion elements never fetches it, and CSS-only effects like the marquee and the background never do either. The effect controllers register eagerly (about 6 KB gzipped together), and confetti and the globe each fetch a small canvas kernel of their own the first time one renders: canvas-confetti (ISC, about 5 KB gzipped) and cobe (MIT, about 7 KB). One motion policy decides reduced motion once (the user's setting, or `data-motion="reduce"` or `"full"` on `<html>`), reads the `--motion-duration-*`, `--motion-ease-*` and `--motion-spring-*` tokens, returns animated elements to their finished state before Turbo caches a page, and keeps layout animation out of a Turbo visit transition; with the motion stylesheet installed, reduced motion also swaps page and layout view transitions without animating. An effect takes a spring token by name (`spring: :snappy`) or its own numbers (`spring: { stiffness: 100, damping: 60 }`, mass 1 when left out). Ten behaviors (`useAnimate`, `useSpring`, `useStagger`, `useScrollValue`, `usePointer`, `useFrame`, `useLayout`, `useDrag`, `useGesture`, `useCanvas`) compose into your own controllers and tear down with `teardown(this)`. `bin/poetry check` warns on a marquee with `pausable: false` (a loop longer than five seconds needs its pause control, WCAG 2.2.2) and on a popover, menu or select inside a tilt card (the tilted layer becomes the floating panel's containing block). No spring, pointer input, scroll link or interruption means a CSS keyframe, not poetry-motion. Install with `gem "poetry-motion"` plus `bin/rails g poetry:install --motion`.
          MD
        end

        def library_island(entry)
          <<~MD
            #{header(entry)}

            poetry-island is the declared exception to "state lives on the server and the URL": `poetry_island` renders a bounded client mount inside server-rendered HTML for a widget whose state changes many times a second (an editor, a canvas, a map, a 3D scene); everything else stays a component with a Stimulus behavior. The block is the shell, what the page shows before the module mounts and whenever it cannot. `import:` names an importmap specifier whose module exports `mount(element, props)` and returns `{ unmount, update?, ready? }` or `null`; `props:` serializes to a JSON script the module mounts with, plus `input` (the hidden input `name:` renders inside the island) and `focus` (true when the shell had focus); `mode: :fill` paints the shell's box and `mode: :flow` takes its place. `ready`, a promise, keeps the shell up until it resolves, for a module still fetching what it draws (an editor from a CDN, a scene's first frame), and a `ready` that rejects is a failed mount; `null` declines (no WebGL2, reduced motion): the shell stays, the island is not marked mounted and nothing is reported. One Stimulus controller handles the Turbo lifecycle for every island: mount on connect, unmount on disconnect, a morph refresh keeps an island that is up or waiting on its `ready` and hands it the server's new props through `update` (one that declined, failed or has not mounted lets the morph through to its shell), a cached snapshot's dead root is cleared, a preview shows the shell, each mount dispatches `poetry--island--island:mount` with its `import` once the island is up (after `ready`), and a failed import or mount leaves the shell and dispatches `poetry--island--island:error`. No framework and no bundler ship with the gem: a plain module, a vendored kernel or a bundle built once all mount the same way. A React component becomes an island by building it once into one module with React inside (`npx esbuild islands/editor.jsx --bundle --format=esm --minify --jsx=automatic --define:process.env.NODE_ENV='"production"' --outfile=app/javascript/islands/editor.js`), committed under `app/javascript/islands/`: its `mount` creates a root in the element and renders into it, its `unmount` unmounts the root, nothing builds on deploy, and each built module carries its own copy of what it bundles. `poetry check` warns (`island-import-unpinned`) when `config/importmap.rb` does not pin the import, exactly or as the `under:` prefix of a `pin_all_from` (so anything under `islands/` passes once the install's line is there). Install with `gem "poetry-island"` plus `bin/rails g poetry:install`, which registers the controller and pins `app/javascript/islands/` as `islands/*` with `preload: false` (a page fetches an island's module when an island on it connects; a re-run rewrites the preloading line 0.2.0 wrote).
          MD
        end

        # The Evals page's mirror: the same rows as a Markdown table, and
        # the same limits.
        def evals(entry)
          ledger = EvalLedger.read
          rows = ledger.fetch("runs").map do |run|
            low, high = run["interval"]
            checks = run["checks"]
            passed = checks ? "#{percent(checks.dig("poetry", "rate"))} / #{percent(checks.dig("raw", "rate"))}" : "not stored"
            "| `#{run["id"]}` | #{run["briefs"]} | #{run["poetry"]} | #{run["raw"]} | #{run["inconclusive"]} | " \
              "#{percent(run["share"])} (#{percent(low)} to #{percent(high)}) | #{passed} |"
          end
          long = ledger["degradation"]
          <<~MD
            #{header(entry)}

            Two agents with the same model, prompt and turn budget build each brief: one in an app with Poetry installed (its skills, MCP server and check), one in a plain Tailwind app. A third model sees the brief and both screenshots, not knowing which is which, in both orders, and picks the better. Both results also run the same mechanical checks (an accessible name, real wiring, no raw colors).

            | Run | Briefs | Poetry | Plain Tailwind | Inconclusive | Poetry's share of decided (95% interval) | Checks passed, Poetry / plain |
            |---|---|---|---|---|---|---|
            #{rows.join("\n")}

            Each brief is generated once per run, so a count is one draw and the interval is the honest width of the claim. `g-control-1` to `g-control-3` are the same conditions run three times: Poetry was preferred on 1, 6 and 5 of 12. A difference between two rows smaller than that spread is not a finding.

            #{long ? "In a longer conversation (`#{long["id"]}`, #{long["briefs"]} briefs, each edited over eight messages), Poetry's pages passed #{percent(long.dig("pass_rates", "poetry", "p2"))} of the checks at the end against #{percent(long.dig("pass_rates", "raw", "p2"))}, and the judge preferred Poetry on #{long.dig("judged_poetry_wins", "p2")} of #{long["briefs"]}." : ""}

            What this does not show: one model, one judge, light theme, desktop width, briefs written by the library's authors. The harness and every result file are in the repository under `gems/poetry-ui/eval`.
          MD
        end

        # A share as a whole percentage, or a dash when there is none.
        def percent(share)
          share ? "#{(share * 100).round}%" : "-"
        end

        # The recipes guide's mirror: the live projection, so the mirror lists
        # exactly what /r/ serves.
        def recipes(entry)
          sections = Poetry::Ui.recipe_items.summaries.map do |recipe|
            targets = recipe["files"].map { |file| "`#{file["target"]}`" }.join(", ")
            deps = recipe["registryDependencies"]
            <<~RECIPE.strip
              ## #{recipe["name"]}

              #{recipe["description"]}

              Install: `bin/rails g poetry:add #{recipe["name"]}` (or `npx shadcn@latest add @poetry/#{recipe["name"]}`). Files: #{targets}.#{deps.any? ? " Pulls blocks: #{deps.join(", ")}." : ""}
            RECIPE
          end
          ([ header(entry) ] + sections).join("\n\n") + "\n"
        end

        # The Community page's mirror: where the guides are, then the items
        # this host serves, each linked to its own page.
        def community(entry, items)
          list = if items.any?
            items.map { |item| "- [#{item.title}](/community/components/#{item.name}) (#{item.kind.downcase}): #{item.description} `#{item.install}`" }.join("\n")
          else
            "This site serves no community registry, so there is nothing to install from here."
          end
          <<~MD
            #{header(entry)}

            Install one with `bin/rails g poetry:add @poetry/<name>`. The files land in the app and are the app's to edit. A maintainer reviewed every item and each passes the registry's checks; nobody audited the code. [Using community items](/community-items) covers installing and using one, and [Publishing components](/community-publishing) covers serving your own.

            ## Items

            #{list}
          MD
        end

        # The Using community items guide's mirror.
        def community_items(entry)
          <<~MD
            #{header(entry)}

            ## What a community item is

            A community item is a component, a block or a restyle the gems do not ship. `bin/rails g poetry:add @poetry/<name>` copies its files into the app, where they are the app's to read and edit; nothing overwrites them later. Poetry's own components come from the gems at runtime, so an item that composes a Button brings no copy of it. [Community components](/community) lists every item.

            ## Install

            `bin/rails g poetry:add @poetry/acme-pricing-table`. A component lands in `app/components/community/<name>/` (class, template, style, preview), its Stimulus controller in `app/javascript/controllers/community/`, a block as one partial at `app/views/blocks/_<name>.html.erb`, and a restyle or an item's own keyframes as one stylesheet in `app/assets/tailwind/poetry/community/` with its import line added to the Tailwind entry. An item with a controller rewrites `config/controllers_manifest.json`: commit it and restart a running server. Gems an item needs are reported, never installed.

            ## Use it

            A component renders through a helper named after the item (`acme_pricing_table(plans: @plans)`), with the options its page lists. A block is a partial to adapt in place (`render "blocks/acme_hero_01"`). A restyle changes the look of a Poetry component and nothing else: its class on a wrapper, or on `body`, and the component inside takes the new look while the views keep calling the Poetry helper.

            ## How items are named

            An item adapted from another library is named for that library and for the library's own name for the item: `@acme`'s `pricing-table` is `acme-pricing-table`, installed as `@poetry/acme-pricing-table`, rendered by `acme_pricing_table`, in the class `Community::AcmePricingTable::Component`. An item written for Poetry has a plain name and a helper that begins with `community_`.

            ## What the install records

            `config/poetry_components.yml` gains an entry per item: the address it came from, the version it stated and a SHA-256 digest of each file written. An item adapted from another library records its origin (registry, item, repository, license, copyright), and the install adds that license to `THIRD_PARTY_NOTICES.md`. The record is what lets an update tell the app's edits from the registry's changes: see [Updating community items](/community-updates).

            ## Reviewed, not audited

            A maintainer reviewed every item, and each passes the registry's checks: it installs into a fresh app, `poetry:check` is clean there, and its demo renders in a browser without an error. Nobody audited the code for security: read what you install. Only permissive licenses are accepted.
          MD
        end

        # The Updating community items guide's mirror.
        def community_updates(entry)
          <<~MD
            #{header(entry)}

            ## See what changed

            The install recorded a digest of every file as it was written. `bin/rails g poetry:diff` compares each file with that record and with the registry's item as it stands now, so it tells an edit made in the app (`edited here`) from a change the registry made (`changed in the registry`), and names a file that is both, one that is `new in the registry` and one that is `no longer part of the item`. It prints and never writes. `--offline` asks no registry and reports the edits alone; a registry that does not answer is named and the edits are still reported.

            ## Update

            `bin/rails g poetry:update` brings every item installed from a registry to its current version; a name updates one (`bin/rails g poetry:update acme-pricing-table`). A file the app has not edited is replaced with the registry's. A file the app edited is kept: quietly when the registry's is unchanged, and named in the report when the registry changed it too. A file new in the item is written, and one the item dropped is named, never deleted. `--force` replaces the edited files too.

            ## The record follows the files

            In `config/poetry_components.yml` a replaced file takes the new digest and a kept file keeps the digest it was installed with. The item's version moves once every file is the registry's, so until then `poetry:diff` still names the file that was kept.

            ## Taking a change into a file you edited

            Commit, run `bin/rails g poetry:update <name> --force`, and read `git diff`: it shows the registry's version against the edit, and `git restore -p` puts back the parts to keep.

            ## Copies of Poetry's own components

            A component copied from the gems (`bin/rails g poetry:add button`) is reported by the same `poetry:diff` against what the installed gems ship; `poetry:update` leaves those alone.
          MD
        end

        # The Publishing components guide's mirror.
        def community_publishing(entry)
          <<~MD
            #{header(entry)}

            ## A registry at your own address

            A registry is an address that answers with one JSON document per item; a folder of files behind any web server is one. An app installs from it by name once `config/poetry_components.yml` names it under `registries:`, as `"@acme": "https://acme.dev/r/{name}.json"`; then `bin/rails g poetry:add @acme/pricing-table`. A full address (`https://acme.dev/r/pricing-table.json`) or a local file (`./registry/pricing-table.json`) installs with nothing configured. A registry is fetched over https (http for localhost only), an item may be up to 1 MB, and a request follows three redirects at most.

            ## A private registry

            An entry may be `url:` and `headers:`. A secret is never written in the file: a header value names an environment variable (`Authorization: "Bearer ${ACME_TOKEN}"`), and the install fails with a clear message when it is not set.

            ## The item

            An item is a JSON object in the registry-item format: `name`, `type` (`registry:component`, `registry:block` or `registry:style`), `title`, `description`, `files` (each with its content and the path it is written to), `registryDependencies` (the Poetry components it builds on, or other items by address), `dependencies` (gems, reported and never installed), `css` (rules a class cannot express) and `meta.version`. Every item this site serves is such a document at `/r/<name>.json`.

            ## Crediting an origin

            An item adapted from someone else's code names its origin in `meta.source`: `registry`, `item`, `url`, `repository`, `license`, `copyright`, and the license text as `notice`. An item that bundles several libraries lists each one under `meta.sources` instead. The install records every origin in the app's components manifest (the license text left out) and adds each license, with its text, to the app's `THIRD_PARTY_NOTICES.md`, once per item.

            ## Names and helpers

            Keep items under a module and a folder of your own; `Community::` belongs to the Poetry registry. A component declares its view helper (`helper :acme_pricing_table`), and Poetry refuses to start when that name is one Rails, Poetry or the app already has, or one two components declare.

            ## Versions

            State a version in `meta.version` and change it when the item changes. The installing app records it beside a digest of each file it wrote.

            ## The Poetry registry

            The items under `@poetry` are added by Poetry's maintainers today: each is reviewed, installs into a fresh app, passes `poetry:check` there and renders its demo without an error. Submissions from outside open later; until then a suggestion is welcome on the project's issues, https://github.com/roboruby/poetry/issues.
          MD
        end

        # One community item's mirror: what its page shows, from the same
        # index entry.
        def community_item(item, demo_url: nil)
          out = [ "# #{item.title}", item.description,
                  "A community #{item.kind.downcase}#{", version `#{item.version}`" if item.version}: reviewed and checked, not audited.",
                  "## Install\n\n`#{item.install}`" ]
          facts = []
          facts << "Writes: #{item.files.map { |file| "`#{file}`" }.join(", ")}." if item.files.any?
          facts << "Builds on: #{item.needs.join(", ")}." if item.needs.any?
          facts << "Needs gems (reported, never installed for you): #{item.gems.join(", ")}." if item.gems.any?
          facts << "Restyles Poetry's #{item.restyles}: the app's views keep calling its helper." if item.restyles
          facts << "Brings #{item.javascript}." if item.javascript
          facts << "Looks: #{item.traits.map { |trait| trait.tr("-", " ") }.join(", ")}." if item.traits.any?
          facts << item.notes if item.notes
          out << facts.join("\n\n") if facts.any?
          if item.demo
            usage = item.helper ? "Render it with `#{item.helper}`.\n\n" : ""
            out << "## Example\n\n#{usage}```erb\n#{item.demo}\n```"
          end
          out << "The demo runs at #{demo_url}" if demo_url
          out << community_table("Options", %w[Option Type Default Description], item.options) do |option|
            default = if option["required"] then "required"
            elsif option.key?("default") then "`#{option["type"] == "symbol" ? ":#{option["default"]}" : option["default"].to_json}`"
            else ""
            end
            [ "`#{option["name"]}:`", option["type"].presence || "any", default, option["description"].to_s ]
          end
          out << community_table("Style axes", %w[Axis Values Default], item.styles) do |style|
            [ "`#{style["name"]}:`", Array(style["variants"]).map { |variant| "`:#{variant}`" }.join(", "),
              style["default"] ? "`:#{style["default"]}`" : "" ]
          end
          out << community_table("Slots", %w[Writer Description], item.slots) do |slot|
            [ "`with_#{slot["name"]}`", slot["description"].to_s ]
          end
          out << "## Usage rules\n\n#{item.agent_rules.map { |rule| "- #{rule}" }.join("\n")}" if item.agent_rules.any?
          origins = item.origins.map do |origin|
            "- Adapted from #{origin["registry"]}/#{origin["item"]} (#{origin["url"]}), #{origin["repository"]}. " \
              "License: #{origin["license"]}. #{origin["copyright"]}"
          end
          out << "## Origin and license\n\n" +
                 (origins.any? ? origins.join("\n") : "An original community item: nothing in it was adapted from another library.")
          out.compact.join("\n\n") + "\n"
        end

        # The agent-skills catalog's mirror: the live projection, so the
        # mirror lists exactly what the discovery index serves. Commands carry
        # the requesting origin so they stay copy-pastable.
        def agent_skills(entry, base_url:)
          sections = SkillCatalog.sets.map do |name, files|
            <<~SKILL.strip
              ## #{name}

              #{SkillCatalog.description(files)}

              #{skill_files(files)}

              Install: `npx skills add #{base_url}/agent-skills --skill #{name}` (add `-a <agent>` to target one of 70+ agents, `-g` for a global install). Dependency-free: `#{curl_command(name, files, base_url)}`.
            SKILL
          end
          intro = <<~MD.strip
            #{header(entry)}

            The discovery index at [/.well-known/agent-skills/index.json](/.well-known/agent-skills/index.json) (agentskills.io discovery schema 0.2.0) lists every skill with a payload url and a `sha256:` digest a conformant installer verifies before writing anything. In a Rails app with Poetry, `bin/rails g poetry:skill` installs the poetry, poetry-design, and poetry-component skills without touching the network. In Claude Code with no app yet, the repository is a plugin marketplace carrying the same skills: `/plugin install poetry --marketplace roboruby/poetry` (before 2.1.275: `/plugin marketplace add roboruby/poetry`, then `/plugin install poetry@poetry`).
          MD
          ([ intro ] + sections).join("\n\n") + "\n"
        end

        # A skill's files in a sentence: each by its path, and a folder an
        # index names by the count of its files, with what a folder is
        # when one is listed.
        def skill_files(files)
          listing = SkillCatalog.listing(files)
          listed = listing.map do |file, count|
            count ? "`#{file}` (#{SkillCatalog.files_in_words(count)})" : "`#{file}`"
          end
          folders = listing.any? { |_file, count| count } ? " A folder holds one file for each component of a family, or for each block; the file of its name beside it is the index." : ""
          "Files: #{listed.join(", ")}.#{folders}"
        end

        # The dependency-free install one-liner: curl for a lone SKILL.md,
        # curl | tar for an archive payload.
        def curl_command(name, files, base_url)
          if SkillCatalog.single_file?(files)
            "curl -fsSL #{base_url}/agent-skills/#{name}/SKILL.md --create-dirs -o ~/.claude/skills/#{name}/SKILL.md"
          else
            "mkdir -p ~/.claude/skills/#{name} && curl -fsSL #{base_url}/agent-skills/#{name}.tar.gz | tar -xz -C ~/.claude/skills/#{name}"
          end
        end

        # The agent guide's mirror.
        def agent(entry)
          <<~MD
            #{header(entry)}

            Experimental. This page embeds page-agent v1.12.2 (MIT, vendored) configured with Poetry's OPERATOR REGISTER - the component contract in GUI-operator vocabulary: `includeAttributes: ["data-component", "data-slot"]` plus per-page instructions served at [/operator-register.json](/operator-register.json). Nothing loads until a visitor activates it (bring-your-own OpenAI-compatible key, session-only). The task list on the page carries pre-registered, measured expectations: each task is pre-classified as ARIA-alone / register-helps / expected-failure-on-the-agent's-input-layer (keyboard-first components cannot be driven by synthetic clicks).
          MD
        end

        # The Simple Form library page's mirror.
        def library_simple_form(entry)
          <<~MD
            #{header(entry)}

            The migration bridge from Simple Form: `bin/rails g poetry:simple_form:install` writes one initializer (`Poetry::SimpleForm.activate!`) that re-maps the input types onto classes rendering whole Poetry fields through `Poetry::Ui::FormBuilder`, so existing `f.input` calls keep working with label, hint, error, and aria derived from the model on the same path the native builder uses. Every stock type maps to a Poetry control (`:datetime` to the composite date-time field) and the types Simple Form never had are reached through `as:` (`:switch`, `:slider`, `:otp`, `:sensitive`, `:tag_group`, `:date_picker`, `:calendar`, `:combobox`, `:autocomplete`, `:native_select`); the table is `Poetry::SimpleForm::COVERAGE`, gated by a parity test. The Composer is the one form control left out on purpose (`Poetry::SimpleForm::BRIDGE_EXEMPT`): a chat message form of its own, never a field inside a Simple Form form. `f.association` works unchanged with `label_method:` / `value_method:` honored, `required:` overrides the presence inference (aria only), `poetry:` options merge last, `input_html` lands on the control minus class and id, and `simple_form.*` i18n keys keep resolving. `:rich_text_area`, `:hidden`, and `:country` stay stock on purpose. Simple Form contributes only type resolution; its wrapper tree is bypassed by design. Delete the initializer to restore stock rendering instantly; the end state is `form_with(model:, builder: Poetry::Ui::FormBuilder)` per the [form builder guide](/forms).
          MD
        end

        # The Jumpstart Pro library page's mirror.
        def library_jumpstart_pro(entry)
          <<~MD
            #{header(entry)}

            The Jumpstart Pro installer: `gem "poetry-jumpstart_pro", group: :development`, then `bin/rails generate poetry_jumpstart_pro:install`. It copies Poetry recreations of a Jumpstart Pro app's screens into `app/views`, where Rails resolves them ahead of the Jumpstart engine's views, written against the same routes, instance variables, locals and translation keys: thirteen categories (`auth`, `shell`, `accounts`, `users`, `api_tokens`, `notifications`, `announcements`, `checkouts`, `public`, `dashboard`, `errors`, `billing`, `madmin`), any subset by name. The gem ships only Poetry views, never Jumpstart's source; delete an override to fall back. The generator also runs `poetry:install` when Poetry is missing, reconciles Jumpstart's stylesheets with Poetry's tokens and components (the forms plugin's class strategy, the primary and background tokens, the global link and list rules, heading, `code` and `kbd` rules that skip Poetry's components), installs `app/helpers/poetry_jumpstart_pro_helper.rb` for pagination and toasts, adds the app stylesheet to Madmin, and updates the selectors in Jumpstart's own sign in, two-factor and pagination tests. In development an untouched copy of a Jumpstart default view is replaced without a prompt. Options: `--skip-stylesheets`, `--skip-tests`, `--skip-poetry-install`, `--theme`. The checkout processor forms, the Braintree and PayPal payment method forms, the agreement texts and the mention list stay Jumpstart's.

Before you install: the app runs Jumpstart Pro on Rails 8 authentication (sign in screens under `users/`; Devise apps are not covered), the development database exists and is migrated (`poetry:install` loads the app, and Jumpstart's admin resources read the database), and your work is committed so the changes read as one diff.

Customizing: the installed views are yours. A re-run skips files that match, replaces Jumpstart's untouched default copies, and treats anything else as a generator conflict: `--pretend` shows what would change, `--skip` keeps every file you have, `--force` takes the gem's version. Delete a file and re-run its category to restore the gem's version; delete an override to go back to Jumpstart's screen.

Upgrading: `bundle update poetry poetry-jumpstart_pro` plus every other Poetry gem in the Gemfile (the family pins its siblings to one version), re-run the installer, rebuild the stylesheet, run the tests; the conflicts are the files you changed. When a Jumpstart Pro update changes a screen, your override keeps rendering in its place: compare the engine views the update touched under `lib/jumpstart/app/views` with your overrides.

Tests: Jumpstart's suite runs against the Poetry screens; the sign in helpers click any element named `commit` and the pagination test reads Poetry's navigation landmark. `Poetry::Ui::Testing` drives Poetry controls in new system tests ([testing](/testing)).

Troubleshooting: unstyled screens need a stylesheet rebuild; a database error from `poetry:install` needs `bin/rails db:prepare`; dark mode follows Jumpstart's theme setting through the `dark` class; unstyled admin pages need the `Madmin.stylesheets` line and a restart.

Removing it: delete the installed views and the helper, revert the stylesheet, initializer and test edits, and remove the gem.
          MD
        end

        # The Extract library page's mirror.
        def library_extract(entry)
          <<~MD
            #{header(entry)}

            Domain in, theme out: `bin/rails "poetry:design:extract[stripe.com]"` writes `DESIGN.md` (YAML frontmatter tokens over a Markdown body), `theme.tailwind.css` (a complete Tailwind v4 stylesheet), and `tokens.css` (plain `:root`/`.dark` custom properties) under `tmp/poetry/design_extract/<domain>/`, all in Poetry's token vocabulary. Fetch rides context.dev (`CONTEXT_DEV_API_KEY`; without a key it degrades to a homepage-only fetch), one Claude call composes the DESIGN.md (`ANTHROPIC_API_KEY`; `POETRY_EXTRACT_MODEL` overrides the model), and the token stylesheets are derived deterministically from the fetched styleguide and brand - same inputs, same bytes, no model output in them. Nothing touches your theme: the printed `bin/rails "poetry:design:import[...]"` runs Poetry's existing importer, which drops any swatch failing WCAG AA.
          MD
        end

        # The Lucide icon-set page's mirror.
        def icons_lucide(entry)
          <<~MD
            #{header(entry)}

            The default icon set: 1,890 Lucide icons vendored into the gem at a pinned upstream commit (`Poetry::Lucide.vendored_commit`) and sanitized at vendor time, so rendering never parses, never sanitizes, and never touches the network. Requiring the gem registers the set as `:lucide`; `poetry_icon(name: :"circle-check")` renders decorative (aria-hidden) by default, and `label:` makes an icon standalone (`role="img"` plus the accessible name). `poetry check` validates icon-name literals statically against the set; a dynamic miss raises with a did-you-mean in development and test and renders the configured fallback (`:"circle-question-mark"`) in production while `on_missing_icon` fires. The 264 names Lucide has renamed (`trash-2` is now `trash`) still render through aliases, and `poetry check` warns on an old name with the new one; `bin/rails poetry:rename` rewrites it. The vendored Lucide icons remain under Lucide's ISC license - see `LICENSE-LUCIDE.txt`, which ships in the gem beside them.
          MD
        end

        # The icon-set gems' mirrors, one per set, from the record the page
        # renders (Poetry::Docs::IconSets).
        IconSets::ALL.each do |set|
          define_method(:"icons_#{set.slug.tr("-", "_")}") do |entry|
            styles = set.rows.map { |row| "- `:#{row[:key]}`: #{row[:style]}, #{row[:count]} icons" }.join("\n")
            sample = set.samples.first.include?("-") ? %(:"#{set.samples.first}") : ":#{set.samples.first}"
            <<~MD
              #{header(entry)}

              #{set.gem} brings #{set.total} #{set.title} icons to Poetry, vendored at a pinned commit of #{set.repository} (`Poetry::#{set.namespace}.vendored_commit`) and sanitized at vendor time. #{set.blurb}

              Add `gem "#{set.gem}"`; requiring it registers each style under its own library key:

              #{styles}

              `poetry_icon(name: #{sample}, library: :#{set.rows.first[:key]})` renders one, and `Poetry::Core::Config.current.icon_library = :#{set.rows.first[:key]}` in `config/initializers/poetry.rb` makes the style the default. `poetry check` validates a literal name against the library the call names.

              Porting from React: #{set.react}

              The icons remain under #{set.title}'s #{set.license} license; `#{set.license_file}` ships in the gem beside them.
            MD
          end
        end

        # The root llms.txt: the whole site, indexed for agents - every docs
        # page with its one-liner, plus the machine-readable resources.
        def site_index
          out = [ <<~MD ]
            # Poetry docs

            > The documentation site for Poetry, an AI-native, Rails-first component library: accessible, themeable ViewComponents on semantic design tokens. Every page below also serves a markdown mirror - append `.md` to its URL or send `Accept: text/markdown`.
          MD
          # The five usage rules first: the one-fetch agent that reads only
          # this index still leaves with the doctrine.
          out << Poetry::Core::LlmsText::USAGE_RULES_SECTION.chomp
          DocsCatalog.listing.each do |title, entries|
            lines = entries.map { |e| [ "- [#{e.title}](#{e.path})", e.description.presence ].compact.join(": ") }
            # A gallery section opens with its index, the page of cards.
            if Gallery::SECTIONS.include?(section = title.downcase)
              lines.unshift("- [All #{Gallery.noun(section)}](/#{section}): the index, a card for each with a " \
                            "picture of its first example")
            end
            out << "## #{title}\n\n#{lines.join("\n")}"
          end
          out << <<~MD
            ## Machine-readable resources

            - [Component catalog for agents](/poetry/llms.txt) and [full contracts + Stimulus wiring](/poetry/llms-full.txt)
            - [Registry index](/r/registry.json) - shadcn-schema items; install with `bin/rails g poetry:add <name>` or `npx shadcn add`
            - [Agent skills inventory](/.well-known/skills/index.json) with per-file serving, and the [discovery index](/.well-known/agent-skills/index.json) (agentskills.io schema 0.2.0, sha256 digests) - `npx skills add <origin>/agent-skills` installs from it
            - [Agent install instructions](/installation.md), and the cold-start prompt for an assistant without the skills or MCP server: `bin/rails poetry:prompt` in an installed app (the text is on the [Installation page](/installation#prompts))
            - [OpenAPI description](/openapi.json) and [API catalog](/.well-known/api-catalog)
            - [Changelog](/changelog.md), every release of the gems newest first, and its [Atom feed](/changelog.xml)
          MD
          out.join("\n\n")
        end

        private

        def header(entry)
          [ "# #{entry.title}", entry.description ].compact.join("\n\n")
        end

        # A titled markdown table of a community item's facts, or nil for none.
        def community_table(title, columns, rows)
          return nil if rows.empty?

          lines = [ "| #{columns.join(" | ")} |", "| #{columns.map { "---" }.join(" | ")} |" ]
          lines += rows.map { |row| "| #{yield(row).map { |cell| cell.gsub("|", "\\|") }.join(" | ")} |" }
          "## #{title}\n\n#{lines.join("\n")}"
        end

        def install_note(entry)
          case entry.section
          when "components"
            "Included in poetry-ui as `poetry_#{entry.slug.tr('-', '_')}` with no per-component step. To own and edit the source: `bin/rails g poetry:add #{entry.slug}`."
          when "charts"
            "Ships in the separate, optional poetry-charts gem."
          when "motion"
            "Ships in the separate, optional poetry-motion gem: `bundle add poetry-motion` and `bin/rails g poetry:install --motion`. The server renders the finished state; motion is enhancement on top."
          end
        end

        # Same discovery + ordering as the HTML gallery (docs_examples_for):
        # the page's example partials, default first; none for a page
        # without a folder of them, whose glob finds nothing.
        def examples_for(entry)
          dir = Poetry::Docs.root.join("app/views/examples/#{entry.section}/#{entry.slug}")
          dir.glob("_*.html.erb")
             .map { |f| [ f.basename.to_s.delete_prefix("_").delete_suffix(".html.erb"), f.read.strip ] }
             .sort_by { |name, _| [ name == "default" ? 0 : 1, name ] }
        end
      end
    end
  end
end
