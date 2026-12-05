# frozen_string_literal: true

require "test_helper"

class ScreenCompilerTest < Minitest::Test
  include FigmaFixtures

  def text(name, property)
    { "type" => "TEXT", "name" => name, "property" => property, "characters" => "x" }
  end

  def slot(name, property)
    { "type" => "FRAME", "name" => name, "slot" => property, "children" => [] }
  end

  def card_component(footer: :slot)
    footer_layer = if footer == :slot
                     slot("card-footer", "Footer")
                   else
                     { "type" => "FRAME", "name" => "card-footer",
                       "children" => [text("text", "Footer")] }
                   end
    tree = { "type" => "FRAME", "name" => "card", "children" => [
      { "type" => "FRAME", "name" => "card-header",
        "children" => [text("card-title", "Title"), text("card-description", "Description")] },
      slot("card-content", "Content"), footer_layer
    ] }
    footer_hint = { "to" => "slot", "name" => "footer" }
    texts = { "Title" => { "to" => "slot", "name" => "title" },
              "Description" => { "to" => "slot", "name" => "description" } }
    slots = { "Content" => { "to" => "content" } }
    footer == :slot ? slots["Footer"] = footer_hint : texts["Footer"] = footer_hint
    { "id" => "poetry/ui/card", "name" => "Card", "axes" => [],
      "variants" => [{ "props" => {}, "key" => "default", "tree" => tree }],
      "code" => { "texts" => texts, "slots" => slots } }
  end

  def button_component
    axes = [{ "name" => "variant", "values" => %w[default outline], "default" => "default" },
            { "name" => "size", "values" => %w[default sm], "default" => "default" }]
    variants = [{ "props" => { "variant" => "outline", "size" => "sm" }, "key" => "variant=outline, size=sm",
                  "tree" => { "type" => "FRAME", "name" => "button", "children" => [text("text", "Label")] } }]
    { "id" => "poetry/ui/button", "name" => "Button", "axes" => axes, "variants" => variants,
      "code" => { "texts" => { "Label" => { "to" => "content" } } } }
  end

  def icon_shapes
    %w[plus circle-alert].to_h do |name|
      [Poetry::Figma::Compiler.shape(facts.dig("cells", "icons|icon=#{name}", "svg")), name]
    end
  end

  def screen_compiler(footer: :slot)
    collection = Poetry::Figma::Tokens.color_collection(color_names, facts.dig("tokens", "colors"))
    Poetry::Figma::ScreenCompiler.new(
      library: [card_component(footer: footer), button_component],
      colors: collection["variables"].to_h { |variable| [variable["name"], variable["values"]] },
      spacing: 4.0, radius: 10.0,
      radius_names: Poetry::Figma::Tokens.radius_names(File.read(File.join(FIXTURES, "tailwind-theme.css")))
    )
  end

  # The fixture's Card (its footer holds a Button) on a page, 24px in.
  def page(without: nil)
    card = shift(JSON.parse(JSON.generate(facts.dig("cells", "card|default"))), 24)
    remove(card, without) if without
    { "kind" => "element", "id" => 9999, "tag" => "div", "attrs" => {},
      "rect" => { "x" => 0, "y" => 0, "w" => 428, "h" => 244 },
      "style" => card["style"].merge("display" => "block", "paddingTop" => "24px", "paddingRight" => "24px",
                                     "paddingBottom" => "24px", "paddingLeft" => "24px",
                                     "borderTopWidth" => "0px", "borderRightWidth" => "0px",
                                     "borderBottomWidth" => "0px", "borderLeftWidth" => "0px", "boxShadow" => "none"),
      "colors" => card["colors"].transform_values { "rgba(0, 0, 0, 0)" }, "declared" => {}, "children" => [card] }
  end

  def shift(node, by)
    return node unless node["kind"] == "element"

    node["rect"] = node["rect"].merge("x" => node["rect"]["x"] + by, "y" => node["rect"]["y"] + by)
    Array(node["children"]).each { |child| shift(child, by) }
    node
  end

  def remove(node, slot)
    node["children"] = Array(node["children"]).reject { |child| child.dig("attrs", "data-slot") == slot }
    node["children"].each { |child| remove(child, slot) if child["kind"] == "element" }
  end

  def card_in(tree)
    nodes(tree).find { |node| node["name"] == "card" || node["component"] == "poetry/ui/card" }
  end

  def test_a_component_becomes_an_instance_carrying_the_pages_content
    compiler = screen_compiler
    card = card_in(compiler.screen(page))

    assert_equal "INSTANCE", card["type"]
    assert_equal "poetry/ui/card", card["component"]
    assert_equal %w[Description Title], card["texts"].keys.sort
    assert_equal %w[Content Footer], card["slots"].keys.sort
    footer = sole(sole(card["slots"]["Footer"])["children"])

    assert_equal ["INSTANCE", "poetry/ui/button"], footer.values_at("type", "component")
    assert_equal({ "variant" => "outline", "size" => "sm" }, footer["props"])
    assert_equal %w[Button Card], compiler.placed.sort
  end

  # A slot holds one frame with the part's layout, its padding left to the slot itself.
  def test_slot_content_is_the_parts_layout_without_its_padding
    card = card_in(screen_compiler.screen(page))
    part = sole(card["slots"]["Footer"])
    button = sole(part["children"])

    assert_equal({ "t" => 0, "r" => 0, "b" => 0, "l" => 0 }, part.dig("layout", "padding"))
    assert_equal "FILL", part.dig("sizing", "h")
    assert_in_delta 0, part["x"], 0.5
    assert_in_delta 24, button["x"], 0.5
  end

  def test_a_part_the_page_leaves_out_is_hidden_in_the_instance
    card = card_in(screen_compiler.screen(page(without: "card-description")))

    assert_equal ["card-description"], card["hidden"]
    refute card["texts"].key?("Description")
  end

  def test_an_instance_must_draw_what_the_page_draws_outside_its_properties
    card = card_component
    card["variants"][0]["tree"]["children"] << { "type" => "TEXT", "name" => "note", "characters" => "Preview only" }
    collection = Poetry::Figma::Tokens.color_collection(color_names, facts.dig("tokens", "colors"))
    compiler = Poetry::Figma::ScreenCompiler.new(
      library: [card, button_component], spacing: 4.0, radius: 10.0,
      colors: collection["variables"].to_h { |variable| [variable["name"], variable["values"]] }
    )

    assert_equal "FRAME", card_in(compiler.screen(page))["type"]
    assert_includes compiler.misses.first, "draws content outside its properties (text \"Preview only\")"
  end

  # Content no property carries but the main has a layer for (a pager's own pages) is carried as an
  # override of that layer: the page leaves out a description, and the instance hides it.
  def test_content_the_main_has_layers_for_is_carried_as_overrides
    collection = Poetry::Figma::Tokens.color_collection(color_names, facts.dig("tokens", "colors"))
    build = lambda do |library|
      Poetry::Figma::ScreenCompiler.new(library: library, spacing: 4.0, radius: 10.0,
                                        colors: collection["variables"].to_h { |each| [each["name"], each["values"]] })
    end
    card = card_component
    card["code"]["texts"].delete("Description")
    card["variants"][0]["tree"] = build.call([card, button_component]).send(:as_own, page["children"].first,
                                                                            "poetry/ui/card")
    compiler = build.call([card, button_component])
    placed = card_in(compiler.screen(page(without: "card-description")))

    assert_equal "INSTANCE", placed["type"]
    changes = placed["at"].map { |change| change.values_at("name", "visible") }

    assert_equal [["card-description", false]], changes
    assert_empty compiler.misses
  end

  # A table on a page (captured without the library's content marks): its sections are the parts the
  # library's content held, and fill the Content slot the table's main gathers them into, as one frame.
  def test_a_tables_own_sections_fill_its_content_slot
    base = facts.dig("cells", "card|default")
    box = lambda do |tag, slot, y, children = []|
      { "kind" => "element", "tag" => tag, "attrs" => { "data-slot" => slot }, "children" => children,
        "rect" => { "x" => 0, "y" => y, "w" => 300, "h" => 20 }, "declared" => {},
        "style" => base["style"].merge("display" => "block", "position" => "static", "paddingTop" => "0px",
                                       "paddingRight" => "0px", "paddingBottom" => "0px", "paddingLeft" => "0px",
                                       "borderTopWidth" => "0px", "borderRightWidth" => "0px",
                                       "borderBottomWidth" => "0px", "borderLeftWidth" => "0px", "boxShadow" => "none"),
        "colors" => base["colors"].transform_values { "rgba(0, 0, 0, 0)" } }
    end
    sections = [box.call("thead", "table-header", 0), box.call("tbody", "table-body", 20)]
    table = box.call("table", "table", 0, sections)
    table["attrs"]["data-component"] = "table"
    content = { "type" => "FRAME", "name" => "Content", "slot" => "Content", "children" => [] }
    library = { "id" => "poetry/ui/table", "name" => "Table", "axes" => [],
                "variants" => [{ "props" => {}, "key" => "default",
                                 "tree" => { "type" => "FRAME", "name" => "table", "children" => [content] } }],
                "code" => { "slots" => { "Content" => { "to" => "content", "at" => "root",
                                                        "parts" => %w[table-header table-body] } } } }
    compiler = Poetry::Figma::ScreenCompiler.new(library: [library], colors: {}, spacing: 4.0, radius: 10.0)
    placed = compiler.screen(box.call("div", "page", 0, [table]))["children"].first

    filled = placed.dig("slots", "Content")
    sections = filled.first["children"].map { |node| node["name"] }

    assert_equal "INSTANCE", placed["type"]
    # One frame, laid out as the page lays its sections out, holding them.
    assert_equal [1, %w[table-header table-body]], [filled.length, sections]
  end

  # A page that rounds a component its own way (robosite's status badges as pills, on a theme whose
  # radius is zero): the instance takes the page's corners.
  def test_an_instance_takes_the_pages_corners_where_they_differ
    rounded = page
    card = rounded["children"].first
    %w[TopLeft TopRight BottomRight BottomLeft].each { |corner| card["style"]["border#{corner}Radius"] = "33554400px" }
    placed = card_in(screen_compiler.screen(rounded))

    assert_equal({ "tl" => 9999.0, "tr" => 9999.0, "br" => 9999.0, "bl" => 9999.0 }, placed.dig("overrides", "radius"))
  end

  def test_a_swappable_icon_takes_the_pages_icon
    icon_button = JSON.parse(JSON.generate(facts.dig("cells", "button|variant=default, size=icon")))
    root = page
    root["children"] = [shift(icon_button, 24)]
    tree = { "type" => "FRAME", "name" => "button", "children" => [
      { "type" => "ICON", "name" => "icon/settings", "icon" => "settings", "swap" => "Leading", "svg" => "<svg></svg>" }
    ] }
    button = { "id" => "poetry/ui/button", "name" => "Button",
               "axes" => [{ "name" => "variant", "values" => %w[default], "default" => "default" },
                          { "name" => "size", "values" => %w[icon], "default" => "icon" }],
               "variants" => [{ "props" => { "variant" => "default", "size" => "icon" }, "key" => "k",
                                "tree" => tree }],
               "code" => { "swaps" => { "Leading" => { "name" => "leading" } } } }
    collection = Poetry::Figma::Tokens.color_collection(color_names, facts.dig("tokens", "colors"))
    compiler = Poetry::Figma::ScreenCompiler.new(
      library: [button], spacing: 4.0, radius: 10.0, icon_shapes: icon_shapes,
      colors: collection["variables"].to_h { |variable| [variable["name"], variable["values"]] }
    )
    placed = compiler.screen(root)["children"].first

    assert_equal "INSTANCE", placed["type"], compiler.misses.inspect
    assert_includes %w[icon/plus icon/circle-alert], placed.dig("swaps", "Leading")
  end

  # A plain element on the fixture card's style, as the walker reports one.
  def element(tag, rect, attrs: {}, children: [], **extra)
    base = facts.dig("cells", "card|default")
    { "kind" => "element", "id" => rand(1_000_000), "tag" => tag, "attrs" => attrs,
      "rect" => { "x" => 0, "y" => 0, "w" => 125, "h" => 36 }.merge(rect),
      "style" => base["style"].merge("display" => "block", "position" => "static", "boxShadow" => "none"),
      "colors" => base["colors"], "declared" => {}, "children" => children }.merge(extra.transform_keys(&:to_s))
  end

  def native_select_component
    tree = { "type" => "FRAME", "name" => "native-select-wrapper", "children" => [
      { "type" => "FRAME", "name" => "native-select", "children" => [text("placeholder", "Value")] }
    ] }
    { "id" => "poetry/ui/native_select", "name" => "Native Select", "axes" => [],
      "variants" => [{ "props" => {}, "key" => "default", "tree" => tree }],
      "code" => { "texts" => { "Value" => { "to" => "selected" } } } }
  end

  # A select shows the option the page chose; the wrapper around it is no structure in the way.
  def test_a_selects_chosen_option_is_its_value_text
    select = element("select", {}, attrs: { "data-slot" => "native-select" },
                                   input: { "value" => "Any job board", "placeholder" => "" })
    wrapper = element("div", {}, attrs: { "data-slot" => "native-select-wrapper", "data-component" => "native_select" },
                                 children: [select])
    root = element("div", { "w" => 200, "h" => 60 }, children: [wrapper])
    collection = Poetry::Figma::Tokens.color_collection(color_names, facts.dig("tokens", "colors"))
    compiler = Poetry::Figma::ScreenCompiler.new(
      library: [native_select_component],
      colors: collection["variables"].to_h { |variable| [variable["name"], variable["values"]] },
      spacing: 4.0, radius: 10.0, radius_names: {}
    )
    instance = nodes(compiler.screen(root)).find { |node| node["type"] == "INSTANCE" }

    assert_equal({ "Value" => "Any job board" }, instance && instance["texts"], compiler.misses.inspect)
  end

  # A select is as wide as its widest option, which the instance does not carry.
  def test_a_select_instance_keeps_chromes_width
    select = element("select", { "w" => 776 }, attrs: { "data-slot" => "native-select" },
                                               input: { "value" => "Any platform", "placeholder" => "" })
    wrapper = element("div", { "w" => 776 },
                      attrs: { "data-slot" => "native-select-wrapper", "data-component" => "native_select" },
                      children: [select])
    compiler = Poetry::Figma::ScreenCompiler.new(library: [native_select_component], colors: {}, spacing: 4.0,
                                                 radius: 10.0, radius_names: {})
    instance = nodes(compiler.screen(element("div", { "w" => 900, "h" => 60 }, children: [wrapper])))
               .find { |node| node["type"] == "INSTANCE" }

    assert_equal ["FIXED", 776], [instance.dig("sizing", "h"), instance["w"]]
  end

  def menu_component
    trigger = { "type" => "INSTANCE", "name" => "dropdown-menu-trigger", "component" => "poetry/ui/button",
                "props" => {}, "texts" => { "Label" => "Open" } }
    { "id" => "poetry/ui/dropdown_menu", "name" => "Dropdown Menu", "axes" => [],
      "variants" => [{ "props" => {}, "key" => "default",
                       "tree" => { "type" => "FRAME", "name" => "dropdown-menu", "children" => [trigger] } }],
      "code" => { "texts" => { "Trigger" => { "to" => "slot", "name" => "trigger" } } } }
  end

  # A menu whose trigger is an icon button: the menu is an instance, its trigger Button set as the page has it.
  def test_a_nested_component_takes_the_pages_variant_and_content
    button = button_on_page(with_icon: true)["children"].first
    button["attrs"] = button["attrs"].merge("data-slot" => "dropdown-menu-trigger")
    menu = element("div", {}, attrs: { "data-slot" => "dropdown-menu", "data-component" => "dropdown_menu" },
                              children: [button])
    compiler = Poetry::Figma::ScreenCompiler.new(library: [menu_component, toggled_button_component], colors: {},
                                                 spacing: 4.0, radius: 10.0, radius_names: {},
                                                 icon_shapes: icon_shapes)
    instance = nodes(compiler.screen(element("div", { "w" => 200, "h" => 60 }, children: [menu])))
               .find { |node| node["component"] == "poetry/ui/dropdown_menu" }
    trigger = instance&.dig("nested", "dropdown-menu-trigger")

    assert_equal [{ "Label" => "New" }, { "Leading" => "icon/plus" }, { "Leading icon" => true }],
                 trigger && trigger.values_at("texts", "swaps", "toggles"), compiler.misses.inspect
  end

  # A pager's page number: an icon-size Button holding "2", shown by its text boolean, its icon off.
  def test_an_icon_form_holding_text_shows_its_text
    glyph = { "type" => "ICON", "name" => "icon/settings", "icon" => "settings", "swap" => "Leading" }
    label = text("label", "Label").merge("visible" => false, "toggle" => "Text")
    tree = { "type" => "FRAME", "name" => "button", "children" => [
      { "type" => "FRAME", "name" => "icon", "toggle" => "Icon", "children" => [glyph] }, label
    ] }
    button = { "id" => "poetry/ui/button", "name" => "Button", "axes" => [],
               "variants" => [{ "props" => {}, "key" => "default", "tree" => tree }],
               "code" => { "texts" => { "Label" => { "to" => "content" } },
                           "swaps" => { "Leading" => { "name" => "leading" } } } }
    run = { "kind" => "text", "text" => "2", "lines" => 1, "rect" => { "x" => 14, "y" => 8, "w" => 8, "h" => 20 } }
    page = element("button", { "w" => 36 }, attrs: { "data-component" => "button" }, children: [run])
    compiler = Poetry::Figma::ScreenCompiler.new(library: [button], colors: {}, spacing: 4.0, radius: 10.0,
                                                 radius_names: {})
    instance = nodes(compiler.screen(element("div", { "w" => 100, "h" => 40 }, children: [page])))
               .find { |node| node["type"] == "INSTANCE" }

    assert_equal [{ "Label" => "2" }, { "Text" => true, "Icon" => false }],
                 instance&.values_at("texts", "toggles"), compiler.misses.inspect
  end

  def toggled_button_component
    glyph = { "type" => "ICON", "name" => "icon/settings", "icon" => "settings", "swap" => "Leading" }
    icon = { "type" => "FRAME", "name" => "icon", "visible" => false, "toggle" => "Leading icon",
             "children" => [glyph] }
    tree = { "type" => "FRAME", "name" => "button", "children" => [icon, text("label", "Label")] }
    { "id" => "poetry/ui/button", "name" => "Button", "axes" => [],
      "variants" => [{ "props" => {}, "key" => "default", "tree" => tree }],
      "code" => { "texts" => { "Label" => { "to" => "content" } },
                  "swaps" => { "Leading" => { "name" => "leading", "toggle" => "Leading icon" } } } }
  end

  def button_on_page(with_icon:)
    run = { "kind" => "text", "text" => "New", "lines" => 1, "rect" => { "x" => 24, "y" => 0, "w" => 30, "h" => 20 } }
    label = element("span", {}, attrs: { "data-slot" => "label" }, children: [run])
    svg = element("svg", { "w" => 16, "h" => 16 }, attrs: { "data-icon" => "plus" },
                                                   svg: facts.dig("cells", "icons|icon=plus", "svg"))
    icon = element("span", { "w" => 16, "h" => 16 }, attrs: { "data-slot" => "icon" }, children: [svg])
    button = element("button", {}, attrs: { "data-slot" => "button", "data-component" => "button" },
                                   children: with_icon ? [icon, label] : [label])
    element("div", { "w" => 200, "h" => 60 }, children: [button])
  end

  # A text button with an icon shows its component's hidden leading icon, swapped to the page's.
  def test_a_button_with_a_leading_icon_turns_its_boolean_on
    compiler = Poetry::Figma::ScreenCompiler.new(library: [toggled_button_component], colors: {}, spacing: 4.0,
                                                 radius: 10.0, radius_names: {}, icon_shapes: icon_shapes)
    with = nodes(compiler.screen(button_on_page(with_icon: true))).find { |node| node["type"] == "INSTANCE" }
    without = nodes(compiler.screen(button_on_page(with_icon: false))).find { |node| node["type"] == "INSTANCE" }

    assert_equal [{ "Leading icon" => true }, { "Leading" => "icon/plus" }, { "Label" => "New" }],
                 with && with.values_at("toggles", "swaps", "texts"), compiler.misses.inspect
    assert_equal [nil, { "Label" => "New" }], without && without.values_at("toggles", "texts")
  end

  def test_a_component_whose_content_its_properties_cannot_carry_stays_as_layers
    compiler = screen_compiler(footer: :text)
    card = card_in(compiler.screen(page))

    assert_equal "FRAME", card["type"]
    assert_equal ["Card: Footer holds more than text in this page (a button)"], compiler.misses
  end
end
