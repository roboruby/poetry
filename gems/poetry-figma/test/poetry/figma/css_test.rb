# frozen_string_literal: true

require "test_helper"

# Css: the declared value that wins for a longhand, each shorthand's share of it, and the token a value
# names.
class CssTest < Minitest::Test
  Css = Poetry::Figma::Css

  def test_the_last_declaration_wins_and_important_beats_it
    list = [["padding-inline", "calc(var(--spacing) * 4)", false], ["padding-left", "2px", true],
            ["padding-inline", "calc(var(--spacing) * 3)", false]]

    assert_equal "calc(var(--spacing) * 3)", Css.winning(list, "padding-right")
    assert_equal "2px", Css.winning(list, "padding-left")
  end

  def test_shorthands_hand_each_side_its_value
    list = [["padding", "1px 2px 3px", false]]

    assert_equal "1px", Css.winning(list, "padding-top")
    assert_equal "2px", Css.winning(list, "padding-left")
    assert_equal "3px", Css.winning(list, "padding-bottom")
    assert_equal "var(--border)", Css.winning([["border", "1px solid var(--border)", false]], "border-top-color")
    assert_equal "calc(var(--spacing) * 2)", Css.winning([["gap", "calc(var(--spacing) * 2)", false]], "column-gap")
  end

  def test_split_keeps_parentheses_whole
    assert_equal ["calc(var(--spacing) * 4)", "1fr"], Css.split("calc(var(--spacing) * 4) 1fr")
  end

  def test_references_name_the_token
    assert_equal({ kind: :token, name: "primary", opacity: 1.0 }, Css.reference("var(--color-primary)"))
    assert_equal({ kind: :token, name: "destructive", opacity: 0.1 },
                 Css.reference("color-mix(in oklab, var(--destructive) 10%, transparent)"))
    assert_equal({ kind: :spacing, step: 2.5 }, Css.reference("calc(var(--spacing) * 2.5)"))
    assert_equal({ kind: :radius, expression: "calc(var(--radius)*0.8)" }, Css.reference("calc(var(--radius) * 0.8)"))
    assert_equal({ kind: :current }, Css.reference("currentcolor"))
    assert_nil Css.reference("12px")
  end

  def test_nothing_wins_where_no_declaration_sets_the_longhand
    list = [["margin", "4px", false], ["padding-left", "", false], ["padding-left", "  ", true]]

    assert_nil Css.winning(list, "padding-left")
    assert_nil Css.winning(list, "padding-left", source: true)
    assert_nil Css.winning([], "color")
  end

  def test_a_blank_value_never_wins
    list = [["padding-left", "4px", false, ".a"], ["padding-left", "  ", false, ".b"],
            ["padding-left", nil, false, ".c"]]

    assert_equal "4px", Css.winning(list, "padding-left")
    assert_equal ["4px", ".a"], Css.winning(list, "padding-left", source: true)
  end

  def test_a_background_without_a_color_leaves_the_background_color_as_it_was
    list = [["background-color", "var(--card)", false], ["background", "url(a.png) no-repeat", false]]

    assert_equal "var(--card)", Css.winning(list, "background-color")
  end

  def test_a_border_names_its_color_wherever_it_writes_it
    {
      "1px solid var(--border)" => "var(--border)", "var(--ring) 2px solid" => "var(--ring)",
      "transparent 1px solid" => "transparent", "currentColor 1px solid" => "currentColor",
      "1px solid red" => "red"
    }.each do |border, color|
      assert_equal color, Css.winning([["border", border, false]], "border-top-color"), border
    end
  end

  def test_two_value_shorthands_give_their_second_value_to_the_end
    list = [["gap", "1px 2px", false], ["padding-inline", "3px 4px", false]]

    assert_equal(%w[1px 2px 3px 4px], %w[row-gap column-gap padding-left padding-right].map { Css.winning(list, it) })
  end

  def test_box_shorthands_hand_each_side_its_value_from_one_two_or_four
    sides = %w[padding-top padding-right padding-bottom padding-left]

    assert_equal(%w[4px 4px 4px 4px], sides.map { Css.winning([["padding", "4px", false]], it) })
    assert_equal(%w[1px 2px 1px 2px], sides.map { Css.winning([["padding", "1px 2px", false]], it) })
    assert_equal(%w[1px 2px 3px 4px], sides.map { Css.winning([["padding", "1px 2px 3px 4px", false]], it) })
    # Extra values past the fourth are not read.
    assert_equal(%w[1px 2px 3px 4px], sides.map { Css.winning([["padding", "1px 2px 3px 4px 5px", false]], it) })
  end

  def test_split_drops_runs_of_space_at_either_end_and_between
    assert_equal %w[1px 2px], Css.split(" 1px  \n2px ")
  end

  def test_the_spacing_unit_itself_is_one_step
    assert_equal({ kind: :spacing, step: 1.0 }, Css.reference("var(--spacing)"))
  end
end
