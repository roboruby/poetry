# frozen_string_literal: true

require "test_helper"
require_relative "compiler_facts"

# A stack's end child that bleeds past its padding by negative margins (a
# dialog's footer, -mx-4 -mb-4): the padding gives way to it, and the rest of
# the stack is held in by a frame whose padding is what the sides gave.
class CompilerHeldTest < Minitest::Test
  include FigmaFixtures
  include CompilerFacts

  PADDED = %w[paddingTop paddingRight paddingBottom paddingLeft].to_h { |side| [side, "16px"] }.freeze
  SIDES = { "marginLeft" => "-16px", "marginRight" => "-16px" }.freeze
  STEP = "calc(var(--spacing) * 4)"

  def compile(root)
    @compiler = compiler
    @compiler.variant(root)
  end

  # A dialog 384 wide at x 10, padded 16, its parts 16 apart down the 352 of its content, and its
  # footer (or header, `held: :first`) bleeding past the padding on its sides and at its end.
  def dialog(heights, held: :last, apart: 16, bled: SIDES, extra: [], style: {}, declared: {})
    y = held == :first ? 40 + apart : 16
    # A hidden part (a closed panel, read open) is drawn where it would open, and takes no room.
    parts = heights.map do |height|
      part = height.is_a?(Hash) ? height.dup : { "h" => height }
      look = part.delete("style") || {}
      hidden = part.delete("hidden")
      el("div", { "x" => 26, "y" => y, "w" => 352 }.merge(part), style: look).tap do |node|
        node["hidden"] = true if hidden
        y += part["h"] + 16 unless hidden
      end
    end
    if held == :first
      parts.unshift(el("header", { "x" => 10, "w" => 384, "h" => 40 }, style: bled.merge("marginTop" => "-16px")))
      height = y
    else
      y += apart - 16
      parts << el("footer", { "x" => 10, "y" => y, "w" => 384, "h" => 40 },
                  style: bled.merge("marginBottom" => "-16px"))
      height = y + 40
    end
    flex({ "x" => 10, "w" => 384, "h" => height }, parts + extra, direction: "column",
                                                                  style: PADDED.merge("rowGap" => "16px").merge(style),
                                                                  declared: { "row-gap" => STEP }.merge(declared))
  end

  def inset(tree)
    tree["children"].find { |child| child["name"] == "inset" }
  end

  def test_the_parts_above_a_bleeding_footer_are_held_in_by_what_the_sides_gave
    sides = { "padding-left" => STEP, "padding-right" => STEP }
    tree = compile(dialog([44, 20, 20], style: { "alignItems" => "center" }, declared: sides))
    held = { "type" => "FRAME", "name" => "inset", "x" => 0.0, "y" => 16.0, "w" => 384.0, "h" => 116.0,
             "sizing" => { "h" => "FILL", "v" => "HUG" }, "fills" => [], "clips" => false,
             "layout" => { "mode" => "VERTICAL", "primary" => "MIN", "counter" => "CENTER",
                           "gap" => { "value" => 16.0, "var" => "spacing/4" },
                           "padding" => { "t" => 0, "r" => 16.0, "b" => 0, "l" => 16.0,
                                          "vars" => { "l" => "spacing/4", "r" => "spacing/4" } } } }

    assert_equal %w[inset footer], names(tree)
    assert_equal held, inset(tree).except("children")
    assert_equal([0, 60, 96], inset(tree)["children"].map { |part| part["y"] })
    assert_equal({ "t" => 16.0, "r" => 0.0, "b" => 0.0, "l" => 0.0 }, tree.dig("layout", "padding"))
  end

  def test_the_spacer_before_a_held_footer_stays_outside_the_inset
    tree = compile(dialog([44, 20], apart: 40))

    assert_equal %w[inset spacer footer], names(tree)
    assert_equal %w[div div], names(inset(tree))
  end

  def test_the_parts_below_a_bleeding_header_are_held_in_after_its_spacer
    tree = compile(dialog([44, 20], held: :first, apart: 40))

    assert_equal %w[header spacer inset], names(tree)
    assert_equal %w[div div], names(inset(tree))
    assert_equal [80.0, 80.0], [inset(tree)["y"], inset(tree)["h"]]
    assert_equal({ "t" => 0.0, "r" => 0.0, "b" => 16.0, "l" => 0.0 }, tree.dig("layout", "padding"))
  end

  # A header bleeding across the sides with a margin above it (mt-2): the spacer for that margin comes first,
  # and the header is still the stack's first part, so the part below it is held in. It had filled the 384
  # the sides gave, where Chrome draws it 352 wide at 16.
  def test_the_parts_below_a_bleeding_header_with_a_margin_above_it_are_held_in
    header = el("header", { "y" => 24, "w" => 384, "h" => 40 }, style: SIDES.merge("marginTop" => "8px"))
    body = el("div", { "x" => 16, "y" => 64, "w" => 352 })
    tree = compile(flex({ "w" => 384, "h" => 100 }, [header, body], direction: "column", style: PADDED))

    assert_equal %w[spacer header inset], names(tree)
    assert_equal %w[div], names(inset(tree))
    assert_equal({ "t" => 0, "r" => 16.0, "b" => 0, "l" => 16.0 }, inset(tree).dig("layout", "padding"))
  end

  # The same at the bottom: a footer with a margin below it (mb-2) is still the last part, and the margins
  # at both ends stay outside the inset.
  def test_the_parts_above_a_bleeding_footer_with_a_margin_below_it_are_held_in
    body = el("div", { "x" => 16, "y" => 24, "w" => 352 }, style: { "marginTop" => "8px" })
    footer = el("footer", { "y" => 44, "w" => 384, "h" => 40 }, style: SIDES.merge("marginBottom" => "8px"))
    tree = compile(flex({ "w" => 384, "h" => 108 }, [body, footer], direction: "column", style: PADDED))

    assert_equal %w[spacer inset footer spacer], names(tree)
    assert_equal %w[div], names(inset(tree))
  end

  def test_a_hidden_part_takes_no_height_in_the_inset
    hidden = { "h" => 30, "hidden" => true }

    assert_in_delta 80.0, inset(compile(dialog([44, hidden, 20])))["h"]
  end

  def test_the_inset_holds_its_side_padding_bound_only_where_the_sides_were
    ends = { "padding-top" => STEP, "padding-bottom" => STEP }
    padding = { "t" => 0, "r" => 16.0, "b" => 0, "l" => 16.0 }

    assert_equal padding, inset(compile(dialog([44, 20], declared: ends))).dig("layout", "padding")
    assert_equal padding, inset(compile(dialog([44, 20]))).dig("layout", "padding")
    assert_equal({ "t" => 16.0, "r" => 0.0, "b" => 0.0, "l" => 0.0, "vars" => { "t" => "spacing/4" } },
                 compile(dialog([44, 20], declared: ends)).dig("layout", "padding"))
  end

  def test_a_footer_bleeding_on_one_side_holds_the_rest_in_on_that_side
    tree = compile(dialog([44, 20], bled: { "marginRight" => "-16px" }).tap do |root|
      root["children"].last["rect"] = root["children"].last["rect"].merge("x" => 26, "w" => 368)
    end)

    assert_equal [0.0, 16.0], inset(tree).dig("layout", "padding").values_at("l", "r")
  end

  # A separator bleeding mid-list (a menu's -mx-1): with another child bleeding, nothing is held in. A
  # child wider than the content without a negative margin, or half a pixel past it, does not bleed.
  def test_nothing_is_held_in_when_another_child_bleeds_too
    separator = { "h" => 1, "x" => 22, "w" => 360, "style" => SIDES.merge("marginLeft" => "-4px") }
    left = { "h" => 1, "x" => 22, "w" => 356, "style" => { "marginLeft" => "-4px" } }
    wide = { "h" => 20, "w" => 360 }
    half = { "h" => 20, "x" => 25.5, "w" => 352.5, "style" => { "marginLeft" => "-0.5px" } }

    [separator, left].each { |part| assert_nil inset(compile(dialog([44, part, 20]))), part.inspect }
    [wide, half].each { |part| refute_nil inset(compile(dialog([44, part, 20]))), part.inspect }
  end

  def test_a_footer_not_as_wide_as_the_content_and_its_bleed_holds_nothing_in
    shifted = dialog([44, 20]).tap { |root| root["children"].last["rect"]["w"] = 352 }
    half = dialog([44, 20], bled: { "marginLeft" => "-16px" }).tap { |root| root["children"].last["rect"]["w"] = 368.5 }

    refute inset(compile(shifted))
    refute inset(compile(half))
  end

  def test_a_footer_bleeding_past_the_padding_holds_nothing_in
    wider = dialog([44, 20], bled: SIDES.merge("marginLeft" => "-20px")).tap do |root|
      root["children"].last["rect"] = root["children"].last["rect"].merge("x" => 6, "w" => 388)
    end
    half = dialog([44, 20], bled: SIDES.merge("marginLeft" => "-16.5px")).tap do |root|
      root["children"].last["rect"] = root["children"].last["rect"].merge("x" => 9.5, "w" => 384.5)
    end

    refute inset(compile(wider))
    assert inset(compile(half))
  end

  # An open overlay's panel beside the footer: drawn outside, it is no part to hold in.
  def test_an_overlay_beside_a_bleeding_footer_holds_nothing_in
    panel = el("div", { "y" => 300, "w" => 100, "h" => 100 }, portaled: true)
    tree = compile(dialog([], extra: [panel]))

    assert_equal %w[footer div], names(tree)
  end

  def test_an_absolute_close_button_after_the_footer_leaves_the_footer_last
    close = el("button", { "x" => 362, "y" => 16, "w" => 16 }, style: { "position" => "absolute" })

    assert_in_delta 0.0, compile(dialog([44], extra: [close])).dig("layout", "padding", "b")
  end

  def test_the_padding_gives_way_inside_a_border
    header = el("header", { "y" => 1, "w" => 40 }, style: { "marginTop" => "-16px" })
    footer = el("footer", { "y" => 61, "w" => 40 }, style: { "marginBottom" => "-16px" })
    box = flex({ "w" => 100, "h" => 82 }, [header, el("div", { "y" => 21, "w" => 40, "h" => 40 }), footer],
               direction: "column", style: PADDED.merge(bordered))

    assert_equal [0.0, 0.0], compile(box).dig("layout", "padding").values_at("t", "b")
  end

  def test_a_negative_margin_takes_padding_only_when_it_reaches_past_the_content
    half = flex({ "w" => 100, "h" => 52 }, [el("div", { "y" => 15.5 }, style: { "marginTop" => "-0.5px" })],
                direction: "column", style: PADDED)
    centred = flex({ "w" => 100, "h" => 72 }, [el("div", { "y" => 26 }, style: { "marginTop" => "-8px" })],
                   direction: "column", style: PADDED.merge("justifyContent" => "center"))

    assert_in_delta 16.0, compile(half).dig("layout", "padding", "t")
    assert_in_delta 16.0, compile(centred).dig("layout", "padding", "t")
  end

  def test_a_row_or_a_reversed_column_gives_no_padding_to_a_child_bleeding_up
    up = el("div", { "y" => 8, "h" => 24 }, style: { "marginTop" => "-8px", "marginBottom" => "-8px" })
    row = flex({ "w" => 100, "h" => 40 }, [up], style: PADDED)
    reversed = flex({ "w" => 100, "h" => 40 }, [up], direction: "column-reverse", style: PADDED)

    assert_equal [16.0, 16.0], compile(row).dig("layout", "padding").values_at("t", "b")
    assert_equal [16.0, 16.0], compile(reversed).dig("layout", "padding").values_at("t", "b")
  end
end
