# frozen_string_literal: true

require "test_helper"

# A component's axes and variants (Library#components, #variants, .overrides,
# .with_pseudo_states): style axes from the registry's styles, open, checked
# and state from its options, and the names a variant answered to before.
class LibraryAxesTest < Minitest::Test
  def components(registry, skip: [])
    Poetry::Figma::Library.new(registry: registry, skip: skip).components
  end

  def axes_of(options)
    components({ "poetry/ui/thing" => { "helper" => "poetry_thing", "options" => options } }).first["axes"]
  end

  def test_skipped_and_nested_entries_are_left_out
    registry = { "poetry/ui/card" => {}, "poetry/ui/chart" => {}, "poetry/ui/card/header" => {} }

    assert_equal(["poetry/ui/card"], components(registry, skip: ["poetry/ui/chart"]).map { |entry| entry["path"] })
  end

  def test_style_values_are_strings_however_the_registry_spells_them
    registry = { "poetry/ui/button" => { "styles" => [{ "name" => "size", "variants" => %i[sm lg],
                                                        "default" => :sm }] } }

    assert_equal [{ "name" => "size", "values" => %w[sm lg], "default" => "sm", "kind" => "style" }],
                 components(registry).first["axes"]
  end

  def test_an_open_option_is_an_axis_whose_other_value_opens_or_closes
    closed = sole_axis(axes_of([{ "name" => "open", "type" => "boolean", "default" => false }]))
    opened = sole_axis(axes_of([{ "name" => "open", "type" => "boolean", "default" => true }]))

    assert_equal ["false", { "true" => { "open" => true } }], closed.values_at("default", "options")
    assert_equal ["true", { "false" => { "open" => false } }], opened.values_at("default", "options")
  end

  def test_a_checked_option_that_is_off_or_on_is_an_axis
    on = sole_axis(axes_of([{ "name" => "checked", "type" => "boolean", "default" => true }]))

    assert_equal "true", on["default"]
    assert_equal({ "false" => { "checked" => false }, "true" => { "checked" => true } }, on["options"])
    assert_empty axes_of([{ "name" => "checked", "type" => "boolean", "default" => nil }])
  end

  def test_only_a_boolean_disabled_option_gives_a_state_axis
    state = sole_axis(axes_of([{ "name" => "disabled", "type" => "boolean" }]))

    assert_equal({ "disabled" => { "disabled" => true } }, state["options"])
    assert_empty axes_of([{ "name" => "disabled", "type" => "string" }])
  end

  def sole_axis(axes)
    assert_equal 1, axes.length, axes.inspect
    axes.first
  end

  # Collapsible had its style axis before it had open: its closed variants answer to their old names.
  def test_a_variant_at_its_added_axes_defaults_answers_to_its_old_name
    open = { "name" => "open", "values" => %w[false true], "default" => "false", "kind" => "open" }
    style = { "name" => "variant", "values" => %w[default ghost], "default" => "default", "kind" => "style" }
    library = Poetry::Figma::Library.new(registry: {})
    aliases = library.variants([style, open]).to_h { |variant| [variant["key"], variant["aliases"]] }

    assert_equal({ "variant=default, open=false" => ["variant=default"], "variant=default, open=true" => nil,
                   "variant=ghost, open=false" => ["variant=ghost"], "variant=ghost, open=true" => nil }, aliases)
    # An axis an older plan wrote without a kind is a style axis, never left out of a name.
    assert_equal ["variant=default"], library.variants([style.except("kind"), open]).first["aliases"]
  end

  def test_overrides_turn_props_into_the_options_a_preview_renders_with
    axes = [{ "name" => "size", "values" => %w[sm lg] },
            { "name" => "variant", "kind" => "style" },
            { "name" => "open", "kind" => "open" },
            { "name" => "state", "kind" => "state", "options" => {} }]

    assert_equal({ size: :lg, open: true },
                 Poetry::Figma::Library.overrides(axes, { "size" => "lg", "open" => "true", "state" => "hover" }))
  end

  def test_a_state_axis_gains_the_pointer_and_keyboard_states
    none = Poetry::Figma::Library.with_pseudo_states([{ "name" => "size" }])
    disabled = { "name" => "state", "values" => %w[default disabled],
                 "options" => { "disabled" => { "disabled" => true } } }
    kept = Poetry::Figma::Library.with_pseudo_states([disabled])

    assert_equal [{ "name" => "size" }, { "name" => "state", "values" => %w[default hover pressed focus],
                                          "default" => "default", "kind" => "state", "options" => {} }], none
    assert_equal [%w[default hover pressed focus disabled], { "disabled" => { "disabled" => true } }],
                 kept.last.values_at("values", "options")
  end
end
