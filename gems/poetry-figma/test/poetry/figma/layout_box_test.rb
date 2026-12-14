# frozen_string_literal: true

require "test_helper"
require_relative "layout_facts"

# A box's corners, sizes, borders, padding, shadows, overflow and place: corners as Figma radii (a pill's as
# 9999), bound to the theme's radius or a radius named for its expression when its value is what Chrome drew; a
# fixed size, a padding or a gap declared as a spacing step bound to that step when it is; a max-width that
# holds it narrower than its parent's content keeping its width; box shadows as effects, the empty rings left
# out; a box that clips or scrolls what runs past its bottom kept at Chrome's height, one scrolled to its end
# showing its end; and each layer placed from its parent's corner.
class LayoutBoxTest < Minitest::Test
  include LayoutFacts

  SQUARE = { "borderTopLeftRadius" => "0px", "borderTopRightRadius" => "0px", "borderBottomRightRadius" => "0px",
             "borderBottomLeftRadius" => "0px" }.freeze

  def corners(top_left, others = top_left)
    { "borderTopLeftRadius" => "#{top_left}px", "borderTopRightRadius" => "#{others}px",
      "borderBottomRightRadius" => "#{others}px", "borderBottomLeftRadius" => "#{others}px" }
  end

  def declared_corners(value)
    %w[top-left top-right bottom-right bottom-left].to_h { ["border-#{it}-radius", value] }
  end

  # The compiled box and the compiler's sizes.
  def built(rect: {}, style: {}, declared: {}, children: [])
    compiler = self.compiler
    tree = compiler.variant(el("div", { "w" => 100, "h" => 40 }.merge(rect), style: SQUARE.merge(style),
                                                                             declared: declared, colors: filled,
                                                                             children: children))
    [tree, compiler.sizes]
  end

  def rounded(pixels, declared)
    built(style: corners(pixels), declared: declared_corners(declared))
  end

  def test_corners_are_radii_and_a_pill_is_the_largest_figma_takes
    square, = built
    one, = built(style: corners(8, 0))
    fours = [4096, 4096.5].map { |pixels| built(style: corners(pixels)).first.dig("radius", "tl") }

    assert_nil square["radius"]
    assert_equal({ "tl" => 8.0, "tr" => 0.0, "br" => 0.0, "bl" => 0.0 }, one["radius"])
    assert_equal [4096.0, 9999.0], fours
    assert_nil one["radiusVars"]
  end

  # The theme's radius, here 10 px, within half a pixel; a radius it computes, named for its expression (or the
  # name the theme gives it), in characters Figma takes, written .8 or 0.8.
  def test_a_declared_radius_binds_when_its_value_is_drawn
    theme, theme_sizes = rounded(10.5, "var(--radius)")
    scaled, scaled_sizes = rounded(8, "calc(var(--radius) * .8)")
    less, less_sizes = rounded(8, "calc(var(--radius) - 2px)")

    names = [theme, scaled, less].map { it.dig("radiusVars", "tl") }

    assert_equal %w[radius radius-md radius/calc-var-radius-2px], names
    assert_equal [{ "value" => 10.0, "codeSyntax" => "var(--radius)" },
                  { "value" => 8.0, "codeSyntax" => "var(--radius-md)" },
                  { "value" => 8.0, "codeSyntax" => "var(--radius/calc-var-radius-2px)" }],
                 [theme_sizes["radius"], scaled_sizes["radius-md"], less_sizes["radius/calc-var-radius-2px"]]
  end

  # The theme's radius drawn otherwise, a radius the theme does not compute, a token of another kind or plain
  # pixels: no binding, and no size.
  def test_a_radius_not_drawn_as_declared_binds_nothing
    cases = [[4, "var(--radius)"], [12, "var(--radius-lg)"], [8, "var(--rounded)"], [8, "8px"]]
    results = cases.map { |pixels, declared| rounded(pixels, declared) }

    assert_equal([[nil, {}]] * 4, results.map { |tree, sizes| [tree["radiusVars"], sizes] })
  end

  # A size fixed on an axis and declared as a spacing step binds it; a size that fills does not, nor one in
  # plain pixels.
  def test_a_fixed_size_declared_as_a_step_binds_it
    steps = { "width" => "calc(var(--spacing) * 25)", "height" => "calc(var(--spacing) * 10)" }
    both, sizes = built(declared: steps)
    grow = el("div", { "w" => 100, "h" => 40 }, style: SQUARE.merge("flexGrow" => "1"), declared: steps,
                                                colors: filled)
    column, = built(style: COLUMN, declared: { "height" => "40px" }, children: [grow])
    pixels, = built(declared: { "width" => "100px", "height" => "40px" })
    # Facts reported before their declarations are merged in.
    bare = compiler.variant(el("div", { "w" => 100, "h" => 40 }, colors: filled).except("declared"))

    assert_equal({ "w" => "spacing/25", "h" => "spacing/10" }, both["vars"])
    assert_equal({ "value" => 100.0, "codeSyntax" => "calc(var(--spacing) * 25)" }, sizes["spacing/25"])
    assert_equal({ "w" => "spacing/25" }, column.dig("children", 0, "vars"))
    assert_nil pixels["vars"]
    assert_equal [{ "h" => "FIXED", "v" => "FIXED" }, nil], bare.values_at("sizing", "vars")
  end

  # Padding binds its steps within half a pixel: a step of a half named 1_5, the unit itself var(--spacing).
  # A step drawn otherwise, or a token of another kind, binds none; nor does a gap drawn otherwise.
  def test_padding_and_gaps_bind_their_steps
    padding = { "paddingTop" => "6px", "paddingLeft" => "8.5px", "paddingRight" => "4px", "paddingBottom" => "4px" }
    declared = { "padding-top" => "calc(var(--spacing) * 1.5)", "padding-left" => "calc(var(--spacing) * 2)",
                 "padding-right" => "var(--spacing)", "padding-bottom" => "var(--rounded)" }
    padded, sizes = built(style: COLUMN.merge(padding), declared: declared, children: [el("div", { "y" => 6 })])
    off, = built(style: COLUMN.merge("paddingTop" => "10px", "rowGap" => "16px"),
                 declared: { "padding-top" => "calc(var(--spacing) * 2)", "row-gap" => "calc(var(--spacing) * 3)" },
                 children: [el("div", { "y" => 10, "h" => 6 }), el("div", { "y" => 32, "h" => 8 })])

    assert_equal({ "t" => "spacing/1_5", "l" => "spacing/2", "r" => "spacing/1" },
                 padded.dig("layout", "padding", "vars"))
    assert_equal(["calc(var(--spacing) * 1.5)", "var(--spacing)"],
                 sizes.values_at("spacing/1_5", "spacing/1").map { it["codeSyntax"] })
    assert_nil off.dig("layout", "padding", "vars")
    assert_equal({ "value" => 16.0 }, off.dig("layout", "gap"))
  end

  # Shadows split at their top-level commas, inset ones inner; a transparent ring (0 0 #0000) and a shadow with
  # no color are left out.
  def test_box_shadows_are_effects
    effects = lambda do |css|
      built(style: { "boxShadow" => css }).first["effects"]&.map { it.values_at("type", "y", "blur", "spread") }
    end

    assert_equal [["DROP_SHADOW", 1.0, 3.0, 0.0], ["DROP_SHADOW", 1.0, 2.0, -1.0]],
                 effects.call("rgba(0, 0, 0, 0.1) 0px 1px 3px 0px, rgba(0, 0, 0, 0.1) 0px 1px 2px -1px")
    assert_equal [["INNER_SHADOW", 2.0, 4.0, 0.0]], effects.call("rgba(0, 0, 0, 0.05) 0px 2px 4px 0px inset")
    assert_equal [["DROP_SHADOW", 1.0, 2.0, 0.0]],
                 effects.call("rgba(0, 0, 0, 0) 0px 0px 0px 0px, rgba(0, 0, 0, 0.1) 0px 1px 2px 0px")
    assert_nil effects.call("0px 1px 2px 0px")
  end

  # A box that clips (or scrolls) keeps Chrome's height when a layer in its flow runs past its bottom, less its
  # padding and border, by more than half a pixel. A box that shows what overflows hugs; so does one whose text,
  # or a layer out of the flow, runs past, or that holds no layer in its flow at all.
  def test_a_clipping_box_keeps_its_height_when_its_content_runs_past
    sizing = lambda do |style, *kids|
      built(rect: { "h" => 100 }, style: COLUMN.merge(style), children: kids).first.dig("sizing", "v")
    end
    hidden = { "overflowY" => "hidden" }
    inset = hidden.merge("paddingBottom" => "4px", "borderBottomWidth" => "2px", "borderBottomStyle" => "solid")
    over = el("div", { "y" => 60, "w" => 10, "h" => 60 }, style: { "position" => "absolute" }, colors: filled)
    tall = ->(height) { el("div", { "h" => height }, colors: filled) }

    assert_equal(%w[FIXED HUG], [hidden, { "overflowY" => "visible" }].map { sizing.call(it, tall.call(130)) })
    assert_equal(%w[HUG HUG HUG], [[words("Long", { "h" => 130 }), tall.call(100)], [over, tall.call(100)],
                                   [words("Long", { "h" => 130 }), over]].map { sizing.call(hidden, *it) })
    assert_equal(%w[FIXED HUG], [95, 94.5].map { sizing.call(inset, tall.call(it)) })
  end

  # A border of no style draws nothing, however wide it is said to be.
  def test_a_border_of_no_style_draws_nothing
    styleless = { "borderTopWidth" => "2px", "borderTopStyle" => "none", "borderRightStyle" => "none",
                  "borderBottomStyle" => "none", "borderLeftStyle" => "none" }

    assert_nil built(style: styleless).first["strokes"]
  end

  # A max-width box narrower than its parent's content box (inside its border) by more than half a pixel
  # keeps its width; as wide, or within half a pixel, it fills. A root with a max-width has no parent to fill.
  def test_a_box_a_max_width_holds_narrower_than_its_parents_content_keeps_its_width
    border = { "borderLeftWidth" => "2px", "borderLeftStyle" => "solid", "borderRightWidth" => "2px",
               "borderRightStyle" => "solid", "borderTopStyle" => "none", "borderBottomStyle" => "none" }
    capped = { "max-width" => "40rem" }
    widths = [196, 195.5, 195.25].map do |width|
      kid = el("div", { "x" => 102, "w" => width, "h" => 20 }, declared: capped, colors: filled)
      built(rect: { "x" => 100, "w" => 200, "h" => 20 }, style: COLUMN.merge(border), children: [kid])
        .first.dig("children", 0, "sizing", "h")
    end

    assert_equal %w[FILL FILL FIXED], widths
    assert_equal({ "h" => "FIXED", "v" => "FIXED" }, built(declared: capped).first["sizing"])
  end

  # A scrolled box keeps its height, unless it fills; scrolled to its end, a column shows its end, a row does
  # not move.
  def test_a_scrolled_box_keeps_its_height_and_shows_its_end
    scrolled = lambda do |style, at_end, outer: nil|
      box = el("div", { "w" => 100, "h" => 50 }, style: style.merge("overflowY" => "auto"),
                                                 scroll: { "top" => 10, "left" => 0, "end" => at_end },
                                                 children: [el("div", { "w" => 100, "h" => 60 }, colors: filled)])
      tree = outer ? compile(outer.merge("children" => [box]))["children"].first : compile(box)
      [tree.dig("sizing", "v"), tree.dig("layout", "primary")]
    end
    holder = el("div", { "w" => 100, "h" => 50 }, style: COLUMN, declared: { "height" => "50px" })

    assert_equal([%w[FIXED MIN], %w[FIXED MAX], %w[FIXED MIN]],
                 [[COLUMN, false], [COLUMN, true], [ROW, true]].map { |style, at_end| scrolled.call(style, at_end) })
    assert_equal %w[FILL MIN], scrolled.call(COLUMN.merge("flexGrow" => "1"), false, outer: holder)
  end

  # Each layer's x and y are measured from its parent's corner, at any depth.
  def test_each_layer_is_placed_from_its_parents_corner
    deepest = el("div", { "x" => 15, "y" => 15, "w" => 20 }, colors: filled)
    inner = el("div", { "x" => 10, "y" => 10, "w" => 50, "h" => 30 }, style: COLUMN, colors: filled,
                                                                      children: [deepest])
    tree, = built(rect: { "h" => 50 }, style: COLUMN, children: [inner])
    places = [tree["children"][0], tree.dig("children", 0, "children", 0)].map { it.values_at("x", "y") }

    assert_equal [[10.0, 10.0], [5.0, 5.0]], places
  end
end
