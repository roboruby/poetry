# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module Stat
      class ComponentTest < ViewComponent::TestCase
        def render_delta(**)
          render_inline(Component.new(label: "Revenue", delta: "-3%", **)) { "$45,231" }
          Nokogiri::HTML5.fragment(rendered_content).at_css('[data-slot="stat-delta"]')
        end

        def classes(element) = element["class"].split

        def test_the_value_is_the_content_under_the_label
          render_inline(Component.new(label: "Revenue")) { "$45,231" }
          stat = Nokogiri::HTML5.fragment(rendered_content).at_css('[data-slot="stat"]')

          assert_equal "Revenue", stat.at_css('[data-slot="stat-label"]').text
          assert_equal "$45,231", stat.at_css('[data-slot="stat-value"]').text
          assert_nil stat.at_css('[data-slot="stat-delta"]'), "no delta: no pill"
        end

        def test_a_stat_without_a_value_raises
          error = assert_raises(ArgumentError) { render_inline(Component.new(label: "Revenue")) }

          assert_equal "Stat requires a content block (the metric value)", error.message
        end

        # The sentiment follows the trend unless it is given: color follows
        # the sentiment, never the arrow.
        def test_the_sentiment_follows_the_trend
          { up: %w[positive cn-stat-delta-positive], down: %w[negative text-destructive],
            flat: %w[neutral text-muted-foreground] }.each do |trend, (sentiment, color)|
            delta = render_delta(trend: trend)

            assert_equal [trend.to_s, sentiment], [delta["data-trend"], delta["data-sentiment"]]
            assert_includes classes(delta), color
            assert_includes classes(delta), "tabular-nums", "the pill's own classes come first"
          end
        end

        # The delta is a flex row and its hidden word is out of flow: with no
        # space before the word, the line break after it is an item of the
        # row, and the delta a gap too wide.
        def test_a_space_parts_the_delta_from_its_hidden_word
          hidden = render_delta(trend: :down).at_css(".sr-only")

          assert_equal ["-3% ", "trending down"], [hidden.previous_sibling.text, hidden.text]
        end

        # Costs going down is good news.
        def test_a_given_sentiment_overrides_the_trend
          delta = render_delta(trend: :down, sentiment: :positive)

          assert_equal %w[down positive], [delta["data-trend"], delta["data-sentiment"]]
          assert_includes classes(delta), "cn-stat-delta-positive"
          refute_includes classes(delta), "text-destructive"
        end
      end
    end
  end
end
