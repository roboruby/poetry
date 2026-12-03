# frozen_string_literal: true

require "test_helper"

module Poetry
  module Core
    module CSS
      class TailwindMergerTest < Minitest::Test
        def setup
          @merger = TailwindMerger.new
        end

        def test_merges_and_resolves_tailwind_conflicts
          assert_equal "p-4 text-blue-500", @merger.merge("text-red-500 p-4", "text-blue-500")
        end

        def test_returns_nil_for_blank_input
          assert_nil @merger.merge(nil, "", [])
        end

        def test_blanks_inside_a_list_are_dropped_like_any_other
          assert_nil @merger.merge([nil, ""], [[""]])

          merger, merged = counting_merger
          merger.merge(["p-4", nil, ""], "rounded")

          assert_equal ["p-4 rounded"], merged
        end

        def test_arrays_and_symbols_merge_as_their_classes
          assert_equal "p-4 rounded bg-white shadow", @merger.merge(%w[p-4 rounded], [:"bg-white", ["shadow"]])
        end

        def test_a_class_list_already_merged_is_not_merged_again
          merger, merged = counting_merger
          2.times { merger.merge("p-4", "rounded") }

          assert_equal ["p-4 rounded"], merged
        end

        def test_the_cache_keeps_its_limit_and_drops_the_oldest_first
          merger, merged = counting_merger
          limit = TailwindMerger::CACHE_LIMIT
          (limit + 1).times { |i| merger.merge("p-#{i}") }
          merged.clear
          merger.merge("p-1")
          merger.merge("p-#{limit}")

          assert_empty merged, "the newest #{limit} class lists are still held"

          merger.merge("p-0")

          assert_equal ["p-0"], merged, "the oldest was dropped to make room"
        end

        private

        # A merger whose own merging is recorded, so a test can see what the
        # cache spared: the merger, and the class lists it had to merge.
        def counting_merger
          merged = []
          base = Object.new
          base.define_singleton_method(:merge) { |classes| (merged << classes) && classes.dup }
          TailwindMerge::Merger.define_singleton_method(:new) { base }
          [TailwindMerger.new, merged]
        ensure
          TailwindMerge::Merger.singleton_class.send(:remove_method, :new)
        end
      end
    end
  end
end
