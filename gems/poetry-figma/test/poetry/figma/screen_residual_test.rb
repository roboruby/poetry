# frozen_string_literal: true

require "test_helper"
require_relative "screen_facts"

# What a page's component draws outside its properties, against what its
# main draws there (ScreenCompiler's residuals): the same text and drawings
# place it as an instance, more or less keep it as layers.
class ScreenResidualTest < Minitest::Test
  include ScreenFacts

  # A drawing no icon set knows (a sparkline's line).
  LINE = '<svg viewBox="0 0 24 24"><path d="M0 12L24 0"/></svg>'
  OTHER_LINE = '<svg viewBox="0 0 24 24"><path d="M0 0L24 12"/></svg>'

  def placed(library, element)
    compiler = screen_compiler_of(*library)
    [instances(compiler.screen(page(element))).first, compiler.misses]
  end

  def drawing(markup, rect = [0, 0, 24, 24], **attrs)
    el("svg", rect, attrs: attrs, svg: markup)
  end

  def holder(*children)
    library_entry("holder", layer("FRAME", "holder", children: children))
  end

  def holder_on_page(*children)
    part("holder", [0, 0, 100, 40], children)
  end

  def outside(what) = ["Holder: draws content outside its properties (#{what})"]

  # A component that is a drawing (a sparkline) is placed where the page draws the main's drawing.
  def test_a_component_that_is_a_drawing_is_its_drawing
    sparkline = library_entry("sparkline", { "type" => "ICON", "name" => "icon", "svg" => LINE })
    root = ->(markup) { drawing(markup, "data-component" => "sparkline", "data-slot" => "sparkline") }
    found, = placed([sparkline], root.call(LINE))
    other, misses = placed([sparkline], root.call(OTHER_LINE))

    assert_equal "poetry/ui/sparkline", found["component"]
    assert_nil other
    assert_equal ["Sparkline: draws content outside its properties (drawings)"], misses
  end

  # A component that is a named icon (a spinner drawing its glyph as its own svg) is that icon, by name on both sides,
  # as an icon inside a component is.
  def test_a_component_that_is_a_named_icon_is_that_icon
    spinner = library_entry("spinner", { "type" => "ICON", "name" => "icon/plus", "icon" => "plus",
                                         "svg" => facts.dig("cells", "icons|icon=plus", "svg") })
    root = svg("plus").merge("attrs" => { "data-component" => "spinner", "data-slot" => "spinner" })
    found, misses = placed([spinner], root)
    named, = placed([spinner], svg("plus").merge("attrs" => root["attrs"].merge("data-icon" => "plus")))

    assert_empty misses
    assert_equal "poetry/ui/spinner", found["component"]
    assert_equal "poetry/ui/spinner", named["component"]
  end

  def test_a_drawing_the_main_lacks_is_content_outside_the_properties
    avatar = el("img", [0, 0, 16, 16], image: { "data" => "data:image/png;base64,AAAA", "fit" => "cover" })

    assert_equal outside("drawings"), placed([holder], holder_on_page(svg("plus"))).last
    assert_equal outside("drawings"), placed([holder], holder_on_page(avatar)).last
    assert_equal outside("drawings"), placed([holder], holder_on_page(el("div", [0, 0, 24, 24], [svg("plus")]))).last
  end

  # An icon the main draws is the same icon by name; a drawing no set knows, by its shape.
  def test_a_drawing_the_main_has_is_no_content_outside_the_properties
    named = holder({ "type" => "ICON", "name" => "icon/plus", "icon" => "plus" })
    unnamed = holder({ "type" => "ICON", "name" => "icon", "svg" => LINE })

    assert_equal "holder", placed([named], holder_on_page(svg("plus"))).first["name"]
    assert_equal "holder", placed([unnamed], holder_on_page(drawing(LINE))).first["name"]
    assert_equal outside("drawings"), placed([unnamed], holder_on_page(drawing(OTHER_LINE))).last
  end

  # Text is compared with its spaces collapsed, as a reader sees it.
  def test_a_text_the_main_has_matches_with_its_spaces_collapsed
    found, = placed([holder(layer("TEXT", "note", characters: "Read\n more"))],
                    holder_on_page(words("Read  more")))

    assert_equal %w[component name props sizing type w h x y].sort, found.keys.sort
  end

  # A component the main holds that the page leaves out would show its text: the instance hides it.
  def test_a_held_component_the_page_leaves_out_is_hidden
    help = layer("INSTANCE", "help", "component" => "poetry/ui/button", "texts" => { "Label" => "Help" })

    assert_equal [{ "path" => [0], "name" => "help", "visible" => false }],
                 placed([holder(help)], holder_on_page).first["at"]
  end

  def test_a_held_component_without_text_is_no_content
    rule = layer("INSTANCE", "rule", "component" => "poetry/ui/separator")
    found, = placed([holder(rule)], holder_on_page)

    assert_equal "poetry/ui/holder", found["component"]
  end

  # In a component whose label is its content, the main's texts are that content, its held components' too.
  def test_a_content_labels_main_texts_are_its_content
    tree = layer("FRAME", "badge", children: [
                   text_layer("label", "Label"), layer("TEXT", "new", characters: "New"),
                   layer("INSTANCE", "help", "component" => "poetry/ui/button", "texts" => { "Label" => "Help" })
                 ])
    badge = library_entry("badge", tree, code: { "texts" => { "Label" => { "to" => "content" } } })
    found, = placed([badge], part("badge", [0, 0, 60, 20], [words("Go", [4, 0, 30, 20])]))

    assert_equal({ "Label" => "Go" }, found["texts"])
    refute found.key?("at")
  end

  # A text layer that shares a held component's name is still the main's own text.
  def test_a_text_named_like_a_held_component_is_the_mains_own
    menu = library_entry("menu", layer("FRAME", "menu", children: [
                                         layer("TEXT", "trigger", characters: "Menu"),
                                         layer("INSTANCE", "trigger", "component" => "poetry/ui/button")
                                       ]))
    button = library_entry("button", layer("FRAME", "button", children: [text_layer("label", "Label")]),
                           code: { "texts" => { "Label" => { "to" => "content" } } })
    trigger = part("button", [0, 20, 60, 20], [words("Open", [0, 20, 40, 20])], slot: "trigger")
    found, = placed([menu, button], part("menu", [0, 0, 100, 40], [words("Menu"), trigger]))

    assert_equal %w[trigger], found["nested"].keys
    refute found.key?("at")
  end

  # What a slot's layer holds in the main is the slot's: the page's content replaces it.
  def test_a_slots_placeholder_is_no_content_of_the_main
    content = layer("FRAME", "card-content", "slot" => "Content",
                                             children: [layer("TEXT", "placeholder", characters: "Placeholder")])
    card = library_entry("card", layer("FRAME", "card", children: [content]),
                         code: { "slots" => { "Content" => { "to" => "content" } } })
    body = el("div", [0, 0, 100, 20], [el("p", [0, 0, 100, 20], [words("Body")])],
              attrs: { "data-slot" => "card-content" })
    found, misses = placed([card], part("card", [0, 0, 100, 40], [body]))

    assert_empty misses
    refute found.key?("at")
  end

  # A checkbox's check, in its box: shown, or kept in place but not drawn (an unchecked box's).
  def check_layers(shown: true)
    indicator = layer("FRAME", "checkbox-indicator", children: [layer("ICON", "icon/plus", "icon" => "plus")])
    indicator["visible"] = false unless shown
    layer("FRAME", "checkbox", children: [indicator])
  end

  def checkbox
    axes = [{ "name" => "checked", "values" => %w[false true], "default" => "false" }]
    variants = %w[false true].map do |on|
      { "props" => { "checked" => on }, "key" => "checked=#{on}", "tree" => check_layers(shown: on == "true") }
    end
    library_entry("checkbox", nil, axes: axes, variants: variants)
  end

  # A horizontal field: its main drew the preview's checked box as layers of its own, not a Checkbox instance.
  def field
    tree = layer("FRAME", "field", children: [check_layers, text_layer("field-description", "Description")])
    library_entry("field", tree, code: { "texts" => { "Description" => { "to" => "content" } } })
  end

  # The page's box as the walker reads it: an unchecked box's check is kept in place, marked invisible.
  def box_on_page(checked)
    check = el("span", [0, 0, 16, 16], [svg("plus")], attrs: { "data-slot" => "checkbox-indicator" })
    check["invisible"] = true unless checked
    part("checkbox", [0, 0, 16, 16], [check], attrs: { "aria-checked" => checked.to_s })
  end

  def field_on_page(checked)
    hint = el("p", [24, 0, 76, 20], [words("Sent weekly", [24, 0, 60, 20])],
              attrs: { "data-slot" => "field-description" })
    part("field", [0, 0, 100, 20], [box_on_page(checked), hint])
  end

  # A check the page does not draw is not what the main draws: a field holding an unchecked box is kept as layers,
  # since no override can take the main's checked box (its fill, its border) back to an unchecked one, and its
  # Checkbox is placed in its own right, unchecked. A checked box is the main's.
  def test_a_check_the_page_does_not_draw_keeps_a_checked_main_as_layers
    compiler = screen_compiler_of(field, checkbox)
    unchecked = instances(compiler.screen(page(field_on_page(false))))
    checked, = placed([field, checkbox], field_on_page(true))

    assert_equal ["Field: draws content outside its properties (drawings)"], compiler.misses
    assert_equal([["poetry/ui/checkbox", { "checked" => "false" }]],
                 unchecked.map { |node| node.values_at("component", "props") })
    assert_equal "poetry/ui/field", checked["component"]
    refute checked.key?("at")
  end

  # A layer the main does not draw (an unchecked box's check) is not its content either: an unchecked box is its
  # unchecked main.
  def test_a_layer_the_main_does_not_draw_is_not_its_content
    found, misses = placed([checkbox], box_on_page(false))

    assert_empty misses
    assert_equal({ "checked" => "false" }, found["props"])
    refute found.key?("at")
  end

  def texts(*characters) = characters.map { |each| layer("TEXT", each.downcase, characters: each) }

  def runs(*characters) = characters.each_with_index.map { |each, i| words(each, [0, i * 20, 40, 20]) }

  # The reason names the first text the page draws that the main does not, else the first the main draws that the
  # page does not.
  def test_the_reason_names_the_first_text_that_differs
    more = placed([holder(*texts("Shared"))], holder_on_page(*runs("Shared", "Extra", "Later"))).last
    fewer = placed([holder(*texts("Shared", "Gone", "Lost"))], holder_on_page(*runs("Shared"), svg("plus"))).last

    assert_equal outside('text "Extra"'), more
    assert_equal outside('text "Gone"'), fewer
  end
end
