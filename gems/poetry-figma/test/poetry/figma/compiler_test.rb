# frozen_string_literal: true

require "test_helper"

# The compiler, on facts Chrome reported for real Poetry components.
class CompilerTest < Minitest::Test
  include FigmaFixtures

  def compile(key, roles = {}, path = nil)
    @compiler ||= compiler
    @compiler.variant(facts.dig("cells", key), roles: roles, self_path: path)
  end

  def test_a_button_is_a_horizontal_auto_layout_bound_to_its_tokens
    tree = compile("button|variant=default, size=default", { "label" => { text: "Label" } }, "poetry/ui/button")

    assert_equal "HORIZONTAL", tree.dig("layout", "mode")
    assert_equal %w[CENTER CENTER], tree["layout"].values_at("primary", "counter")
    assert_equal "spacing/2", tree.dig("layout", "gap", "var")
    assert_equal "primary", tree.dig("fills", 0, "var")
    assert_equal "radius-md", tree.dig("radiusVars", "tl")
    assert_equal({ "h" => "HUG", "v" => "FIXED" }, tree["sizing"])
    label = tree["children"].first

    assert_equal %w[TEXT Label primary-foreground],
                 [label["type"], label["property"], label.dig("fills", 0, "var")]
  end

  def test_an_inherited_color_is_traced_past_the_reset
    tree = compile("button|variant=outline, size=sm", { "label" => { text: "Label" } }, "poetry/ui/button")

    assert_equal "foreground", tree.dig("children", 0, "fills", 0, "var")
  end

  def test_an_icon_is_named_by_its_drawing
    tree = compile("button|variant=default, size=icon", {}, "poetry/ui/button")
    icon = nodes(tree).find { |node| node["type"] == "ICON" }

    assert_equal "plus", icon["icon"]
    refute_includes icon["svg"], "oklch("
  end

  def test_a_soft_badge_keeps_its_opacity_and_its_transparent_border_width
    tree = compile("badge|variant=destructive", { "text" => { text: "Label" } }, "poetry/ui/badge")

    assert_equal ["destructive", 0.1], tree.dig("fills", 0).values_at("var", "opacity")
    assert_in_delta(0.0, tree.dig("strokes", 0, "opacity"))
    assert_in_delta(1.0, tree.dig("strokeWeights", "t"))
  end

  def test_a_two_column_grid_becomes_a_figma_grid
    tree = compile("alert|variant=destructive",
                   { "alert-title" => { text: "Title" }, "alert-description" => { text: "Description" },
                     "icon:alert" => { swap: "Icon" } }, "poetry/ui/alert")

    assert_equal "GRID", tree.dig("layout", "mode")
    assert_equal [{ "type" => "FIXED", "value" => 16.0 }, { "type" => "FLEX", "value" => 1.0 }],
                 tree.dig("layout", "grid", "columns")
    icon = tree["children"].find { |node| node["type"] == "ICON" }

    # The icon is nudged down 2px (translate-y-0.5) in its 20px row: the middle of its cell.
    assert_equal [{ "row" => 0, "column" => 0, "rowSpan" => 1, "columnSpan" => 1, "vAlign" => "CENTER" }, "Icon"],
                 [icon["grid"], icon["swap"]]
    assert_equal(%w[Title Description], nodes(tree).filter_map { |node| node["property"] })
  end

  def test_a_card_has_slots_and_a_real_button_instance
    tree = compile("card|default",
                   { "card-title" => { text: "Title" }, "card-content" => { slot: "Content" },
                     "card-footer" => { slot: "Footer" } }, "poetry/ui/card")

    assert_equal ["VERTICAL", "spacing/6"], [tree.dig("layout", "mode"), tree.dig("layout", "gap", "var")]
    assert_equal(%w[Content Footer], tree["children"].filter_map { |node| node["slot"] })
    button = nodes(tree).find { |node| node["type"] == "INSTANCE" }

    assert_equal ["poetry/ui/button", { "variant" => "outline", "size" => "sm" }, { "Label" => "Cancel" }],
                 button.values_at("component", "props", "texts")
  end

  def test_an_input_placeholder_binds_by_value
    tree = compile("input|state=default", { "placeholder" => { text: "Placeholder" } }, "poetry/ui/input")
    placeholder = tree["children"].first

    assert_equal %w[Placeholder muted-foreground value],
                 [placeholder["property"], placeholder.dig("fills", 0, "var"), placeholder.dig("fills", 0, "matched")]
  end

  # A closed panel the walker read open: its content is kept, as a hidden
  # layer, and the layers after it sit where the page draws them.
  def test_a_closed_panel_is_a_hidden_layer_that_takes_no_part_in_the_layout
    card = JSON.parse(JSON.generate(facts.dig("cells", "card|default")))
    content = card["children"].find { |child| child.dig("attrs", "data-slot") == "card-content" }
    footer = card["children"].find { |child| child.dig("attrs", "data-slot") == "card-footer" }
    content["hidden"] = true
    footer["rect"] = footer["rect"].merge("y" => content.dig("rect", "y"))
    tree = compiler.variant(card, self_path: "poetry/ui/card")
    names = tree["children"].map { |child| [child["name"], child.fetch("visible", true)] }

    assert_equal [["card-header", true], ["card-content", false], ["card-footer", true]], names
    assert_equal "spacing/6", tree.dig("layout", "gap", "var")
  end

  # A transcript scrolled to its latest message: the frame clips what
  # overflows it and keeps its end in view, as Chrome shows it.
  def test_a_container_scrolled_to_its_end_clips_and_keeps_its_end_in_view
    card = JSON.parse(JSON.generate(facts.dig("cells", "card|default")))
    card["style"] = card["style"].merge("overflowY" => "auto")
    card["scroll"] = { "top" => 40, "left" => 0, "end" => true }
    tree = compiler.variant(card, self_path: "poetry/ui/card")

    assert tree["clips"]
    assert_equal "MAX", tree.dig("layout", "primary")
  end

  # A stylesheet's own radius (.8 where the theme writes 0.8), and one the
  # theme does not name, in a name Figma takes.
  def test_a_radius_binds_to_the_themes_name_however_it_is_written
    assert_equal "radius-md", compiler.send(:radius_var, "calc(var(--radius) * .8)", 8.0)
    assert_equal "radius/calc-var-radius-1-7", compiler.send(:radius_var, "calc(var(--radius) * 1.7)", 17.0)
  end

  def test_found_sizes_and_text_styles
    compile("card|default")

    assert_equal({ "value" => 24.0, "codeSyntax" => "calc(var(--spacing) * 6)" }, @compiler.sizes["spacing/6"])
    assert_includes @compiler.text_styles.keys, "text-base/semibold/leading-none"
    assert_empty @compiler.warnings
  end
end
