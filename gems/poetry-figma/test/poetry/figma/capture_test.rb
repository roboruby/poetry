# frozen_string_literal: true

require "test_helper"

# The reader shares the matched-styles work among tabs on the same page (Matt's "Faster Chrome in the app",
# 2026-12-13): each tab answers for its share of the numbered elements, by their place in the document, and the
# shares make the declarations one tab would.
class CaptureTest < Minitest::Test
  # A page as Chrome answers the reader: six numbered elements, each declaring its own color.
  class FakePage
    attr_reader :asked

    def initialize
      @asked = []
    end

    def evaluate(script)
      script.start_with?("JSON.stringify") ? JSON.generate("cells" => [], "tokens" => {}) : nil
    end

    def command(method, **params)
      case method
      when "DOM.getDocument" then { "root" => { "nodeId" => 1 } }
      when "DOM.querySelectorAll"
        { "nodeIds" => params[:selector] == "[data-pf-id]" ? (11..16).to_a : [] }
      when "DOM.getAttributes" then { "attributes" => ["data-pf-id", (params[:nodeId] - 10).to_s] }
      when "CSS.getMatchedStylesForNode" then matched(params[:nodeId])
      else {}
      end
    end

    private

    def matched(node_id)
      @asked << node_id
      { "matchedCSSRules" => [{ "rule" => { "origin" => "regular", "selectorList" => { "text" => ".x#{node_id}" },
                                            "style" => { "cssProperties" => [{ "name" => "color",
                                                                               "value" => "red#{node_id}" }] } } }] }
    end
  end

  def declarations(page, share, shares)
    Poetry::Figma::Capture.new(page).send(:declarations, 1, share, shares)
  end

  def test_each_tab_answers_for_its_share_and_the_shares_make_the_whole
    whole = declarations(FakePage.new, 0, 1)
    tabs = Array.new(3) { FakePage.new }
    shares = tabs.each_with_index.map { |tab, share| declarations(tab, share, 3) }

    assert_equal([[11, 14], [12, 15], [13, 16]], tabs.map(&:asked))
    assert_equal whole, shares.reduce({}, :merge)
    assert_equal [1, 2, 3, 4, 5, 6], whole.keys
  end

  def test_a_read_with_helpers_asks_every_tab_for_a_share
    main = FakePage.new
    helpers = [FakePage.new, FakePage.new]
    Poetry::Figma::Capture.new(main).read([], helpers: helpers)

    assert_equal([[11, 14], [12, 15], [13, 16]], [main, *helpers].map(&:asked))
  end
end
