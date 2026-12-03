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
end
