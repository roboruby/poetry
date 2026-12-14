# frozen_string_literal: true

require "test_helper"

# The record a push leaves and the library it merges (PlanDiff): when it was pushed, what a first push keeps,
# the text styles, icons and collections of two pushes, and the variants and variables a dry run counts.
class PlanDiffTest < Minitest::Test
  DIFF = Poetry::Figma::PlanDiff

  def plan(components: {}, collections: [], text_styles: [], icons: [])
    { "theme" => "vega", "mode" => "light", "collections" => collections, "textStyles" => text_styles,
      "icons" => icons,
      "components" => components.map do |id, hashes|
        { "id" => id, "name" => id, "variants" => hashes.map { |key, hash| { "key" => key, "hash" => hash } } }
      end }
  end

  def sized(values)
    [{ "name" => "Poetry size",
       "variables" => values.map { |id, px| { "id" => id, "values" => { "default" => px } } } }]
  end

  def test_a_push_is_recorded_at_its_time_in_utc
    record = DIFF.record(plan, at: Time.new(2026, 12, 13, 10, 0, 0, "+02:00"))

    assert_equal "2026-12-13T08:00:00Z", record["pushed"]
  end

  def test_the_first_push_is_the_library_as_it_is
    first = plan(components: { "poetry/ui/badge" => { "a" => "1" } })

    assert_same first, DIFF.merge(nil, first)
  end

  def test_the_library_keeps_the_text_styles_icons_and_collections_of_both_pushes_the_new_ones_first
    before = plan(text_styles: [{ "id" => "text/body", "size" => 14 }, { "id" => "text/small", "size" => 12 }],
                  icons: [{ "id" => "icon/x", "svg" => "old" }, { "id" => "icon/plus", "svg" => "+" }],
                  collections: [{ "name" => "Poetry color", "variables" => [] }])
    pushed = plan(text_styles: [{ "id" => "text/body", "size" => 16 }],
                  icons: [{ "id" => "icon/x", "svg" => "new" }],
                  collections: sized("size/spacing/1" => 4))
    library = DIFF.merge(before, pushed)

    assert_equal [{ "id" => "text/body", "size" => 16 }, { "id" => "text/small", "size" => 12 }], library["textStyles"]
    assert_equal [{ "id" => "icon/x", "svg" => "new" }, { "id" => "icon/plus", "svg" => "+" }], library["icons"]
    assert_equal(["Poetry color", "Poetry size"], library["collections"].map { it["name"] })
  end

  def test_a_component_counts_its_changed_variants_apart_from_those_it_kept
    before = DIFF.record(plan(components: { "poetry/ui/badge" => { "a" => "1", "b" => "2", "c" => "3" } }))
    change = DIFF.new(before, plan(components: { "poetry/ui/badge" => { "a" => "1", "b" => "8", "c" => "9" } }))

    assert_equal [2, 0, 0], change.changes.first.values_at("changed", "added", "gone")
  end

  def test_before_the_first_push_every_variable_is_set_by_name
    diff = DIFF.new(nil, plan(collections: sized("size/spacing/1" => 4, "size/radius-md" => 6)))

    assert_equal %w[size/spacing/1 size/radius-md], diff.changed_variables
  end

  def test_a_variable_that_changed_since_the_last_push_is_set
    before = DIFF.record(plan(collections: sized("size/spacing/1" => 4, "size/radius-md" => 6)))

    assert_predicate DIFF.new(before, plan(collections: sized("size/radius-md" => 10))), :variables_changed?
  end
end
