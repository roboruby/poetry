# frozen_string_literal: true

require "test_helper"

module Poetry
  module Core
    module Stimulus
      class MergerTest < Minitest::Test
        def setup
          @merger = Merger.new
        end

        def test_merge_controllers_deduplicates
          assert_equal "dropdown modal tooltip",
                       @merger.merge_controllers("dropdown modal", "dropdown tooltip")
        end

        def test_merge_controllers_ignores_blank
          assert_equal "dropdown", @merger.merge_controllers("dropdown", nil, "")
        end

        def test_merge_actions_deduplicates_preserving_order
          assert_equal "click->modal#open keyup->form#validate",
                       @merger.merge_actions("click->modal#open", "click->modal#open", "keyup->form#validate")
        end

        def test_controllers_and_actions_given_in_lists_merge_as_if_given_one_by_one
          assert_equal "tabs menu", @merger.merge_controllers(["tabs", ["menu tabs"]], "menu")
          assert_equal "click->tabs#go", @merger.merge_actions(["click->tabs#go"], [["click->tabs#go"]])
          assert_nil @merger.merge_controllers(nil, [""])
          assert_nil @merger.merge_actions(nil, [""])
        end

        def test_merge_joins_controllers_and_actions_and_lets_the_last_value_win_for_the_rest
          merged = @merger.merge({ controller: "tabs", action: "click->tabs#go", tabs_index_value: 1 },
                                 { controller: "menu tabs", action: "click->menu#open", tabs_index_value: 2 })

          assert_equal({ "controller" => "tabs menu", "action" => "click->tabs#go click->menu#open",
                         "tabs_index_value" => 2 }, merged)
          assert_equal "tabs menu", merged[:controller], "the result reads by symbol or string"
        end

        def test_merge_takes_lists_of_hashes_string_keys_and_nothing_at_all
          merged = @merger.merge([{ "controller" => "tabs" }, nil], [[{ controller: "menu" }]])

          assert_equal "tabs menu", merged[:controller]
          assert_equal({ "controller" => nil, "action" => nil }, @merger.merge({}))
          assert_empty @merger.merge
        end

        def test_merge_joins_controllers_and_actions_named_by_string_keys
          merged = @merger.merge({ "controller" => "tabs", "action" => "click->tabs#show" },
                                 { "controller" => "menu", "action" => "keydown->menu#move" })

          assert_equal ["tabs menu", "click->tabs#show keydown->menu#move"], merged.values_at(:controller, :action)
        end

        def test_merge_hands_a_key_given_twice_to_the_block
          merged = @merger.merge({ count: 1, controller: "a" }, { count: 2, controller: "b" }) do |_key, old, new|
            old + new
          end

          assert_equal 3, merged[:count]
          assert_equal "a b", merged[:controller], "controllers are joined, never handed to the block"
        end

        def test_merge_leaves_the_hashes_it_was_given_as_they_were_and_shares_nothing_with_them
          first = { controller: "tabs", label: +"open" }
          merged = @merger.merge(first)
          merged[:label] << "!"

          assert_equal({ controller: "tabs", label: "open" }, first)
        end

        def test_merge_attributes_joins_the_stimulus_data_and_merges_the_rest_deeply
          base = { class: "card", data: { controller: "tabs", action: "click->tabs#go", tabs_index_value: 1 },
                   aria: { label: "Tabs", hidden: true } }
          other = { id: "t", data: { controller: "menu tabs", action: "click->menu#open" }, aria: { label: "Menu" } }
          data = { tabs_index_value: 1, controller: "tabs menu", action: "click->tabs#go click->menu#open" }

          assert_equal({ class: "card", id: "t", data: data, aria: { label: "Menu", hidden: true } },
                       @merger.merge_attributes(base, other))
        end

        def test_merge_attributes_leaves_every_hash_it_was_given_as_it_was
          base = { data: { controller: "tabs" } }
          other = { data: { controller: "menu", action: "click->menu#open" } }
          bare = { id: "t" }
          2.times { @merger.merge_attributes(base, other, bare) }

          assert_equal({ data: { controller: "tabs" } }, base)
          assert_equal({ data: { controller: "menu", action: "click->menu#open" } }, other)
          assert_equal({ id: "t" }, bare)
          assert_equal "tabs menu", @merger.merge_attributes(base, other)[:data][:controller],
                       "a second merge still finds them"
        end

        def test_merge_attributes_bang_merges_into_the_hash_it_was_given
          base = { class: "card" }
          merged = @merger.merge_attributes!(base, { data: { controller: "menu" } }, { data: nil })

          assert_same base, merged
          assert_equal({ class: "card", data: { controller: "menu", action: nil } }, base)
          assert_equal({ data: {} }, @merger.merge_attributes!({}), "with nothing to merge it still has its data")
        end
      end
    end
  end
end
