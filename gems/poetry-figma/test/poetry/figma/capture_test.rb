# frozen_string_literal: true

require "test_helper"

# The reader of a rendered page: the selector a matched rule applied through, the states it forces, the walker
# it runs, the declared value that wins for each longhand of every numbered element (own rules first, then the
# nearest ancestor for an inherited one), and the matched-styles work shared among tabs on the same page
# (Matt's "Faster Chrome in the app", 2026-12-13), each tab answering for its share of the elements.
class CaptureTest < Minitest::Test
  Capture = Poetry::Figma::Capture

  # A page as Chrome answers the reader: the walker's facts, and for each numbered element (node 100 + its
  # data-pf-id) the rules it matched. Elements marked for a state are nodes of their own.
  class FakePage
    attr_reader :scripts, :commands, :asked

    def initialize(elements, facts: { "cells" => [], "tokens" => {} }, forced: {}, together: nil)
      @elements = elements
      @facts = facts
      @forced = forced
      @together = together
      @scripts = []
      @commands = []
      @asked = []
    end

    def evaluate(script)
      @scripts << script
      script.start_with?("JSON.stringify") ? JSON.generate(@facts) : nil
    end

    def command(method, **params)
      @commands << [method, params]
      case method
      when "DOM.getDocument" then { "root" => { "nodeId" => 1 } }
      when "DOM.querySelectorAll" then { "nodeIds" => nodes(params) }
      when "DOM.getAttributes"
        { "attributes" => @forced.fetch(params[:nodeId]) { ["data-pf-id", (params[:nodeId] - 100).to_s] } }
      when "CSS.getMatchedStylesForNode" then matched(params[:nodeId])
      else {}
      end
    end

    private

    def nodes(params)
      raise "queried under node #{params[:nodeId]}, not the document" unless params[:nodeId] == 1

      params[:selector] == "[data-pf-id]" ? @elements.keys.map { |id| 100 + id } : @forced.keys
    end

    def matched(node_id)
      @asked << node_id
      # Tabs asked at once all reach this point before any goes on; tabs asked one by one never do.
      @together&.arrive
      @elements.fetch(node_id - 100)
    end
  end

  # Holds each tab until every tab has arrived, and fails a tab that waits too long.
  class Together
    def initialize(count)
      @count = count
      @lock = Mutex.new
      @all = ConditionVariable.new
    end

    def arrive
      @lock.synchronize do
        @count -= 1
        @all.broadcast if @count <= 0
        @all.wait(@lock, 2) while @count.positive? && !timed_out?
        raise "the tabs were asked one at a time" if @count.positive?
      end
    end

    private

    def timed_out?
      @since ||= Process.clock_gettime(Process::CLOCK_MONOTONIC)
      Process.clock_gettime(Process::CLOCK_MONOTONIC) - @since > 2
    end
  end

  def rule(selector, *properties, origin: "regular")
    { "rule" => { "origin" => origin, "selectorList" => { "text" => selector },
                  "style" => { "cssProperties" => properties } } }
  end

  def property(name, value, **extra) = { "name" => name, "value" => value }.merge(extra.transform_keys(&:to_s))

  def element(id, children = []) = { "kind" => "element", "id" => id, "children" => children }

  def cells(*roots) = { "cells" => roots.map { |root| { "root" => root } }, "tokens" => { "primary" => "x" } }

  # Each numbered element's declared values and the selectors they came from, as a read leaves them.
  def read(elements, **page)
    roots = elements.keys.map { |id| element(id) }
    facts = Capture.new(FakePage.new(elements, facts: cells(*roots), **page)).read([])
    facts["cells"].to_h { |cell| [cell.dig("root", "id"), cell["root"].values_at("declared", "sources")] }
  end

  # --- the selector a rule applied through ---------------------------------------------------

  def test_the_selector_is_the_one_of_the_list_that_matched
    list = { "selectors" => [{ "text" => ".a" }, { "text" => ".b" }], "text" => ".a, .b" }

    assert_equal ".b", Capture.selector("rule" => { "selectorList" => list }, "matchingSelectors" => [1])
    assert_equal ".a", Capture.selector("rule" => { "selectorList" => list }, "matchingSelectors" => [0, 1])
    assert_equal ".a, .b", Capture.selector("rule" => { "selectorList" => list })
  end

  def test_a_selector_the_list_does_not_hold_falls_back_to_the_lists_text
    assert_equal ".a, .b", Capture.selector("rule" => { "selectorList" => { "selectors" => [{ "text" => ".a" }],
                                                                            "text" => ".a, .b" } },
                                            "matchingSelectors" => [5])
    assert_equal ".a", Capture.selector("rule" => { "selectorList" => { "selectors" => [{}], "text" => ".a" } },
                                        "matchingSelectors" => [0])
    assert_equal ".a", Capture.selector("rule" => { "selectorList" => { "text" => ".a" } }, "matchingSelectors" => [0])
  end

  def test_a_match_with_no_selector_has_none
    assert_nil Capture.selector({})
    assert_nil Capture.selector("rule" => {})
  end

  def test_a_nested_rule_is_read_inside_the_rules_around_it
    assert_equal ".cn-button:has(>svg)",
                 Capture.selector("rule" => { "selectorList" => { "text" => " &:has(>svg) " },
                                              "nestingSelectors" => [" .cn-button "] })
    assert_equal ".card .cn-button .icon",
                 Capture.selector("rule" => { "selectorList" => { "text" => ".icon" },
                                              "nestingSelectors" => [".cn-button", ".card"] })
  end

  # --- a read -----------------------------------------------------------------------------

  def test_a_read_forces_each_marked_elements_state_before_it_walks
    forced = { 50 => %w[data-pf-force focus], 51 => %w[data-pf-force-up focus],
               52 => %w[data-pf-force pressed], 53 => %w[data-pf-force-up hover] }
    page = FakePage.new({}, forced: forced)
    Capture.new(page).read(["primary"], hidden: true)
    states = page.commands.filter_map { |method, params| params if method == "CSS.forcePseudoState" }

    assert_equal [%w[DOM.enable CSS.enable DOM.getDocument]], [page.commands.first(3).map(&:first)]
    assert_equal({ 50 => %w[focus focus-visible focus-within], 51 => %w[focus-within], 52 => %w[hover active],
                   53 => %w[hover] }, states.to_h { |params| params.values_at(:nodeId, :forcedPseudoClasses) })
    assert_equal Capture::MARK_STATES, page.scripts.first
    assert page.scripts.last.start_with?("JSON.stringify((")
    assert_equal '}))(["primary"], {"hidden":true}))', page.scripts.last[-34..]
  end

  def test_a_read_merges_each_elements_declarations_into_the_walkers_facts
    text = { "kind" => "text", "text" => "Save" }
    tree = element(1, [text, element(2, [element(3)])])
    elements = { 1 => { "matchedCSSRules" => [rule(".cn-button", property("opacity", "0.5"))] },
                 2 => { "matchedCSSRules" => [] },
                 3 => { "matchedCSSRules" => [rule(".x", property("width", "1px"))] } }
    facts = Capture.new(FakePage.new(elements, facts: cells(tree))).read([])
    root = facts.dig("cells", 0, "root")

    assert_equal [{ "opacity" => "0.5" }, { "opacity" => ".cn-button" }], root.values_at("declared", "sources")
    assert_equal({ "kind" => "text", "text" => "Save" }, root["children"].first)
    assert_equal [{}, {}], root["children"].last.values_at("declared", "sources")
    assert_equal [{ "width" => "1px" }, { "width" => ".x" }],
                 root.dig("children", 1, "children", 0).values_at("declared", "sources")
    assert_equal({ "primary" => "x" }, facts["tokens"])
  end

  def test_own_rules_win_by_cascade_order_and_importance_leaving_the_user_agents_out
    own = [rule("button", property("border-top-width", "2px"), origin: "user-agent"),
           rule(".cn-button", property("padding-inline", "calc(var(--spacing) * 4)", parsedOk: true),
                property("cursor", "pointer"), property("color", "red", disabled: true),
                property("min-width", "nonsense", parsedOk: false)),
           rule(".a", property("opacity", "0.5", important: true)), rule(".b", property("opacity", "1"))]
    inline = { "cssProperties" => [property("background-color", "var(--primary)")] }
    declared, sources = read({ 1 => { "matchedCSSRules" => own, "inlineStyle" => inline } })[1]

    assert_equal({ "padding-left" => "calc(var(--spacing) * 4)", "padding-right" => "calc(var(--spacing) * 4)",
                   "opacity" => "0.5", "background-color" => "var(--primary)" }, declared)
    assert_equal({ "padding-left" => ".cn-button", "padding-right" => ".cn-button", "opacity" => ".a",
                   "background-color" => "style" }, sources)
  end

  def test_an_inherited_longhand_comes_from_the_nearest_ancestor_that_declares_one
    ancestors = [{ "matchedCSSRules" => [rule(".p1", property("color", "inherit"), property("padding-left", "8px"))] },
                 { "matchedCSSRules" => [], "inlineStyle" => { "cssProperties" => [property("color", "var(--fg)")] } },
                 { "matchedCSSRules" => [rule(".p3", property("color", "var(--other)"))] }]
    elements = { 1 => { "matchedCSSRules" => [rule(".own", property("color", " revert-layer "))],
                        "inherited" => ancestors },
                 2 => { "matchedCSSRules" => [rule(".own", property("color", "var(--own)"))],
                        "inherited" => ancestors },
                 3 => { "matchedCSSRules" => [] },
                 4 => { "matchedCSSRules" => [rule(".own", property("color", "unset"))],
                        "inherited" => [{ "matchedCSSRules" => [rule(".p", property("color", "revert"))] }] },
                 5 => { "matchedCSSRules" => [], "inherited" => ancestors.drop(1) } }
    found = read(elements)

    assert_equal [{ "color" => "var(--fg)" }, { "color" => "style" }], found[1]
    assert_equal [{ "color" => "var(--own)" }, { "color" => ".own" }], found[2]
    assert_equal [{}, {}], found[3]
    assert_equal [{}, {}], found[4]
    # Declaring none, it inherits as one declaring inherit does.
    assert_equal [{ "color" => "var(--fg)" }, { "color" => "style" }], found[5]
  end

  def test_a_placeholder_color_comes_from_the_placeholder_pseudo_element
    before = { "pseudoType" => "before", "matches" => [rule(".x::before", property("color", "red"))] }
    placeholder = lambda do |*properties|
      { "pseudoType" => "placeholder", "matches" => [rule(".x::placeholder", *properties)] }
    end
    muted = placeholder.call(property("color", "var(--muted-foreground)"))
    found = read({ 1 => { "pseudoElements" => [before, muted] },
                   2 => { "pseudoElements" => [before, placeholder.call(property("opacity", "1"))] } })

    assert_equal [{ "placeholder-color" => "var(--muted-foreground)" }, {}], found[1]
    assert_equal [{}, {}], found[2]
  end

  # A page whose Chrome has gone away.
  class GonePage < FakePage
    def evaluate(_script)
      raise IOError, "Chrome went away"
    end
  end

  def test_a_read_on_one_tab_raises_chromes_error_as_it_is
    assert_silent do
      error = assert_raises(IOError) { Capture.new(GonePage.new({})).read([]) }

      assert_equal "Chrome went away", error.message
    end
  end

  # --- tabs sharing the work -----------------------------------------------------------------

  def numbered
    (1..6).to_h { |id| [id, { "matchedCSSRules" => [rule(".x#{id}", property("color", "red#{id}"))] }] }
  end

  def test_a_read_with_helpers_asks_every_tab_for_a_share_and_the_shares_make_the_whole
    roots = numbered.keys.map { |id| element(id) }
    whole = Capture.new(FakePage.new(numbered, facts: cells(*roots))).read([])
    main = FakePage.new(numbered, facts: cells(*roots))
    helpers = [FakePage.new(numbered, facts: cells), FakePage.new(numbered, facts: cells)]
    shared = Capture.new(main).read([], helpers: helpers)

    assert_equal([[101, 104], [102, 105], [103, 106]], [main, *helpers].map(&:asked))
    assert_equal whole, shared
  end

  def test_the_tabs_are_asked_at_once
    together = Together.new(2)
    tabs = Array.new(2) { FakePage.new({ 1 => numbered[1], 2 => numbered[2] }, together: together) }

    assert_equal({ "cells" => [], "tokens" => {} }, Capture.new(tabs.first).read([], helpers: [tabs.last]))
  end
end
