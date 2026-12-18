# frozen_string_literal: true

require "test_helper"
require "poetry/agent/cli"

module Poetry
  module Agent
    module MCP
      # The search `bin/poetry search` answers with: one ranked list over
      # what the bundle's server names. Held here: every result's line is
      # one the command line runs, the everyday words name things the
      # registry has, and the same words always give the same list.
      class SearchTest < Minitest::Test
        def search = Poetry::Agent::CLI.server.search

        def names(query, **) = search.find(query, **).map(&:name)

        # The names the bundle's server lists, components and blocks.
        def listed
          cli = Poetry::Agent::CLI
          cli.ask("list_components", {}).lines.filter_map { |line| line[/\A- ([a-z0-9_]+)/, 1] } +
            cli.ask("list_blocks", {}).lines.filter_map { |line| line[/\A- ([a-z0-9-]+):/, 1] }
        end

        def test_a_name_asked_for_by_name_comes_first
          assert_equal "button", names("button").first
          assert_equal "date_picker", names("date picker").first
          assert_equal "pricing", names("pricing").first
        end

        def test_an_everyday_word_finds_the_name_it_goes_by_here
          assert_equal "alert_dialog", names("modal confirm delete").first
          assert_equal "toast", names("snackbar").first
          assert_equal "stat", names("kpi").first
          assert_includes names("navbar").first(2), "navigation_menu"
        end

        def test_every_everyday_word_names_a_component_or_a_block_the_registry_has
          known = listed
          Search::ALSO.each do |word, meant|
            assert_empty meant - known, "#{word.inspect} names something the registry does not have"
            assert_equal word, word.downcase
          end
        end

        def test_a_slip_of_the_hand_is_read_as_the_name_nearest_it
          assert_equal({ "buton" => "button" }, search.reading("buton"))
          assert_equal "button", names("buton").first
          assert_equal "accordion", names("acordion").first
        end

        # A word that only looks like a part of a name is not rewritten into one.
        def test_a_word_that_is_no_slip_is_left_as_written
          assert_equal({ "uptime" => "uptime" }, search.reading("uptime"))
          assert_equal({ "button" => "button", "audit" => "audit" }, search.reading("button audit"))
        end

        def test_every_result_carries_a_line_the_command_line_runs
          commands = Poetry::Core::CLI.commands
          %w[modal pricing trash forms screen button].flat_map { |query| search.find(query) }.each do |result|
            words = result.run.split

            assert_equal "bin/poetry", words.first, result.run
            assert commands.key?(words[1]), "#{result.run} names no command"
            assert_includes Search::KINDS, result.kind
          end
        end

        def test_a_component_is_read_by_show_and_a_block_by_show_block
          found = search.find("pricing button").to_h { |result| [result.name, result.run] }

          assert_equal "bin/poetry show button", found.fetch("button")
          assert_equal "bin/poetry show pricing --block", found.fetch("pricing")
        end

        # A file of the guidance says how long it is before anyone reads it.
        def test_a_guide_says_how_long_it_is
          guide = search.find("forms", kind: "guide").first

          assert_equal "poetry/references/forms.md", guide.name
          assert_equal "bin/poetry guide poetry --file references/forms.md", guide.run
          assert_match(/\(\d{1,3}(,\d{3})+ characters\)\z/, guide.summary)
        end

        # A component is found as the component: neither its family's
        # index nor its own file in the usage skill is a second result.
        def test_a_component_does_not_bring_its_familys_file_or_its_own_with_it
          refute_includes names("accordion"), "poetry/references/data.md"
          refute_includes names("accordion"), "poetry/references/data/accordion.md"
          assert_equal %w[button], names("button").grep(%r{(\A|/)button(\.md)?\z})
          assert_equal %w[pricing], names("pricing").grep(%r{(\A|/)pricing(\.md)?\z})
          assert_empty search.find("button", kind: "guide").map(&:name).grep(%r{references/[a-z]+/})
        end

        # A file an index names holds one component or one block, which is
        # found as what it is: the file is passed over and the index beside
        # its folder is read. The form builder's rules are no component's,
        # so their file is read, and so is a file in a folder with no index.
        def test_a_file_an_index_names_is_passed_over_and_the_index_is_read
          search = catalog(guides: { "poetry" => {
                             "SKILL.md" => "# Start\n",
                             "references/forms.md" => "# Fields\n",
                             "references/forms/button.md" => "# button - Fields\n## Sizing\n",
                             "references/forms/form_builder.md" => "# form_builder - Fields\n## Bound forms\n",
                             "references/notes/button.md" => "# Ours\n"
                           } })
          guides = ->(query) { search.find(query, kind: "guide").map(&:name) }

          assert_equal ["poetry/references/notes/button.md"], guides.call("button")
          assert_empty guides.call("sizing")
          assert_equal ["poetry/references/forms/form_builder.md"], guides.call("bound")
          assert_includes guides.call("fields"), "poetry/references/forms.md"
          refute_includes guides.call("fields"), "poetry/references/forms/button.md"
        end

        # A heading that names a helper is a component's own section, and
        # the component is the result: its words find no guide. A heading
        # in plain words does. The family files held this until they
        # became indexes; a file of another shape still may.
        def test_a_heading_that_names_a_helper_is_not_what_a_guide_is_found_by
          search = catalog(guides: { "poetry" => {
                             "references/notes.md" => "# Notes\n## zebra (`poetry_zebra`)\n## Quagga rules\n"
                           } })
          guides = ->(query) { search.find(query, kind: "guide").map(&:name) }

          assert_equal ["poetry/references/notes.md"], guides.call("quagga")
          assert_empty guides.call("zebra")
        end

        def test_the_icons_are_one_result_after_everything_else
          found = search.find("delete")
          icons = found.select { |result| result.kind == "icon" }

          assert_equal 1, icons.size
          assert_equal found.last, icons.first
          assert_equal "bin/poetry icons delete", icons.first.run
          assert_includes icons.first.summary, "poetry_icon(name: :"
        end

        def test_one_kind_alone
          assert_equal ["component"], search.find("button", kind: "component").map(&:kind).uniq
          assert_equal ["block"], search.find("pricing", kind: "block").map(&:kind).uniq
        end

        def test_the_same_words_give_the_same_list
          first = search.find("status badge table").map(&:to_h)

          ordered = first.sort_by { |result| [-result["score"], Search::KINDS.index(result["kind"]), result["name"]] }

          assert_equal first, search.find("status badge table").map(&:to_h)
          assert_equal ordered, first
        end

        def test_words_that_mean_nothing_find_nothing
          assert_empty search.find("zzzqq")
          assert_empty search.find("the and for")
          assert_empty search.find("")
        end

        def test_a_name_that_is_none_is_offered_the_names_it_may_mean
          assert_equal %w[alert_dialog dialog sheet], search.named("modal").map(&:name)
          assert_equal "button", search.named("buton").first.name
          assert_empty search.named("zzzqq")
          search.named("buton").each { |result| assert_includes result.name, "button" }
        end

        # --- a catalog of its own ---
        #
        # The bundle's names do not happen to decide every case of the
        # ranking and the reading. These searches run over a few made-up
        # names, where each test holds one case.

        def test_words_that_mean_nothing_find_no_icon_either_and_the_icons_are_named_best_first
          anything = Object.new
          def anything.find(_query, limit:) = [{ name: :trash }, { name: :"trash-2" }].first(limit)
          search = catalog(components: { "button" => "A button" }, icons: anything)

          assert_empty search.find("the and for")
          assert_equal ["trash", "trash, trash-2 - poetry_icon(name: :trash)"],
                       search.find("zzzqq").last.to_h.values_at("name", "summary")
        end

        def test_a_query_is_read_in_lower_case
          assert_equal "button", catalog(components: { "button" => "A button" }).find("BUTTON").first.name
        end

        def test_a_trailing_s_is_dropped_past_three_letters_from_the_words_and_from_the_names
          search = catalog(components: { "sms" => "A text", "tabs" => "Panels" })

          assert_equal({ "sms" => "sms", "tab" => "tab" }, search.reading("sms tabs"))
          assert_equal([["tabs", 8]], search.find("tabs").map { |result| [result.name, result.score] })
        end

        def test_a_recipe_is_found_by_what_is_written_about_it
          recipe = { "name" => "checkout-flow", "title" => "Paying for an order", "description" => "Cart to receipt" }
          found = catalog(recipes: [recipe]).find("paying")

          assert_equal([["recipe", "checkout-flow", "bin/poetry list recipes", 1]],
                       found.map { |result| result.to_h.values_at("kind", "name", "run", "score") })
        end

        def test_a_block_is_found_by_a_keyword_however_it_is_written
          block = { "title" => "Three columns", "description" => "Side by side", "keywords" => ["Members"] }
          found = catalog(blocks: { "team-grid" => block }).find("members")

          assert_equal([["team-grid", 3]], found.map { |result| [result.name, result.score] })
        end

        # A file of the guidance is found by its name before its title and
        # headings; the title is its first heading of the first level, and
        # the skill's own file is read with no --file.
        def test_a_guide_is_found_by_its_files_name_before_its_title_and_headings
          skill = "---\nname: poetry\n---\n# Getting started\n\n## Install\n# Not the title\n"
          search = catalog(guides: { "poetry" => { "SKILL.md" => skill, "references/forms.md" => "# Fields\n",
                                                   "references/data.md" => "# Tables\n## Sorting rows\n" } })
          found = %w[started forms sorting].to_h do |word|
            [word, search.find(word).map { |result| result.to_h.values_at("name", "run", "score") }]
          end

          assert_equal [["poetry/SKILL.md", "bin/poetry guide poetry", 1]], found["started"]
          assert_equal [["poetry/references/forms.md", "bin/poetry guide poetry --file references/forms.md", 3]],
                       found["forms"]
          assert_equal [["poetry/references/data.md", "bin/poetry guide poetry --file references/data.md", 1]],
                       found["sorting"]
          assert_equal "Getting started (#{skill.size} characters)", search.find("started").first.summary
        end

        # A word something here holds is never read as another, however
        # near a name it is: held in a summary, in a block, in a recipe, in
        # the guidance, or as an everyday word.
        def test_a_word_the_catalog_holds_is_left_as_written_wherever_it_is_held
          search = catalog(
            components: { "table" => "Rows", "form" => "Fields", "badge" => "A label", "tabs" => "Panels",
                          "card" => "A cart of things" },
            blocks: { "pricing" => { "title" => "Plans", "description" => "For a tablet" } },
            recipes: [{ "name" => "signup", "title" => "A forum page", "description" => "Joining" }],
            guides: { "poetry" => { "SKILL.md" => "# Start\n## Badger notes\n" } }
          )

          assert_equal({ "cart" => "cart", "tablet" => "tablet", "forum" => "forum", "badger" => "badger",
                         "tag" => "tag" }, search.reading("cart tablet forum badger tag"))
          assert_equal({ "tabel" => "table", "bagde" => "badge" }, search.reading("tabel bagde"))
        end

        # Only a slip of the hand is read as a name: the nearest part of a
        # component's or a block's name, with the same first letter and a
        # length within one.
        def test_a_slip_is_read_as_the_nearest_part_with_the_same_first_letter_and_a_like_length
          search = catalog(components: { "table" => "Rows", "tabs" => "Panels", "date_picker" => "Days",
                                         "data_table" => "Rows" },
                           blocks: { "pricing" => { "title" => "Plans" } })

          assert_equal({ "pricng" => "pricing" }, search.reading("pricng"), "a part of a block's name")
          assert_equal({ "tav" => "tab" }, search.reading("tav"), "a part is read without its trailing s")
          assert_equal({ "datx" => "data" }, search.reading("datx"), "the nearest of two")
          assert_equal({ "cable" => "cable" }, search.reading("cable"), "another first letter is another word")
          assert_equal({ "tabletop" => "tabletop" }, search.reading("tabletop"), "a longer word is another word")
        end

        def test_one_letter_is_no_word
          assert_empty catalog(components: { "button" => "A button to press" }).find("a")
        end

        def test_an_everyday_word_is_read_without_its_trailing_s_and_counts_five
          found = catalog(blocks: { "pricing" => { "title" => "Tiers" } }).find("plans")

          assert_equal([["pricing", 5]], found.map { |result| [result.name, result.score] })
        end

        def test_a_block_and_a_recipe_are_found_by_each_word_written_about_them
          block = { "title" => "Three columns", "description" => "Side by side" }
          recipe = { "name" => "checkout-flow", "title" => "Paying for an order", "description" => "Cart to receipt" }
          search = catalog(blocks: { "team-grid" => block }, recipes: [recipe])
          found = %w[columns order cart].map do |word|
            search.find(word).map do |result|
              [result.summary, result.score]
            end
          end

          assert_equal [[["Three columns (a whole section, with its source)", 1]],
                        [["checkout-flow: Paying for an order", 1]], [["checkout-flow: Paying for an order", 1]]], found
        end

        def test_a_guide_is_found_by_one_word_of_its_files_name
          search = catalog(guides: { "poetry" => { "references/getting-started.md" => "# First steps\n" } })

          assert_equal [3], search.find("started").map(&:score)
        end

        def test_a_slip_is_read_as_a_part_of_a_hyphenated_name_and_two_letters_longer_is_another_word
          search = catalog(components: { "date_picker" => "Days" },
                           blocks: { "price-table" => { "title" => "People" } })

          assert_equal({ "pirce" => "price" }, search.reading("pirce"))
          assert_equal({ "pickered" => "pickered" }, search.reading("pickered"))
        end

        def test_the_icons_line_runs_the_words_as_they_were_meant
          anything = Object.new
          def anything.find(_query, limit:) = [{ name: :trash }].first(limit)

          assert_equal "bin/poetry icons zzzqq", catalog(icons: anything).find(" zzzqq ").last.run
        end

        def test_only_components_and_blocks_are_offered_for_a_name_best_first_and_no_more_than_asked
          search = catalog(components: { "dialog" => "A window", "alert_dialog" => "A question" },
                           recipes: [{ "name" => "dialog", "title" => "A dialog flow", "description" => "Steps" }])

          assert_equal "recipe", search.find("dialog").first.kind
          assert_equal %w[dialog alert_dialog], search.named("dialog").map(&:name)
          assert_equal %w[dialog], search.named("dialog", limit: 1).map(&:name)
        end

        private

        # A search over a catalog of its own: components as name => summary.
        def catalog(components: {}, blocks: {}, recipes: [], guides: {}, icons: nil)
          Search.new(components: components.map { |name, summary| { "name" => name, "summary" => summary } },
                     blocks: blocks, recipes: recipes, icons: icons, guides: -> { guides })
        end
      end
    end
  end
end
