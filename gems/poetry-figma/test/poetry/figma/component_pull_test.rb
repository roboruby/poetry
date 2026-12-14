# frozen_string_literal: true

require "test_helper"
require "yaml"

# ComponentPull: a designer's edits read back from a file, turned into theme overrides, their
# declarations and change requests.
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

  # --- the outputs ------------------------------------------------------------

  ACCENT = { "r" => 0.96, "g" => 0.96, "b" => 0.96, "opacity" => 1.0, "var" => "accent" }.freeze
  GREY = { "r" => 0.5, "g" => 0.5, "b" => 0.5, "opacity" => 1.0 }.freeze

  # The button's plan with +planned+ as the tree of both variants, and +extra+ merged over it.
  def plan_of(planned, extra = {})
    variants = %w[default outline].map do |name|
      { "id" => "poetry/ui/button#variant=#{name}", "key" => "variant=#{name}", "hash" => "h-#{name}",
        "tree" => planned }
    end
    plan.merge("components" => [{ "id" => "poetry/ui/button", "name" => "Button", "variants" => variants }])
        .merge(extra)
  end

  # Both variants' sources with +nodes+ as the rules the capture found.
  def sources_of(nodes, classes: true)
    { "poetry/ui/button" => %w[default outline].to_h do |name|
      found = { "nodes" => nodes }
      found["classes"] = ["cn-button", "cn-button-variant-#{name}"] if classes
      ["variant=#{name}", found]
    end }
  end

  def pull_with(built, *variants, found: sources, library: nil)
    Poetry::Figma::ComponentPull.new(plan: built, sources: found, library: library,
                                     edits: [{ "id" => "poetry/ui/button", "edited" => variants }])
  end

  def facts_of(edit) = edit.to_h.slice(:longhand, :from, :to, :value, :rebind)

  def rgba(paint) = { "r" => paint["r"], "g" => paint["g"], "b" => paint["b"], "a" => paint["opacity"] }

  def saved
    state.merge("children" => [state["children"].first.merge("characters" => "Save")])
  end

  def test_the_css_names_the_library_and_writes_each_rule_under_its_notes
    result = pull_with(plan, edited("default", wider), library: "robosite·light")

    assert_equal <<~CSS, result.css(date: "2026-12-14")
      /* Generated by poetry-figma from designers' edits in Figma (robosite·light), 2026-12-14.
         Unlayered, so these rules win over the theme's layer(base); each is declared under
         overrides: in config/poetry_components.yml. Review before merging. */

      /* Button · variant=default: button padding-inline 16px -> 20px */
      .cn-button.cn-button-variant-default.cn-button-size-default {
        padding-inline: calc(var(--spacing) * 5);
      }
    CSS
    assert result.css(date: "2026-12-14").start_with?("/* Generated by poetry-figma from designers' edits in Figma " \
                                                      "(robosite·light), 2026-12-14.\n")
    assert pull(edited("default", wider)).css(date: "2026-12-14")
                                         .start_with?("/* Generated by poetry-figma from designers' edits in Figma, " \
                                                      "2026-12-14.\n")
  end

  def test_a_rule_on_one_class_declares_it_bare_and_one_on_several_as_a_list
    shared = pull(edited("default", wider), edited("outline", wider)).declarations(date: "2026-12-14")
    scoped = pull(edited("default", wider)).declarations(date: "2026-12-14")

    assert shared.start_with?(%(- cn: "cn-button-size-default"\n  files: ["app/assets/tailwind/figma-overrides.css"]\n))
    assert_includes shared, %(  reason: "From Figma: Button · variant=default: button padding-inline 16px -> 20px; ) +
                            %(Button · variant=outline: button padding-inline 16px -> 20px"\n  created: 2026-12-14\n)
    assert scoped.start_with?(%(- cn: ["cn-button", "cn-button-variant-default", "cn-button-size-default"]\n))
  end

  def test_change_requests_are_grouped_under_each_components_name
    result = Poetry::Figma::ComponentPull.new(
      plan: plan, sources: sources, library: "robosite·light",
      edits: [{ "id" => "poetry/ui/button", "edited" => [edited("default", saved)] },
              { "id" => "poetry/ui/toggle_group", "edited" => [edited("default", state)] }]
    )
    lines = result.change_requests.lines(chomp: true)

    assert_equal ["# Change requests from Figma (robosite·light)", ""], lines[0, 2]
    assert lines[2].start_with?("Edits the theme cannot carry. A gem's component is not restructured in place: ")
    assert_equal ["", "## Button", "",
                  '- variant=default: the text "Button" became "Save" (text comes from the template, not the theme)',
                  "", "## Toggle group", "", "- all: not in this plan"], lines[3..]
    assert result.change_requests.end_with?("not in this plan\n")
  end

  def test_a_pull_with_no_requests_writes_none_and_one_without_a_library_names_none
    assert_equal "", pull(edited("default", wider)).change_requests
    assert_equal "# Change requests from Figma\n", pull(edited("default", saved)).change_requests.lines.first
  end

  def test_the_report_counts_the_edits_rules_and_requests
    one = pull(edited("default", wider.merge("children" => saved["children"])))

    assert_equal ["2 value edits become 1 override rule; 1 change request.",
                  "  .cn-button.cn-button-variant-default.cn-button-size-default " \
                  "{ padding-inline: calc(var(--spacing) * 5) }",
                  '  request: Button · variant=default: the text "Button" became "Save" ' \
                  "(text comes from the template, not the theme)"], one.report.lines(chomp: true)
    widest = wider.merge("padding" => [8, 24, 8, 24], "children" => saved["children"])
    two = pull(edited("default", wider.merge("children" => saved["children"])), edited("outline", widest))

    assert_equal "4 value edits become 2 override rules; 2 change requests.", two.report.lines.first.chomp
    assert_equal "0 value edits become 0 override rules; 0 change requests.", pull(edited("default", state)).report
  end

  def test_the_report_agrees_with_one_value_edit
    left = state.merge("padding" => [8, 16, 8, 20], "vars" => state["vars"].except("paddingLeft"))

    assert_equal "1 value edit becomes 1 override rule; 0 change requests.",
                 pull(edited("default", left)).report.lines.first.chomp
  end

  # --- reading the variants ------------------------------------------------------

  def test_a_variant_is_found_by_its_id_or_else_by_its_key
    by_key = edited("outline", wider).merge("variant" => "poetry/ui/button#gone")
    by_id = edited("default", wider).merge("key" => "variant=renamed")

    assert_equal %w[variant=outline variant=outline], pull(by_key).edits.map(&:variant)
    assert_equal %w[variant=default variant=default], pull(by_id).edits.map(&:variant)
  end

  def test_a_variant_neither_its_id_nor_its_key_finds_is_a_request
    result = pull(edited("default", wider).merge("variant" => "poetry/ui/button#gone", "key" => "variant=gone"))
    request = sole(result.requests)

    assert_empty result.edits
    assert_equal "variant=gone", request.variant
    assert_includes request.what, "its plan has changed since it was built"
  end

  def test_a_component_not_in_the_plan_is_one_request_and_a_missing_reading_is_skipped
    result = Poetry::Figma::ComponentPull.new(
      plan: plan, sources: sources,
      edits: [nil, { "id" => "poetry/ui/toggle_group", "edited" => [edited("default", wider)] }]
    )

    assert_equal({ component: "poetry/ui/toggle_group", variant: "all", what: "not in this plan" },
                 sole(result.requests).to_h)
    assert_empty result.edits
  end

  def test_a_variant_the_capture_has_no_sources_for_turns_its_edits_into_requests
    result = pull_with(plan, edited("default", wider), found: {})

    assert_empty result.rules
    assert_equal [nil, nil], result.edits.map(&:carried)
    assert_equal ["button padding-right 16px -> 20px: set outside the theme's rules, and the layer has no cn-* " \
                  "class to carry an override",
                  "button padding-left 16px -> 20px: set outside the theme's rules, and the layer has no cn-* " \
                  "class to carry an override"], result.requests.map(&:what)
  end

  def test_a_layer_that_became_another_kind_is_a_request
    frame = { "name" => "text", "type" => "FRAME", "path" => "0" }

    assert_equal ["text (layer 0) became a frame"],
                 pull(edited("default", state.merge("children" => [frame]))).requests.map(&:what)
  end

  # --- frames -------------------------------------------------------------------

  def test_a_frame_with_no_auto_layout_compares_no_padding_gap_or_direction
    unbound = state["vars"].reject { |key, _| key.start_with?("padding") || key == "itemSpacing" }
    now = state.merge("layout" => "VERTICAL", "gap" => 12, "padding" => [0, 0, 0, 0], "vars" => unbound)
    result = pull_with(plan_of(tree.except("layout")), edited("default", now))

    assert_empty result.edits
    assert_empty result.requests
  end

  def test_an_auto_layout_with_no_padding_reads_as_zero
    now = state.merge("layout" => "VERTICAL", "padding" => [0, 0, 0, 0], "gap" => 0, "vars" => {})
    result = pull_with(plan_of(tree.merge("layout" => { "mode" => "VERTICAL" })), edited("default", now))

    assert_empty result.edits
    assert_empty result.requests
  end

  def test_a_typed_radius_equal_to_the_planned_one_is_not_an_edit
    typed = state.merge("vars" => state["vars"].reject { |key, _| key.end_with?("Radius") })

    assert_empty pull(edited("default", typed)).edits
  end

  def test_a_changed_auto_layout_direction_is_a_request_and_an_unread_one_is_not
    assert_equal ["button (the root) changed its layout from HORIZONTAL to VERTICAL"],
                 pull(edited("default", state.merge("layout" => "VERTICAL"))).requests.map(&:what)
    assert_empty pull(edited("default", state.except("layout"))).requests
  end

  RING = { "r" => 0.9, "g" => 0.9, "b" => 0.9, "opacity" => 1.0 }.freeze

  def stroked = tree.merge("strokes" => [RING], "strokeWeights" => { "t" => 1, "r" => 1, "b" => 1, "l" => 1 })

  def border_rules
    %w[top right bottom left].each_with_object({}) do |side, rules|
      rules["border-#{side}-width"] = ".cn-button"
      rules["border-#{side}-color"] = ".cn-button"
    end
  end

  def test_a_stroke_added_to_a_layer_with_none_records_its_widths_and_colors
    edits = pull(edited("default", state.merge("strokes" => [RING], "strokeWeights" => [1, 1, 1, 1]))).edits
    widths = edits.select { |edit| edit.longhand.end_with?("-width") }

    assert_equal %w[border-top-width border-right-width border-bottom-width border-left-width], widths.map(&:longhand)
    assert_equal [[0.0, 1.0, "1px"]], widths.map { |edit| [edit.from, edit.to, edit.value] }.uniq
    assert_equal %w[border-top-color border-right-color border-bottom-color border-left-color],
                 (edits - widths).map(&:longhand)
    assert_equal [[nil, rgba(RING)]], (edits - widths).map { |edit| [edit.from, edit.to] }.uniq
  end

  def test_an_unchanged_stroke_is_not_an_edit_nor_is_the_weight_of_a_layer_with_none
    assert_empty pull_with(plan_of(stroked),
                           edited("default", state.merge("strokes" => [RING], "strokeWeights" => [1, 1, 1, 1]))).edits
    assert_empty pull(edited("default", state.merge("strokeWeights" => [1, 1, 1, 1]))).edits
  end

  def test_a_removed_stroke_folds_its_new_width_and_a_transparent_color
    now = state.merge("strokes" => [], "strokeWeights" => [2, 2, 2, 2])
    result = pull_with(plan_of(stroked), edited("default", now), edited("outline", now),
                       found: sources_of({ "" => border_rules }))
    widths = result.edits.select { |edit| edit.longhand.end_with?("-width") }

    assert_equal [[1.0, 2.0, "2px"]], widths.map { |edit| [edit.from, edit.to, edit.value] }.uniq
    assert_includes result.css, ".cn-button {\n  border-color: transparent;\n  border-width: 2px;\n}\n"
  end

  def test_a_stroke_weight_bound_to_a_variable_becomes_that_variable
    now = state.merge("strokes" => [RING], "strokeWeights" => [2, 1, 1, 1],
                      "vars" => state["vars"].merge("strokeTopWeight" => "border-2"))

    assert_equal({ longhand: "border-top-width", from: 1.0, to: "border-2", value: "var(--border-2)", rebind: true },
                 facts_of(sole(pull_with(plan_of(stroked), edited("default", now)).edits)))
  end

  def test_a_layers_opacity_is_an_edit_and_an_unread_one_is_not
    assert_equal({ longhand: "opacity", from: 1.0, to: 0.5, value: "0.5", rebind: false },
                 facts_of(sole(pull(edited("default", state.merge("opacity" => 0.5))).edits)))
    assert_empty pull(edited("default", state.except("opacity"))).edits
    assert_equal ["0.01"],
                 pull_with(plan_of(tree.merge("opacity" => 0)), edited("default", state.merge("opacity" => 0.01)))
                   .edits.map(&:value)
  end

  def test_a_fixed_height_that_changed_is_an_edit_and_a_hugging_width_is_not
    assert_equal({ longhand: "height", from: 36.0, to: 40.0, value: "calc(var(--spacing) * 10)", rebind: false },
                 facts_of(sole(pull(edited("default", state.merge("h" => 40, "w" => 120))).edits)))
  end

  def test_a_fixed_size_bound_to_a_variable_becomes_that_variable
    fixed = tree.merge("sizing" => { "h" => "FIXED", "v" => "FIXED" })
    now = state.merge("w" => 80, "h" => 36, "vars" => state["vars"].merge("width" => "size-20", "height" => "size-9"))

    assert_equal([{ longhand: "width", from: 80.0, to: "size-20", value: "var(--size-20)", rebind: true },
                  { longhand: "height", from: 36.0, to: "size-9", value: "var(--size-9)", rebind: true }],
                 pull_with(plan_of(fixed), edited("default", now)).edits.map { |edit| facts_of(edit) })
  end

  SHADOW = { "type" => "DROP_SHADOW", "x" => 0, "y" => 4, "blur" => 8 }.freeze

  def test_a_shadow_within_half_a_pixel_is_unchanged
    shadowed = plan_of(tree.merge("effects" => [SHADOW]))

    assert_empty pull_with(shadowed, edited("default", state.merge("effects" => [SHADOW]))).requests
    assert_empty pull_with(shadowed, edited("default", state.merge("effects" => [SHADOW.merge("y" => 4.5)]))).requests
  end

  def test_a_moved_retyped_or_added_shadow_is_a_request
    shadowed = plan_of(tree.merge("effects" => [SHADOW]))

    [[SHADOW.merge("x" => 4)], [SHADOW.merge("type" => "INNER_SHADOW")], [SHADOW, SHADOW]].each do |effects|
      assert_equal ["button (the root) changed its shadow (not traced back to a rule yet)"],
                   pull_with(shadowed, edited("default", state.merge("effects" => effects))).requests.map(&:what)
    end
  end

  # --- sizes ------------------------------------------------------------------------

  def test_a_padding_bound_to_another_spacing_step_becomes_that_variable
    now = state.merge("padding" => [8, 16, 8, 12], "vars" => state["vars"].merge("paddingLeft" => "spacing/3"))

    assert_equal({ longhand: "padding-left", from: "spacing/4", to: "spacing/3", value: "var(--spacing-3)",
                   rebind: true }, facts_of(sole(pull(edited("default", now)).edits)))
  end

  def test_a_gap_bound_to_a_variable_is_an_edit_at_the_same_size_and_written_as_its_code
    same_size = state.merge("vars" => state["vars"].merge("itemSpacing" => "gap-default"))
    larger = state.merge("gap" => 16, "vars" => state["vars"].merge("itemSpacing" => "spacing/4"))

    assert_equal({ longhand: "column-gap", from: "spacing/2", to: "gap-default", value: "var(--gap-default)",
                   rebind: true }, facts_of(sole(pull(edited("default", same_size)).edits)))
    assert_equal "calc(var(--spacing) * 4)", sole(pull(edited("default", larger)).edits).value
  end

  def test_a_typed_size_is_an_edit_past_half_a_pixel_and_an_unread_one_is_skipped
    unbound = state["vars"].reject { |key, _| key.start_with?("padding") }

    assert_equal([{ longhand: "padding-right", from: 16.0, to: 20.0, value: "calc(var(--spacing) * 5)", rebind: false },
                  { longhand: "padding-left", from: 16.0, to: 20.0, value: "calc(var(--spacing) * 5)", rebind: false }],
                 pull(edited("default", wider)).edits.map { |edit| facts_of(edit) })
    assert_empty pull(edited("default", state.merge("padding" => [8, 16.5, 8, 15.5], "vars" => unbound))).edits
    assert_empty pull(edited("default", state.except("padding").merge("vars" => unbound))).edits
  end

  def padded(pixels)
    unbound = state["vars"].reject { |key, _| key.start_with?("padding") }
    state.merge("padding" => [8, 16, 8, pixels], "vars" => unbound)
  end

  def radiused(pixels)
    state.merge("radius" => [pixels, 8, 8, 8], "vars" => state["vars"].reject { |key, _| key.end_with?("Radius") })
  end

  def test_a_typed_length_off_the_scale_stays_in_pixels
    assert_equal "13px", sole(pull(edited("default", padded(13))).edits).value
    assert_equal "0.02px", sole(pull(edited("default", padded(0.02))).edits).value
    assert_equal "16px", sole(pull(edited("default", radiused(16))).edits).value
    assert_equal "12px", sole(pull(edited("default", radiused(12))).edits).value
    none = { "name" => "radius-none", "type" => "FLOAT", "codeSyntax" => "var(--radius-none)",
             "values" => { "default" => 0 } }
    rounded = plan.merge("collections" => plan["collections"] + [{ "variables" => [none] }])

    assert_equal "0.01px", sole(pull_with(rounded, edited("default", radiused(0.01))).edits).value
    assert_equal "var(--radius-none)", sole(pull_with(rounded, edited("default", radiused(0))).edits).value
  end

  def spaced(steps)
    variables = steps.map do |name, pixels|
      { "name" => name, "type" => "FLOAT", "codeSyntax" => "x", "values" => { "default" => pixels } }
    end
    plan.merge("collections" => [{ "variables" => variables }])
  end

  def test_the_spacing_base_comes_from_the_first_spacing_step
    assert_equal "calc(var(--spacing) * 2)",
                 sole(pull_with(spaced("spacing/4" => 20), edited("default", padded(10))).edits).value
    assert_equal "calc(var(--spacing) * 2.5)",
                 sole(pull_with(spaced("spacing/4" => 16, "spacing/2" => 10),
                                edited("default", padded(10))).edits).value
  end

  # --- paints -------------------------------------------------------------------------

  def test_only_the_first_fill_is_compared
    assert_empty pull_with(plan_of(tree.merge("fills" => [BLACK, GREY])),
                           edited("default", state.merge("fills" => [BLACK, GREY]))).edits
  end

  def test_a_fill_added_to_a_layer_with_none_is_an_edit_from_nothing
    bare = plan_of(tree.merge("fills" => []))
    bound = sole(pull_with(bare, edited("default", state.merge("fills" => [ACCENT]))).edits)
    typed = sole(pull_with(bare, edited("default", state.merge("fills" => [GREY]))).edits)

    assert_equal({ longhand: "background-color", from: nil, to: "accent", value: "var(--accent)", rebind: true },
                 facts_of(bound))
    assert_equal({ longhand: "background-color", from: nil, to: rgba(GREY), value: "oklch(0.598 0 0)", rebind: false },
                 facts_of(typed))
  end

  def test_a_removed_fill_becomes_transparent
    result = pull(edited("default", state.merge("fills" => [])))

    assert_equal({ longhand: "background-color", from: rgba(BLACK), to: nil, value: "transparent", rebind: false },
                 facts_of(sole(result.edits)))
    assert_equal ["Button · variant=default: button background-color #171717 -> none"], sole(result.rules).notes
  end

  def test_a_fill_at_the_same_color_without_a_new_variable_is_not_an_edit
    typed = plan_of(tree.merge("fills" => [GREY]))

    assert_empty pull(edited("default", state.merge("fills" => [BLACK.except("var")]))).edits
    assert_empty pull_with(typed, edited("default", state.merge("fills" => [GREY]))).edits
    assert_equal({ longhand: "background-color", from: rgba(GREY), to: rgba(GREY.merge("r" => 0.6)),
                   value: "oklch(0.622 0.031 18.031)", rebind: false },
                 facts_of(sole(pull_with(typed, edited("default", state.merge("fills" => [GREY.merge("r" => 0.6)])))
                                 .edits)))
  end

  def test_a_fill_rebound_to_a_variable_of_the_same_color_is_an_edit
    now = state.merge("fills" => [BLACK.merge("var" => "foreground")])

    assert_equal({ longhand: "background-color", from: "primary", to: "foreground", value: "var(--foreground)",
                   rebind: true }, facts_of(sole(pull(edited("default", now)).edits)))
  end

  def test_fills_keep_where_they_came_from
    rebound = sole(pull(edited("default", state.merge("fills" => [ACCENT]))).edits)
    detached = sole(pull(edited("default", state.merge("fills" => [GREY]))).edits)
    bound = sole(pull_with(plan_of(tree.merge("fills" => [GREY])), edited("default", state.merge("fills" => [ACCENT])))
                   .edits)

    assert_equal ["primary", "accent", true], [rebound.from, rebound.to, rebound.rebind]
    assert_equal [rgba(BLACK), rgba(GREY), false], [detached.from, detached.to, detached.rebind]
    assert_equal [rgba(GREY), "accent", true], [bound.from, bound.to, bound.rebind]
  end

  def test_a_bound_fill_given_another_opacity_is_an_edit_of_its_color
    half = sole(pull(edited("default", state.merge("fills" => [BLACK.merge("opacity" => 0.5)]))).edits)
    clear = plan_of(tree.merge("fills" => [BLACK.merge("opacity" => 0.0)]))
    faint = pull_with(clear, edited("default", state.merge("fills" => [BLACK.merge("opacity" => 0.01)]))).edits

    assert_equal({ longhand: "background-color", from: rgba(BLACK), to: rgba(BLACK).merge("a" => 0.5),
                   value: "color-mix(in oklab, var(--primary) 50%, transparent)", rebind: false }, facts_of(half))
    assert_equal([0.01], faint.map { |edit| edit.to["a"] })
  end

  def test_a_fill_bound_to_a_variable_is_written_as_its_code_mixed_by_its_opacity
    sidebar = { "name" => "sidebar/accent", "type" => "COLOR", "codeSyntax" => "var(--sidebar-accent)",
                "values" => { "light" => { "r" => 0.3, "g" => 0.3, "b" => 0.3, "a" => 1.0 } } }
    named = plan.merge("collections" => plan["collections"] + [{ "variables" => [sidebar] }])
    value = lambda { |paint, built = plan|
      sole(pull_with(built, edited("default", state.merge("fills" => [paint]))).edits).value
    }

    assert_equal "var(--sidebar-accent)", value.call(ACCENT.merge("var" => "sidebar/accent"), named)
    assert_equal "var(--ring)", value.call(GREY.merge("var" => "ring"))
    assert_equal "color-mix(in oklab, var(--accent) 50%, transparent)", value.call(ACCENT.merge("opacity" => 0.5))
    assert_equal "var(--accent)", value.call(ACCENT.merge("opacity" => 0.999))
  end

  def test_a_typed_color_matching_a_tokens_dark_value_becomes_that_token
    muted = { "name" => "muted", "type" => "COLOR", "codeSyntax" => "var(--muted)",
              "values" => { "light" => { "r" => 0.96, "g" => 0.96, "b" => 0.96, "a" => 1.0 },
                            "dark" => { "r" => 0.3, "g" => 0.3, "b" => 0.3, "a" => 1.0 } } }
    built = plan.merge("collections" => plan["collections"] + [{ "variables" => [muted] }])
    dark = { "r" => 0.3, "g" => 0.3, "b" => 0.3, "opacity" => 1.0 }

    assert_equal "var(--muted)", sole(pull_with(built, edited("default", state.merge("fills" => [dark]))).edits).value
  end

  # --- text, instances and icons ----------------------------------------------------------

  def text_with(changes) = state.merge("children" => [state["children"].first.merge(changes)])

  def styled(*styles) = plan.merge("textStyles" => plan["textStyles"] + styles)

  def test_a_text_bound_to_a_component_property_may_change
    labelled = plan_of(tree.merge("children" => [tree["children"].first.merge("property" => "label")]))

    assert_empty pull_with(labelled, edited("default", saved)).requests
  end

  def test_a_text_style_outside_the_plans_styles_is_a_request
    custom = plan_of(tree.merge("children" => [tree["children"].first.merge("style" => "text-2xl/custom")]))
    unstyled = plan_of(tree.merge("children" => [tree["children"].first.except("style")]))

    assert_equal ['text (layer 0) took the text style "text-2xl/custom"'],
                 pull(edited("default", text_with("style" => "text-2xl/custom"))).requests.map(&:what)
    assert_equal ['text (layer 0) took the text style "text-sm/medium"'],
                 pull_with(custom, edited("default", state)).requests.map(&:what)
    assert_empty pull_with(unstyled, edited("default", text_with("style" => nil))).requests
  end

  def test_a_text_color_change_is_an_edit_of_its_color
    edit = sole(pull(edited("default", text_with("fills" => [ACCENT]))).edits)

    assert_equal ["0", "color", "var(--accent)"], [edit.path, edit.longhand, edit.value]
  end

  def test_a_text_style_change_records_only_what_differs
    built = styled({ "name" => "text-sm/semibold", "size" => 14, "weight" => 600, "lineHeight" => 20 },
                   { "name" => "text-sm/auto", "size" => 14, "weight" => 500, "lineHeight" => nil })
    values = lambda do |style|
      pull_with(built, edited("default", text_with("style" => style))).edits.to_h { |edit| [edit.longhand, edit.value] }
    end

    assert_equal({ "font-weight" => "600" }, values.call("text-sm/semibold"))
    assert_equal({ "line-height" => "normal" }, values.call("text-sm/auto"))
  end

  def test_font_sizes_a_hundredth_of_a_pixel_apart_are_the_same_size
    built = styled({ "name" => "tiny/a", "size" => 0.01, "weight" => 500, "lineHeight" => 20 },
                   { "name" => "tiny/b", "size" => 0.02, "weight" => 500, "lineHeight" => 20 })
    tiny = plan_of(tree.merge("children" => [tree["children"].first.merge("style" => "tiny/a")]))
           .merge("textStyles" => built["textStyles"])

    assert_empty pull_with(tiny, edited("default", text_with("style" => "tiny/b"))).edits
  end

  def nested(changes = {})
    { "name" => "group", "type" => "INSTANCE", "path" => "1", "component" => "poetry/ui/input_group",
      "props" => { "size" => "sm", "disabled" => "false" } }.merge(changes)
  end

  def instance_requests(now)
    group = { "type" => "INSTANCE", "name" => "group", "component" => "poetry/ui/input_group",
              "props" => { "size" => "sm", "disabled" => false } }
    built = plan_of(tree.merge("children" => tree["children"] + [group]))
    built["components"] << { "id" => "poetry/ui/input_group", "name" => "Input Group", "variants" => [] }
    pull_with(built, edited("default", state.merge("children" => state["children"] + [now]))).requests.map(&:what)
  end

  def test_a_nested_component_is_compared_by_its_component_and_props
    assert_empty instance_requests(nested)
    assert_empty instance_requests(nested.except("props"))
    assert_equal ["the nested Input Group became Toggle group"],
                 instance_requests(nested("component" => "poetry/ui/toggle_group"))
    assert_equal ["the nested Input Group's size went from sm to lg"],
                 instance_requests(nested("props" => { "size" => "lg" }))
  end

  def icon_requests(planned, now)
    icon = { "type" => "ICON", "name" => "icon", "x" => 0, "y" => 0, "w" => 16, "h" => 16 }.merge(planned)
    reading = { "name" => "icon", "type" => "INSTANCE", "path" => "1" }.merge(now)
    pull_with(plan_of(tree.merge("children" => tree["children"] + [icon])),
              edited("default", state.merge("children" => state["children"] + [reading]))).requests
  end

  def test_an_icon_either_side_does_not_name_is_not_a_swap
    assert_empty icon_requests({}, "component" => "icon/chevron-down")
    assert_empty icon_requests({ "icon" => "chevron-right" }, {})
  end

  # --- children -------------------------------------------------------------------------

  def hint = { "type" => "TEXT", "name" => "hint", "characters" => "Hint", "style" => "text-sm/medium" }

  def child_requests(planned_children, now_children)
    pull_with(plan_of(tree.merge("children" => planned_children)),
              edited("default", state.merge("children" => now_children))).requests.map(&:what)
  end

  def test_a_nested_frame_keeps_its_childrens_paths
    group = { "type" => "FRAME", "name" => "group", "children" => [hint] }
    now = { "name" => "group", "type" => "FRAME", "path" => "1",
            "children" => [hint.merge("path" => "1/0")] }

    assert_empty child_requests(tree["children"] + [group], state["children"] + [now])
  end

  def test_an_added_layer_is_one_request
    badge = { "name" => "badge", "type" => "FRAME", "path" => "5" }

    assert_equal ['added a layer "badge" (frame) inside button'],
                 child_requests(tree["children"], state["children"] + [badge])
  end

  def test_a_removed_spacer_is_not_a_request
    assert_empty child_requests(tree["children"] + [{ "type" => "FRAME", "name" => "spacer" }], state["children"])
  end

  def test_reordered_layers_are_a_request
    assert_equal ["moved the layers inside button"],
                 child_requests(tree["children"] + [hint], [hint.merge("path" => "1")] + state["children"])
  end

  def test_a_layer_hidden_since_the_plan_is_a_request_and_one_hidden_in_it_is_not
    text = state["children"].first

    assert_equal ['hid the layer "text" in button'],
                 child_requests(tree["children"], [text.merge("hidden" => true)])
    assert_empty child_requests([tree["children"].first.merge("hidden" => true)], [text.merge("hidden" => true)])
  end

  # --- rules -----------------------------------------------------------------------------

  def test_a_value_carried_on_its_own_class_takes_the_layers_first_class
    own = sources.to_h do |id, variants|
      [id, variants.to_h do |key, found|
        [key, found.merge("own" => { "" => ["cn-button", "cn-button-#{key.delete_prefix("variant=")}"] })]
      end]
    end
    gap = state.merge("gap" => 12, "vars" => state["vars"].except("itemSpacing"))

    assert_equal ".cn-button", sole(pull_with(plan, edited("default", gap), edited("outline", gap), found: own).rules)
      .selector
  end

  def faded = state.merge("opacity" => 0.5)

  def test_a_single_value_edited_on_every_variant_overrides_the_rule_itself
    result = pull_with(plan, edited("default", faded), edited("outline", faded),
                       found: sources_of({ "" => { "opacity" => ".cn-button" } }))

    assert_equal ".cn-button", sole(result.rules).selector
  end

  def test_another_variants_unrelated_edit_does_not_widen_a_rule
    result = pull(edited("default", wider), edited("outline", state.merge("fills" => [ACCENT])))

    assert_equal [".cn-button-variant-outline", ".cn-button.cn-button-variant-default.cn-button-size-default"],
                 result.rules.map(&:selector)
  end

  def test_the_same_value_on_another_side_of_the_rule_does_not_widen_it
    nodes = { "" => { "padding-top" => ".cn-size", "padding-left" => ".cn-size" } }
    unbound = state["vars"].reject { |key, _| key.start_with?("padding") }
    left = state.merge("padding" => [8, 16, 8, 20], "vars" => unbound)
    top = state.merge("padding" => [20, 16, 8, 16], "vars" => unbound)
    result = pull_with(plan, edited("default", left), edited("outline", top), found: sources_of(nodes))

    assert_equal [".cn-button.cn-button-variant-default", ".cn-button.cn-button-variant-outline"],
                 result.rules.map(&:selector)
  end

  def test_another_value_on_the_same_rule_scopes_each_variant
    widest = wider.merge("padding" => [8, 24, 8, 24])
    result = pull(edited("default", wider), edited("outline", widest))

    assert_equal [".cn-button.cn-button-variant-default.cn-button-size-default",
                  ".cn-button.cn-button-variant-outline.cn-button-size-default"], result.rules.map(&:selector)
  end

  def test_the_same_edit_at_another_layer_does_not_widen_a_rule
    nodes = { "0" => { "font-size" => ".cn-label" }, "1" => { "font-size" => ".cn-label" } }
    labels = plan_of(tree.merge("children" => tree["children"] + [hint]))
    first = state.merge("children" => [state["children"].first.merge("style" => "text-base/medium"),
                                       hint.merge("path" => "1")])
    second = state.merge("children" => [state["children"].first,
                                        hint.merge("path" => "1", "style" => "text-base/medium")])
    result = pull_with(labels, edited("default", first), edited("outline", second), found: sources_of(nodes))

    assert_equal [".cn-button.cn-button-variant-default .cn-label", ".cn-button.cn-button-variant-outline .cn-label"],
                 result.rules.map(&:selector)
  end

  def test_the_same_edit_on_another_component_does_not_widen_a_rule
    toggle = plan["components"].first.merge("id" => "poetry/ui/toggle", "name" => "Toggle")
    both = plan.merge("components" => plan["components"] + [toggle])
    found = sources.merge("poetry/ui/toggle" => sources["poetry/ui/button"])
    result = Poetry::Figma::ComponentPull.new(plan: both, sources: found,
                                              edits: [{ "id" => "poetry/ui/button",
                                                        "edited" => [edited("default", wider)] },
                                                      { "id" => "poetry/ui/toggle",
                                                        "edited" => [edited("outline", wider)] }])

    assert_equal [".cn-button.cn-button-variant-default.cn-button-size-default",
                  ".cn-button.cn-button-variant-outline.cn-button-size-default"], result.rules.map(&:selector)
  end

  def test_a_variant_the_capture_found_no_classes_for_keeps_the_rules_own_selector
    found = sources.transform_values { |variants| variants.transform_values { |entry| entry.except("classes") } }

    assert_equal ".cn-button-size-default", sole(pull_with(plan, edited("default", wider), found: found).rules).selector
  end

  def test_sides_fold_only_when_they_agree_and_declarations_are_sorted
    nodes = { "" => { "padding-top" => ".cn-button", "padding-bottom" => ".cn-button", "padding-left" => ".cn-button",
                      "padding-right" => ".cn-button", "opacity" => ".cn-button",
                      "border-top-left-radius" => ".cn-button", "border-top-right-radius" => ".cn-button",
                      "border-bottom-right-radius" => ".cn-button", "border-bottom-left-radius" => ".cn-button" } }
    unbound = state["vars"].reject { |key, _| key.start_with?("padding") || key.end_with?("Radius") }
    now = state.merge("padding" => [12, 20, 12, 24], "radius" => [6, 6, 6, 6], "opacity" => 0.5, "vars" => unbound)
    result = pull_with(plan, edited("default", now), edited("outline", now), found: sources_of(nodes))

    assert_includes result.css, ".cn-button {\n  border-radius: var(--radius-sm);\n  opacity: 0.5;\n  " \
                                "padding-block: calc(var(--spacing) * 3);\n  " \
                                "padding-left: calc(var(--spacing) * 6);\n  " \
                                "padding-right: calc(var(--spacing) * 5);\n}\n"
  end
end
