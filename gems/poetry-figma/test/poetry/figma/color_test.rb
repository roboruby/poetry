# frozen_string_literal: true

require "test_helper"

# Color: every CSS form Chrome reports read into Figma's sRGB, OKLCH mapped into the gamut by chroma, and sRGB
# read back into OKLCH.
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

  # --- parsing every form, exactly -------------------------------------------------------------

  def rgba(red, green, blue, alpha = 1.0) = { "r" => red, "g" => green, "b" => blue, "a" => alpha }

  def test_a_color_is_read_whatever_its_case_and_surrounding_space
    assert_equal rgba(1.0, 1.0, 1.0), Color.parse("  OKLCH(1 0 0)\n")
  end

  def test_a_color_wider_than_srgb_keeps_its_lightness_and_hue_with_less_chroma
    assert_equal rgba(0.0, 0.6089, 0.159807), Color.parse("oklch(0.6 0.4 145)")
  end

  # sRGB's own magenta sits on the gamut's edge: it is inside, so its chroma is kept whole.
  def test_a_color_inside_srgb_keeps_its_chroma
    assert_equal rgba(1.0, 0.000134, 1.0), Color.parse("oklch(0.7017 0.3225 328.36)")
  end

  def test_rgb_reads_bytes_percentages_and_its_first_three_channels
    assert_equal rgba(1.0, 0.0, 0.5), Color.parse("rgb(100% 0% 50%)")
    assert_equal rgba(0.501961, 0.0, 0.0), Color.parse("rgb(128 0 0)")
    assert_equal rgba(1.0, 0.0, 0.0), Color.parse("rgb(255,0,0)")
    assert_equal rgba(1.0, 0.0, 0.0), Color.parse("rgb(255 0 0 7 / 1)")
  end

  def test_an_alpha_is_kept_between_zero_and_one
    assert_equal [1.0, 0.0], [Color.parse("rgba(0, 0, 0, 2)")["a"], Color.parse("rgba(0, 0, 0, -1)")["a"]]
  end

  def test_a_percentage_is_read_against_its_channels_range_and_a_missing_channel_is_none
    assert_equal Color.parse("oklch(0.5 0.1 200)"), Color.parse("oklch(50% 25% 200)")
    assert_equal Color.parse("oklch(0.5 0.1 0)"), Color.parse("oklch(0.5 0.1)")
    assert_equal Color.parse("oklch(0.5 0 200)"), Color.parse("oklch(0.5 none 200)")
  end

  def test_color_reads_srgb_with_its_alpha_after_the_slash_and_no_other_space
    assert_equal rgba(0.5, 0.0, 0.0, 0.5), Color.parse("color(srgb 0.5 0 0 / 0.5)")
    assert_nil Color.parse("color(display-p3 1 0 0)")
  end

  def test_hex_reads_three_four_six_and_eight_digits
    assert_equal rgba(1.0, 0.0, 0.0), Color.parse("#f00")
    assert_equal rgba(1.0, 0.0, 0.0, 0.533333), Color.parse("#f008")
    assert_equal rgba(0.501961, 0.501961, 0.501961), Color.parse("#808080")
    assert_equal rgba(1.0, 0.0, 0.0, 0.501961), Color.parse("#ff000080")
    assert_nil Color.parse("#ff00f")
  end

  # --- reading back and comparing --------------------------------------------------------------

  def test_a_neutral_has_no_hue
    assert_equal [0.5982, 0.0, 0.0], Color.to_oklch(rgba(0.5, 0.5, 0.5))
  end

  # A blue-grey found to land on 1e-4 exactly: at the cut-off a color still has its hue.
  def test_a_color_whose_chroma_is_exactly_the_neutral_cut_off_keeps_its_hue
    grey = 0.2705497768408601

    assert_equal [0.3904, 0.0001, 286.397], Color.to_oklch(rgba(grey, grey, 0.2707856167831414))
  end

  def test_two_colors_are_close_up_to_the_tolerance_and_never_when_one_is_missing
    white = rgba(1.0, 1.0, 1.0)

    assert Color.close?(rgba(0.5, 0.5, 0.5), rgba(0.75, 0.5, 0.5), tolerance: 0.25)
    refute Color.close?(rgba(0.5, 0.5, 0.5), rgba(0.75, 0.5, 0.5), tolerance: 0.2)
    assert_equal [false, false, false], [Color.close?(nil, white), Color.close?(white, nil), Color.close?(nil, nil)]
  end

  # --- the conversions ---------------------------------------------------------------------------

  def test_the_srgb_curve_is_linear_up_to_its_knee_and_odd_below_zero
    assert_equal [12.92 * 0.0031308, 12.92 * 0.001], Color.linear_to_srgb([0.0031308, 0.001])
    assert_in_delta(-0.735357, Color.linear_to_srgb([-0.5]).first, 1e-6)
    assert_equal [0.04045 / 12.92, 0.04 / 12.92], [Color.srgb_to_linear(0.04045), Color.srgb_to_linear(0.04)]
  end

  def test_a_color_is_in_gamut_only_when_every_channel_is
    assert Color.in_gamut?([1.0005, -0.0005, 0.5])
    refute Color.in_gamut?([2.0, 0.5, 0.5])
  end

  def test_a_negative_cube_root_is_negative
    assert_in_delta(-2.0, Color.cbrt(-8.0))
    assert_in_delta 2.0, Color.cbrt(8.0)
  end
end
