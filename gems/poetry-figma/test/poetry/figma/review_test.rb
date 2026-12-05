# frozen_string_literal: true

require "test_helper"
require "tmpdir"

class ReviewTest < Minitest::Test
  ORANGE = { "r" => 0.761, "g" => 0.255, "b" => 0.047, "a" => 1.0 }.freeze

  def tokens
    { "library" => "default·light", "strays" => [], "variables" => [
      { "id" => "color/primary", "name" => "primary", "collection" => "poetry/color", "derived" => false,
        "values" => { "light" => ORANGE }, "aliases" => {},
        "base" => { "light" => Poetry::Figma::Color.parse("oklch(0.205 0 0)") }, "css" => nil }
    ] }
  end

  def tree(padding)
    { "type" => "FRAME", "name" => "badge", "x" => 0, "y" => 0, "w" => 40, "h" => 20,
      "layout" => { "mode" => "HORIZONTAL", "gap" => { "value" => 4 },
                    "padding" => { "t" => 2, "r" => padding, "b" => 2, "l" => padding } },
      "children" => [] }
  end

  def plan
    { "components" => [{ "id" => "poetry/ui/badge", "name" => "Badge", "variants" => [
      { "id" => "poetry/ui/badge#default", "key" => "default", "hash" => "h", "props" => {}, "tree" => tree(8) }
    ] }], "collections" => [], "textStyles" => [] }
  end

  def sources
    { "poetry/ui/badge" => { "default" => { "classes" => ["cn-badge"],
                                            "nodes" => { "" => { "padding-left" => ".cn-badge",
                                                                 "padding-right" => ".cn-badge" } } } } }
  end

  def review(components: [])
    { "format" => 1, "kind" => "poetry-figma-review", "library" => "default·light", "at" => "2026-11-29T21:00:00Z",
      "tokens" => tokens, "components" => components }
  end

  def edited_badge
    state = { "name" => "default", "type" => "COMPONENT", "layout" => "HORIZONTAL", "padding" => [2, 12, 2, 12],
              "gap" => 4, "radius" => [0, 0, 0, 0], "fills" => [], "strokes" => [], "opacity" => 1, "effects" => [],
              "children" => [] }
    [{ "id" => "poetry/ui/badge", "name" => "Badge",
       "edited" => [{ "variant" => "poetry/ui/badge#default", "key" => "default", "hash" => "h", "tree" => state }] }]
  end

  def test_turns_a_review_into_the_token_file_overrides_and_declarations
    Dir.mktmpdir do |out|
      report = Poetry::Figma::Review.new(review(components: edited_badge), plan: plan, sources: sources).write(out)

      assert_equal %w[figma-overrides.css figma-tokens.json overrides.yml], Dir.children(out).sort
      assert_equal %w[primary], JSON.parse(File.read(File.join(out, "figma-tokens.json"))).dig("color", "light").keys
      assert_includes File.read(File.join(out, "figma-overrides.css")), "padding-inline: calc(var(--spacing) * 3);"
      assert_includes report, "Review of default·light sent 2026-11-29T21:00:00Z."
      assert_includes report, "primary (light): #171717 -> #c2410c"
    end
  end

  def test_says_when_a_side_has_nothing
    Dir.mktmpdir do |out|
      report = Poetry::Figma::Review.new(review, plan: plan, sources: sources).write(out)

      assert_includes report, "No component edits."
      assert_equal %w[figma-tokens.json], Dir.children(out)
    end
  end

  def test_refuses_a_file_that_is_not_a_review
    assert_raises(ArgumentError) { Poetry::Figma::Review.new({ "tokens" => tokens }, plan: plan, sources: sources) }
  end
end
