# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module MetadataList
      class ComponentTest < ViewComponent::TestCase
        def test_a_list_needs_an_item
          error = assert_raises(ArgumentError) { render_inline(Component.new) }

          assert_equal "MetadataList requires at least one with_item", error.message
        end

        def test_each_item_is_a_term_and_its_value
          html = render_inline(Component.new) do |list|
            list.with_item(label: "Status") { "Active" }
            list.with_item(label: "Plan") { "Pro" }
          end
          pairs = html.css("dt").map { |term| [term.text.strip, term.next_element.text.strip] }

          assert_equal [%w[Status Active], %w[Plan Pro]], pairs
        end
      end
    end
  end
end
