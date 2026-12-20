# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Poetry
  module Core
    # LlmsText's blocks surface: the index teaches the
    # block-first decision hierarchy, the full text inlines every block's
    # source (metadata header stripped), and registries without blocks emit
    # neither section. Component emission is covered end-to-end by the
    # registry gates; these tests pin the new blocks logic with a minimal
    # registry double.
    class LlmsTextTest < Minitest::Test
      FakeRegistry = Data.define(:entries, :blocks, :source_root)

      TEMPLATE = <<~ERB
        <%# poetry:block title="Data index" description="A records screen." %>
        <section>
          <%= poetry_badge { "Fulfilled" } %>
        </section>
      ERB

      def with_registry
        Dir.mktmpdir("llms-blocks") do |dir|
          Pathname(dir).join("blocks").mkpath
          Pathname(dir).join("blocks/data_index.html.erb").write(TEMPLATE)
          yield FakeRegistry.new(
            entries: {},
            blocks: { "data-index" => { "title" => "Data index", "description" => "A records screen.",
                                        "components" => %w[badge], "template" => "blocks/data_index.html.erb" } },
            source_root: Pathname(dir)
          )
        end
      end

      def test_a_deprecated_option_is_marked_where_an_agent_reads_the_contract
        entry = { "styles" => [], "options" => [
          { "name" => "variant", "type" => "symbol" },
          { "name" => "kind", "type" => "symbol", "deprecated" => { "use" => "variant", "since" => "0.2.0" } }
        ] }
        registry = FakeRegistry.new(entries: {}, blocks: {}, source_root: nil)
        lines = LlmsText.new(registry: registry).send(:prop_lines, entry)

        assert_equal ["- `variant:` (symbol)", "- `kind:` (symbol) - DEPRECATED since 0.2.0 - use variant:"], lines
      end

      # An option declared with the any-value type has no type name in the
      # registry. Its line says any, where it once printed empty parentheses.
      def test_an_untyped_option_reads_any_where_a_typed_one_names_its_type
        entry = { "styles" => [], "options" => [
          { "name" => "title", "type" => "string", "description" => "The heading." },
          { "name" => "config", "type" => nil, "required" => true, "description" => "The series config." },
          { "name" => "props", "type" => nil }
        ] }
        registry = FakeRegistry.new(entries: {}, blocks: {}, source_root: nil)
        lines = LlmsText.new(registry: registry).send(:prop_lines, entry)

        assert_equal ["- `title:` (string) - The heading.",
                      "- `config:` (any) - required - The series config.",
                      "- `props:` (any)"], lines
      end

      def test_index_and_full_open_on_the_five_usage_rules
        with_registry do |registry|
          text = LlmsText.new(registry: registry)

          assert_equal 5, LlmsText::USAGE_RULES.size
          [text.index, text.full].each do |surface|
            assert_operator surface.index("## Usage rules"), :<, surface.index("## Block")
            LlmsText::USAGE_RULES.each { |rule| assert_includes surface, "- #{rule}" }
          end

          assert_match(/Check comes LAST/, LlmsText::USAGE_RULES.last)
        end
      end

      def test_full_lists_the_declared_tools
        with_registry do |registry|
          entry = { "class_name" => "Poetry::Ui::Tabs::Component", "styles" => [], "options" => [], "slots" => [],
                    "tools" => [{ "name" => "set_value", "description" => "Activate the tab whose value matches.",
                                  "inputSchema" => { "type" => "object",
                                                     "properties" => { "value" => { "type" => "string" } },
                                                     "required" => ["value"] },
                                  "annotations" => { "readOnlyHint" => false, "untrustedContentHint" => false,
                                                     "consequentialHint" => false, "debugging" => false },
                                  "executes" => "poetry--core--tabs#setValue" }] }
          full = LlmsText.new(registry: FakeRegistry.new(entries: { "poetry/ui/tabs" => entry },
                                                         blocks: registry.blocks,
                                                         source_root: registry.source_root)).full

          assert_includes full, "- tool set_value (mutating; params: value (string, required))"
          assert_includes full, "dispatches poetry--core--tabs#setValue"
        end
      end

      APP_ENTRY = { "class_name" => "Demo::Badge::Component", "bem_block" => "demo-badge", "helper" => "demo_badge",
                    "styles" => [{ "name" => "tone", "variants" => %w[neutral loud] }], "options" => [], "slots" => [],
                    "agent_rules" => ["Demo badges are read-only labels."] }.freeze

      def test_full_names_the_hints_a_tool_sets
        with_registry do |registry|
          hints = { "readOnlyHint" => false, "untrustedContentHint" => false, "consequentialHint" => true,
                    "debugging" => false }
          entry = { "class_name" => "Poetry::Ui::Tabs::Component", "styles" => [], "options" => [], "slots" => [],
                    "tools" => [{ "name" => "commit", "description" => "Commit the order.", "annotations" => hints,
                                  "executes" => "poetry--core--tabs#commit" },
                                { "name" => "dump", "description" => "Dump the state.",
                                  "annotations" => hints.merge("readOnlyHint" => true, "untrustedContentHint" => true,
                                                               "consequentialHint" => false, "debugging" => true),
                                  "executes" => "poetry--core--tabs#dump" }] }
          full = LlmsText.new(registry: FakeRegistry.new(entries: { "poetry/ui/tabs" => entry },
                                                         blocks: registry.blocks,
                                                         source_root: registry.source_root)).full

          assert_includes full, "- tool commit (mutating, consequential) - Commit the order."
          assert_includes full, "- tool dump (read-only, untrusted content, debugging) - Dump the state."
        end
      end

      def test_app_components_follow_the_gem_catalog_under_their_declared_helpers
        with_registry do |registry|
          host = FakeRegistry.new(entries: { "demo/badge" => APP_ENTRY }, blocks: nil,
                                  source_root: registry.source_root)
          text = LlmsText.new(registry: registry, host_registry: host)

          assert_includes text.index, "## App components"
          assert_includes text.index, "- demo_badge: `demo_badge` - tone: neutral|loud"
          assert_includes text.full, "## App components"
          assert_includes text.full, "## demo_badge (`demo_badge`)"
          assert_includes text.full, "- RULE: Demo badges are read-only labels."
          refute_includes LlmsText.new(registry: registry).index, "## App components", "nothing without app components"
        end
      end

      # A component's known problems follow its rules in the full text, one
      # TROUBLE line each, and stay out of the index.
      def test_full_gives_each_known_problem_after_the_rules
        with_registry do |registry|
          entry = APP_ENTRY.merge("troubleshooting" => [{ "symptom" => "The badge never updates.",
                                                          "fix" => "Render it again from the server." }])
          host = FakeRegistry.new(entries: { "demo/badge" => entry }, blocks: nil, source_root: registry.source_root)
          text = LlmsText.new(registry: registry, host_registry: host)
          trouble = "- TROUBLE: The badge never updates. FIX: Render it again from the server."

          assert_includes text.full, trouble
          assert_operator text.full.index("- RULE: Demo badges are read-only labels."), :<, text.full.index(trouble)
          refute_includes text.index, "TROUBLE"
        end
      end

      # A host's other gem registries (poetry-charts', poetry-motion's,
      # poetry-island's) join the catalog after the registry's own
      # components, in the index and the full text alike; a later one wins
      # a path two share.
      def test_the_other_registries_components_join_the_catalog_after_the_registrys
        with_registry do |registry|
          gem_entry = APP_ENTRY.merge("helper" => "poetry_badge")
          ui = FakeRegistry.new(entries: { "poetry/ui/badge" => gem_entry }, blocks: registry.blocks,
                                source_root: registry.source_root)
          chart = APP_ENTRY.merge("helper" => "poetry_area_chart", "agent_rules" => ["Caption every chart."])
          charts = FakeRegistry.new(entries: { "poetry/charts/area_chart" => chart }, blocks: nil, source_root: nil)
          later = FakeRegistry.new(entries: { "poetry/charts/area_chart" => chart.merge("description" => "Newer.") },
                                   blocks: nil, source_root: nil)
          text = LlmsText.new(registry: ui, others: [charts, later])

          assert_operator text.index.index("- badge: `poetry_badge`"), :<,
                          text.index.index("- area_chart: `poetry_area_chart` - Newer.")
          assert_equal 1, text.index.scan("- area_chart:").size
          assert_includes text.full, "## area_chart (`poetry_area_chart`)"
          assert_includes text.full, "- RULE: Caption every chart."
          refute_includes LlmsText.new(registry: ui).index, "area_chart", "none without other registries"
        end
      end

      PILL_ENTRY = APP_ENTRY.merge("class_name" => "Demo::Pill::Component",
                                   "bem_block" => "demo-pill").except("helper").freeze

      def test_an_app_component_without_a_helper_is_listed_by_class_never_a_phantom_helper
        with_registry do |registry|
          host = FakeRegistry.new(entries: { "demo/pill" => PILL_ENTRY }, blocks: nil,
                                  source_root: registry.source_root)
          text = LlmsText.new(registry: registry, host_registry: host)

          assert_includes text.index, "- demo_pill: `render Demo::Pill::Component` - tone: neutral|loud"
          refute_includes text.full, "poetry_demo_pill"
        end
      end

      def test_index_lists_blocks_with_the_decision_hierarchy
        with_registry do |registry|
          index = LlmsText.new(registry: registry).index

          assert_includes index, "## Blocks"
          assert_includes index, "Blocks are the DEFAULT starting point, not a fallback"
          assert_includes index, "route every\nbrief through the MCP `compose` tool first"
          assert_includes index, "- Data index (`data-index`): A records screen. [composes: badge]"
        end
      end

      # The block back-reference: the component section points UP at
      # the blocks composing it, so wherever an agent enters the catalog
      # the arrow to the vetted composition is in view.
      def test_component_sections_carry_the_block_back_reference
        with_registry do |registry|
          entry = { "class_name" => "Poetry::Ui::Badge::Component", "bem_block" => "poetry-ui-badge",
                    "styles" => [], "options" => [], "slots" => [] }
          full = LlmsText.new(registry: FakeRegistry.new(entries: { "poetry/ui/badge" => entry },
                                                         blocks: registry.blocks,
                                                         source_root: registry.source_root)).full

          assert_includes full, "In blocks: `data-index` - for a screen, start from the block"
        end
      end

      def test_full_inlines_block_source_without_the_metadata_header
        with_registry do |registry|
          full = LlmsText.new(registry: registry).full

          assert_includes full, "## Block: Data index (`data-index`)"
          assert_includes full, "bin/rails g poetry:block data-index"
          assert_includes full, %(<%= poetry_badge { "Fulfilled" } %>)
          refute_includes full, "poetry:block title=", "the source metadata header is stripped"
        end
      end

      # A block's line and a block in full are written once, for the skill's
      # files and for the MCP server's list_blocks and describe_block.
      def test_a_block_has_one_line_and_one_full_text
        entry = { "title" => "Data index", "description" => "A records screen.", "components" => %w[badge table] }

        assert_equal "- data-index: Data index - A records screen. [composes: badge, table]",
                     LlmsText.block_line("data-index", entry)
        assert_equal "# Data index (`data-index`)\nA records screen.\nComposes: badge, table.\n" \
                     "In an app: `bin/rails g poetry:block data-index` copies this into app/views/blocks/.\n\n" \
                     "Source (adapt freely - the sample content is meant to be replaced):\n\n<section></section>",
                     LlmsText.block_text("data-index", entry, "<section></section>")
      end

      # A template's source loses the metadata header the registry reads
      # and the blank lines at its end, and nothing else: a comment that is
      # not the header stays, as does a header's look-alike further down.
      def test_a_block_source_drops_the_metadata_header_and_the_trailing_blank_lines
        header = %(<%# poetry:block title="Data index" description="A records screen." %>)

        assert_equal "<section>\n  <p></p>\n</section>",
                     LlmsText.block_source("#{header}\n<section>\n  <p></p>\n</section>\n\n")
        assert_equal "<section></section>", LlmsText.block_source("#{header}<section></section>")
        assert_equal "<%# locals: () %>\n<section></section>\n#{header}",
                     LlmsText.block_source("<%# locals: () %>\n<section></section>\n#{header}\n")
        assert_equal "\n<section></section>", LlmsText.block_source("#{header}\n\n<section></section>\n")
      end

      def test_registries_without_blocks_emit_no_blocks_sections
        registry = FakeRegistry.new(entries: {}, blocks: nil, source_root: Pathname("."))
        text = LlmsText.new(registry: registry)

        refute_includes text.index, "## Blocks"
        refute_includes text.full, "## Block:"
      end

      # The setter-seam crash classes, stated in the contract text: a component
      # that requires content says so up front; a slot states its yieldless
      # setters, its closed keyword set, and its required content block.
      def test_full_states_the_block_seam_contracts
        entry = {
          "class_name" => "Poetry::Ui::Carousel::Component", "bem_block" => "poetry-ui-carousel",
          "identifier" => "poetry--ui--carousel",
          "styles" => [], "options" => [],
          "requires_content" => "the initials fallback",
          "slots" => [
            { "name" => "items", "many" => true,
              "yieldless" => ["item"],
              "setter_kwargs" => { "item" => ["classes"] },
              "required_content" => { "item" => "the slide" } }
          ]
        }
        registry = FakeRegistry.new(entries: { "poetry/ui/carousel" => entry }, blocks: nil,
                                    source_root: Pathname("."))
        full = LlmsText.new(registry: registry).full

        assert_includes full, "Content block REQUIRED (the initials fallback) - a blockless call raises."
        assert_includes full, "with_item yields NOTHING to the block - no |param|, write content directly"
        assert_includes full, "with_item keywords: classes: ONLY"
        assert_includes full, "with_item REQUIRES a content block (the slide)"
      end

      # The styling contract, stated where agents read: every part
      # with its state attributes (enum values inline) and var seams.
      def test_full_states_the_part_contract
        entry = {
          "class_name" => "Poetry::Ui::Dialog::Component", "bem_block" => "poetry-ui-dialog",
          "identifier" => "poetry--ui--dialog",
          "styles" => [], "options" => [], "slots" => [],
          "parts" => [
            { "name" => "dialog-content", "description" => "The panel",
              "states" => [
                { "attr" => "data-open", "condition" => "panel is open" },
                { "attr" => "data-side", "condition" => "resolved side", "values" => %w[top bottom] }
              ],
              "vars" => [{ "name" => "--transform-origin", "description" => "popper origin" }] }
          ]
        }
        registry = FakeRegistry.new(entries: { "poetry/ui/dialog" => entry }, blocks: nil,
                                    source_root: Pathname("."))
        full = LlmsText.new(registry: registry).full

        assert_includes full,
                        "- PART `dialog-content` - The panel | states: data-open (panel is open); " \
                        "data-side=top|bottom (resolved side) | vars: --transform-origin (popper origin)"
      end

      # The menu crash class, stated in the contract text: a
      # required slot speaks at the component level AND at the nested
      # builder seam where the menu crash actually lived.
      def test_full_states_the_required_slot_contracts
        entry = {
          "class_name" => "Poetry::Ui::Menubar::Component", "bem_block" => "poetry-ui-menubar",
          "identifier" => "poetry--ui--menubar",
          "styles" => [], "options" => [],
          "required_slots" => { "menu" => "at least one menu" },
          "slots" => [
            { "name" => "menus", "many" => true,
              "builders" => { "menu" => {
                "required_slots" => { "trigger" => "the top-level menu button" }, "slots" => []
              } } }
          ]
        }
        registry = FakeRegistry.new(entries: { "poetry/ui/menubar" => entry }, blocks: nil,
                                    source_root: Pathname("."))
        full = LlmsText.new(registry: registry).full

        assert_includes full, "Slot REQUIRED: with_menu (at least one menu) - a call without it raises."
        assert_includes full,
                        "each with_menu REQUIRES with_trigger inside its block (the top-level menu button)"
      end

      # The any-of contracts, stated in the contract text: the
      # disjunction reads as one line naming every alternative.
      def test_full_states_the_any_of_contracts
        entry = {
          "class_name" => "Poetry::Ui::Button::Component", "bem_block" => "poetry-ui-button",
          "identifier" => "poetry--ui--button",
          "styles" => [], "options" => [], "slots" => [],
          "requires_any" => [
            { "hint" => "nothing visible renders without one", "content" => true,
              "slots" => %w[leading trailing], "options" => %w[loading] }
          ]
        }
        registry = FakeRegistry.new(entries: { "poetry/ui/button" => entry }, blocks: nil,
                                    source_root: Pathname("."))
        full = LlmsText.new(registry: registry).full

        assert_includes full, "REQUIRED - one of a content block / with_leading / with_trailing / " \
                              "loading: (nothing visible renders without one); a call satisfying " \
                              "none raises."
      end
    end
  end
end
