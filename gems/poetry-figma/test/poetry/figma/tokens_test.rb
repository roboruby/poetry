# frozen_string_literal: true

require "test_helper"

# Tokens: Poetry's token sheet as Figma variables, a color collection in two modes and a size collection,
# each variable with its CSS name and the pickers Figma offers it in.
class TokensTest < Minitest::Test
  include FigmaFixtures

  Tokens = Poetry::Figma::Tokens

  def test_color_names_come_from_the_token_sheet_with_derived_ones_marked
    names = color_names

    assert_includes names, { name: "primary", derived: false }
    assert_includes names, { name: "success-strong", derived: true }
    refute(names.any? { |entry| entry[:name] == "radius" })
  end

  def test_the_color_collection_carries_both_modes_and_css_names
    collection = Tokens.color_collection(color_names, facts.dig("tokens", "colors"))
    primary = collection["variables"].find { |variable| variable["name"] == "primary" }

    assert_equal %w[light dark], collection["modes"]
    assert_equal "var(--primary)", primary["codeSyntax"]
    assert_operator primary["values"]["dark"]["r"], :>, primary["values"]["light"]["r"]
  end

  def test_radius_names_and_pixels
    names = Tokens.radius_names(File.read(File.join(FIXTURES, "tailwind-theme.css")))

    assert_equal "radius-md", names["calc(var(--radius)*0.8)"]
    assert_in_delta 10.0, Tokens.pixels("0.625rem")
    assert_in_delta 16.0, Tokens.pixels("16px")
    assert_nil Tokens.pixels("auto")
  end

  def test_the_color_collection_skips_a_token_the_page_did_not_resolve_in_both_modes
    names = %w[primary missing faint-light faint-dark].map { |name| { name: name, derived: false } }
    probed = { "primary" => { "light" => "#000000", "dark" => "#ffffff" },
               "faint-light" => { "light" => "lab(50 0 0)", "dark" => "#ffffff" },
               "faint-dark" => { "light" => "#000000", "dark" => "lab(50 0 0)" } }

    assert_equal(%w[primary], Tokens.color_collection(names, probed)["variables"].map { it["name"] })
  end

  def test_the_mode_the_file_shows_comes_first
    assert_equal %w[dark light], Tokens.color_collection([], {}, first: "dark")["modes"]
    assert_equal %w[light dark], Tokens.color_collection([], {}, first: "light")["modes"]
  end

  def test_each_color_is_offered_where_figma_would_use_it
    assert_equal({ "primary-foreground" => %w[TEXT_FILL SHAPE_FILL STROKE_COLOR],
                   "ring" => %w[STROKE_COLOR FRAME_FILL SHAPE_FILL],
                   "primary" => %w[ALL_FILLS STROKE_COLOR EFFECT_COLOR] },
                 %w[primary-foreground ring primary].to_h { |name| [name, Tokens.color_scopes(name)] })
  end

  def test_the_size_collection_lists_the_radius_its_steps_then_spacing_by_step
    sizes = { "spacing/4" => 16.0, "radius-md" => 8.0, "spacing/12" => 48.0, "radius" => 10.0, "spacing/0.5" => 2.0 }
            .to_h { |name, value| [name, { "value" => value, "codeSyntax" => "var(--#{name})" }] }
    collection = Tokens.size_collection(sizes)

    assert_equal({ "id" => "poetry/size", "name" => "Poetry size", "modes" => %w[default] },
                 collection.except("variables"))
    rows = collection["variables"].map do |variable|
      [variable["name"], variable.dig("values", "default"), variable["derived"], variable["scopes"]]
    end

    assert_equal [["radius", 10.0, false, %w[CORNER_RADIUS]], ["radius-md", 8.0, true, %w[CORNER_RADIUS]],
                  ["spacing/0.5", 2.0, true, %w[GAP WIDTH_HEIGHT]], ["spacing/4", 16.0, true, %w[GAP WIDTH_HEIGHT]],
                  ["spacing/12", 48.0, true, %w[GAP WIDTH_HEIGHT]]], rows
    assert_equal({ "id" => "size/radius", "type" => "FLOAT", "codeSyntax" => "var(--radius)" },
                 collection["variables"].first.slice("id", "type", "codeSyntax"))
  end

  def test_a_unitless_length_is_in_pixels
    assert_in_delta 12.0, Tokens.pixels(" 12 ")
    assert_in_delta(-4.5, Tokens.pixels("-4.5"))
  end
end
