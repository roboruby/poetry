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

        # A family's file holds every component of the family in full: the
        # result says how long it is before anyone reads it.
        def test_a_guide_says_how_long_it_is
          guide = search.find("forms", kind: "guide").first

          assert_equal "poetry/references/forms.md", guide.name
          assert_equal "bin/poetry guide poetry --file references/forms.md", guide.run
          assert_match(/\(\d{1,3}(,\d{3})+ characters\)\z/, guide.summary)
        end

        # A component's own section in a family's file is the component,
        # not a second result for the file that holds it.
        def test_a_component_does_not_bring_its_familys_file_with_it
          refute_includes names("accordion"), "poetry/references/data.md"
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
      end
    end
  end
end
