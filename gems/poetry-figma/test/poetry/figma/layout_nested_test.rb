# frozen_string_literal: true

require "test_helper"
require_relative "layout_facts"

# What a Poetry component inside another carries as an instance: its variant off its root, its text, its
# controls' values, the icons on each side of its text and an icon form's text, each by its main's hints,
# and what it draws of its own beyond its main, as overrides.
class LayoutNestedTest < Minitest::Test
  include LayoutFacts

  PLUS = "icons|icon=plus"
  ALERT = "icons|icon=circle-alert"

  def icon(cell, x, name: nil)
    attrs = name ? { "data-icon" => name } : {}
    el("svg", { "x" => x, "y" => 10, "w" => 16, "h" => 16 }, attrs: attrs, svg: facts.dig("cells", cell, "svg"))
  end

  def run_at(text, x, w = 40)
    words(text, { "x" => x, "y" => 10, "w" => w })
  end

  def button(*kids, size: "default", **attrs)
    el("button", { "w" => 100, "h" => 36 },
       attrs: { "data-component" => "button", "data-size" => size }.merge(attrs.transform_keys(&:to_s)),
       children: kids)
  end

  # The instance a component became, alone in a box, compiled with these hints.
  def held(component, codes: {}, **)
    compiler_with(codes: codes, **).variant(el("div", { "w" => 300, "h" => 60 }, children: [component]))
                                   .dig("children", 0)
  end

  SWAPS = { "Leading" => { "name" => "leading", "toggle" => "Leading icon" },
            "Trailing" => { "name" => "trailing", "toggle" => "Trailing icon" } }.freeze

  def swapped(component, swaps = SWAPS)
    held(component, codes: { "poetry/ui/button" => { "swaps" => swaps } }).values_at("swaps", "toggles")
  end

  # --- texts --------------------------------------------------------------

  # A Select shows its chosen option, an Input its value or else its placeholder: each by its own hint.
  def test_a_controls_value_or_placeholder_goes_to_the_property_its_hint_names
    codes = { "poetry/ui/select" => { "texts" => { "Value" => { "to" => "selected" } } },
              "poetry/ui/input" => { "texts" => { "Placeholder" => { "to" => "option", "name" => "placeholder" } } } }
    components = %w[poetry/ui/select poetry/ui/input]
    control = el("select", { "w" => 120, "h" => 36 }, input: { "value" => "Ruby" })
    select = el("div", { "w" => 120, "h" => 36 }, attrs: { "data-component" => "select" }, children: [control])
    input = el("input", { "w" => 120, "h" => 36 }, attrs: { "data-component" => "input" },
                                                   input: { "value" => "", "placeholder" => "Filter" })

    assert_equal({ "Value" => "Ruby" }, held(select, codes: codes, components: components)["texts"])
    assert_equal({ "Placeholder" => "Filter" }, held(input, codes: codes, components: components)["texts"])
  end

  # Only those two hints read a control: a text the content sets, or an option of another name, does not.
  def test_other_hints_read_no_control
    hints = { "Label" => { "to" => "content" }, "Note" => { "to" => "option", "name" => "value" },
              "Hint" => { "to" => "content", "name" => "placeholder" } }
    field = el("input", { "x" => 40, "w" => 40, "h" => 20 }, input: { "value" => "typed" })

    assert_equal({ "Label" => "Go" },
                 held(button(run_at("Go", 8), field), codes: { "poetry/ui/button" => { "texts" => hints } })["texts"])
  end

  # A control inside a component the instance holds is that component's, not the instance's.
  def test_a_control_of_a_nested_component_is_not_read
    codes = { "poetry/ui/select" => { "texts" => { "Value" => { "to" => "selected" } } } }
    control = el("select", { "w" => 80, "h" => 36 }, input: { "value" => "Ruby" })
    inner = el("div", { "w" => 80, "h" => 36 }, attrs: { "data-component" => "badge" }, children: [control])
    select = el("div", { "w" => 120, "h" => 36 }, attrs: { "data-component" => "select" }, children: [inner])

    assert_nil held(select, codes: codes, components: %w[poetry/ui/select poetry/ui/badge])["texts"]
  end

  # --- an icon form's text ------------------------------------------------

  # A pager's page number: an icon-sized Button drawing text and no icon shows its text, not its icon.
  def test_an_icon_form_holding_text_shows_its_text
    assert_equal({ "Text" => true, "Icon" => false }, held(button(run_at("3", 14, 8), size: "icon"))["toggles"])
  end

  def test_an_icon_form_holding_an_icon_or_nothing_or_a_text_form_shows_as_its_main
    with_icon = button(icon(PLUS, 10, name: "plus"), run_at("Add", 30), size: "icon")
    blank = button(run_at("  ", 14, 8), size: "icon")

    assert_nil held(with_icon)["toggles"]
    assert_nil held(button(size: "icon"))["toggles"]
    assert_nil held(blank)["toggles"]
    assert_nil held(button(run_at("3", 14, 8)))["toggles"]
  end

  # Any of its texts shown is enough: its label, though the field it holds shows nothing.
  def test_an_icon_form_shows_its_text_when_any_property_holds_some
    codes = { "poetry/ui/button" => { "texts" => { "Field" => { "to" => "option", "name" => "placeholder" } } } }
    field = el("input", { "x" => 20, "w" => 20, "h" => 20 }, input: { "value" => "", "placeholder" => "" })

    assert_equal({ "Text" => true, "Icon" => false },
                 held(button(run_at("3", 4, 8), field, size: "icon"), codes: codes)["toggles"])
  end

  # --- icons --------------------------------------------------------------

  # An icon-only Button's icon is its first, whichever slot hint names it; a hint with a toggle turns
  # nothing on, as the icon is all it draws.
  def test_an_icon_forms_first_icon_goes_to_each_swap
    two = button(icon(PLUS, 10, name: "plus"), icon(ALERT, 30, name: "circle-alert"), size: "icon")

    assert_equal [{ "Icon" => "icon/plus" }, nil], swapped(two, { "Icon" => { "name" => "icon" } })
    assert_equal [{ "Icon" => "icon/plus" }, nil],
                 swapped(two, { "Icon" => { "name" => "icon", "toggle" => "Show icon" } })
  end

  # A text Button's icon goes to the slot on its side of the text, and turns that slot's boolean on; a
  # slot hint with no boolean takes none.
  def test_a_text_forms_icon_goes_to_the_slot_on_its_side
    leading = button(icon(PLUS, 8, name: "plus"), run_at("Previous", 28, 60))

    assert_equal [{ "Leading" => "icon/plus" }, { "Leading icon" => true }], swapped(leading)
    assert_equal [nil, nil], swapped(leading, { "Leading" => { "name" => "leading" } })
  end

  # An icon between two runs of text, or on a text with none, is on neither side.
  def test_an_icon_between_texts_or_without_one_is_on_no_side
    between = button(run_at("Page", 10, 20), icon(PLUS, 50, name: "plus"), run_at("of 3", 60, 20))

    assert_equal [nil, nil], swapped(between)
    assert_equal [nil, nil], swapped(button(icon(PLUS, 8, name: "plus")))
  end

  # The sides meet the text's ends: an icon where the text starts is not before it, one where it ends is
  # after it.
  def test_the_sides_meet_the_texts_ends
    assert_equal [nil, nil], swapped(button(icon(PLUS, 10, name: "plus"), run_at("Next", 10, 70)))
    assert_equal [{ "Trailing" => "icon/plus" }, { "Trailing icon" => true }],
                 swapped(button(run_at("Next", 10, 70), icon(PLUS, 80, name: "plus")))
  end

  # An icon no name is known for, or one a component inside the Button draws, is not the Button's.
  def test_an_unnamed_icon_or_a_nested_components_is_not_swapped_in
    unknown = el("svg", { "x" => 8, "y" => 10, "w" => 16, "h" => 16 },
                 svg: '<svg viewBox="0 0 24 24"><circle r="4"/></svg>')
    badge = el("span", { "x" => 8, "w" => 20, "h" => 20 }, attrs: { "data-component" => "badge" },
                                                           children: [icon(PLUS, 8, name: "plus")])

    assert_equal [nil, nil], swapped(button(unknown, run_at("Previous", 28, 60)))
    assert_equal [nil, nil], swapped(button(badge, run_at("Previous", 28, 60)))
  end

  # A Button with an icon and no swap hints carries none.
  def test_an_icon_without_swap_hints_is_not_swapped
    assert_nil held(button(icon(PLUS, 8, name: "plus"), run_at("Previous", 28, 60)))["swaps"]
  end

  # The icon a swap names is drawn into the plan's icons as a main's, in black.
  def test_a_swapped_icon_is_drawn_black_into_the_plans_icons
    built = compiler_with(codes: { "poetry/ui/button" => { "swaps" => SWAPS } })
    built.variant(el("div", { "w" => 300, "h" => 60 }, children: [button(icon(PLUS, 8), run_at("Add", 28))]))

    assert_includes built.icons.fetch("plus"), 'stroke="#000000"'
  end

  # --- the instance's own properties ----------------------------------------

  def badge(*kids, **attrs)
    el("span", { "w" => 40, "h" => 20 }, attrs: { "data-component" => "badge" }.merge(attrs.transform_keys(&:to_s)),
                                         children: kids)
  end

  # Its style axes off its root's data attributes: only those named for it, and only those it has.
  def test_an_instance_takes_the_axes_its_root_sets
    axes = { "poetry/ui/badge" => %w[variant] }
    both = badge("data-variant": "secondary", "data-size": "sm")

    assert_equal({ "variant" => "secondary" }, held(both, components: axes)["props"])
    assert_equal({ "size" => "sm" }, held(badge("data-size": "sm"))["props"])
  end

  # Its text goes to its text property; an icon-only control's accessible name when it draws none.
  def test_an_instance_carries_its_text_or_else_its_accessible_name
    assert_equal({ "Label" => "Save" }, held(button(run_at("Save", 8), "aria-label": "Save draft"))["texts"])
    assert_equal({ "Label" => "Close" }, held(button(icon(PLUS, 10, name: "plus"), "aria-label": "Close"))["texts"])
  end

  # A component whose content sets no text property carries no text.
  def test_an_instance_without_a_text_property_carries_no_text
    silent = { "poetry/ui/badge" => nil }

    assert_nil held(badge(run_at("New", 4)), text_properties: silent)["texts"]
    assert_nil held(badge("aria-label": "Status"), text_properties: silent)["texts"]
  end

  # An instance that hugs and draws only what its main does carries no overrides and no alignment.
  def test_an_instance_drawing_its_mains_content_carries_no_overrides
    node = held(button(run_at("Save", 8)))

    refute node.key?("at")
    refute node.key?("align")
  end

  # --- content of its own -------------------------------------------------

  def card(*kids, **attrs)
    el("div", { "w" => 200, "h" => 40 }, attrs: { "data-component" => "card" }.merge(attrs.transform_keys(&:to_s)),
                                         style: LayoutFacts::ROW, children: kids)
  end

  def text_at(text, x)
    label(text, { "x" => x, "y" => 10 }, 20)
  end

  # A compiler that knows the card's main as compiled from these layers (by another compiler, so its icons
  # and warnings are not this one's), for these props.
  def knowing(main, props: {}, axes: [], **)
    tree = compiler_with(**).variant(main, self_path: "poetry/ui/card")
    built = compiler_with(**)
    built.main("poetry/ui/card", axes, [{ "props" => props, "tree" => tree }])
    built
  end

  def page(built, *kids, self_path: nil)
    built.variant(el("div", { "w" => 300, "h" => 80 }, children: kids), self_path: self_path)
  end

  # Laid over the main of its own variant, every other axis at its default.
  def test_own_content_is_laid_over_the_main_of_its_variant
    axes = [{ "name" => "variant", "default" => "default" }]
    outline = knowing(card(text_at("A", 0), text_at("B", 40)), props: { "variant" => "outline" }, axes: axes)

    assert_equal [{ "path" => [1], "name" => "span", "visible" => false }],
                 page(outline, card(text_at("A", 0), "data-variant": "outline")).dig("children", 0, "at")
    plain = knowing(card(text_at("A", 0), text_at("B", 40)), props: { "variant" => "default" }, axes: axes)

    assert_equal [{ "path" => [1], "name" => "span", "visible" => false }],
                 page(plain, card(text_at("A", 0))).dig("children", 0, "at")
  end

  # Content the main has no layer for cannot be overridden: said, naming the component it sits in.
  def test_content_the_main_has_no_layer_for_is_said
    built = knowing(card(text_at("A", 0)))
    page(built, card(text_at("A", 0), text_at("B", 40)))
    page(built, card(text_at("A", 0), text_at("B", 40)), self_path: "poetry/ui/alert")

    assert_equal ["card: draws content its main has no layer for",
                  "card in alert: draws content its main has no layer for"], built.warnings.grep(/no layer/)
  end

  # Compiled as its own variant, the instance draws an icon the plan keeps only for an override: drawing
  # just what its main draws, it leaves the plan's icons, warnings and origins as they were.
  def test_own_content_like_the_mains_leaves_the_plan_as_it_was
    uneven = %w[0 30 44].map.with_index do |y, index|
      el("div", { "x" => index * 50, "y" => y.to_i, "w" => 40 }, colors: filled)
    end
    main = card(icon(PLUS, 0), *uneven)
    built = knowing(main)
    first = el("div", { "w" => 20, "h" => 20 }, colors: filled)
    tree = page(built, first,
                card(icon(PLUS, 0), *uneven).merge("rect" => { "x" => 0, "y" => 20, "w" => 200, "h" => 40 }))

    refute tree.dig("children", 1).key?("at")
    assert_empty built.icons
    assert_empty built.warnings
    assert_equal first["id"], built.origins["0"]["id"]
  end

  # A pager's Previous Button, a part of the card, with another icon than its main's: the override swaps the
  # icon in, and the plan keeps it.
  def test_own_content_that_swaps_an_icon_keeps_it_in_the_plan
    codes = { "poetry/ui/button" => { "swaps" => SWAPS } }
    previous = lambda do |cell, name|
      button(icon(cell, 8, name: name), run_at("Prev", 28), "data-slot": "card-action")
    end
    built = knowing(card(previous.call(PLUS, "plus")), codes: codes)
    tree = page(built, card(previous.call(ALERT, "circle-alert")))

    swap = { "swaps" => { "Leading" => "icon/circle-alert" } }

    assert_equal [{ "path" => [0], "name" => "card-action", "nested" => swap }], tree.dig("children", 0, "at")
    assert_includes built.icons.keys, "circle-alert"
  end

  # --- alignment ----------------------------------------------------------

  # A Badge stretched across its column sets what it hugs where its own layout does: here its content,
  # centred in it (its hidden parts aside). Its main, which hugs, sets it left.
  def test_a_stretched_instance_aligns_its_content_as_its_layout_does
    centred = el("span", { "x" => 70, "w" => 160 }, colors: filled)
    aside = el("span", { "w" => 20 }, colors: filled, hidden: true)
    node = held(badge(centred, aside).merge("rect" => { "x" => 0, "y" => 0, "w" => 300, "h" => 20 }))

    assert_equal %w[FILL CENTER], [node.dig("sizing", "h"), node["align"]]
  end

  # One that hugs is its main's size, so its main's alignment is its own.
  def test_a_hugging_instance_aligns_as_its_main
    centred = LayoutFacts::COLUMN.merge("display" => "inline-flex", "alignItems" => "center")
    kids = [el("span", { "x" => 10, "w" => 20 }, colors: filled), el("span", { "y" => 20, "w" => 40 }, colors: filled)]
    node = held(el("span", { "w" => 40, "h" => 40 }, attrs: { "data-component" => "badge" }, style: centred,
                                                     children: kids))

    assert_equal "HUG", node.dig("sizing", "h")
    refute node.key?("align")
  end
end
