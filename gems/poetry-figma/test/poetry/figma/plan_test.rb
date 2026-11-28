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
end
