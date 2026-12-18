# frozen_string_literal: true

require "test_helper"
require_relative "../../../eval/layout"

module Poetry
  module Ui
    # The layout run's two halves (eval/layout.md): the earlier layout of
    # the usage skill rebuilt from the files written today, and the reading
    # of a unit, of a layout's units and of the predictions.
    class EvalLayoutTest < Minitest::Test
      Layout = Poetry::Eval::Layout

      OPENING = "Contracts generated from the registry. `RULE` lines are constraints."
      SOURCE = "Source (adapt freely - the sample content is meant to be replaced):"
      # A usage skill of two of the gem's families, one lent family and one
      # block, in the shape Poetry::Core::SkillText writes one.
      TODAY = {
        "SKILL.md" => <<~MD,
          # poetry
          - FIRST MOVE: with no `bin/poetry` in the app, open
            `references/blocks.md`, the list of blocks (a block's source is
            `references/blocks/<name>.md`), and run
            `bin/rails g poetry:block --list`. Composing a screen from
            scratch when a block matched is the known losing path.

          Every component has a file of its own that holds its full contract
          (options, variants, slots, parts, wiring, RULE lines), at
          `references/<family>/<name>.md` (button: `references/forms/button.md`).
          The lines below give each family and its names. Open the files of
          the components you are composing with, and only those. A family's
          own file is an index, one line a component, for choosing among
          them. A block's file holds its source.

          - **forms** (`references/forms.md`): button, input, form_builder (the form builder's rules)
          - **data** (`references/data.md`): badge
        MD
        "references/forms.md" => "# poetry forms components\n\n#{OPENING}\n\n- button (`poetry_button`): A button.\n",
        "references/forms/button.md" =>
          "# button - poetry forms components\n\n#{OPENING}\n\n## button (`poetry_button`)\n\nA button.\n",
        "references/forms/input.md" =>
          "# input - poetry forms components\n\n#{OPENING}\n\n## input (`poetry_input`)\n\nAn input.\n\n- RULE: one\n",
        "references/forms/form_builder.md" =>
          "# form_builder - poetry forms components\n\n#{OPENING}\n\n" \
          "## Form builder (model-bound forms)\n\n- RULE: bind\n",
        "references/data.md" => "# poetry data components\n\n#{OPENING}\n\n- badge (`poetry_badge`): A badge.\n",
        "references/data/badge.md" =>
          "# badge - poetry data components\n\n#{OPENING}\n\n## badge (`poetry_badge`)\n\nA badge.\n",
        "references/blocks.md" => "# poetry blocks\n\n- pricing: Pricing - Three plans. [composes: card, button]\n",
        "references/blocks/pricing.md" =>
          "# Pricing (`pricing`)\nThree plans.\nComposes: card, button.\n" \
          "In an app: `bin/rails g poetry:block pricing` copies this into app/views/blocks/.\n\n" \
          "#{SOURCE}\n\n<section>\n  <%= poetry_card { \"Team\" } %>\n</section>\n",
        "references/deciding.md" => "# Which component\n",
        "references/charts.md" =>
          "# poetry chart components\n\nCharts open.\n\n- bar_chart (`poetry_bar_chart`): Bars.\n",
        "references/charts/bar_chart.md" =>
          "# bar_chart - poetry chart components\n\nCharts open.\n\n## bar_chart (`poetry_bar_chart`)\n\nBars.\n"
      }.freeze

      def earlier(files = TODAY) = Layout.families(files, families: %w[forms data])

      # --- the earlier layout, rebuilt ----------------------------------

      def test_the_earlier_layout_is_a_file_a_family_in_the_order_the_files_are_written
        assert_equal %w[SKILL.md references/forms.md references/data.md references/blocks.md references/deciding.md
                        references/charts.md], earlier.keys
        assert_equal "# Which component\n", earlier.fetch("references/deciding.md"), "a file with no folder is kept"
      end

      def test_a_familys_file_is_its_opening_words_once_then_every_section_and_the_builders_rules_last
        assert_equal "# poetry forms components\n\n#{OPENING}\n\n## button (`poetry_button`)\n\nA button.\n\n" \
                     "## input (`poetry_input`)\n\nAn input.\n\n- RULE: one\n\n" \
                     "## Form builder (model-bound forms)\n\n- RULE: bind\n",
                     earlier.fetch("references/forms.md")
      end

      # The gem's own families ended with the line the builder's rules
      # would take, and a family lent by another registry did not.
      def test_a_family_of_the_gems_without_the_builder_and_a_lent_family_end_as_they_did
        assert_equal "# poetry data components\n\n#{OPENING}\n\n## badge (`poetry_badge`)\n\nA badge.\n\n\n",
                     earlier.fetch("references/data.md")
        assert_equal "# poetry chart components\n\nCharts open.\n\n## bar_chart (`poetry_bar_chart`)\n\nBars.\n\n",
                     earlier.fetch("references/charts.md")
      end

      def test_the_blocks_file_is_the_paragraph_then_every_block_with_its_source
        assert_equal "#{Layout::BLOCKS}\n## Block: Pricing (`pricing`)\n\nThree plans.\n" \
                     "Composes: card, button. Generate: `bin/rails g poetry:block pricing`.\n#{SOURCE}\n\n" \
                     "<section>\n  <%= poetry_card { \"Team\" } %>\n</section>\n\n",
                     earlier.fetch("references/blocks.md")
        assert Layout::BLOCKS.start_with?("# poetry blocks - vetted composed screens\n\nBlocks are the DEFAULT")
        assert Layout::BLOCKS.end_with?("blank. The sample content is meant to be replaced.\n")
      end

      def test_two_blocks_are_a_blank_line_apart_and_no_block_leaves_the_paragraph
        second = TODAY.fetch("references/blocks/pricing.md").gsub("Pricing", "Plans").gsub("pricing", "plans")
        laid = earlier(TODAY.merge("references/blocks/plans.md" => second)).fetch("references/blocks.md")

        assert_includes laid, "</section>\n\n## Block: Plans (`plans`)\n\nThree plans.\n"
        assert laid.end_with?("</section>\n\n")
        assert_equal "#{Layout::BLOCKS}\n", Layout.blocks_file({})
      end

      def test_the_menu_takes_back_the_three_passages_of_the_earlier_layout
        menu = earlier.fetch("SKILL.md")

        assert_equal <<~MD, menu
          # poetry
          - FIRST MOVE: with no `bin/poetry` in the app, open
            `references/blocks.md` and `bin/rails g poetry:block --list`.
            Composing a screen from scratch when a block matched is the
            known losing path.

          Load the reference for the family you are composing in - each file
          carries the full contracts (options, variants, slots, wiring, RULE
          lines) for its components:

          - **forms** (`references/forms.md`): button, input
          - **data** (`references/data.md`): badge
        MD
      end

      def test_a_text_that_has_moved_on_stops_the_build_of_the_earlier_layout
        menu = TODAY.fetch("SKILL.md")
        moved = { "the fallback" => menu.sub("the list of blocks", "every block"),
                  "the paragraph" => menu.sub("Every component has a file of its own", "Each component has a file"),
                  "the builder's name" => menu.sub("form_builder (the form builder's rules)", "form_builder") }
        moved.each do |what, text|
          error = assert_raises(Layout::Error, what) { earlier(TODAY.merge("SKILL.md" => text)) }

          assert_includes error.message, "bring Layout::MENU up to date"
        end
        member = assert_raises(Layout::Error) { earlier(TODAY.merge("references/data/badge.md" => "## badge\n")) }
        block = assert_raises(Layout::Error) { earlier(TODAY.merge("references/blocks/pricing.md" => "# Pricing\n")) }

        assert_includes member.message, "references/data/badge.md does not open with its family's words"
        assert_includes block.message, "references/blocks/pricing.md is not a block's file"
      end

      # The skill as the registry writes it today: the rebuilt layout holds
      # every contract and every block's source once, in its family's file.
      def test_the_real_skill_loses_no_contract_between_the_layouts
        today = Poetry::Ui.skill_files
        laid = Layout.families(today)
        text = Poetry::Core::SkillText.new(registry: Poetry::Ui.registry, families: SKILL_FAMILIES)

        assert_equal today.keys.grep_v(Layout::MEMBER), laid.keys
        SKILL_FAMILIES.each do |family, members|
          paths = Poetry::Ui.registry.entries.keys.select { |path| members.include?(path.split("/").drop(2).join("_")) }

          assert_equal members.size, paths.size
          paths.each do |path|
            holders = laid.select { |_file, content| content.include?(text.sections([path])) }.keys

            assert_equal ["references/#{family}.md"], holders, path
          end
        end
        Poetry::Ui.registry.blocks.each_key do |name|
          source = today.fetch("references/blocks/#{name}.md").split("#{SOURCE}\n\n", 2).last

          assert_includes laid.fetch("references/blocks.md"), "#{SOURCE}\n\n#{source}"
        end
        refute_includes laid.fetch("SKILL.md"), "references/<family>/<name>.md"
        assert_includes laid.fetch("SKILL.md"), "Load the reference for the family you are composing in"
        assert_includes laid.fetch("references/forms.md"), "## Form builder (model-bound forms)"
      end

      # --- the reading ----------------------------------------------------

      def entry(**changes)
        { "cost_usd" => 0.5, "num_turns" => 12, "duration_s" => 80.0, "artifact" => true,
          "reading" => { "family" => 1000, "command_line" => 200, "all" => 1500 },
          "tools" => { "Read" => 4, "Grep" => 2, "Glob" => 1 },
          "trace" => ["Read: .claude/skills/poetry/SKILL.md", "Read: .claude/skills/poetry/references/data.md",
                      "Read: .claude/skills/poetry/references/data/badge.md",
                      "Read: .claude/skills/poetry/references/data/badge.md",
                      "Read: .claude/skills/poetry/references/blocks/action-bar.md",
                      "Read: .claude/skills/poetry-design/references/compose.md",
                      "Bash: bin/poetry show badge stat", "Bash: ./bin/poetry guide poetry --file references/data.md",
                      "Bash: bin/poetry search zzz [error: This command requires approval]",
                      "Write: app/views/eval/x.html.erb",
                      "Bash: bin/poetry check app/views/eval/x.html.erb"] }.merge(changes.transform_keys(&:to_s))
      end

      def test_a_unit_is_read_for_the_reference_files_it_opened_and_what_it_ran
        unit = Layout.unit(entry, findings: { "errors" => 1, "warnings" => 2, "design" => 3 })

        assert_equal %w[blocks/action-bar data data/badge], unit["reference_files"]
        assert_equal [4, 3], unit.values_at("reference_reads", "searches")
        assert_equal({ "show" => 1, "search" => 0, "guide" => 1, "start" => 0, "check" => 1 }, unit["commands"])
        assert_equal [1000, 200, 1500], unit.values_at("read_references", "read_command_line", "read_all")
        assert_equal [0.5, 12, 80.0], unit.values_at("cost_usd", "turns", "duration_s")
        assert_equal [1, 2, 3, true, nil], unit.values_at("errors_left", "warnings_left", "design_left", "artifact",
                                                          "error")
      end

      def test_a_unit_with_no_page_no_trace_and_no_tally_is_read_as_empty
        unit = Layout.unit({ "error" => "boom", "artifact" => false })

        assert_equal [[], 0, 0, nil, nil, false, "boom"],
                     unit.values_at("reference_files", "reference_reads", "searches", "read_references",
                                    "errors_left", "artifact", "error")
        assert_equal 0, Layout.unit(entry(tools: { "Read" => 2 }))["searches"]
        assert_equal 1, Layout.unit(entry(tools: { "Glob" => 1 }))["searches"]
      end

      def test_a_layout_is_pooled_over_the_units_that_ran
        unit = Layout.unit(entry, findings: { "errors" => 1, "warnings" => 2, "design" => 3 })
        quiet = Layout.unit(entry(cost_usd: 0.7, num_turns: 20, duration_s: 100.0, trace: [], tools: {},
                                  reading: { "family" => 0, "command_line" => 0, "all" => 500 }),
                            findings: { "errors" => 0, "warnings" => 0, "design" => 0 })
        blank = Layout.unit(entry(cost_usd: 0.9, num_turns: 30, artifact: false))
        pooled = Layout.pool([unit, quiet, blank, Layout.unit({ "error" => "boom" })])

        assert_equal [4, 1, 2.1, 0.7], pooled.values_at("units", "errored", "cost_usd", "mean_cost_usd")
        assert_equal [20, 80.0], pooled.values_at("median_turns", "median_duration_s")
        assert_equal [667, 133, 1167], pooled.values_at("mean_read_references", "mean_read_command_line",
                                                        "mean_read_all")
        assert_equal [3, 1, 2], pooled.values_at("median_reference_files", "opened_no_reference_file", "searched")
        assert_equal({ "show" => 2, "search" => 0, "guide" => 2, "start" => 0, "check" => 2 }, pooled["ran"])
        assert_equal [1, 1, 2, 3, 1], pooled.values_at("pages_with_errors", "errors_left", "warnings_left",
                                                       "design_left", "no_page")
      end

      def test_no_unit_pools_to_nothing_and_an_even_count_takes_the_middle_pair
        empty = Layout.pool([])

        assert_equal [0, 0, 0.0, nil, nil, nil, 0], empty.values_at("units", "errored", "cost_usd", "mean_cost_usd",
                                                                    "median_turns", "mean_read_references",
                                                                    "pages_with_errors")
        assert_in_delta 2.5, Layout.median([4, 1, 2, 3])
        assert_equal 2, Layout.median([3, 1, 2])
        assert_in_delta 2.0, Layout.mean([1, 2, 3])
      end

      # One unit a layout: cost, reference characters, pages with an error,
      # the check's warnings, the design check's, turns.
      def pooled_unit((cost, references, errors, warnings, design, turns))
        { "cost_usd" => cost, "turns" => turns, "duration_s" => 60.0, "read_references" => references,
          "read_command_line" => 0, "read_all" => references, "reference_files" => [], "reference_reads" => 0,
          "searches" => 0, "commands" => {}, "errors_left" => errors, "warnings_left" => warnings,
          "design_left" => design, "artifact" => true }
      end

      def predictions(earlier, cut)
        Layout.result("families" => [pooled_unit(earlier)], "files" => [pooled_unit(cut)])
      end

      def test_the_predictions_are_the_protocols_five_and_each_holds_at_its_line
        result = predictions([1.0, 100_000, 0, 4, 4, 20], [0.9, 50_000, 0, 6, 6, 23])

        assert_equal %w[p1_half_the_reference_characters_read p2_a_unit_costs_a_tenth_less
                        p3_no_more_pages_with_errors p4_no_more_warnings_left p5_no_more_turns],
                     result.fetch("predictions").keys
        assert_equal [true, true, true, true, true], result.fetch("predictions").values
        assert_equal "layout-v1", result["schema"]
        assert_equal %w[families files], result.fetch("layouts").keys
        assert_equal([1, 1], result.fetch("layouts").values.map { |layout| layout["units"] })
        assert result["ship"]
      end

      def test_each_prediction_fails_just_past_its_line
        base = [1.0, 100_000, 0, 4, 4, 20]
        past = { "p1_half_the_reference_characters_read" => [0.9, 50_001, 0, 6, 6, 23],
                 "p2_a_unit_costs_a_tenth_less" => [0.901, 50_000, 0, 6, 6, 23],
                 "p4_no_more_warnings_left" => [0.9, 50_000, 0, 6, 7, 23],
                 "p5_no_more_turns" => [0.9, 50_000, 0, 6, 6, 24] }
        past.each do |name, cut|
          failed = predictions(base, cut).fetch("predictions").reject { |_prediction, held| held }.keys

          assert_equal [name], failed
        end
        three = Layout.result("families" => [pooled_unit(base)],
                              "files" => Array.new(3) { pooled_unit([0.9, 50_000, 1, 2, 2, 23]) })
        two = Layout.result("families" => [pooled_unit(base)],
                            "files" => Array.new(2) { pooled_unit([0.9, 50_000, 1, 3, 3, 23]) })

        refute three.dig("predictions", "p3_no_more_pages_with_errors"), "three pages where the margin is two"
        assert two.dig("predictions", "p3_no_more_pages_with_errors")
      end

      # The rule: P3, P4 and P5 hold and a unit does not cost more. P1 and
      # P2 say what the layout saved, and neither stops it shipping.
      def test_the_rule_for_shipping_reads_three_predictions_and_the_cost
        base = [1.0, 100_000, 0, 4, 4, 20]

        assert predictions(base, [1.0, 100_000, 0, 4, 4, 20])["ship"], "no saving, no harm: the rule is met"
        refute predictions(base, [1.001, 50_000, 0, 4, 4, 20])["ship"], "a unit costs more"
        refute predictions(base, [0.5, 50_000, 0, 6, 7, 20])["ship"], "more warnings left"
        refute predictions(base, [0.5, 50_000, 0, 4, 4, 24])["ship"], "more turns"
        refute Layout.result("families" => [pooled_unit(base)],
                             "files" => Array.new(3) { pooled_unit([0.5, 50_000, 1, 0, 0, 20]) })["ship"],
               "more pages with an error"
      end

      def test_a_layout_with_no_unit_leaves_its_predictions_and_the_rule_unanswered
        result = Layout.result("families" => [pooled_unit([1.0, 100_000, 0, 4, 4, 20])])

        assert_equal [nil, nil, true, true, nil], result.fetch("predictions").values
        assert_nil result["ship"]
        assert_nil Layout.result({})["ship"]
      end

      def test_the_trials_alternate_and_a_hosts_folder_says_nothing_of_its_layout
        assert_equal %w[families-1 files-1 families-2 files-2 families-3 files-3], Layout::TRIALS
        assert_equal Layout::LAYOUTS, Layout::HOSTS.keys
        Layout::HOSTS.each_value { |folder| refute_match(/famil|file|layout|index/, folder) }
        assert_operator Layout::ONE_TRIAL * Layout::TRIALS.size, :<=, Layout::CAP
      end
    end
  end
end
