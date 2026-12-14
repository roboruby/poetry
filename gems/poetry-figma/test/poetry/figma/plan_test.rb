# frozen_string_literal: true

require "test_helper"

class PlanTest < Minitest::Test
  def build
    plan = Poetry::Figma::Plan.new(theme: "default", poetry: "0.1.13")
    axes = [{ "name" => "variant", "values" => %w[a b], "default" => "a" },
            { "name" => "size", "values" => %w[sm], "default" => "sm" }]
    plan.component(id: "poetry/ui/thing", name: "Thing", axes: axes, description: "d",
                   variants: [{ "props" => { "variant" => "a", "size" => "sm" }, "tree" => { "type" => "FRAME" } }])
    plan
  end

  def test_variants_carry_figma_names_ids_and_hashes
    variant = build.to_h["components"].first["variants"].first

    assert_equal "variant=a, size=sm", variant["key"]
    assert_equal "poetry/ui/thing#variant=a, size=sm", variant["id"]
    assert_match(/\A\h{16}\z/, variant["hash"])
  end

  def test_the_same_input_gives_the_same_bytes
    assert_equal build.to_json, build.to_json
  end

  # Every part a plan is built from, each added in a call that hands the plan back, and what each call returned.
  def built_whole
    plan = Poetry::Figma::Plan.new(theme: "vega", poetry: "0.2.0", mode: "dark")
    [plan, [plan.collection({ "name" => "poetry/color", "variables" => [] }),
            plan.text_styles("body" => { "size" => 14 }, "a-heading" => { "size" => 24 }),
            plan.icons("x" => "<svg>x</svg>", "a" => "<svg>a</svg>"),
            plan.screen(id: "screen/orders@1440", name: "orders", width: 1440, tree: { "type" => "FRAME" }),
            plan.warnings(%w[one two]),
            plan.component(id: "poetry/ui/dot", name: "Dot", axes: [], description: "d",
                           variants: [{ "props" => {}, "tree" => { "type" => "FRAME" } }],
                           interactions: [{ "from" => "default" }])]]
  end

  def test_each_part_is_added_in_a_call_that_hands_the_plan_back
    plan, calls = built_whole

    assert(calls.all? { it.equal?(plan) })
  end

  def test_a_plan_carries_its_theme_mode_version_and_every_part_in_name_order
    plan = built_whole.first.to_h

    assert_equal [1, "0.2.0", "vega", "dark", %w[one two]],
                 plan.values_at("format", "poetry", "theme", "mode", "warnings")
    assert_equal [{ "name" => "poetry/color", "variables" => [] }], plan["collections"]
    assert_equal [{ "size" => 24, "id" => "text/a-heading", "name" => "a-heading" },
                  { "size" => 14, "id" => "text/body", "name" => "body" }], plan["textStyles"]
    assert_equal [{ "id" => "icon/a", "name" => "icon/a", "svg" => "<svg>a</svg>" },
                  { "id" => "icon/x", "name" => "icon/x", "svg" => "<svg>x</svg>" }], plan["icons"]
    screen = { "id" => "screen/orders@1440", "name" => "orders", "width" => 1440, "tree" => { "type" => "FRAME" } }

    assert_equal [screen], plan["screens"]
  end

  def test_a_component_with_no_axes_has_one_default_variant_and_keeps_its_interactions
    component = built_whole.first.to_h["components"].first

    assert_equal %w[default poetry/ui/dot#default], component["variants"].first.values_at("key", "id")
    assert_equal [{ "from" => "default" }], component["interactions"]
  end

  def test_a_plan_with_no_screens_warnings_or_interactions_says_nothing_of_them
    plan = build.to_h

    assert_equal [], plan["warnings"]
    refute plan.key?("screens")
    refute plan["components"].first.key?("interactions")
    refute plan["components"].first["variants"].first.key?("aliases")
  end

  # A variant that had other ids before (a plan with fewer axes) names them, so the plugin updates that node.
  def test_a_component_keeps_only_each_axis_name_values_and_default_and_the_ids_a_variant_had
    plan = Poetry::Figma::Plan.new(theme: "default", poetry: "0.1.13")
    axes = [{ "name" => "variant", "values" => %w[a], "default" => "a", "source" => "the preview" }]
    plan.component(id: "poetry/ui/thing", name: "Thing", axes: axes, description: "d",
                   variants: [{ "props" => { "variant" => "a" }, "tree" => {}, "aliases" => ["default"] }])
    component = plan.to_h["components"].first

    assert_equal [{ "name" => "variant", "values" => %w[a], "default" => "a" }], component["axes"]
    assert_equal ["poetry/ui/thing#default"], component["variants"].first["aliases"]
  end

  def test_carries_the_contrast_pairs_without_moving_any_variants_hash
    with = build.contrast(Poetry::Figma::Tokens.contrast_pairs("dark")).to_h

    assert_includes with["contrast"],
                    { "fg" => "white", "bg" => "destructive", "bgAlpha" => 0.6, "bgOver" => "background" }
    assert_equal build.to_h["components"], with["components"]
    refute build.to_h.key?("contrast")
  end
end
