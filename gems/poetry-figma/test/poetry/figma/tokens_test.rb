# frozen_string_literal: true

require "test_helper"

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
end
