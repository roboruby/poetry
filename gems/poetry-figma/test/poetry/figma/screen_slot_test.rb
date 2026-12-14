# frozen_string_literal: true

require "test_helper"
require_relative "screen_facts"

# What a slot holds (ScreenCompiler's slot_content): a part's content as
# one frame laid out as the page lays it out, without the part's own look,
# which the slot has; an items slot's items one by one; a lone text or icon
# as itself.
class ScreenSlotTest < Minitest::Test
  include ScreenFacts

  LINE = '<svg viewBox="0 0 24 24"><path d="M0 12L24 0"/></svg>'

  def slot(tree_slots, code, *kids)
    tree = layer("FRAME", "card", children: tree_slots)
    card = library_entry("card", tree, code: { "slots" => code })
    compiler = screen_compiler_of(card)
    found = instances(compiler.screen(page(part("card", [0, 0, 200, 80], kids)))).first

    refute_nil found, compiler.misses.inspect
    found["slots"].values.first
  end

  def content(*kids, **extra)
    el("div", [0, 0, 200, 40], kids, attrs: { "data-slot" => "card-content" }, **extra)
  end

  def content_slot(*kids, **extra)
    slot([layer("FRAME", "card-content", "slot" => "Content")], { "Content" => { "to" => "content" } },
         content(*kids, **extra))
  end

  def line(text, y) = el("p", [0, y, 200, 10], [words(text, [0, y, 30, 10])])

  def item(y) = el("div", [0, y, 200, 20], [line("Title", y), line("Answer", y + 10)])

  def test_a_slots_frame_drops_the_parts_own_look
    colors = plain_colors.merge("backgroundColor" => "oklch(0.145 0 0)")
    style = { "borderTopWidth" => "1px", "paddingTop" => "8px", "borderTopLeftRadius" => "6px",
              "boxShadow" => "rgba(0, 0, 0, 0.1) 0px 1px 2px 0px" }
    frame = content_slot(line("One", 0), line("Two", 10), style: style, colors: colors,
                                                          declared: { "height" => "40px" }).first

    assert_equal({ "h" => "FILL", "v" => "HUG" }, frame["sizing"])
    assert_equal({ "t" => 0, "r" => 0, "b" => 0, "l" => 0 }, frame.dig("layout", "padding"))
    assert_equal [[], [], []], frame.values_at("fills", "strokes", "effects")
    refute frame.key?("strokeWeights")
    refute frame.key?("radius")
  end

  def test_a_slot_holding_a_lone_text_holds_the_text_as_drawn
    text = content_slot(words("Only", [0, 0, 30, 10])).first

    assert_equal "TEXT", text["type"]
    assert_equal({ "h" => "HUG", "v" => "HUG", "wrap" => false }, text["sizing"])
    assert_equal 1, text["fills"].length
  end

  # An icon keeps the name its markup gives it.
  def test_a_slot_part_that_is_an_icon_keeps_its_name
    icon = el("svg", [0, 0, 24, 24], attrs: { "data-slot" => "card-media", "data-icon" => "trend" }, svg: LINE)
    media = { "Media" => { "to" => "slot", "name" => "media" } }
    found = slot([layer("FRAME", "card-media", "slot" => "Media")], media, icon)

    assert_equal(["trend"], found.map { |node| node["icon"] })
  end

  def items_slot(*kids)
    slot([layer("FRAME", "card-items", "slot" => "Items")], { "Items" => { "to" => "items" } }, *kids)
  end

  def test_an_items_slot_holds_each_item
    assert_equal(%w[div div], items_slot(item(0), item(20)).map { |node| node["name"] })
  end

  def test_an_items_slot_holding_a_lone_text_holds_the_text
    assert_equal(["TEXT"], items_slot(words("None yet", [0, 0, 60, 10])).map { |node| node["type"] })
  end
end
