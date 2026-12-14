# frozen_string_literal: true

require "test_helper"
require_relative "screen_facts"

# What an instance's text and slot properties take from the page
# (ScreenCompiler#place_component): parts left out, slots emptied or grown,
# content put straight into the root, and content no property carries.
class ScreenContentTest < Minitest::Test
  include ScreenFacts

  def placed(library, element)
    compiler = screen_compiler_of(*library)
    [instances(compiler.screen(page(element))).first, compiler.misses]
  end

  def label_hint = { "Label" => { "to" => "content" } }

  # An image the page puts where the main boxes an icon (an avatar in an icon button) is no structure in its label.
  def test_an_image_in_an_icon_box_is_carried_beside_the_label
    box = layer("FRAME", "box", children: [{ "type" => "ICON", "name" => "plus", "icon" => "plus" }])
    button = library_entry("button", layer("FRAME", "button", children: [box, text_layer("label", "Label")]),
                           code: { "texts" => label_hint })
    avatar = el("img", [0, 0, 16, 16], image: { "data" => "data:image/png;base64,AAAA", "fit" => "cover" })
    found, = placed([button], part("button", [0, 0, 60, 20], [avatar, words("Hi", [20, 0, 20, 20])]))

    assert_equal({ "Label" => "Hi" }, found["texts"])
    assert_equal({ "data" => "AAAA", "scaleMode" => "FILL" }, found["at"][1]["image"])
  end

  def menu(code)
    trigger = layer("INSTANCE", "trigger", "component" => "poetry/ui/button", "texts" => { "Label" => "Open" })
    library_entry("menu", layer("FRAME", "menu", children: [text_layer("label", "Label"), trigger]), code: code)
  end

  def button
    library_entry("button", layer("FRAME", "button", children: [text_layer("label", "Label")]),
                  code: { "texts" => label_hint })
  end

  def menu_on_page
    trigger = part("button", [0, 20, 60, 20], [words("Open", [0, 20, 40, 20])], slot: "trigger")
    part("menu", [0, 0, 100, 40], [words("Actions", [0, 0, 60, 20]), trigger])
  end

  # A component the main holds, placed in its own right, is neither structure in the label nor content outside it.
  def test_a_held_component_is_its_own_instance
    found, = placed([menu("texts" => label_hint), button], menu_on_page)

    assert_equal %w[trigger], found["nested"].keys
    assert_equal({ "Label" => "Open" }, found.dig("nested", "trigger", "texts"))
  end

  def test_a_held_components_text_is_no_content_outside_the_properties
    menu = menu("slots" => {})
    trigger = part("button", [0, 20, 60, 20], [words("Open", [0, 20, 40, 20])], slot: "trigger")
    found, misses = placed([menu, button], part("menu", [0, 0, 100, 40], [trigger]))

    assert_empty misses
    assert_equal({ "Label" => "Open" }, found.dig("nested", "trigger", "texts"))
    refute found.key?("at")
  end

  # A label the root holds beside a named part: the root's text is the label's, not content outside it.
  def test_a_content_label_beside_a_named_part_is_carried
    tree = layer("FRAME", "alert", children: [text_layer("label", "Label"), text_layer("description", "Description")])
    alert = library_entry("alert", tree, code: { "texts" => label_hint.merge(
      "Description" => { "to" => "slot", "name" => "description" }
    ) })
    description = el("span", [0, 20, 100, 20], [words("Saved", [0, 20, 40, 20])],
                     attrs: { "data-slot" => "alert-description" })
    found, = placed([alert], part("alert", [0, 0, 100, 40], [words("Done", [0, 0, 40, 20]), description]))

    assert_equal({ "Label" => "Done Saved", "Description" => "Saved" }, found["texts"])
  end

  # A text a property draws that the plan gives no hint for: the page's own text, which no override can carry.
  def test_content_no_override_carries_is_a_miss
    fills = [{ "r" => 0.039388, "g" => 0.039388, "b" => 0.039388, "opacity" => 1.0 }]
    badge = library_entry("badge", layer("FRAME", "badge", children: [text_layer("label", "Label", fills: fills)]))
    found, misses = placed([badge], part("badge", [0, 0, 60, 20], [words("New", [4, 0, 30, 20])]))

    assert_nil found
    assert_equal ["Badge: draws content outside its properties (text \"New\")"], misses
  end

  def alert(texts)
    tree = layer("FRAME", "alert", children: [text_layer("title", "Title")])
    library_entry("alert", tree, code: { "texts" => texts })
  end

  # A part the page leaves out hides its frame, else its text layer; one with neither hides nothing.
  def test_a_part_left_out_hides_its_layer
    texts = { "Title" => { "to" => "slot", "name" => "title" }, "Extra" => { "to" => "slot", "name" => "extra" } }
    found, = placed([alert(texts)], part("alert", [0, 0, 100, 40]))
    bare, = placed([alert(texts.except("Title"))], part("alert", [0, 0, 100, 40]))

    assert_equal ["title"], found["hidden"]
    refute bare.key?("hidden")
  end

  def card(slots, *children)
    tree = layer("FRAME", "card", children: [layer("FRAME", "card-content", "slot" => "Content")] + children)
    library_entry("card", tree, code: { "slots" => slots })
  end

  # A slot the page leaves empty is emptied, not hidden; one with no layer is left alone.
  def test_a_slot_the_page_leaves_out_is_emptied
    found, = placed([card({ "Content" => { "to" => "content" } })], part("card", [0, 0, 100, 40]))
    bare, = placed([card({ "Footer" => { "to" => "slot", "name" => "footer" } })], part("card", [0, 0, 100, 40]))

    assert_equal ["Content"], found["empty"]
    assert_equal %w[component name props sizing type w h x y].sort, bare.keys.sort
  end

  def content(grow)
    el("div", [0, 0, 100, 20], [el("p", [0, 0, 100, 20], [words("Body", [0, 0, 40, 20])])],
       attrs: { "data-slot" => "card-content" }, style: { "flexGrow" => grow })
  end

  def test_a_slot_part_that_grows_grows_in_the_instance
    slots = { "Content" => { "to" => "content" } }
    grown, = placed([card(slots)], part("card", [0, 0, 100, 40], [content("1")]))
    fixed, = placed([card(slots)], part("card", [0, 0, 100, 40], [content("0")]))

    assert_equal ["Content"], grown["grow"]
    refute fixed.key?("grow")
    assert_equal 1, fixed["slots"]["Content"].length
  end

  # Content put straight into the root (a table's sections) is its parts only, not a caption beside them.
  def test_root_content_is_its_parts_only
    table = library_entry("table", layer("FRAME", "table", children: [text_layer("caption", "Caption")]),
                          code: { "texts" => { "Caption" => { "to" => "slot", "name" => "caption" } },
                                  "slots" => { "Content" => { "to" => "content", "at" => "root",
                                                              "parts" => ["table-body"] } } })
    caption = el("caption", [0, 0, 100, 20], [words("Plans", [0, 0, 40, 20])],
                 attrs: { "data-slot" => "table-caption" })
    body = el("div", [0, 20, 100, 20], [el("p", [0, 20, 100, 20], [words("Pro", [0, 20, 30, 20])])],
              attrs: { "data-slot" => "table-body" })
    found, = placed([table], part("table", [0, 0, 100, 40], [caption, body]))
    frame = found["slots"]["Content"].first

    assert_equal({ "Caption" => "Plans" }, found["texts"])
    assert_equal(["table-body"], frame["children"].map { |kid| kid["name"] })
  end

  # An instance wider than it hugs sets its label where its own layout does.
  def test_a_stretched_instance_centres_its_label
    badge = library_entry("badge", layer("FRAME", "badge", children: [text_layer("label", "Label")]),
                          code: { "texts" => label_hint })
    row = { "display" => "flex", "justifyContent" => "center", "flexDirection" => "row" }
    found, = placed([badge], part("badge", [0, 0, 100, 20], [words("Go", [40, 0, 20, 20])], style: row))

    assert_equal "CENTER", found["align"]
  end
end
