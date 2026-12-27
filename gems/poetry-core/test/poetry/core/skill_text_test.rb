# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Poetry
  module Core
    # SkillText: the component-usage skill is generated
    # from the registry as a lean SKILL.md menu over reference files cut
    # by component and by block: a family's file is an index and each of
    # its components has a file in the family's folder. These tests pin
    # the file map and each file's load-bearing content with a minimal
    # registry double; the real-roster coverage (every component in
    # exactly one family, one file each) is gated in poetry-ui, where the
    # roster lives.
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

      # A registry another gem (or the app) lends: one entry at this path.
      def lend(path)
        FakeRegistry.new(entries: { path => BADGE_ENTRY }, blocks: nil, source_root: Pathname("."))
      end

      def skill(registry, charts_registry: nil, motion_registry: nil, island_registry: nil)
        SkillText.new(registry: registry, families: { "data" => %w[badge] },
                      charts_registry: charts_registry, motion_registry: motion_registry,
                      island_registry: island_registry)
      end

      def test_files_map_is_the_menu_an_index_and_a_file_a_member_for_families_and_blocks
        with_registry do |registry|
          assert_equal ["SKILL.md", "references/data.md", "references/data/badge.md", "references/blocks.md",
                        "references/blocks/data-index.md", "references/deciding.md"],
                       skill(registry).files.keys
        end
      end

      # The lent families come after the decision tree, in the order the
      # menu lists them, each an index and its folder.
      def test_files_map_puts_the_lent_families_after_the_decision_tree
        with_registry do |registry|
          files = SkillText.new(registry: registry, families: { "data" => %w[badge] },
                                charts_registry: lend("poetry/charts/area_chart"),
                                motion_registry: lend("poetry/motion/marquee"),
                                island_registry: lend("poetry/island/island"),
                                host_registry: lend("demo/badge")).files

          assert_equal ["references/deciding.md", "references/charts.md", "references/charts/area_chart.md",
                        "references/motion.md", "references/motion/marquee.md", "references/islands.md",
                        "references/islands/island.md", "references/app.md", "references/app/demo_badge.md"],
                       files.keys.last(9)
        end
      end

      # Reduced motion is the library's to honour, and the decision tree says
      # so: an assistant adds no variant of its own to a helper, and stills
      # the motion it writes on its own elements.
      def test_the_decision_tree_says_who_honours_reduced_motion
        text = SkillText.deciding_reference.gsub(/\s+/, " ")

        assert_includes text, "Reduced motion is honoured for you: every component is stilled for a person who asked"
        assert_includes text, "(the system's setting, or `data-motion=\"reduce\"` on `<html>`)"
        assert_includes text, "never add a motion class to a Poetry helper"
        assert_includes text, "Motion on an element of your own is yours to still with `motion-off:`"
      end

      def test_app_components_get_their_own_index_and_files
        with_registry do |registry|
          entry = BADGE_ENTRY.merge("class_name" => "Demo::Badge::Component", "helper" => "demo_badge",
                                    "agent_rules" => ["Demo badges are read-only labels."])
          host = FakeRegistry.new(entries: { "demo/badge" => entry }, blocks: nil, source_root: registry.source_root)
          files = SkillText.new(registry: registry, families: { "data" => %w[badge] }, host_registry: host).files
          member = files.fetch("references/app/demo_badge.md")

          assert member.start_with?("# demo_badge - This application's own components\n\n" \
                                    "Components the app defines on the Poetry DSL, rendered with the\n")
          assert_includes member, "content is the\nblock.\n\n## demo_badge (`demo_badge`)\n"
          assert_includes member, "- RULE: Demo badges are read-only labels."
          assert_includes files.fetch("references/app.md"), "is `references/app/<name>.md`.\n\n" \
                                                            "- demo_badge (`demo_badge`): variant: default|success\n"
          assert_includes files.fetch("SKILL.md"), "(1 component + 1 app component + 1 block)"
          assert_includes files.fetch("SKILL.md"), "- **app** (`references/app.md`): demo_badge"
          assert_empty skill(registry).files.keys.grep(%r{\Areferences/app}), "nothing without app components"
        end
      end

      def test_skill_md_is_a_lean_menu_with_guardrails_census_and_index
        with_registry do |registry|
          menu = skill(registry).files.fetch("SKILL.md")

          assert_includes menu, "name: poetry"
          assert_includes menu, "Generated from the Poetry registry (1 component + 1 block). After updating"
          assert_includes menu, "- **data** (`references/data.md`): badge\n"
          assert_includes menu, "- **blocks** (`references/blocks.md`): data-index\n"
          assert_includes menu, "kebab-case symbols"
          assert_includes menu, "`poetry-design` skill"
          refute_includes menu, "cn-badge", "contracts live in references, not the menu"
        end
      end

      # The path rule: a component's file is one step from the menu, named
      # by the family and the name the lines under the rule give.
      def test_skill_md_states_the_path_rule_with_an_example_from_the_first_family
        with_registry do |registry|
          menu = skill(registry).files.fetch("SKILL.md")

          assert_includes menu, "Every component has a file of its own that holds its full contract\n" \
                                "(options, variants, slots, parts, wiring, RULE and TROUBLE lines), at\n" \
                                "`references/<family>/<name>.md` (badge: `references/data/badge.md`).\n" \
                                "The lines below give each family and its names."
          assert_includes menu, "A family's\nown file is an index, one line a component"
          assert_includes menu, "A block's file holds its source.\n\n- **data**"
          assert_includes menu, "open\n  `references/blocks.md`, the list of blocks (a block's source is\n  " \
                                "`references/blocks/<name>.md`), and run\n  `bin/rails g poetry:block --list`."
        end
      end

      # The example names the first component any family has; a family map
      # that names none leaves the rule without one.
      def test_the_path_rule_takes_its_example_from_the_first_family_that_names_a_component
        with_registry do |registry|
          later = SkillText.new(registry: registry, families: { "forms" => [], "data" => %w[badge card] })
          none = SkillText.new(registry: registry, families: { "forms" => [] })

          assert_includes later.files.fetch("SKILL.md"),
                          "`references/<family>/<name>.md` (badge: `references/data/badge.md`).\n"
          assert_includes none.files.fetch("SKILL.md"), "at\n`references/<family>/<name>.md`.\nThe lines below"
        end
      end

      def test_a_member_file_is_its_section_under_its_heading_and_the_family_words
        with_registry do |registry|
          text = skill(registry)
          member = text.files.fetch("references/data/badge.md")

          assert_equal "# badge - poetry data components\n\n" \
                       "Contracts generated from the registry. `RULE` lines are constraints,\n" \
                       "not suggestions. Options are keywords; content is the block.\n\n" \
                       "#{text.sections(["poetry/ui/badge"])}", member
          assert_includes member, "## badge (`poetry_badge`)"
          assert_includes member, "one of default|success"
          assert_includes member, "- RULE: Status badges on one surface read as a SET."
        end
      end

      def test_a_family_index_is_its_words_the_path_rule_and_one_line_a_member
        with_registry do |registry|
          assert_equal <<~MD, skill(registry).files.fetch("references/data.md")
            # poetry data components

            Contracts generated from the registry. `RULE` lines are constraints,
            not suggestions. Options are keywords; content is the block.

            One line each: the helper, what it is for, and what a call must
            give it. The full contract of each (options, slots, parts, wiring,
            `RULE` and `TROUBLE` lines) is `references/data/<name>.md`.

            - badge (`poetry_badge`): variant: default|success
          MD
        end
      end

      # A family's files are its members and no other component's, in the
      # registry's order whatever order the family map names them in.
      def test_a_family_holds_its_own_members_in_the_registry_order
        with_registry do |registry|
          entries = { "poetry/ui/badge" => BADGE_ENTRY, "poetry/ui/card" => BADGE_ENTRY,
                      "poetry/ui/command/dialog" => BADGE_ENTRY, "poetry/ui/input" => BADGE_ENTRY }
          many = FakeRegistry.new(entries: entries, blocks: nil, source_root: registry.source_root)
          files = SkillText.new(registry: many, families: { "data" => %w[command_dialog card badge],
                                                            "forms" => %w[input] }).files

          assert_equal ["SKILL.md", "references/data.md", "references/data/badge.md", "references/data/card.md",
                        "references/data/command_dialog.md", "references/forms.md", "references/forms/input.md",
                        "references/blocks.md", "references/deciding.md"], files.keys
          assert_equal ["- badge (`poetry_badge`): variant: default|success",
                        "- card (`poetry_card`): variant: default|success",
                        "- command_dialog (`poetry_command_dialog`): variant: default|success"],
                       files.fetch("references/data.md").lines(chomp: true).last(3)
          assert files.fetch("references/data/command_dialog.md")
                      .start_with?("# command_dialog - poetry data components\n")
        end
      end

      # An index line says what a component is for (its description, or its
      # style surface when it has none) and what a call must give it.
      def test_an_index_line_names_the_helper_the_description_and_what_a_call_must_give
        described = BADGE_ENTRY.merge("description" => "A small status label.")
        needy = BADGE_ENTRY.merge(
          "description" => "A field.",
          "styles" => [{ "name" => "size", "type" => "symbol", "required" => true, "default" => "md" },
                       { "name" => "tone", "type" => "symbol", "required" => true }],
          "options" => [{ "name" => "name", "type" => "string", "required" => true },
                        { "name" => "id", "type" => "string" },
                        { "name" => "kind", "type" => "string", "required" => true, "default" => nil }],
          "requires_content" => "the label", "required_slots" => { "trigger" => "the opener", "item" => "a row" },
          "requires_any" => [{ "content" => true, "slots" => %w[leading], "options" => %w[loading],
                               "hint" => "a face" }]
        )
        plain = BADGE_ENTRY.merge("styles" => [])
        registry = FakeRegistry.new(blocks: nil, source_root: Pathname("."),
                                    entries: { "poetry/ui/badge" => described, "poetry/ui/field" => needy,
                                               "poetry/ui/plain" => plain })
        lines = SkillText.new(registry: registry, families: {}).index_lines

        assert_equal ["- badge (`poetry_badge`): A small status label.",
                      "- field (`poetry_field`): A field. [requires: `tone:`; `name:`; a content block; " \
                      "`with_trigger`; `with_item`; one of a content block / with_leading / loading: (a face)]",
                      "- plain (`poetry_plain`): no style attributes"], lines
        assert_equal [lines.last], SkillText.new(registry: registry, families: {}).index_lines(["poetry/ui/plain"])
      end

      def test_member_sections_pairs_each_name_with_its_section
        with_registry do |registry|
          text = skill(registry)

          assert_equal({ "badge" => text.sections(["poetry/ui/badge"]) }, text.member_sections)
          assert_equal({ "badge" => text.sections }, text.member_sections(["poetry/ui/badge"]))
          assert_empty text.member_sections([])
          assert_equal "", text.sections([])
        end
      end

      def test_the_form_builder_section_gets_a_file_in_the_builder_family_and_a_line_in_its_index
        with_registry do |registry|
          builder = FakeBuilderRegistry.new(
            entries: registry.entries, blocks: registry.blocks, source_root: registry.source_root,
            form_builder: { "rules" => ["Model-bound forms use the builder."],
                            "methods" => { "input" => "the inferred entrypoint" },
                            "input_types" => %w[boolean switch] }
          )
          files = SkillText.new(registry: builder, families: { "forms" => %w[badge], "data" => %w[badge] }).files
          forms = files.fetch("references/forms/form_builder.md")

          assert forms.start_with?("# form_builder - poetry forms components\n\nContracts generated from the registry.")
          assert_includes forms, "content is the block.\n\n## Form builder (model-bound forms)\n"
          assert_includes forms, "- RULE: Model-bound forms use the builder."
          assert_includes forms, "- `input` - the inferred entrypoint"
          assert forms.end_with?("`f.input` `as:` values: boolean, switch\n")
          assert_equal "- form_builder: the form builder's rules for a model-bound form " \
                       "(`form_with(model:, builder:)`), its methods and the `f.input` `as:` values - " \
                       "read it before writing one\n", files.fetch("references/forms.md").lines.last
          assert_includes files.fetch("SKILL.md"),
                          "- **forms** (`references/forms.md`): badge, form_builder (the form builder's rules)\n"
          assert_includes files.fetch("SKILL.md"), "- **data** (`references/data.md`): badge\n"
          assert_equal %w[references/data.md references/data/badge.md], files.keys.grep(%r{references/data}),
                       "only the builder family carries it"
          refute_includes files.fetch("references/data.md"), "form_builder"
          refute_includes files.fetch("references/forms/badge.md"), "## Form builder", "its own file, and no other"
        end
      end

      # A registry without the section, or with an empty one, adds no file,
      # no line and no name; another family named as the builder's takes it.
      def test_the_form_builder_file_needs_a_section_and_follows_the_builder_family
        with_registry do |registry|
          with = lambda do |section|
            FakeBuilderRegistry.new(entries: registry.entries, blocks: registry.blocks,
                                    source_root: registry.source_root, form_builder: section)
          end
          families = { "forms" => %w[badge], "data" => %w[badge] }
          [registry, with.call({}), with.call(nil)].each do |bare|
            files = SkillText.new(registry: bare, families: families).files

            refute files.key?("references/forms/form_builder.md")
            assert_equal "- badge (`poetry_badge`): variant: default|success\n",
                         files.fetch("references/forms.md").lines.last
            assert_includes files.fetch("SKILL.md"), "- **forms** (`references/forms.md`): badge\n"
          end
          moved = SkillText.new(registry: with.call({ "rules" => ["Use the builder."] }), families: families,
                                builder_family: "data").files

          assert_equal "# form_builder - poetry data components\n\n#{SkillText::OPENING}\n\n" \
                       "## Form builder (model-bound forms)\n\n" \
                       "Inside `form_with(model:, builder:)` forms the builder derives label, hint, error, " \
                       "and aria from the model; these `RULE` lines bind there.\n\n- RULE: Use the builder.\n",
                       moved.fetch("references/data/form_builder.md")
          refute moved.key?("references/forms/form_builder.md")
        end
      end

      # A family another registry lends never carries the form builder's
      # rules, whatever it is named and whatever that registry holds.
      def test_a_lent_family_carries_no_form_builder_file
        with_registry do |registry|
          charts = FakeBuilderRegistry.new(entries: { "poetry/charts/area_chart" => BADGE_ENTRY }, blocks: nil,
                                           source_root: Pathname("."), form_builder: { "rules" => ["A rule."] })
          main = FakeBuilderRegistry.new(entries: registry.entries, blocks: nil, source_root: registry.source_root,
                                         form_builder: { "rules" => ["A rule."] })
          files = SkillText.new(registry: main, families: { "data" => %w[badge] }, charts_registry: charts,
                                builder_family: "charts").files

          assert_equal %w[references/charts.md references/charts/area_chart.md], files.keys.grep(/charts/)
          assert_equal "- area_chart (`poetry_area_chart`): variant: default|success\n",
                       files.fetch("references/charts.md").lines.last
        end
      end

      def test_the_blocks_index_lists_a_line_a_block_and_says_where_a_source_is
        with_registry do |registry|
          index = skill(registry).files.fetch("references/blocks.md")

          assert index.start_with?("# poetry blocks - vetted composed screens\n\nBlocks are the DEFAULT starting point")
          assert_includes index, "`compose` tool routes a brief"
          assert_includes index, "this file lists the same catalog,\none line a block, and " \
                                 "`references/blocks/<name>.md` holds a block\nwith its full source."
          assert index.end_with?("The sample content is meant to be replaced.\n\n" \
                                 "- data-index: Data index - A records screen. [composes: badge]\n")
          refute_includes index, "poetry_badge", "the source is in the block's own file"
        end
      end

      def test_a_block_file_is_the_block_in_full_without_the_metadata_header
        with_registry do |registry|
          assert_equal <<~MD, skill(registry).files.fetch("references/blocks/data-index.md")
            # Data index (`data-index`)
            A records screen.
            Composes: badge.
            In an app: `bin/rails g poetry:block data-index` copies this into app/views/blocks/.

            Source (adapt freely - the sample content is meant to be replaced):

            <section><%= poetry_badge { "Fulfilled" } %></section>
          MD
        end
      end

      # A registry with no blocks, or an empty catalog of them, still has the
      # index the menu and the decision tree point at, and no block file.
      def test_a_registry_without_blocks_keeps_the_index_and_writes_no_block_file
        [nil, {}].each do |blocks|
          registry = FakeRegistry.new(entries: { "poetry/ui/badge" => BADGE_ENTRY }, blocks: blocks,
                                      source_root: Pathname("."))
          files = skill(registry).files

          assert_equal ["SKILL.md", "references/data.md", "references/data/badge.md", "references/blocks.md",
                        "references/deciding.md"], files.keys
          assert files.fetch("references/blocks.md").end_with?("meant to be replaced.\n\n\n")
          assert_includes files.fetch("SKILL.md"), "- **blocks** (`references/blocks.md`): \n"
        end
      end

      def test_charts_files_appear_only_with_a_charts_registry
        with_registry do |registry|
          charts = FakeRegistry.new(entries: { "poetry/charts/area_chart" => BADGE_ENTRY },
                                    blocks: nil, source_root: Pathname("."))
          files = skill(registry, charts_registry: charts).files
          member = files.fetch("references/charts/area_chart.md")

          assert member.start_with?("# area_chart - poetry chart components\n\n" \
                                    "Contracts generated from the charts registry. Chart data is\n")
          assert_includes member, "one positional argument.\n\n## area_chart (`poetry_area_chart`)\n"
          assert files.fetch("references/charts.md").start_with?("# poetry chart components\n\nContracts generated")
          assert_includes files.fetch("references/charts.md"), "is `references/charts/<name>.md`.\n\n" \
                                                               "- area_chart (`poetry_area_chart`): "
          assert_includes files.fetch("SKILL.md"), "(1 component + 1 chart component + 1 block)"
          assert_includes files.fetch("SKILL.md"), "- **charts** (`references/charts.md`): area_chart"
          assert_empty skill(registry).files.keys.grep(%r{\Areferences/charts})
        end
      end

      def test_motion_files_appear_only_with_a_motion_registry
        with_registry do |registry|
          motion = FakeRegistry.new(entries: { "poetry/motion/marquee" => BADGE_ENTRY },
                                    blocks: nil, source_root: Pathname("."))
          files = skill(registry, motion_registry: motion).files
          member = files.fetch("references/motion/marquee.md")

          assert member.start_with?("# marquee - poetry motion effects\n\nContracts generated from the poetry-motion")
          assert_includes member, "not an effect.\n\n## marquee (`poetry_marquee`)\n"
          assert_includes member, "finished state on the server"
          assert_includes files.fetch("references/motion.md"), "finished state on the server"
          assert_includes files.fetch("references/motion.md"), "- marquee (`poetry_marquee`): "
          assert_includes files.fetch("SKILL.md"), "(1 component + 1 motion effect + 1 block)"
          assert_includes files.fetch("SKILL.md"), "**motion** (`references/motion.md`): marquee"
          assert_empty skill(registry).files.keys.grep(%r{\Areferences/motion})
        end
      end

      def test_islands_files_appear_only_with_an_island_registry
        with_registry do |registry|
          island = FakeRegistry.new(entries: { "poetry/island/island" => BADGE_ENTRY },
                                    blocks: nil, source_root: Pathname("."))
          files = skill(registry, island_registry: island).files
          member = files.fetch("references/islands/island.md")

          assert member.start_with?("# island - poetry islands\n\nContracts generated from the poetry-island registry.")
          assert_includes member, "Reach for it last.\n\n## island (`poetry_island`)\n"
          assert_includes member, "declared exception"
          assert_includes member, "returns { unmount, update?, ready? }"
          assert_includes files.fetch("references/islands.md"), "declared exception"
          assert_includes files.fetch("references/islands.md"), "- island (`poetry_island`): "
          assert_includes files.fetch("SKILL.md"), "(1 component + 1 island component + 1 block)"
          assert_includes files.fetch("SKILL.md"), "**islands** (`references/islands.md`): island"
          assert_empty skill(registry).files.keys.grep(%r{\Areferences/islands})
        end
      end

      # Every line of an index names a file the map holds, and every file of
      # a folder has its line: the path rule can be followed from either end.
      def test_every_index_line_names_a_file_and_every_file_has_its_line
        with_registry do |registry|
          builder = FakeBuilderRegistry.new(entries: registry.entries, blocks: registry.blocks,
                                            source_root: registry.source_root, form_builder: { "rules" => ["A rule."] })
          files = SkillText.new(registry: builder, families: { "forms" => %w[badge] },
                                charts_registry: lend("poetry/charts/area_chart"),
                                host_registry: lend("demo/badge")).files
          indexes = files.keys.grep(%r{\Areferences/[a-z]+\.md\z}) - ["references/deciding.md"]

          assert_equal %w[references/forms.md references/blocks.md references/charts.md references/app.md], indexes
          indexes.each do |index|
            folder = index.delete_suffix(".md")
            named = files.fetch(index).lines.grep(/\A- /).map { |line| "#{folder}/#{line[/\A- ([a-z0-9_-]+)/, 1]}.md" }

            assert_equal files.keys.select { |path| path.start_with?("#{folder}/") }, named
          end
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
    end
  end
end
