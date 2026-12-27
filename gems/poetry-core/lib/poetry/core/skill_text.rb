# frozen_string_literal: true

module Poetry
  module Core
    # Generates the component-usage Claude Code skill from the registry -
    # the same never-hand-maintained discipline as LlmsText, one delivery
    # surface over: a lean SKILL.md menu (guardrails + family index) over
    # references/ files an agent loads selectively. The references are
    # cut by component and by block, because an agent opens files and a
    # family had become too big a unit to open: a family's own file
    # (references/forms.md) is an index, one line a component, and each
    # component's contract is a file in the family's folder
    # (references/forms/button.md). SKILL.md states that path rule, so a
    # component's file is one step from it.
    # The family partition itself belongs to the UI gem (it knows its
    # roster); this class only formats.
    #
    # @example The installable skill file map
    #   Poetry::Core::SkillText.new(registry: registry, families: families).files
    #
    # @api private
    class SkillText < LlmsText
      # One family of the references: the name its index file and its
      # folder share, the index's heading, the words every one of its
      # files opens with, the text that writes its members' sections,
      # and the registry paths of its members (nil for all of them).
      Family = Data.define(:name, :heading, :opening, :text, :paths)

      # The words a file of the gem's own families opens with.
      OPENING = <<~TEXT.chomp.freeze
        Contracts generated from the registry. `RULE` lines are constraints,
        not suggestions. Options are keywords; content is the block.
      TEXT

      # The file of the form builder's rules, in the folder of the family
      # that hosts the form controls.
      BUILDER_FILE = "form_builder"

      # The skill text over the registries and the family map.
      # @param registry [Registry] the component registry the skill describes
      # @param families [Hash{String => Array<String>}] family name => component names
      # @param charts_registry [Registry, nil] the charts registry, when the gem is present
      # @param motion_registry [Registry, nil] the motion effects registry, when the gem is present
      # @param island_registry [Registry, nil] the islands registry, when the gem is present
      # @param builder_family [String] the family whose folder carries the registry's
      #   form_builder section (rules, method summaries, the f.input as: vocabulary)
      # @param host_registry [Registry, nil] the app's own components
      #   (HostComponents.registry) - a references/app.md and folder of their own
      # rubocop:disable Metrics/ParameterLists
      def initialize(registry:, families:, charts_registry: nil, motion_registry: nil, island_registry: nil,
                     builder_family: "forms", host_registry: nil)
        # rubocop:enable Metrics/ParameterLists
        super(registry: registry)
        @families = families
        @charts_registry = charts_registry
        @motion_registry = motion_registry
        @island_registry = island_registry
        @builder_family = builder_family
        @host_registry = host_registry if host_registry&.entries&.any?
      end

      # The installable file map, paths relative to .claude/skills/poetry/:
      # SKILL.md, then for each family its index (references/forms.md) and
      # a file a member in its folder (references/forms/button.md), the
      # blocks the same way, and the decision tree.
      def files
        files = { "SKILL.md" => skill_md }
        @families.each_key { |name| files.merge!(family_files(gem_family(name))) }
        files.merge!(block_files)
        files["references/deciding.md"] = self.class.deciding_reference
        lent_families.each { |family| files.merge!(family_files(family)) }
        files
      end

      # Contract sections for every entry, llms-full format - public here
      # (unlike LlmsText's internals) so a charts-registry instance can
      # lend its sections to the main skill's charts reference.
      def sections(paths = nil)
        entries_at(paths).map { |path, entry| component_section(path, entry) }.join("\n")
      end

      # Each entry's name beside its contract section: the files of a
      # family's folder. Public as {#sections} is, for the instance that
      # lends them.
      #
      # @param paths [Array<String>, nil] the registry paths, or every entry
      # @return [Hash{String => String}] name => section
      def member_sections(paths = nil)
        entries_at(paths).to_h { |path, entry| [title(path), component_section(path, entry)] }
      end

      # One line for each entry: its name, its helper, what it is for and
      # what a call must give it. A family's index is these lines. Public
      # as {#sections} is, for the instance that lends them.
      #
      # @param paths [Array<String>, nil] the registry paths, or every entry
      # @return [Array<String>]
      def index_lines(paths = nil)
        entries_at(paths).map do |path, entry|
          needs = requirements(entry)
          "- #{title(path)} (`#{helper(path, entry)}`): #{entry["description"] || surface_summary(entry)}" \
            "#{" [requires: #{needs.join("; ")}]" if needs.any?}"
        end
      end

      # The component decision tree: curated head-to-heads keyed on the
      # INTERACTION MODEL. The
      # roster facts it names are gate-checked (doc-prose scans installed
      # skill prose), so keep every claim registry-true. A PUBLIC class
      # method: the boot-free MCP agent serves it too (the guidance tool),
      # without a registry in hand.
      def self.deciding_reference
        <<~MD
          # deciding - which component

          Match the INTERACTION MODEL first - what the user does - and the
          visual treatment second. The look is the theme's job; the
          component's job is behavior. When a whole screen is the brief,
          the `compose` MCP tool routes to a vetted block BEFORE any of
          this (see `references/blocks.md`).

          ## Options are VALUES vs options DO things

          - Choosing writes a form value: Select (closed pick), Select
            `multiple:` (pick several from a short list - the labels in
            the trigger), NativeSelect (zero-JS forms), Combobox (filter
            to pick), Combobox `multiple:` (type to filter and pick
            several - chips), RadioGroup (few always-visible exclusive
            choices), ToggleGroup `type: :single` (exclusive UI state, no
            form machinery).
          - Choosing runs an action: DropdownMenu (per-item actions),
            ContextMenu (right-click/long-press), Menubar (app-wide command
            strip), Command (searchable palette).
          - The rule: if the choice submits, it is never a menu; if it
            navigates or mutates, it is never a select.

          ## Overlays

          - Dialog: interrupt for a task; focus trapped; explicit close.
          - AlertDialog: confirm a destructive or irreversible act - no
            light dismiss, the cancel action is the default focus.
          - Sheet: a side panel for secondary work while the page stays
            visible; Drawer: the bottom-edge mobile-first surface.
          - Popover: a light-dismiss micro-surface anchored to its trigger.
          - HoverCard: a hover PREVIEW - never interactive controls.
          - Tooltip: one line of labeling; never actions, never required
            information.

          ## Chips, toggles, badges

          - Exists until removed (recipients, filters): TagGroup.
          - A choice among chips that exist, one or several, in a grid a
            screen reader walks, and it can post: TagGroup
            `selection_mode:` (`selection_name:` posts it).
          - On/off UI state: Toggle; a row of pressed buttons that holds
            interface state and posts nothing: ToggleGroup.
          - Picked from a list that is not all on screen: Combobox
            `multiple:` (its chips remove back into the option list;
            TagGroup chips are just gone).
          - Static status: Badge - never clickable.

          ## Quantity, progress, waiting

          - A quantity within a known range (disk, seats, strength): Meter.
          - An operation completing over time: Progress (determinate only).
          - Unknown duration: Spinner; structure-shaped waits: Skeleton;
            Turbo-loaded regions: Deferred.

          ## Text and value entry

          - One line: Input; multi-line: Textarea; search: SearchField
            (Escape clears, the clear affordance rides it).
          - Fixed format: Input `mask:`; numbers: NumberField; one-time
            codes: InputOtp.
          - Dates and times: DateField / TimeField (segmented editing);
            DatePicker when a calendar aids the pick; Calendar alone for
            in-page selection; Slider / range for magnitudes.
          - File upload: FileInput (`variant: :dropzone` when dragging is
            the point).

          ## Structure and records

          - Tabular records with sort/filter/page: DataTable
            (server-driven URL state); plain semantics: Table.
          - Label:value facts on a detail page: MetadataList; one KPI:
            Stat; grouped content: Card; freeform rows: Item.
          - Hierarchy that expands and collapses: Tree; app navigation:
            Sidebar (shell) / NavigationMenu (site) / Tabs (views of one
            thing); progressive disclosure: Accordion (a one-off:
            Collapsible).
          - Grouped controls in ONE Tab stop: Toolbar; visually fused
            buttons: ButtonGroup.

          ## Chat and agent replies

          - The message form: Composer (a growing field; the server turns
            Send into Stop while a reply runs). It is a form of its own,
            never a field inside another form.
          - One turn: Message (author, avatar, content) holding a Bubble
            (aligned to its sender); MessageScroller keeps the newest turn in
            view.
          - The reply's text: Markdown (rendered safely, a reply still
            streaming included); a claim's source: Citation in the sentence
            and Sources under the reply.
          - The steps an agent took (tool calls, searches, a reasoning
            summary): Trace, one line per step.
          - Files sent with a message: Attachment; code in a reply:
            CodeBlock.

          ## Suggestions while typing

          - The text itself is the value and the suggestions only help
            type it (a search box, a city): Autocomplete.
          - The value must be one of the options (an assignee, a country):
            Combobox.

          ## Motion and islands

          - Motion (the poetry-motion gem) decorates content that already
            reads: the server renders every effect's finished state, so pick
            an effect only when its movement says something (a figure that
            changed, a list that reordered) and never to carry information
            alone.
          - Reduced motion is honoured for you: every component is stilled
            for a person who asked for it (the system's setting, or
            `data-motion="reduce"` on `<html>`), so never add a motion class
            to a Poetry helper. Motion on an element of your own is yours to
            still with `motion-off:` (`motion-off:transition-none`), which reads
            both; Tailwind's `motion-reduce:` reads the system alone.
          - State that lives on the client and changes many times a second
            (an editor, a map, a canvas) is an island (the poetry-island
            gem, `poetry_island`); everything else stays a component with a
            Stimulus behavior.

          ## When two still fit

          Prefer the narrower component (Stat over a hand-built Card;
          SearchField over Input-plus-button), and prefer the one whose
          KEYBOARD contract matches what the user expects to press. If the
          answer still is not obvious, the block catalog probably already
          composed it - check `references/blocks.md` before building.
        MD
      end

      private

      # The skill's front matter and body.
      def skill_md
        <<~MD
          ---
          name: poetry
          description: >-
            Build Rails views with the Poetry component library: helper
            contracts, options, slots, blocks, and the check workflow. Use
            whenever writing or editing ERB/UI in an app that has Poetry
            installed.
          ---

          # poetry - component usage

          Generated from the Poetry registry (#{census}). After updating
          Poetry gems, regenerate with `bin/rails g poetry:skill`.

          ## Guardrails

          - FIRST MOVE, for every brief: call the poetry MCP `compose` tool
            with the task text, before writing any ERB. It routes you to the
            matching vetted block (source included, adapt in place - the
            known winning path for screens) or to the right components for
            single-component work. No MCP? `bin/poetry start <the task>`
            gives the same answer from a shell, and `bin/poetry` lists what
            else it has (both come with the poetry-agent gem); with no
            `bin/poetry` in the app or no poetry-agent in its bundle, open
            `references/blocks.md`, the list of blocks (a block's source is
            `references/blocks/<name>.md`), and run
            `bin/rails g poetry:block --list`. Composing a screen from
            scratch when a block matched is the known losing path.
          - Compose with the `poetry_<name>` helpers; never hand-write `cn-*`
            classes, raw hex/oklch colors, or off-scale arbitrary values -
            tokens and variants carry the design.
          - Options are keywords; content is the block. Helpers take at most
            the positional arguments their contract lists - most take none.
          - A typed slot renders another component: the call takes THAT
            component's props, never a render block.
          - Icon names are kebab-case symbols: `:"circle-check"`, never
            `:circle_check`.
          - Status reads as a set: one badge treatment family per surface -
            never mix solid (default/destructive) and soft
            (success/warning/info) pills in one table.
          - Page framing: a section that IS the page's subject keeps its
            container and breathing room (`mx-auto max-w-* p-6`); a bare
            component at the viewport origin reads cramped. Drop the wrapper
            when composing into an already-padded frame.
          - One visual theme per app (chosen at install); components read
            tokens, never restate them.
          - Browser agents (WebMCP): opt a rendered component into the user's
            own agent with `webmcp: "name"` on the call - only components that
            declare tools (Combobox, Composer, Dialog, Sheet, Drawer, Tabs; `describe_component`
            at `full` lists them); a form becomes a tool with
            `poetry_webmcp_form(tool: { name:, description: })` (autosubmit is
            GET-only). Needs the poetry-agent gem; check gates the opt-ins.
          - Check comes LAST: run `bin/poetry check <the files you wrote>` (or
            the poetry MCP `check` tool; neither boots the app) as the FINAL action, after
            your last edit. No `bin/poetry` in the app yet, or no poetry-agent
            in its bundle: `bin/rails poetry:check`. An edit made after your last check is
            unverified markup - re-run check before finishing, every time.

          ## Find your component

          Not sure WHICH component the job calls for? Open
          `references/deciding.md` first - the decision tree matches the
          INTERACTION MODEL (what the user does), never the visual look.

          Every component has a file of its own that holds its full contract
          (options, variants, slots, parts, wiring, RULE and TROUBLE lines), at
          `references/<family>/<name>.md`#{path_example}.
          The lines below give each family and its names. Open the files of
          the components you are composing with, and only those. A family's
          own file is an index, one line a component, for choosing among
          them. A block's file holds its source.

          #{family_index}

          ## Composing a page? Load poetry-design

          Building or restyling a full page, screen, or dashboard - not a
          lone component? Load the `poetry-design` skill BEFORE composing:
          theme fit, page macrostructure, hierarchy, status color, and the
          finishing audit live there. Component contracts alone do not make
          a composed page - and neither does guidance: start the page from
          `compose`'s block match and adapt, don't rebuild its advice from
          a blank file.

          ## Authoring a component? Load poetry-component

          Building a component of your own - one this catalog doesn't
          cover? Load the `poetry-component` skill BEFORE writing the
          class: the canonical anatomy (section order), the documentation
          standard, and the audit checklist live there.
        MD
      end

      # The component, chart, motion, island, app and block counts as a phrase.
      def census
        parts = [counted(@registry.entries.size, "component")]
        parts << counted(@charts_registry.entries.size, "chart component") if @charts_registry
        parts << counted(@motion_registry.entries.size, "motion effect") if @motion_registry
        parts << counted(@island_registry.entries.size, "island component") if @island_registry
        parts << counted(@host_registry.entries.size, "app component") if @host_registry
        blocks = @registry.blocks
        parts << counted(blocks.size, "block") if blocks&.any?
        parts.join(" + ")
      end

      # A count with its noun, in the plural unless it counts one: the
      # island gem ships a single component.
      def counted(count, noun)
        "#{count} #{noun}#{"s" unless count == 1}"
      end

      # One line per family: its index file, then every name its folder
      # holds a file for, which is what the path rule above them reads.
      def family_index
        lines = @families.map do |family, members|
          builder = builder?(family) ? ", #{BUILDER_FILE} (the form builder's rules)" : ""
          "- **#{family}** (`references/#{family}.md`): #{members.join(", ")}#{builder}"
        end
        lines << "- **blocks** (`references/blocks.md`): #{(@registry.blocks || {}).keys.join(", ")}"
        lines.concat(lent_families.map do |family|
          "- **#{family.name}** (`references/#{family.name}.md`): #{family.text.member_sections.keys.join(", ")}"
        end)
        lines.join("\n")
      end

      # The path rule's example: the first component a family names with
      # its file, or nothing where no family names one.
      def path_example
        family, members = @families.find { |_family, names| names.any? }
        family ? " (#{members.first}: `references/#{family}/#{members.first}.md`)" : ""
      end

      # The entries at these registry paths, or every entry.
      def entries_at(paths)
        paths ? @registry.entries.slice(*paths) : @registry.entries
      end

      # What a call must give a component, for its line in an index: the
      # options, the content block and the slots it raises without. An
      # option that has a default is given already.
      def requirements(entry)
        needs = (entry["styles"] + entry["options"]).select { |prop| prop["required"] && !prop.key?("default") }
                                                    .map { |prop| "`#{prop["name"]}:`" }
        needs << "a content block" if entry["requires_content"]
        needs.concat((entry["required_slots"] || {}).keys.map { |setter| "`with_#{setter}`" })
        needs.concat((entry["requires_any"] || []).map { |group| RequiresAny.phrase(group) })
      end

      # One of the gem's own families: the components the family map
      # names, in the registry's order.
      def gem_family(name)
        members = @families.fetch(name)
        paths = @registry.entries.keys.select { |path| members.include?(title(path)) }
        Family.new(name: name, heading: "poetry #{name} components", opening: OPENING, text: self, paths: paths)
      end

      # The families another registry lends: the charts, the motion
      # effects, the islands and the app's own components, each when its
      # registry is here.
      def lent_families
        [(charts_family if @charts_registry), (motion_family if @motion_registry),
         (island_family if @island_registry), (app_family if @host_registry)].compact
      end

      # A family's files: its index, at the path the family's one file
      # had, and a file a member in the folder of the family's name.
      def family_files(family)
        folder = "references/#{family.name}"
        files = { "#{folder}.md" => family_index_file(family) }
        family.text.member_sections(family.paths).each do |name, section|
          files["#{folder}/#{name}.md"] = member_file(family, name, section)
        end
        if family.text.equal?(self) && builder?(family.name)
          files["#{folder}/#{BUILDER_FILE}.md"] = member_file(family, BUILDER_FILE, "#{builder_reference}\n")
        end
        files
      end

      # A family's index: its opening words, where each member's file is,
      # and one line a member.
      def family_index_file(family)
        lines = family.text.index_lines(family.paths)
        lines << builder_line if family.text.equal?(self) && builder?(family.name)
        <<~MD
          # #{family.heading}

          #{family.opening}

          One line each: the helper, what it is for, and what a call must
          give it. The full contract of each (options, slots, parts, wiring,
          `RULE` and `TROUBLE` lines) is `references/#{family.name}/<name>.md`.

          #{lines.join("\n")}
        MD
      end

      # One member's file: its section as the registry writes it, under a
      # heading that names it, after the family's opening words - so a
      # file read alone still carries what stood at the top of its family.
      def member_file(family, name, section)
        "# #{name} - #{family.heading}\n\n#{family.opening}\n\n#{section}"
      end

      # Whether this family's folder carries the form builder's rules.
      def builder?(family)
        family == @builder_family && !builder_reference.empty?
      end

      # The form builder's line in its family's index.
      def builder_line
        "- #{BUILDER_FILE}: the form builder's rules for a model-bound form (`form_with(model:, builder:)`), " \
          "its methods and the `f.input` `as:` values - read it before writing one"
      end

      # The registry's form_builder section rides the family that hosts the
      # form controls, in a file of its own: the builder's RULE lines, its
      # method summaries, and the f.input as: vocabulary. A registry
      # without one (charts, a host without the UI gem) contributes nothing.
      def builder_reference
        section = @registry.respond_to?(:form_builder) ? @registry.form_builder : nil
        return "" unless section.is_a?(Hash) && section.any?

        out = ["## Form builder (model-bound forms)", "",
               "Inside `form_with(model:, builder:)` forms the builder derives label, hint, error, " \
               "and aria from the model; these `RULE` lines bind there."]
        rules = Array(section["rules"])
        out << "" << rules.map { |rule| "- RULE: #{rule}" }.join("\n") if rules.any?
        methods = section["methods"]
        if methods.is_a?(Hash) && methods.any?
          out << "" << "Methods:" << "" << methods.map { |name, summary| "- `#{name}` - #{summary}" }.join("\n")
        end
        types = Array(section["input_types"])
        out << "" << "`f.input` `as:` values: #{types.join(", ")}" if types.any?
        out.join("\n")
      end

      # The blocks' files: the index, one line a block, and a file a block
      # that holds its full source - the block WITH source is the
      # load-bearing agent path. A block's file is what describe_block
      # answers ({LlmsText.block_text}).
      def block_files
        files = { "references/blocks.md" => blocks_reference }
        (@registry.blocks || {}).each do |name, entry|
          files["references/blocks/#{name}.md"] = "#{LlmsText.block_text(name, entry, block_source(entry))}\n"
        end
        files
      end

      # The blocks' index: why a block is where a screen starts, and one
      # line a block, as list_blocks answers ({LlmsText.block_line}).
      def blocks_reference
        lines = (@registry.blocks || {}).map { |name, entry| LlmsText.block_line(name, entry) }
        <<~MD
          # poetry blocks - vetted composed screens

          Blocks are the DEFAULT starting point for a screen, not a
          fallback: the MCP `compose` tool routes a brief to the right one
          automatically (call it first); this file lists the same catalog,
          one line a block, and `references/blocks/<name>.md` holds a block
          with its full source. `bin/rails g poetry:block <name>` copies one
          into app/views/blocks/ as source the app owns. Blocks carry the
          composed patterns - containment, status color-coding, page
          furniture, realistic content - so a screen starts composed, not
          blank. The sample content is meant to be replaced.

          #{lines.join("\n")}
        MD
      end

      # The app's own components: the same contract format as the gem
      # families, under the helpers the app declared.
      def app_family
        lent_family("app", "This application's own components", @host_registry, <<~TEXT)
          Components the app defines on the Poetry DSL, rendered with the
          helper named in each heading. Same contract as the gem families:
          `RULE` lines are constraints, options are keywords, content is the
          block.
        TEXT
      end

      # The chart components.
      def charts_family
        lent_family("charts", "poetry chart components", @charts_registry, <<~TEXT)
          Contracts generated from the charts registry. Chart data is
          server-rendered; the `poetry_chart(type, ...)` shorthand takes the
          chart type as its one positional argument.
        TEXT
      end

      # The motion effects, after the doctrine.
      def motion_family
        lent_family("motion", "poetry motion effects", @motion_registry, <<~TEXT)
          Contracts generated from the poetry-motion registry. Every effect renders
          its finished state on the server; motion is enhancement, and reduced
          motion leaves the finished state in place. No spring, pointer input,
          scroll link or interruption means a CSS keyframe, not an effect.
        TEXT
      end

      # The islands: the contract of the one place in a page where the
      # client owns the state, and when to reach for it.
      def island_family
        lent_family("islands", "poetry islands", @island_registry, <<~TEXT)
          Contracts generated from the poetry-island registry. An island is the
          declared exception to "state lives on the server and the URL": a
          bounded mount for a widget whose state changes many times a second
          (an editor, a canvas, a map, a 3D scene). Everything else is a
          component with a Stimulus behavior. The block is the shell the server
          renders; the module is an importmap specifier exporting
          mount(element, props), which returns { unmount, update?, ready? }
          (the shell stays up until ready, a promise, resolves) or null (the
          module declines, no WebGL2 or reduced motion, and the shell stays);
          state that must outlive the page leaves through name:, a hidden
          input inside the island. Reach for it last.
        TEXT
      end

      # A family whose sections another registry's text writes, over every
      # entry of that registry.
      def lent_family(name, heading, registry, opening)
        Family.new(name: name, heading: heading, opening: opening.chomp,
                   text: self.class.new(registry: registry, families: {}), paths: nil)
      end
    end
  end
end
