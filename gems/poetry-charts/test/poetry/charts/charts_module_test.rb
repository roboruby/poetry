# frozen_string_literal: true

require "test_helper"

module Poetry
  module Charts
    # What the gem's own module answers outside any chart: the display
    # string the tooltips share, and the installable items the docs site
    # serves from the committed registry.
    class ChartsModuleTest < ActiveSupport::TestCase
      # Numbers are delimited and whole ones stay whole; text is shown as
      # given, even text that reads as a number; anything else as its text.
      def test_the_display_value
        assert_nil Charts.display_value(nil)
        assert_equal "1,234,567", Charts.display_value(1_234_567)
        assert_equal "1,234.5", Charts.display_value(1234.5)
        assert_equal "1234", Charts.display_value("1234")
        assert_equal "north", Charts.display_value(:north)
      end

      def test_the_registry_items_come_from_the_committed_registry
        items = Charts.registry_items

        assert_includes items.names, "area-chart"
        assert_equal ["poetry-charts", VERSION, "Poetry::Charts::AreaChart::Component"],
                     items.item("area-chart")["meta"].values_at("gem", "gem_version", "class_name")
      end
    end
  end
end
