# frozen_string_literal: true

require "test_helper"
require_relative "screen_facts"

# Which of a page component's parts its properties take (ScreenCompiler's
# slot_part, parts_used) and what a text property refuses to hold
# (structured?, inner): the reason a component is kept as layers names the
# first structure it found.
class ScreenPartsTest < Minitest::Test
  include ScreenFacts

  def compiled(library, element)
    compiler = screen_compiler_of(library)
    [instances(compiler.screen(page(element))).first, compiler.misses]
  end

  def button
    library_entry("button", layer("FRAME", "button", children: [text_layer("label", "Label")]),
                  code: { "texts" => { "Label" => { "to" => "content" } } })
  end

  def label_holding(*kids) = compiled(button, part("button", [0, 0, 80, 20], kids + [words("Save", [40, 0, 30, 20])]))

  # The first structure, however deep markup that is not one holds it.
  def test_the_reason_names_the_structure_inside_plain_markup
    found, misses = label_holding(el("span", [0, 0, 30, 20], [el("div", [0, 0, 20, 20], [words("A", [0, 0, 8, 20])])]))

    assert_nil found
    assert_equal ["Button: Label holds more than text in this page (a div)"], misses
  end

  # A component the library does not have is structure whatever its tag (a keyboard key in a label).
  def test_a_component_in_a_label_is_structure
    key = el("kbd", [0, 0, 20, 20], [words("S", [4, 0, 8, 20])], attrs: { "data-component" => "kbd" })

    assert_equal ["Button: Label holds more than text in this page (a kbd)"], label_holding(key).last
  end

  def card(slot_layer, code)
    library_entry("card", layer("FRAME", "card", children: [slot_layer]), code: { "slots" => code })
  end

  def footer
    el("div", [0, 20, 100, 20], [el("p", [0, 20, 100, 20], [words("Total", [0, 20, 30, 20])])],
       attrs: { "data-slot" => "card-footer" })
  end

  # A named slot's part is the part of that name, whatever the main calls its layer.
  def test_a_named_slot_takes_its_named_part
    named = card(layer("FRAME", "footer", "slot" => "Footer"), "Footer" => { "to" => "slot", "name" => "footer" })
    found, = compiled(named, part("card", [0, 0, 100, 40], [footer]))

    assert_equal ["Footer"], found["slots"].keys
    refute found.key?("empty")
  end

  # Content with no layer of its own in the main is the component's content part.
  def test_content_without_a_layer_takes_the_content_part
    content = el("div", [0, 0, 100, 20], [el("p", [0, 0, 100, 20], [words("Body", [0, 0, 30, 20])])],
                 attrs: { "data-slot" => "card-content" })
    found, = compiled(card(layer("FRAME", "frame"), "Content" => { "to" => "content" }),
                      part("card", [0, 0, 100, 40], [content]))

    assert_equal ["Content"], found["slots"].keys
  end

  # Items sitting in the component itself are its items only: a heading beside them is content outside its properties.
  def test_items_in_the_root_are_the_items_only
    list = library_entry("list", layer("FRAME", "list", children: [layer("FRAME", "list-items", "slot" => "Items")]),
                         code: { "slots" => { "Items" => { "to" => "items", "item" => "list-item" } } })
    item = lambda do |y|
      el("div", [0, y, 100, 20], [el("p", [0, y, 100, 20], [words("Row", [0, y, 30, 20])])],
         attrs: { "data-slot" => "list-item" })
    end
    heading = el("h2", [0, 0, 100, 20], [words("Recent", [0, 0, 50, 20])])
    found, = compiled(list, part("list", [0, 0, 100, 60], [item.call(0), item.call(20)]))
    _, misses = compiled(list, part("list", [0, 0, 100, 60], [heading, item.call(20), item.call(40)]))

    assert_equal 2, found["slots"]["Items"].length
    assert_equal ["List: draws content outside its properties (text \"Recent\")"], misses
  end

  # A table: its caption a text property, its sections content at the root.
  def table(hint, caption: true)
    texts = caption ? { "Caption" => { "to" => "slot", "name" => "caption" } } : {}
    layers = caption ? [text_layer("caption", "Caption")] : []
    content = { "to" => "content", "at" => "root" }.merge(hint)
    library_entry("table", layer("FRAME", "table", children: layers),
                  code: { "texts" => texts, "slots" => { "Content" => content } })
  end

  def section(slot, y, **attrs)
    el("div", [0, y, 100, 20], [el("p", [0, y, 100, 20], [words("Row", [0, y, 30, 20])])],
       attrs: { "data-slot" => slot }.merge(attrs))
  end

  def root_content(hint, *kids)
    caption = el("caption", [0, 0, 100, 20], [words("Plans", [0, 0, 40, 20])],
                 attrs: { "data-slot" => "table-caption" })
    captioned = hint.key?("parts")
    found, misses = compiled(table(hint, caption: captioned),
                             part("table", [0, 0, 100, 80], (captioned ? [caption] : []) + kids))

    assert_empty misses
    found["slots"]["Content"].first["children"].map { |kid| kid["name"] }
  end

  # The root's content is what a capture marked as content, else the parts the library's content held, else all of it
  # (a typeset's prose, which held no named parts).
  def test_root_content_is_the_marked_elements_first
    marked = section("table-header", 20, "data-figma-content" => "")

    assert_equal ["table-header"], root_content({ "parts" => ["table-body"] }, marked)
    assert_equal %w[table-header table-body], root_content({}, section("table-header", 20), section("table-body", 40))
  end

  def alert(*layers)
    library_entry("alert", layer("FRAME", "alert", children: layers),
                  code: { "texts" => { "Title" => { "to" => "slot", "name" => "title" } } })
  end

  # A part the page leaves out hides the main's frame for it, not just its text.
  def test_a_part_left_out_hides_its_frame
    framed = layer("FRAME", "alert-title", children: [text_layer("title", "Title")])
    found, = compiled(alert(layer("FRAME", "alert-body", children: [framed])), part("alert", [0, 0, 100, 40]))

    assert_equal ["alert-title"], found["hidden"]
  end

  # An empty state whose options are drawn in parts of their own (Library#derive's option_parts): each option's
  # layer is named for its part, which need not be the option's name (a meter's value_text in meter-value).
  def empty_state
    layers = [text_layer("empty-title", "Title"), text_layer("empty-text", "Description")]
    texts = { "Title" => { "to" => "option", "name" => "title" },
              "Description" => { "to" => "option", "name" => "description" } }
    library_entry("empty", layer("FRAME", "empty", children: layers), code: { "texts" => texts })
  end

  def empty_part(slot, text, y)
    el("span", [0, y, 100, 20], [words(text, [0, y, 60, 20])], attrs: { "data-slot" => slot })
  end

  # An option drawn in a part is read from that part, and the part is no content outside the properties.
  def test_an_option_drawn_in_a_part_is_read_from_it
    kids = [empty_part("empty-title", "Nothing here", 0), empty_part("empty-text", "Add one", 20)]
    found, misses = compiled(empty_state, part("empty", [0, 0, 100, 40], kids))

    assert_empty misses
    assert_equal({ "Title" => "Nothing here", "Description" => "Add one" }, found["texts"])
    refute found.key?("at")
  end

  # An option whose part the page leaves out is hidden, as a named part is.
  def test_an_option_whose_part_is_left_out_is_hidden
    found, = compiled(empty_state, part("empty", [0, 0, 100, 40], [empty_part("empty-text", "Add one", 20)]))

    assert_equal ["empty-title"], found["hidden"]
    assert_equal({ "Description" => "Add one" }, found["texts"])
  end

  # An option its main draws no layer for (a questionnaire's next label, inside its held Button) names no part:
  # it is read from the whole component, not hidden.
  def test_an_option_without_a_layer_is_read_from_the_whole_component
    note = library_entry("note", layer("FRAME", "note"),
                         code: { "texts" => { "Hint" => { "to" => "option", "name" => "hint" } } })
    found, = compiled(note, part("note", [0, 0, 100, 20]))

    assert_equal({ "Hint" => "" }, found["texts"])
    refute found.key?("hidden")
  end

  # An alert or a toast: its title a slot part, its content (Description) drawn in a part of its own beside it
  # (Library#derive's content part), the layer for it named for that part.
  def titled(id)
    layers = [text_layer("#{id}-title", "Title"), text_layer("#{id}-description", "Description")]
    library_entry(id, layer("FRAME", id, children: layers),
                  code: { "texts" => { "Title" => { "to" => "slot", "name" => "title" },
                                       "Description" => { "to" => "content" } } })
  end

  def titled_part(tag, slot, text, y)
    el(tag, [0, y, 100, 20], [words(text, [0, y, 60, 20])], attrs: { "data-slot" => slot })
  end

  # Content drawn in a part is read from that part: the title's part beside it is not structure in the content.
  def test_content_drawn_in_a_part_is_read_from_it
    kids = [titled_part("div", "alert-title", "Heads up", 0), titled_part("div", "alert-description", "Disk full", 20)]
    found, misses = compiled(titled("alert"), part("alert", [0, 0, 100, 40], kids))

    assert_empty misses
    assert_equal({ "Title" => "Heads up", "Description" => "Disk full" }, found["texts"])
  end

  # Content whose part the page leaves out (a toast without a description) is hidden, not read from the title.
  def test_content_whose_part_is_left_out_is_hidden
    found, misses = compiled(titled("toast"),
                             part("toast", [0, 0, 100, 20], [titled_part("span", "toast-title", "Saved", 0)]))

    assert_empty misses
    assert_equal ["toast-description"], found["hidden"]
    assert_equal({ "Title" => "Saved" }, found["texts"])
  end

  def card_titled
    library_entry("card", layer("FRAME", "card", children: [text_layer("title", "Title")]),
                  code: { "texts" => { "Title" => { "to" => "slot", "name" => "title" } } })
  end

  def title(text) = el("div", [0, 0, 100, 20], [words(text, [0, 0, 40, 20])], attrs: { "data-slot" => "card-title" })

  # A card inside a card: the inner one's title is not the outer one's.
  def test_a_nested_components_parts_are_its_own
    inner = part("card", [0, 0, 100, 20], [title("Inner")])
    _, misses = compiled(card_titled, part("card", [0, 0, 100, 40], [inner]))

    assert_equal ["Card: draws content outside its properties (text \"Inner\")"], misses
  end

  # A part is named for its component: a bare "content" is no card's content.
  def test_a_part_without_the_components_prefix_is_not_its_part
    card = library_entry("card", layer("FRAME", "card", children: [layer("FRAME", "content", "slot" => "Content")]),
                         code: { "slots" => { "Content" => { "to" => "content" } } })
    body = el("div", [0, 0, 100, 20], [el("p", [0, 0, 100, 20], [words("Body", [0, 0, 30, 20])])],
              attrs: { "data-slot" => "content" })
    _, misses = compiled(card, part("card", [0, 0, 100, 40], [body]))

    assert_equal ["Card: draws content outside its properties (text \"Body\")"], misses
  end

  # A label's text as a reader sees it, its spaces collapsed.
  def test_a_label_collapses_its_spaces
    found, = compiled(button, part("button", [0, 0, 80, 20], [words("Save\n   draft", [0, 0, 60, 20])]))

    assert_equal({ "Label" => "Save draft" }, found["texts"])
  end

  # A component's state, open and checked axes are not style values read from data-<axis>.
  def test_only_style_axes_are_read_from_the_page
    axes = [{ "name" => "size", "values" => %w[default sm], "default" => "default" },
            { "name" => "state", "values" => %w[off on], "default" => "off" }]
    variants = %w[default sm].product(%w[off on]).map do |size, state|
      { "props" => { "size" => size, "state" => state }, "key" => "#{size}/#{state}",
        "tree" => layer("FRAME", "toggle") }
    end
    toggle = library_entry("toggle", nil, axes: axes, variants: variants)
    found, = compiled(toggle, part("toggle", [0, 0, 40, 20], attrs: { "data-size" => "sm", "data-state" => "on" }))

    assert_equal({ "size" => "sm" }, found["props"])
  end
end
