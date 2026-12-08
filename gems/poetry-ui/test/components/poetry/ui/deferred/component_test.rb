# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module Deferred
      class ComponentTest < ViewComponent::TestCase
        def test_a_blank_src_is_refused_by_name
          error = assert_raises(ArgumentError) { render_inline(Component.new(src: " ")) }

          assert_equal "poetry_deferred requires src:", error.message
        end
      end
    end
  end
end
