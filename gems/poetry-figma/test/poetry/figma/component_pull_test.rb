# frozen_string_literal: true

require "test_helper"
require "yaml"

class ComponentPullTest < Minitest::Test
  # The one element of a list that must have exactly one.
  def sole(list)
    assert_equal 1, list.length, list.inspect[0, 300]
    list.first
  end

  BLACK = { "r" => 0.09, "g" => 0.09, "b" => 0.09, "opacity" => 1.0, "var" => "primary" }.freeze
  WHITE = { "r" => 0.98, "g" => 0.98, "b" => 0.98, "opacity" => 1.0, "var" => "primary-foreground" }.freeze

  def tree
    {
      "type" => "FRAME", "name" => "button", "x" => 0, "y" => 0, "w" => 80, "h" => 36,
      "sizing" => { "h" => "HUG", "v" => "FIXED" },
      "layout" => { "mode" => "HORIZONTAL", "gap" => { "value" => 8, "var" => "spacing/2" },
                    "padding" => { "t" => 8, "r" => 16, "b" => 8, "l" => 16,
                                   "vars" => { "t" => "spacing/2", "r" => "spacing/4", "b" => "spacing/2",
                                               "l" => "spacing/4" } } },
      "radius" => { "tl" => 8, "tr" => 8, "br" => 8, "bl" => 8 },
      "radiusVars" => { "tl" => "radius-md", "tr" => "radius-md", "br" => "radius-md", "bl" => "radius-md" },
      "fills" => [BLACK],
      "children" => [{ "type" => "TEXT", "name" => "text", "characters" => "Button", "style" => "text-sm/medium",
                       "fills" => [WHITE], "x" => 16, "y" => 8, "w" => 48, "h" => 20 }]
    }
  end

  # What the plugin reads back from a variant nobody touched.
  def state
    {
      "name" => "variant=default", "type" => "COMPONENT", "layout" => "HORIZONTAL", "padding" => [8, 16, 8, 16],
      "gap" => 8, "radius" => [8, 8, 8, 8], "fills" => [BLACK], "strokes" => [], "strokeWeights" => [0, 0, 0, 0],
      "opacity" => 1, "effects" => [], "sizing" => %w[HUG FIXED], "h" => 36,
      "vars" => { "paddingTop" => "spacing/2", "paddingRight" => "spacing/4", "paddingBottom" => "spacing/2",
                  "paddingLeft" => "spacing/4", "itemSpacing" => "spacing/2", "topLeftRadius" => "radius-md",
                  "topRightRadius" => "radius-md", "bottomRightRadius" => "radius-md",
                  "bottomLeftRadius" => "radius-md" },
      "children" => [{ "name" => "text", "type" => "TEXT", "path" => "0", "characters" => "Button",
                       "style" => "text-sm/medium", "fills" => [WHITE] }]
    }
  end

  def plan
    variants = %w[default outline].map do |name|
      { "id" => "poetry/ui/button#variant=#{name}", "key" => "variant=#{name}", "hash" => "h-#{name}",
        "props" => { "variant" => name }, "tree" => tree }
    end
    {
      "components" => [{ "id" => "poetry/ui/button", "name" => "Button", "variants" => variants }],
      "collections" => [
        { "variables" => [
          { "name" => "primary", "type" => "COLOR", "codeSyntax" => "var(--primary)",
            "values" => { "light" => { "r" => 0.09, "g" => 0.09, "b" => 0.09, "a" => 1.0 } } },
          { "name" => "accent", "type" => "COLOR", "codeSyntax" => "var(--accent)",
            "values" => { "light" => { "r" => 0.96, "g" => 0.96, "b" => 0.96, "a" => 1.0 } } }
        ] },
        { "variables" => [
          { "name" => "spacing/4", "type" => "FLOAT", "codeSyntax" => "calc(var(--spacing) * 4)",
            "values" => { "default" => 16 } },
          { "name" => "radius-sm", "type" => "FLOAT", "codeSyntax" => "var(--radius-sm)",
            "values" => { "default" => 6 } },
          { "name" => "radius-md", "type" => "FLOAT", "codeSyntax" => "var(--radius-md)",
            "values" => { "default" => 8 } }
        ] }
      ],
      "textStyles" => [{ "name" => "text-sm/medium", "size" => 14, "weight" => 500, "lineHeight" => 20 },
                       { "name" => "text-base/medium", "size" => 16, "weight" => 500, "lineHeight" => 24 }]
    }
  end

  def sources
    node = { "" => { "padding-left" => ".cn-button-size-default", "padding-right" => ".cn-button-size-default",
                     "border-top-left-radius" => ".cn-button", "border-top-right-radius" => ".cn-button",
                     "border-bottom-right-radius" => ".cn-button", "border-bottom-left-radius" => ".cn-button" },
             "0" => { "font-size" => ".cn-button", "font-weight" => ".cn-button" } }
    { "poetry/ui/button" => %w[default outline].to_h do |name|
      root = node[""].merge("background-color" => ".cn-button-variant-#{name}")
      ["variant=#{name}", { "classes" => ["cn-button", "cn-button-variant-#{name}", "cn-button-size-default"],
                            "nodes" => node.merge("" => root) }]
    end }
  end

  def edited(name, now)
    { "variant" => "poetry/ui/button#variant=#{name}", "key" => "variant=#{name}", "hash" => "h-#{name}",
      "tree" => now }
  end

  def pull(*variants)
    Poetry::Figma::ComponentPull.new(plan: plan, sources: sources,
                                     edits: [{ "id" => "poetry/ui/button", "edited" => variants }])
  end

  def wider
    state.merge("padding" => [8, 20, 8, 20], "vars" => state["vars"].except("paddingLeft", "paddingRight"))
  end

  def test_an_edit_to_one_variant_is_scoped_to_that_variants_classes
    rule = sole(pull(edited("default", wider)).rules)

    assert_equal ".cn-button.cn-button-variant-default.cn-button-size-default", rule.selector
    assert_equal "calc(var(--spacing) * 5)", rule.declarations["padding-left"]
    assert_includes pull(edited("default", wider)).css, "padding-inline: calc(var(--spacing) * 5);"
  end

  def test_the_same_edit_on_every_variant_using_the_rule_overrides_the_rule_itself
    rule = sole(pull(edited("default", wider), edited("outline", wider)).rules)

    assert_equal ".cn-button-size-default", rule.selector
  end

  def test_a_fill_bound_to_another_variable_becomes_that_token
    accent = { "r" => 0.96, "g" => 0.96, "b" => 0.96, "opacity" => 1.0, "var" => "accent" }
    edit = sole(pull(edited("default", state.merge("fills" => [accent]))).edits)

    assert edit.rebind
    assert_equal "background-color", edit.longhand
    assert_equal "var(--accent)", edit.value
  end

  def test_a_value_still_bound_to_its_token_is_not_an_edit
    retinted = state.merge("fills" => [BLACK.merge("r" => 0.76, "g" => 0.25, "b" => 0.05)],
                           "padding" => [8, 18, 8, 18])

    assert_empty pull(edited("default", retinted)).edits
  end

  def test_a_typed_value_snaps_to_the_step_or_token_it_matches
    radius = state.merge("radius" => [6, 6, 6, 6], "vars" => state["vars"].reject { |key, _| key.end_with?("Radius") })
    rule = sole(pull(edited("default", radius), edited("outline", radius)).rules)

    assert_equal ".cn-button", rule.selector
    assert_includes pull(edited("default", radius), edited("outline", radius)).css, "border-radius: var(--radius-sm);"
    grey = { "r" => 0.96, "g" => 0.96, "b" => 0.96, "opacity" => 1.0 }

    assert_equal "var(--accent)", sole(pull(edited("default", state.merge("fills" => [grey]))).edits).value
    teal = { "r" => 0.0, "g" => 0.5, "b" => 0.5, "opacity" => 1.0 }

    assert_match(/\Aoklch\(/, sole(pull(edited("default", state.merge("fills" => [teal]))).edits).value)
  end

  def test_a_text_style_change_comes_back_as_the_styles_values
    text = state["children"].first.merge("style" => "text-base/medium")
    edits = pull(edited("default", state.merge("children" => [text]))).edits

    assert_equal({ "font-size" => "1rem", "line-height" => "calc(var(--spacing) * 6)" },
                 edits.to_h { |edit| [edit.longhand, edit.value] })
    assert_equal "1rem",
                 sole(pull(edited("default", state.merge("children" => [text]))).rules).declarations["font-size"]
  end

  def test_structure_and_values_the_theme_does_not_set_become_change_requests
    badge = { "name" => "badge", "type" => "FRAME", "layout" => "HORIZONTAL" }
    text = state["children"].first.merge("characters" => "Save")
    typed_gap = { "gap" => 12, "vars" => state["vars"].except("itemSpacing") }
    requests = pull(edited("default", state.merge("children" => [text, badge], **typed_gap))).requests.map(&:what)

    assert(requests.any? { |what| what.include?('added a layer "badge"') })
    assert(requests.any? { |what| what.include?('the text "Button" became "Save"') })
    assert(requests.any? { |what| what.include?("column-gap 8px -> 12px: set outside the theme's rules") })
    removed = pull(edited("default", state.merge("children" => []))).requests.map(&:what)

    assert(removed.any? { |what| what.include?('removed the layer "text"') })
  end

  def test_a_value_no_theme_rule_set_is_carried_on_the_layers_own_class
    own = sources.transform_values do |variants|
      variants.transform_values { |found| found.merge("own" => { "" => %w[cn-button cn-button-variant-default] }) }
    end
    gap = state.merge("gap" => 12, "vars" => state["vars"].except("itemSpacing"))
    edits = [{ "id" => "poetry/ui/button", "edited" => [edited("default", gap)] }]
    result = Poetry::Figma::ComponentPull.new(plan: plan, sources: own, edits: edits)
    rule = sole(result.rules)

    assert_equal ".cn-button.cn-button-variant-default.cn-button-size-default", rule.selector
    assert_equal "calc(var(--spacing) * 3)", rule.declarations["column-gap"]
    assert_includes rule.notes.first, "carried on the layer's own class"
    assert_empty result.requests
  end

  def test_an_icon_is_compared_by_name_and_a_swap_is_a_request
    icon = { "type" => "ICON", "name" => "icon", "icon" => "chevron-right", "x" => 0, "y" => 0, "w" => 16, "h" => 16 }
    with_icon = tree.merge("children" => tree["children"] + [icon])
    swapped = plan.merge("components" => [plan["components"].first.merge(
      "variants" => plan["components"].first["variants"].map { |variant| variant.merge("tree" => with_icon) }
    )])
    now = lambda { |name|
      state.merge("children" => state["children"] + [{ "name" => "icon", "type" => "INSTANCE", "path" => "1",
                                                       "component" => name }])
    }
    pull = ->(name) { Poetry::Figma::ComponentPull.new(plan: swapped, sources: sources, edits: [{ "id" => "poetry/ui/button", "edited" => [edited("default", now.call(name))] }]) }

    assert_empty pull.call("icon/chevron-right").requests
    assert_includes sole(pull.call("icon/chevron-down").requests).what, "the icon chevron-right became chevron-down"
  end

  def test_a_variant_built_from_another_plan_is_not_compared
    stale = edited("default", wider).merge("hash" => "older")
    result = pull(stale)

    assert_empty result.edits
    assert_includes sole(result.requests).what, "its plan has changed since it was built"
  end

  def test_declares_each_rule_for_the_override_contract
    yaml = pull(edited("default", wider)).declarations(date: "2026-11-29")
    entry = sole(YAML.safe_load(yaml, permitted_classes: [Date]))

    assert_equal %w[cn-button cn-button-variant-default cn-button-size-default], entry["cn"]
    assert_equal ["app/assets/tailwind/figma-overrides.css"], entry["files"]
    assert_includes entry["reason"], "Button · variant=default: button padding-inline 16px -> 20px"
  end
end
