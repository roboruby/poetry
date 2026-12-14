# frozen_string_literal: true

require "test_helper"
require_relative "compiler_facts"

# The frames a component's root gathers its items and its content into, so a
# designer can fill them as slots: laid out as the root laid them out, at the
# place and size of what they hold, the root's own markup left outside.
class CompilerSlotsTest < Minitest::Test
  include FigmaFixtures
  include CompilerFacts

  CENTRED = { "rowGap" => "8px", "alignItems" => "center" }.freeze
  ITEMS = { "items:menu-item" => { items: "Items" } }.freeze
  CONTENT = { "content:root" => { content: "Content" } }.freeze

  # A label, two parts between, and a footer, in a column that centres them 8 px apart.
  def menu(part, attrs = {}, second_y: 56)
    kids = [el("div", { "w" => 200 }, attrs: { "data-slot" => "menu-label" }),
            el("div", { "x" => 5, "y" => 28, "w" => 190 }, attrs: { "data-slot" => part }.merge(attrs)),
            el("div", { "x" => 3, "y" => second_y, "w" => 194, "h" => 24 },
               attrs: { "data-slot" => part }.merge(attrs)),
            el("div", { "y" => second_y + 32, "w" => 200 }, attrs: { "data-slot" => "menu-footer" })]
    flex({ "w" => 200, "h" => second_y + 52 }, kids, direction: "column", style: CENTRED)
  end

  # The frame a slot wraps, without what it holds.
  def wrapper(name, height: 52)
    { "type" => "FRAME", "name" => name, "slot" => name, "x" => 3, "y" => 28, "w" => 194, "h" => height,
      "sizing" => { "h" => "FILL", "v" => "HUG" }, "fills" => [], "clips" => false,
      "layout" => { "mode" => "VERTICAL", "primary" => "MIN", "counter" => "CENTER", "gap" => { "value" => 8.0 },
                    "padding" => { "t" => 0, "r" => 0, "b" => 0, "l" => 0 } } }
  end

  def test_the_items_under_a_root_are_gathered_into_their_slot_where_they_stood
    tree = compiler.variant(menu("menu-item"), roles: ITEMS)
    slot = tree["children"][1]

    assert_equal %w[menu-label Items menu-footer], names(tree)
    assert_equal wrapper("Items"), slot.except("children")
    assert_equal([[2, 0], [0, 28]], slot["children"].map { |item| item.values_at("x", "y") })
  end

  def test_a_grid_root_keeps_its_items_and_content_where_they_are
    grid = { "display" => "grid", "gridTemplateColumns" => "100px 100px", "gridTemplateRows" => "20px" }
    attrs = { "data-slot" => "menu-item", "data-figma-content" => "" }
    kids = [el("div", attrs: attrs), el("div", { "x" => 100 }, attrs: attrs)]
    root = el("div", { "w" => 200, "h" => 20 }, style: grid, children: kids)

    assert_equal %w[menu-item menu-item], names(compiler.variant(root, roles: ITEMS))
    assert_equal %w[menu-item menu-item], names(compiler.variant(root, roles: CONTENT))
  end

  def test_the_content_in_a_root_is_gathered_into_its_slot_and_the_footer_after_it_stays
    tree = compiler.variant(menu("row", { "data-figma-content" => "" }), roles: CONTENT)

    assert_equal %w[menu-label Content menu-footer], names(tree)
    assert_equal wrapper("Content"), tree["children"][1].except("children")
  end

  def test_the_spacer_between_two_parts_of_the_content_goes_into_its_slot
    tree = compiler.variant(menu("row", { "data-figma-content" => "" }, second_y: 76), roles: CONTENT)
    slot = tree["children"][1]

    assert_equal %w[menu-label Content menu-footer], names(tree)
    assert_equal %w[row spacer row], names(slot)
  end

  def test_content_with_the_roots_own_markup_between_its_parts_is_left_as_it_is
    marked = { "data-figma-content" => "" }
    kids = [el("div", attrs: marked), el("div", { "y" => 20 }), el("div", { "y" => 40 }, attrs: marked)]
    tree = compiler.variant(el("div", { "w" => 200, "h" => 60 }, children: kids), roles: CONTENT)

    assert_equal %w[div div div], names(tree)
  end

  def test_no_content_slot_without_its_role_or_without_content
    plain = compiler.variant(menu("row", { "data-figma-content" => "" }))
    unmarked = compiler.variant(menu("row"), roles: CONTENT)

    assert_equal %w[menu-label row row menu-footer], names(plain)
    assert_equal %w[menu-label row row menu-footer], names(unmarked)
  end

  def test_no_items_slot_without_items
    assert_equal %w[menu-label row row menu-footer], names(compiler.variant(menu("row"), roles: ITEMS))
  end
end
