# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Poetry
  module Core
    # SkillText: the component-usage skill is generated
    # from the registry as a lean SKILL.md menu over per-family reference
    # files. These tests pin the file map and each file's load-bearing
    # content with a minimal registry double; the real-roster coverage
    # (every component in exactly one family) is gated in poetry-ui, where
    # the roster lives.
    class SkillTextTest < Minitest::Test
      FakeRegistry = Data.define(:entries, :blocks, :source_root)
      FakeBuilderRegistry = Data.define(:entries, :blocks, :source_root, :form_builder)

      BADGE_ENTRY = {
        "class_name" => "Poetry::Ui::Badge::Component",
        "bem_block" => "cn-badge",
        "styles" => [{ "name" => "variant", "variants" => %w[default success] }],
        "options" => [],
        "slots" => [],
        "agent_rules" => ["Status badges on one surface read as a SET."]
      }.freeze

      TEMPLATE = <<~ERB
        <%# poetry:block title="Data index" description="A records screen." %>
        <section><%= poetry_badge { "Fulfilled" } %></section>
      ERB

      def with_registry
        Dir.mktmpdir("skill-text") do |dir|
          Pathname(dir).join("blocks").mkpath
          Pathname(dir).join("blocks/data_index.html.erb").write(TEMPLATE)
          yield FakeRegistry.new(
            entries: { "poetry/ui/badge" => BADGE_ENTRY },
            blocks: { "data-index" => { "title" => "Data index", "description" => "A records screen.",
                                        "components" => %w[badge], "template" => "blocks/data_index.html.erb" } },
            source_root: Pathname(dir)
          )
        end
      end

      def skill(registry, charts_registry: nil, motion_registry: nil, island_registry: nil)
        SkillText.new(registry: registry, families: { "data" => %w[badge] },
                      charts_registry: charts_registry, motion_registry: motion_registry,
                      island_registry: island_registry)
      end

      def test_app_components_get_their_own_reference
        with_registry do |registry|
          entry = BADGE_ENTRY.merge("class_name" => "Demo::Badge::Component", "helper" => "demo_badge",
                                    "agent_rules" => ["Demo badges are read-only labels."])
          host = FakeRegistry.new(entries: { "demo/badge" => entry }, blocks: nil, source_root: registry.source_root)
          files = SkillText.new(registry: registry, families: { "data" => %w[badge] }, host_registry: host).files

          assert_includes files.fetch("references/app.md"), "## demo_badge (`demo_badge`)"
          assert_includes files.fetch("references/app.md"), "- RULE: Demo badges are read-only labels."
          assert_includes files.fetch("SKILL.md"), "(1 component + 1 app component + 1 block)"
          assert_includes files.fetch("SKILL.md"), "- **app** (`references/app.md`): demo_badge"
          refute skill(registry).files.key?("references/app.md"), "nothing without app components"
        end
      end

      def test_files_map_covers_menu_families_and_blocks
        with_registry do |registry|
          assert_equal ["SKILL.md", "references/data.md", "references/blocks.md",
                        "references/deciding.md"],
                       skill(registry).files.keys
        end
      end

      def test_skill_md_is_a_lean_menu_with_guardrails_census_and_index
        with_registry do |registry|
          menu = skill(registry).files.fetch("SKILL.md")

          assert_includes menu, "name: poetry"
          assert_includes menu, "Generated from the Poetry registry (1 component + 1 block). After updating"
          assert_includes menu, "- **data** (`references/data.md`): badge"
          assert_includes menu, "- **blocks** (`references/blocks.md`): data-index"
          assert_includes menu, "kebab-case symbols"
          assert_includes menu, "`poetry-design` skill"
          refute_includes menu, "cn-badge", "contracts live in references, not the menu"
        end
      end

      # The census names one of a kind in the singular and more in the
      # plural: the island gem ships one component, and the line once read
      # "1 island components".
      def test_the_census_counts_one_of_each_kind_in_the_singular
        with_registry do |registry|
          one = FakeRegistry.new(entries: { "poetry/kind/one" => BADGE_ENTRY }, blocks: nil,
                                 source_root: registry.source_root)
          menu = SkillText.new(registry: registry, families: { "data" => %w[badge] }, charts_registry: one,
                               motion_registry: one, island_registry: one, host_registry: one).files.fetch("SKILL.md")

          assert_includes menu, "registry (1 component + 1 chart component + 1 motion effect + " \
                                "1 island component + 1 app component + 1 block). After updating"
        end
      end

      def test_the_census_counts_two_of_each_kind_in_the_plural
        with_registry do |registry|
          entries = { "poetry/kind/one" => BADGE_ENTRY, "poetry/kind/two" => BADGE_ENTRY }
          two = FakeRegistry.new(entries: entries, source_root: registry.source_root,
                                 blocks: { "data-index" => registry.blocks.fetch("data-index"),
                                           "data-show" => registry.blocks.fetch("data-index") })
          menu = SkillText.new(registry: two, families: { "data" => %w[badge] }, charts_registry: two,
                               motion_registry: two, island_registry: two, host_registry: two).files.fetch("SKILL.md")

          assert_includes menu, "registry (2 components + 2 chart components + 2 motion effects + " \
                                "2 island components + 2 app components + 2 blocks). After updating"
        end
      end

      # A registry with no blocks, or with an empty catalog of them, leaves
      # them out of the census.
      def test_the_census_leaves_out_blocks_a_registry_has_none_of
        [nil, {}].each do |blocks|
          registry = FakeRegistry.new(entries: { "poetry/ui/badge" => BADGE_ENTRY }, blocks: blocks,
                                      source_root: Pathname("."))

          assert_includes skill(registry).files.fetch("SKILL.md"),
                          "Generated from the Poetry registry (1 component). After updating"
        end
      end

      # The first-move doctrine: compose is unconditional and leads
      # the guardrails - the lesson being that a conditional trigger
      # ("starting a new SCREEN?") never fires because agents see
      # components in the brief, not screens.
      def test_skill_md_leads_with_the_unconditional_compose_first_move
        with_registry do |registry|
          menu = skill(registry).files.fetch("SKILL.md")
          guardrails = menu[/## Guardrails.*?## Find your component/m]

          assert_match(/\A## Guardrails\s+- FIRST MOVE, for every brief/, guardrails)
          assert_includes guardrails, "`compose` tool"
          assert_includes guardrails, "known losing path"
          refute_includes menu, "Starting a new SCREEN?", "the conditional trigger is retired"
          assert_includes menu, "start the page from\n`compose`'s block match"
        end
      end

      def test_family_reference_carries_the_component_contract
        with_registry do |registry|
          reference = skill(registry).files.fetch("references/data.md")

          assert_includes reference, "## badge (`poetry_badge`)"
          assert_includes reference, "one of default|success"
          assert_includes reference, "- RULE: Status badges on one surface read as a SET."
        end
      end

      def test_forms_reference_carries_the_registry_form_builder_section
        with_registry do |registry|
          builder = FakeBuilderRegistry.new(
            entries: registry.entries, blocks: registry.blocks, source_root: registry.source_root,
            form_builder: { "rules" => ["Model-bound forms use the builder."],
                            "methods" => { "input" => "the inferred entrypoint" },
                            "input_types" => %w[boolean switch] }
          )
          text = SkillText.new(registry: builder, families: { "forms" => %w[badge], "data" => %w[badge] })
          forms = text.files.fetch("references/forms.md")

          assert_includes forms, "## Form builder (model-bound forms)"
          assert_includes forms, "- RULE: Model-bound forms use the builder."
          assert_includes forms, "- `input` - the inferred entrypoint"
          assert_includes forms, "`as:` values: boolean, switch"
          refute_includes text.files.fetch("references/data.md"), "## Form builder",
                          "only the builder family carries it"
          refute_includes skill(registry).files.fetch("references/data.md"), "## Form builder",
                          "a registry without the section adds nothing"
        end
      end

      def test_blocks_reference_inlines_source_without_the_metadata_header
        with_registry do |registry|
          reference = skill(registry).files.fetch("references/blocks.md")

          assert_includes reference, "## Block: Data index (`data-index`)"
          assert_includes reference, %(<%= poetry_badge { "Fulfilled" } %>)
          refute_includes reference, "poetry:block title="
          assert_includes reference, "DEFAULT starting point"
          assert_includes reference, "`compose` tool routes a brief"
        end
      end

      def test_charts_reference_appears_only_with_a_charts_registry
        with_registry do |registry|
          charts = FakeRegistry.new(entries: { "poetry/charts/area_chart" => BADGE_ENTRY },
                                    blocks: nil, source_root: Pathname("."))
          files = skill(registry, charts_registry: charts).files

          assert_includes files.fetch("references/charts.md"), "## area_chart (`poetry_area_chart`)"
          assert_includes files.fetch("SKILL.md"), "(1 component + 1 chart component + 1 block)"
          refute_includes skill(registry).files.keys, "references/charts.md"
        end
      end

      def test_motion_reference_appears_only_with_a_motion_registry
        with_registry do |registry|
          motion = FakeRegistry.new(entries: { "poetry/motion/marquee" => BADGE_ENTRY },
                                    blocks: nil, source_root: Pathname("."))
          files = skill(registry, motion_registry: motion).files

          assert_includes files.fetch("references/motion.md"), "## marquee (`poetry_marquee`)"
          assert_includes files.fetch("references/motion.md"), "finished state on the server"
          assert_includes files.fetch("SKILL.md"), "(1 component + 1 motion effect + 1 block)"
          assert_includes files.fetch("SKILL.md"), "**motion** (`references/motion.md`): marquee"
          refute_includes skill(registry).files.keys, "references/motion.md"
        end
      end

      def test_islands_reference_appears_only_with_an_island_registry
        with_registry do |registry|
          island = FakeRegistry.new(entries: { "poetry/island/island" => BADGE_ENTRY },
                                    blocks: nil, source_root: Pathname("."))
          files = skill(registry, island_registry: island).files

          assert_includes files.fetch("references/islands.md"), "## island (`poetry_island`)"
          assert_includes files.fetch("references/islands.md"), "declared exception"
          assert_includes files.fetch("references/islands.md"), "returns { unmount, update?, ready? }"
          assert_includes files.fetch("SKILL.md"), "(1 component + 1 island component + 1 block)"
          assert_includes files.fetch("SKILL.md"), "**islands** (`references/islands.md`): island"
          refute_includes skill(registry).files.keys, "references/islands.md"
        end
      end
    end
  end
end
