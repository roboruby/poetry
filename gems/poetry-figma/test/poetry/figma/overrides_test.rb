# frozen_string_literal: true

require "test_helper"

# An instance showing content of its own: the page's tree laid over its main's.
class OverridesTest < Minitest::Test
  def link(label, variant = "ghost")
    { "type" => "INSTANCE", "name" => "pagination-link", "component" => "poetry/ui/button",
      "props" => { "size" => "icon", "variant" => variant }, "texts" => { "Label" => label } }
  end

  def item(child) = { "type" => "FRAME", "name" => "pagination-item", "children" => [child] }

  def ellipsis
    icon = { "type" => "ICON", "name" => "icon/ellipsis", "icon" => "ellipsis" }
    item({ "type" => "FRAME", "name" => "pagination-ellipsis", "children" => [icon] })
  end

  def pager(*items) = { "type" => "FRAME", "name" => "pagination", "children" => items }

  # Pagination's main shows 1 … 3 4 5 … 10 with 4 current; a table's pager shows 1 2 3 with 2 current.
  # The current page lands on the main's current one, so only numbers change and the rest is hidden.
  def test_a_pager_with_fewer_pages_hides_the_rest_and_renumbers_the_ones_it_keeps
    main = pager(item(link("1")), ellipsis, item(link("3")), item(link("4", "outline")), item(link("5")), ellipsis,
                 item(link("10")))
    page = pager(item(link("1")), item(link("2", "outline")), item(link("3")))
    changes = Poetry::Figma::Overrides.between(main, page)

    hidden = changes.select { |change| change["visible"] == false }.map { |change| change["path"] }

    assert_equal [[1], [2], [5], [6]], hidden
    assert_equal({ [3, 0] => { "texts" => { "Label" => "2" } }, [4, 0] => { "texts" => { "Label" => "3" } } },
                 changes.select { |change| change["nested"] }.to_h { |change| [change["path"], change["nested"]] })
  end

  def test_content_the_main_has_no_layer_for_gives_nil
    main = pager(item(link("1")))
    page = pager(item(link("1")), ellipsis)

    assert_nil Poetry::Figma::Overrides.between(main, page)
  end

  # A field's typed value is drawn in the foreground color where the main draws its placeholder muted;
  # the text itself is the instance's property to set.
  def test_a_text_drawn_in_another_color_takes_its_fills_but_a_property_keeps_its_characters
    muted = [{ "r" => 0.45, "g" => 0.45, "b" => 0.45, "opacity" => 1.0, "var" => "muted-foreground" }]
    strong = [{ "r" => 0.04, "g" => 0.04, "b" => 0.04, "opacity" => 1.0, "var" => "foreground" }]
    main = { "type" => "FRAME", "name" => "input", "children" => [
      { "type" => "TEXT", "name" => "placeholder", "property" => "Placeholder", "characters" => "Search",
        "fills" => muted }
    ] }
    page = { "type" => "FRAME", "name" => "input", "children" => [
      { "type" => "TEXT", "name" => "span", "characters" => "inv", "fills" => strong }
    ] }

    assert_equal [{ "path" => [0], "name" => "placeholder", "fills" => strong }],
                 Poetry::Figma::Overrides.between(main, page)
  end

  # An icon-only button's icon drawn bare on the page, boxed in the main, and swapped: nothing to override.
  def test_a_bare_icon_matches_the_mains_boxed_one_and_a_swap_is_left_to_the_instance
    main = { "type" => "FRAME", "name" => "button", "children" => [
      { "type" => "FRAME", "name" => "icon", "toggle" => "Icon",
        "children" => [{ "type" => "ICON", "name" => "icon/settings", "icon" => "settings", "swap" => "Leading" }] }
    ] }
    page = { "type" => "FRAME", "name" => "tooltip-trigger",
             "children" => [{ "type" => "ICON", "name" => "icon/plus", "icon" => "plus" }] }

    assert_empty Poetry::Figma::Overrides.between(main, page)
  end

  # A field the page leaves without a placeholder: the property holds the empty text, the layer stays shown,
  # so what a designer types into the property shows.
  def test_a_text_a_property_carries_is_never_hidden
    main = { "type" => "FRAME", "name" => "input", "children" => [
      { "type" => "TEXT", "name" => "placeholder", "property" => "Placeholder", "characters" => "you@example.com" }
    ] }
    page = { "type" => "FRAME", "name" => "input", "children" => [
      { "type" => "TEXT", "name" => "placeholder", "characters" => "", "visible" => false }
    ] }

    assert_empty Poetry::Figma::Overrides.between(main, page)
  end

  # A page that sets a component's labels its own way (robosite's pager in bold capitals): the components
  # the instance holds take that look, by their text layer's name.
  def test_a_held_component_takes_the_pages_text_look
    look = { "label" => { "style" => "text-sm/bold", "case" => "UPPER" } }
    page = pager(item(link("1").merge("textLooks" => look)))

    assert_equal [{ "path" => [0, 0], "name" => "pagination-link", "nested" => { "textLooks" => look } }],
                 Poetry::Figma::Overrides.between(pager(item(link("1"))), page)
  end

  # An avatar image where the main's icon button draws an icon: the icon's box takes the image and the
  # page's corners, and its icon (renamed by any swap) is hidden by place.
  def test_an_image_where_the_main_draws_an_icon_fills_the_icons_box
    image = { "data" => "iVBOR", "scaleMode" => "FILL" }
    round = { "tl" => 9999.0, "tr" => 9999.0, "br" => 9999.0, "bl" => 9999.0 }
    box = { "type" => "FRAME", "name" => "icon", "toggle" => "Icon",
            "children" => [{ "type" => "ICON", "name" => "icon/settings", "icon" => "settings", "swap" => "Leading" }] }
    main = { "type" => "FRAME", "name" => "button", "children" => [box] }
    avatar = { "type" => "FRAME", "name" => "img", "image" => image, "w" => 24, "h" => 24, "radius" => round }
    page = { "type" => "FRAME", "name" => "dropdown-menu-trigger", "children" => [avatar] }

    assert_equal [{ "path" => [0, 0], "name" => nil, "visible" => false },
                  { "path" => [0], "name" => "icon", "image" => image, "radius" => round }],
                 Poetry::Figma::Overrides.between(main, page)
  end

  # --- one layer against the page's: what changes, and how many ------------------------------

  Overrides = Poetry::Figma::Overrides
  IMAGE = { "data" => "iVBOR", "scaleMode" => "FILL" }.freeze
  SQUARE = { "tl" => 0, "tr" => 0, "br" => 0, "bl" => 0 }.freeze

  def frame_of(name, *children, **extra)
    { "type" => "FRAME", "name" => name, "children" => children }.merge(extra.transform_keys(&:to_s))
  end

  def text_of(name, characters, **extra)
    { "type" => "TEXT", "name" => name, "characters" => characters }.merge(extra.transform_keys(&:to_s))
  end

  def icon_of(drawing, **extra)
    { "type" => "ICON", "name" => "icon/#{drawing}", "icon" => drawing }.merge(extra.transform_keys(&:to_s))
  end

  def held(component, **extra)
    { "type" => "INSTANCE", "name" => "link", "component" => component }.merge(extra.transform_keys(&:to_s))
  end

  # An icon button's box around its icon, as the main draws it.
  def box(drawing = "settings", **extra) = frame_of("icon", icon_of(drawing), **extra)

  def test_a_layer_the_page_hides_is_hidden_and_one_it_shows_is_shown
    main = frame_of("row", frame_of("a", text_of("t", "x")), frame_of("b", visible: false))
    page = frame_of("row", frame_of("a", text_of("t", "changed"), visible: false), frame_of("b"))

    assert_equal [{ "path" => [0], "name" => "a", "visible" => false },
                  { "path" => [1], "name" => "b", "visible" => true }], Overrides.between(main, page)
  end

  def test_a_layer_a_boolean_shows_is_left_to_the_instances_toggles
    main = frame_of("row", frame_of("icon", visible: false, toggle: "Icon"), frame_of("badge", toggle: "Badge"))

    assert_empty Overrides.between(main, frame_of("row", frame_of("icon")))
  end

  def test_a_layer_already_hidden_or_carrying_a_property_is_never_hidden_again
    main = frame_of("row", frame_of("a"), frame_of("gone", visible: false),
                    text_of("hint", "Optional", property: "Hint"))

    assert_empty Overrides.between(main, frame_of("row", frame_of("a")))
  end

  def test_an_icon_is_the_same_drawing_or_one_a_swap_holds
    assert_equal [0, []], Overrides.node(icon_of("plus"), icon_of("plus"), [0])
    assert_equal [0, []], Overrides.node(icon_of("settings", swap: "Leading"), icon_of("plus"), [0])
    assert_nil Overrides.node(icon_of("settings"), icon_of("plus"), [0])
  end

  def test_a_layer_is_the_same_by_its_type_and_name_unless_it_is_an_icon_or_a_carried_text
    pairs = [[text_of("label", "x"), frame_of("label")], [frame_of("a"), frame_of("b")], [frame_of("a"), frame_of("a")],
             [icon_of("settings"), icon_of("plus")],
             [text_of("placeholder", "x", property: "Placeholder"), text_of("span", "y")]]

    assert_equal([false, false, true, true, true], pairs.map { |main, page| Overrides.same_layer?(main, page) })
  end

  def test_whether_a_layer_is_shown_carried_or_boxes_an_icon
    assert_equal([true, true, false], [{}, { "visible" => true }, { "visible" => false }].map { Overrides.shown?(it) })
    assert_equal([true, false, false, false],
                 [text_of("a", "x", property: "A"), text_of("a", "x"), text_of("a", "x", property: nil),
                  frame_of("a", property: "A")].map { Overrides.carried?(it) })
    assert_equal([true, false, false], [box, frame_of("a", icon_of("x"), icon_of("y")), frame_of("a")]
      .map { Overrides.boxes_icon?(it) })
  end

  def test_only_a_frame_holding_one_icon_boxes_the_pages_bare_icon_or_image
    held_icon = held("poetry/ui/button", name: "icon", children: [icon_of("settings")])

    assert_nil Overrides.node(frame_of("icon", icon_of("settings"), text_of("label", "Go")), icon_of("settings"), [0])
    assert_nil Overrides.node(held_icon, icon_of("settings"), [0])
    assert_nil Overrides.node(held_icon, frame_of("img", image: IMAGE), [0])
    assert_equal [0, []], Overrides.node(frame_of("img"), frame_of("img", image: IMAGE), [0])
  end

  def test_an_image_box_without_corners_is_square_and_a_box_the_main_hides_is_shown_unless_a_boolean_does
    image = frame_of("img", image: IMAGE)
    hidden = { "path" => [0, 0], "name" => nil, "visible" => false }
    change = { "path" => [0], "name" => "icon", "image" => IMAGE, "radius" => SQUARE }

    assert_equal [2, [hidden, change]], Overrides.node(box, image, [0])
    assert_equal [2, [hidden, change.merge("visible" => true)]], Overrides.node(box(visible: false), image, [0])
    assert_equal [2, [hidden, change]], Overrides.node(box(visible: false, toggle: "Icon"), image, [0])
  end

  def test_a_bare_icon_shows_the_box_the_main_hides_unless_a_boolean_does
    shown = { "path" => [0], "name" => "icon", "visible" => true }

    assert_equal [1, [shown]], Overrides.node(box(visible: false), icon_of("settings"), [0])
    assert_equal [0, []], Overrides.node(box, icon_of("settings"), [0])
    assert_equal [0, []], Overrides.node(box(visible: false, toggle: "Icon"), icon_of("settings"), [0])
    hidden_icon = frame_of("icon", icon_of("settings", visible: false), visible: false)

    assert_equal [2, [shown, { "path" => [0, 0], "name" => "icon/settings", "visible" => true }]],
                 Overrides.node(hidden_icon, icon_of("settings"), [0])
  end

  def test_a_bare_icon_of_another_drawing_has_no_layer_in_the_mains_box
    assert_nil Overrides.between(frame_of("button", box), frame_of("button", icon_of("plus")))
  end

  def test_an_instance_of_another_component_is_not_the_mains
    main = frame_of("row", held("poetry/ui/button", props: { "variant" => "ghost" }))

    assert_nil Overrides.between(main, frame_of("row", held("poetry/ui/badge", props: { "variant" => "outline" })))
  end

  def test_a_held_component_counts_each_value_it_changes
    main = held("poetry/ui/button", props: { "variant" => "ghost" }, texts: { "Label" => "1", "Hint" => "a" })
    page = held("poetry/ui/button", props: { "variant" => "outline" }, texts: { "Label" => "2", "Hint" => "a" })

    assert_equal [2, [{ "path" => [3], "name" => "link",
                        "nested" => { "props" => { "variant" => "outline" }, "texts" => { "Label" => "2" } } }]],
                 Overrides.node(main, page, [3])
  end

  # A component the page's instance holds changes layers deeper in it; the outer instance overrides those, by
  # their place inside this one.
  def test_layers_deeper_in_a_held_component_are_overridden_from_the_outer_instance
    deeper = { "path" => [0, 1], "name" => "chevron", "visible" => false }
    main = held("poetry/ui/button", props: { "variant" => "ghost" })
    page = held("poetry/ui/button", props: { "variant" => "outline" }, at: [deeper])

    assert_equal [2, [{ "path" => [3], "name" => "link", "nested" => { "props" => { "variant" => "outline" } } },
                      deeper.merge("path" => [3, 0, 1])]],
                 Overrides.node(main, page, [3])
    assert_equal [0, []], Overrides.node(main.merge("at" => [deeper]), page.merge("props" => main["props"]), [3])
    # What the main changes inside it, the page would have to undo.
    assert_nil Overrides.node(main.merge("at" => [deeper.merge("visible" => true)]), page, [3])
  end

  def test_a_text_no_property_carries_takes_the_pages_characters_and_keeps_its_fills_where_the_page_has_none
    muted = [{ "r" => 0.45, "g" => 0.45, "b" => 0.45, "opacity" => 1.0, "var" => "muted-foreground" }]

    assert_equal [1, [{ "path" => [0], "name" => "title", "characters" => "Orders" }]],
                 Overrides.node(text_of("title", "Pagination"), text_of("title", "Orders"), [0])
    assert_equal [0, []], Overrides.node(text_of("title", "Orders", fills: muted), text_of("title", "Orders"), [0])
  end

  def test_passing_a_layer_the_main_already_hides_costs_nothing
    main = frame_of("row", frame_of("h", visible: false), frame_of("f"))

    assert_equal [0, []], Overrides.children(main, frame_of("row", frame_of("f")), [])
  end
end
