# frozen_string_literal: true

require "test_helper"

class ColorTest < Minitest::Test
  Color = Poetry::Figma::Color

  def test_oklch_neutrals_convert_to_srgb
    assert_equal({ "r" => 1.0, "g" => 1.0, "b" => 1.0, "a" => 1.0 }, Color.parse("oklch(1 0 0)"))
    dark = Color.parse("oklch(0.205 0 0)")

    assert_in_delta 0.0902, dark["r"], 0.001
    assert_in_delta dark["r"], dark["b"], 1e-6
  end

  def test_out_of_gamut_colors_are_mapped_inside_by_chroma
    vivid = Color.parse("oklch(0.6 0.4 145)")

    %w[r g b].each { |key| assert_includes 0.0..1.0, vivid[key] }
    assert_operator vivid["g"], :>, vivid["r"]
  end

  def test_the_forms_chrome_reports
    assert_in_delta 0.05, Color.parse("rgba(0, 0, 0, 0.05)")["a"], 1e-6
    assert_in_delta 0.1, Color.parse("oklab(0.577 0.217662 0.112464 / 0.1)")["a"], 1e-6
    assert_in_delta 1.0, Color.parse("#ff0000")["r"], 1e-6
    assert_in_delta 0.5, Color.parse("color(srgb 0.5 0 0)")["r"], 1e-6
    assert_in_delta(0.0, Color.parse("transparent")["a"])
    assert_nil Color.parse("lab(50 10 10)")
  end

  def test_oklab_and_oklch_agree
    from_lab = Color.parse("oklab(0.577 0.217662 0.112464)")
    from_lch = Color.parse("oklch(0.577 0.245 27.325)")

    assert Color.close?(from_lab, from_lch, tolerance: 1.0 / 255)
  end

  def test_round_trip_back_to_oklch
    l, c, h = Color.to_oklch(Color.parse("oklch(0.6 0.1 200)"))

    assert_in_delta 0.6, l, 0.002
    assert_in_delta 0.1, c, 0.002
    assert_in_delta 200, h, 0.5
  end

  # Poetry's destructive red is wider than sRGB, so Figma receives it with
  # less chroma and a read-back cannot recover it: the plan keeps the OKLCH
  # source beside the variable so an unchanged token never reads as an edit.
  def test_a_token_wider_than_srgb_comes_back_with_less_chroma
    _, chroma, = Color.to_oklch(Color.parse("oklch(0.577 0.245 27.325)"))

    assert_operator chroma, :<, 0.24
  end
end
