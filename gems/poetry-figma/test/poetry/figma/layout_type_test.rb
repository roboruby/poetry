# frozen_string_literal: true

require "test_helper"
require_relative "layout_facts"

# The text style a run wears, named by the token its size came from (else Tailwind's scale, else its pixels)
# and its weight, then its leading when it is not the size's default, its tracking, mono, italic; drawn in
# Inter, or Menlo for a mono stack, with a warning for any other family.
class LayoutTypeTest < Minitest::Test
  include LayoutFacts

  BASE = { "fontSize" => "14px", "fontWeight" => "400", "lineHeight" => "20px", "letterSpacing" => "normal",
           "fontFamily" => "Inter, sans-serif", "fontStyle" => "normal" }.freeze

  # The style's name, the style, and the compiler's warnings, for a span in this style.
  def styled(style = {}, declared = {})
    built = compiler
    span = el("span", { "w" => 60, "h" => 20 }, style: BASE.merge(style), declared: declared,
                                                children: [words("Word", { "h" => 15 })])
    name = built.variant(el("div", { "w" => 100, "h" => 20 }, children: [span])).dig("children", 0, "style")
    [name, built.text_styles[name], built.warnings]
  end

  def name_of(style = {}, declared = {})
    styled(style, declared).first
  end

  # A size token names the style even where the theme sets it otherwise; a token of another name, or a size
  # declared through the spacing unit, leaves it to the scale.
  def test_a_text_size_token_names_the_style
    assert_equal "text-sm/regular", name_of({ "fontSize" => "13px" }, { "font-size" => "var(--text-sm)" })
    assert_equal "text-13px/regular/leading-[20.0px]",
                 name_of({ "fontSize" => "13px" }, { "font-size" => "var(--font-size-small)" })
    assert_equal "text-base/regular",
                 name_of({ "fontSize" => "16px", "lineHeight" => "24px" },
                         { "font-size" => "calc(var(--spacing) * 4)" })
  end

  # A line half a pixel off the size's default is a leading of its own; a size with no default has one for
  # any line; a line Chrome computes as normal, or a text of no size, has none.
  def test_a_line_off_the_default_is_a_leading
    assert_equal "text-sm/regular/leading-[20.5px]", name_of("lineHeight" => "20.5px")
    assert_equal "text-sm/regular", name_of("lineHeight" => "normal")
    assert_equal "text-0px/regular", name_of("fontSize" => "0px", "letterSpacing" => "1px")
  end

  # A spacing of half a hundredth of a pixel is one; one on no step is named for its pixels.
  def test_a_letter_spacing_off_the_steps_is_named_for_its_pixels
    assert_equal "text-sm/regular/tracking-[0.01px]", name_of("letterSpacing" => "0.005px")
    assert_equal "text-xs/regular/tracking-[0.5px]",
                 name_of("fontSize" => "12px", "lineHeight" => "16px", "letterSpacing" => "0.5px")
  end

  # Inter, quoted or not, is drawn as it is; a mono stack in Menlo; another family in Inter, with a warning.
  def test_a_family_other_than_inter_or_mono_is_drawn_in_inter_and_said
    quoted = styled("fontFamily" => "\"Inter\", sans-serif")
    mono = styled("fontFamily" => "ui-monospace, monospace")
    other = styled("fontFamily" => "Roboto, sans-serif")

    assert_equal([["Inter", []], ["Menlo", []]], [quoted, mono].map { |_, look, warned| [look["family"], warned] })
    assert_equal ["Inter", ["text-sm/regular: font \"Roboto\" is not Inter; Inter used"]],
                 [other[1]["family"], other[2]]
  end

  # Italic and oblique (at an angle) are italic; upright is not.
  def test_italic_and_oblique_are_italic
    looks = ["italic", "oblique 10deg", "normal"].map { |style| styled("fontStyle" => style)[0, 2] }

    assert_equal([["text-sm/regular/italic", true], ["text-sm/regular/italic", true], ["text-sm/regular", nil]],
                 looks.map { |name, look| [name, look["italic"]] })
  end
end
