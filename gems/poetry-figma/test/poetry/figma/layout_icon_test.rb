# frozen_string_literal: true

require "test_helper"
require_relative "layout_facts"

# How an svg becomes an icon: its name off its markup or its drawing, its main drawn black into the plan,
# its color, the swap its role names, and a frame that holds it at its proportions when its box has others.
class LayoutIconTest < Minitest::Test
  include LayoutFacts

  PLUS = "icons|icon=plus"

  def svg(rect = {}, cell: PLUS, **extra)
    el("svg", { "w" => 16, "h" => 16 }.merge(rect), svg: facts.dig("cells", cell, "svg"), **extra)
  end

  def drawn(markup, rect)
    el("svg", rect, svg: markup)
  end

  # The compiler, after it placed this svg alone in a box (a slot's, when named).
  def placing(icon, slot: nil, roles: {})
    holder = el("div", { "w" => 100, "h" => 40 }, children: [icon])
    holder["attrs"] = { "data-slot" => slot } if slot
    built = compiler
    [built, built.variant(el("div", { "w" => 100, "h" => 40 }, children: [holder]), roles: roles).dig("children", 0,
                                                                                                      "children", 0)]
  end

  # --- names --------------------------------------------------------------

  # The markup's name comes first, data-icon before data-name; the drawing's only when it names none.
  def test_an_icon_is_named_by_its_markup_before_its_drawing
    assert_equal "icon/add", placing(svg(attrs: { "data-icon" => "add", "data-name" => "new" }))[1]["name"]
    assert_equal "icon/new", placing(svg(attrs: { "data-name" => "new" }))[1]["name"]
    assert_equal "icon/plus", placing(svg(attrs: {}))[1]["name"]
    assert_equal "icon/plus", placing(svg.except("attrs"))[1]["name"]
  end

  # Its main goes into the plan's icons once, in black, under its name; nothing is said of it.
  def test_a_known_icon_is_drawn_black_into_the_plan
    built, node = placing(svg)

    assert_equal %w[ICON plus], node.values_at("type", "icon")
    assert_equal ["plus"], built.icons.keys
    assert_includes built.icons["plus"], 'stroke="#000000"'
    assert_empty built.warnings
  end

  # One the plan has no name for is drawn as a vector, said, and kept out of the plan's icons.
  def test_an_unknown_icon_is_drawn_as_a_vector_and_said
    built, node = placing(drawn('<svg viewBox="0 0 24 24"><circle r="4"/></svg>', { "w" => 16, "h" => 16 }))

    assert_equal ["ICON", "icon", nil], node.values_at("type", "name", "icon")
    assert_empty built.icons
    assert_equal ["icon: an icon the plan does not know; drawn as a vector"], built.warnings
  end

  # A drawn color is the icon's; an svg drawing in none carries none.
  def test_an_icon_carries_the_color_it_is_drawn_in
    colored = svg(colors: { "color" => "rgb(255, 0, 0)" })

    assert_equal({ "r" => 1.0, "g" => 0.0, "b" => 0.0, "opacity" => 1.0 }, placing(colored)[1]["color"])
    refute placing(svg)[1].key?("color")
  end

  # An svg that is the whole variant has no parent slot to take a role from.
  def test_an_icon_alone_is_the_variant
    assert_equal "icon/plus", compile(svg)["name"]
  end

  # --- roles --------------------------------------------------------------

  # A filled-in icon takes its optional slot's role, before its part's and the variant's own.
  def test_an_icons_swap_is_its_optional_slots_then_its_parts_then_the_variants
    roles = { "icon:trigger:leading" => { swap: "Leading" }, "icon:trigger" => { swap: "Icon" },
              "icon" => { swap: "Glyph" } }
    marked = svg(attrs: { "data-figma-optional" => "leading" })

    assert_equal "Leading", placing(marked, slot: "trigger", roles: roles)[1]["swap"]
    assert_equal "Icon", placing(svg, slot: "trigger", roles: roles)[1]["swap"]
    assert_equal "Glyph", placing(svg, roles: roles)[1]["swap"]
    assert_equal "Glyph", placing(marked, roles: roles.except("icon:trigger:leading"))[1]["swap"]
  end

  # --- fitted -------------------------------------------------------------

  # A square drawing in a tall box: the icon at its own proportions, centred in a frame of the box's size.
  def test_an_icon_in_a_box_of_other_proportions_is_fitted_in_a_frame
    node = placing(svg({ "x" => 4, "y" => 2, "w" => 16, "h" => 32 }))[1]

    assert_equal({ "x" => 4, "y" => 2, "w" => 16, "h" => 32, "type" => "FRAME", "name" => "icon/plus-box",
                   "sizing" => { "h" => "FIXED", "v" => "FIXED" }, "fills" => [], "clips" => false },
                 node.except("layout", "children"))
    assert_equal %w[HORIZONTAL CENTER CENTER], node["layout"].values_at("mode", "primary", "counter")
    assert_equal([["ICON", 16.0, 16.0]], node["children"].map { |kid| kid.values_at("type", "w", "h") })
    assert_equal [32.0, 16.0], placing(svg({ "w" => 32, "h" => 16 }))[1].values_at("w", "h")
  end

  # Within half a pixel either way, the icon is its box.
  def test_an_icon_within_half_a_pixel_of_its_box_is_not_framed
    assert_equal "ICON", placing(svg({ "w" => 16.5, "h" => 16 }))[1]["type"]
    assert_equal "ICON", placing(svg({ "w" => 16, "h" => 16.5 }))[1]["type"]
    assert_equal "FRAME", placing(svg({ "w" => 16.6, "h" => 16 }))[1]["type"]
  end

  # Without a box to measure, or with an empty one either side, the icon is drawn as its box.
  def test_an_icon_without_a_measurable_box_is_not_framed
    shapes = ['<svg viewBox="0 0 24"><path d="M5 12h14"/></svg>', '<svg viewBox="0 0 0 24"><path d="M5 12h14"/></svg>',
              '<svg viewBox="0 0 24 0"><path d="M5 12h14"/></svg>', '<svg><path d="M5 12h14"/></svg>',
              '<svg viewBox="0 0 24 24" preserveAspectRatio="none"><path d="M5 12h14"/></svg>']

    shapes.each do |markup|
      assert_equal ["ICON", 32.0, 16.0], placing(drawn(markup, { "w" => 32, "h" => 16 }))[1].values_at("type", "w", "h")
    end
    assert_equal ["ICON", 0.0, 16.0], placing(svg({ "w" => 0, "h" => 16 }))[1].values_at("type", "w", "h")
    assert_equal ["ICON", 16.0, 0.0], placing(svg({ "w" => 16, "h" => 0 }))[1].values_at("type", "w", "h")
  end
end
