# frozen_string_literal: true

require "test_helper"
require_relative "screen_facts"

# A field's own text (ScreenCompiler's field_control): an input's
# placeholder and a select's chosen option are read from the control; any
# other text property holding a control holds structure.
class ScreenFieldTest < Minitest::Test
  include ScreenFacts

  def field(id, texts, *layers)
    library_entry(id, layer("FRAME", id, children: layers), code: { "texts" => texts })
  end

  def compiled(library, element)
    compiler = screen_compiler_of(library)
    [instances(compiler.screen(page(element))).first, compiler.misses]
  end

  def control(tag, facts, **attrs)
    el(tag, [0, 0, 120, 20], attrs: attrs, input: facts)
  end

  def test_a_placeholder_is_read_from_the_input
    input = field("input", { "Placeholder" => { "to" => "option", "name" => "placeholder" } },
                  text_layer("placeholder", "Placeholder"))
    root = control("input", { "placeholder" => "Email" }, "data-component" => "input", "data-slot" => "input")

    assert_equal({ "Placeholder" => "Email" }, compiled(input, root).first["texts"])
  end

  def test_a_chosen_option_is_read_from_the_select
    select = field("native_select", { "Value" => { "to" => "selected" } }, text_layer("value", "Value"))
    root = part("native_select", [0, 0, 120, 20], [control("select", { "value" => "Apple" })])

    assert_equal({ "Value" => "Apple" }, compiled(select, root).first["texts"])
  end

  def holding(hint, kid)
    library = field("search", { "Label" => hint }, text_layer("label", "Label"))
    compiled(library, part("search", [0, 0, 120, 40], [words("Find", [0, 0, 30, 20]), kid])).last
  end

  def test_a_label_holding_a_control_holds_structure
    input = control("input", { "placeholder" => "Email" })
    select = control("select", { "value" => "Apple" })

    assert_equal ["Search: Label holds more than text in this page (a input)"], holding({ "to" => "content" }, input)
    assert_equal ["Search: Label holds more than text in this page (a select)"], holding({ "to" => "content" }, select)
    assert_equal ["Search: Label holds more than text in this page (a input)"],
                 holding({ "to" => "option", "name" => "title" }, input)
  end

  # A part named for a placeholder is a part like any other: its text, not the field's.
  def test_a_part_named_placeholder_is_read_as_a_part
    library = field("combobox", { "Hint" => { "to" => "slot", "name" => "placeholder" } }, text_layer("hint", "Hint"))
    hint = el("span", [0, 0, 60, 20], [words("Pick one", [0, 0, 50, 20])],
              attrs: { "data-slot" => "combobox-placeholder" })
    root = part("combobox", [0, 0, 120, 40], [hint, control("input", { "value" => "Ap" })])

    assert_equal({ "Hint" => "Pick one" }, compiled(library, root).first["texts"])
  end
end
