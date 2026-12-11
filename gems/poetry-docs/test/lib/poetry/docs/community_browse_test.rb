require "test_helper"

# CommunityBrowse read directly (Poetry::Docs::CommunityBrowse): the
# parameters however they arrive, the search in any case, and a filter's
# choices in their order. community_browse_test.rb under test/controllers
# walks the pages these make.
class CommunityBrowseReaderTest < ActiveSupport::TestCase
  Browse = Poetry::Docs::CommunityBrowse
  Item = Poetry::Docs::CommunityRegistry::Item

  ITEMS = [
    { "name" => "hero", "title" => "Hero", "meta" => { "javascript" => "none" } },
    { "name" => "pricing-table", "title" => "Pricing table", "meta" => { "javascript" => "stimulus" } },
    { "name" => "note-pad", "title" => "Note pad", "description" => "A pad.", "meta" => { "javascript" => "stimulus" } },
    { "name" => "bare", "title" => "Bare" }
  ].freeze

  test "the parameters may be keyed by strings, and a search is kept without the spaces around it" do
    browse = Browse.new(items, { "q" => "  pad ", "javascript" => "stimulus" })

    assert_equal [ "pad", { "javascript" => "stimulus" } ], [ browse.query, browse.chosen ]
    assert_equal %w[note-pad], browse.items.map(&:name)
  end

  test "a search alone narrows the list, whatever its case" do
    browse = Browse.new(items, q: "PAD")

    assert_predicate browse, :narrowed?
    assert_equal %w[note-pad], browse.items.map(&:name)
  end

  test "a filter's choices come the most items first, and an item that says nothing gives none" do
    javascript = Browse.new(items).facets.find { |facet| facet.param == "javascript" }

    assert_equal [ [ "stimulus", 2 ], [ "none", 1 ] ], javascript.options.map { |option| [ option.value, option.count ] }
  end

  test "a filter reads each answer as text" do
    numbered = Item.new({ "name" => "numbered", "meta" => { "javascript" => 2 } })

    assert_equal [ "2" ], Browse.new([ numbered ]).facets.find { |facet| facet.param == "javascript" }.options.map(&:value)
    assert_equal %w[numbered], Browse.new([ numbered ], javascript: "2").items.map(&:name)
  end

  private

  def items = ITEMS.map { |entry| Item.new(entry) }
end
