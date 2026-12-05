# frozen_string_literal: true

require "test_helper"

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
end
