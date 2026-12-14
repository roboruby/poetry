# frozen_string_literal: true

require "test_helper"
require_relative "compiler_facts"

# How one element becomes a node: a text, a frame holding its children, or an
# instance of a component; and what its children keep of the element they sit in.
class CompilerElementTest < Minitest::Test
  include FigmaFixtures
  include CompilerFacts

  def compile(root, **)
    @compiler = compiler
    @compiler.variant(root, **)
  end

  def big(text)
    el("span", style: { "display" => "contents", "fontSize" => "20px", "lineHeight" => "28px" },
               children: [words(text, { "h" => 28 })])
  end

  def test_a_component_inside_its_own_variant_is_drawn_as_layers_not_an_instance
    button = el("button", { "w" => 60, "h" => 32 }, attrs: { "data-component" => "button" },
                                                    children: [words("Go", { "y" => 4 })])
    root = el("div", { "w" => 100, "h" => 32 }, children: [button])

    assert_equal "TEXT", compile(root, self_path: "poetry/ui/button")["children"].first["type"]
    assert_equal "INSTANCE", compile(root, self_path: "poetry/ui/card")["children"].first["type"]
  end

  def test_a_lone_text_wears_the_font_of_the_contents_span_around_it
    assert_equal "text-xl/regular", compile(el("p", { "h" => 28 }, children: [big("Big")]))["style"]
  end

  def test_a_text_among_boxes_wears_its_contents_spans_font_and_traces_to_that_span
    root = el("section", { "w" => 100, "h" => 72 }, children: [big("Big"), words("Small", { "y" => 28 }),
                                                               el("div", { "y" => 52 })])
    tree = compile(root)

    assert_equal(["text-xl/regular", "text-base/regular", nil], tree["children"].map { |node| node["style"] })
    assert_equal({ "" => "section", "0" => "span", "1" => "section", "2" => "div" },
                 @compiler.origins.transform_values { |fact| fact["tag"] })
  end

  # A line of text with a link in it is one text; a box around it (padding here) holds that text, filling it.
  def test_a_run_of_text_and_inline_elements_is_one_text_held_in_a_frame_when_its_box_is_drawn
    run = lambda do |style|
      link = el("a", { "x" => 60, "w" => 30 }, style: { "display" => "inline" },
                                               children: [words("docs", { "x" => 60, "w" => 30 })])
      el("p", { "w" => 200, "h" => 48 }, style: style, children: [words("Read the ", { "w" => 60 }), link])
    end
    plain = compile(run.call({}))
    padded = compile(run.call("paddingTop" => "8px", "paddingLeft" => "8px"))

    assert_equal ["TEXT", "Read the docs"], plain.values_at("type", "characters")
    assert_equal({ "mode" => "VERTICAL", "primary" => "MIN", "counter" => "MIN", "gap" => { "value" => 0 },
                   "padding" => { "t" => 8.0, "r" => 0.0, "b" => 0.0, "l" => 8.0 } }, padded["layout"])
    text = sole(padded["children"])

    assert_equal "Read the docs", text["characters"]
    assert_equal({ "h" => "FILL", "v" => "HUG", "wrap" => true }, text["sizing"])
  end

  def test_an_image_contained_in_its_box_is_fitted_and_any_other_is_cropped
    png = "data:image/png;base64,AAAA"
    image = ->(fit) { el("img", { "w" => 40, "h" => 40 }, image: { "data" => png, "fit" => fit }) }

    assert_equal({ "data" => "AAAA", "scaleMode" => "FIT" }, compile(image.call("contain"))["image"])
    assert_equal({ "data" => "AAAA", "scaleMode" => "FILL" }, compile(image.call("cover"))["image"])
  end

  # A lone line in a column that hugs it has no room to be set in: it starts at the left.
  def test_a_lone_text_in_a_hugging_column_is_set_left_and_texts_beside_others_as_the_column_sets_them
    look = { "display" => "inline-flex", "alignItems" => "center", "rowGap" => "4px" }
    column = ->(texts) { flex({ "w" => 60, "h" => texts.length * 28 }, texts, direction: "column", style: look) }
    lone = compile(column.call([words("Hi", { "x" => 10 })]))
    pair = compile(column.call([words("Hi", { "x" => 10 }), words("Yo", { "x" => 10, "y" => 28 })]))

    assert_equal(%w[LEFT], lone["children"].map { |node| node["align"] })
    assert_equal(%w[CENTER CENTER], pair["children"].map { |node| node["align"] })
  end

  # Only boxes are stacked in the order they are drawn: a line's text and inline boxes keep their order.
  def test_a_block_holding_text_keeps_its_childrens_order
    tag = el("span", { "y" => 2, "w" => 30 }, style: { "display" => "inline-block" })
    tree = compile(el("p", { "w" => 200, "h" => 24 }, children: [tag, words("Tags", { "x" => 34 })]))

    assert_equal %w[::inline], names(tree)
    assert_equal %w[span text], names(tree["children"].first)
  end

  def test_a_child_out_of_the_flow_keeps_its_width_instead_of_filling
    floating = el("div", { "y" => 30 }, style: { "position" => "absolute" })
    tree = compile(el("div", { "w" => 100, "h" => 60 }, children: [el("div"), floating]))

    assert_equal([{ "h" => "FILL", "v" => "HUG" }, { "h" => "FIXED", "v" => "HUG" }],
                 tree["children"].map { |node| node["sizing"] })
  end

  # A portaled panel sits where the page puts it: no constraint ties it to the component.
  def test_a_portaled_panel_is_not_pinned_where_an_absolute_child_is
    corner = { "x" => 80, "y" => 40, "w" => 20 }
    pinned = el("div", corner, style: { "position" => "absolute" })
    portaled = el("div", corner, style: { "position" => "absolute" }, portaled: true)

    corner_of = ->(kid) { compile(el("div", { "w" => 100, "h" => 60 }, children: [el("div"), kid]))["children"][1] }

    assert_equal({ "h" => "MAX", "v" => "MAX" }, corner_of.call(pinned)["constraints"])
    assert_nil corner_of.call(portaled)["constraints"]
  end

  def test_a_growing_child_with_a_side_margin_in_a_row_is_not_wrapped_in_a_margin
    grows = el("div", { "x" => 8, "w" => 192 }, style: { "flexGrow" => "1", "marginLeft" => "8px" })

    assert_equal %w[div], names(compile(flex({ "w" => 200, "h" => 20 }, [grows])))
  end

  # A component's slots are its top layer's: the same parts deeper down stay as they are.
  def test_items_and_content_inside_a_group_are_not_gathered_into_a_slot
    items = [0, 20].map { |y| el("div", { "y" => y }, attrs: { "data-slot" => "menu-item" }) }
    marked = [0, 20].map { |y| el("div", { "y" => y }, attrs: { "data-figma-content" => "" }) }
    grouped = ->(kids) { el("div", { "w" => 100, "h" => 40 }, children: [el("div", { "h" => 40 }, children: kids)]) }

    listed = compile(grouped.call(items), roles: { "items:menu-item" => { items: "Items" } })
    filled = compile(grouped.call(marked), roles: { "content:root" => { content: "Content" } })

    assert_equal %w[menu-item menu-item], names(sole(listed["children"]))
    assert_equal %w[div div], names(sole(filled["children"]))
  end

  def test_a_parts_text_property_goes_to_its_one_text_and_to_neither_of_two
    roles = { "label" => { text: "Label" } }
    label = ->(kids) { el("div", { "w" => 100, "h" => 68 }, attrs: { "data-slot" => "label" }, children: kids) }
    one = compile(label.call([words("One"), el("div", { "y" => 24 })]), roles: roles)
    two = compile(label.call([words("One"), el("div", { "y" => 24 }), words("Two", { "y" => 44 })]), roles: roles)

    assert_equal(["Label", nil], one["children"].map { |node| node["property"] })
    assert_equal([nil, nil, nil], two["children"].map { |node| node["property"] })
  end
end
