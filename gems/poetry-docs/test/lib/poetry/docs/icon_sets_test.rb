require "test_helper"

# The icon-set pages' facts (Poetry::Docs::IconSets): each set's gem
# module, its styles with their icon counts, and the commit it vendors.
class IconSetsTest < ActiveSupport::TestCase
  Sets = Poetry::Docs::IconSets

  test "a set's rows are its styles with how many icons each holds, and its total their sum" do
    tabler = Sets.find("tabler")
    counts = Poetry::Tabler.sets.transform_values { |set| set.names.size }

    assert_equal Poetry::Tabler, tabler.module
    assert_equal [ { key: :tabler, style: "outline, a 2px stroke like Lucide's", count: counts.fetch(:tabler) },
                   { key: :tabler_filled, style: "filled", count: counts.fetch(:tabler_filled) } ], tabler.rows
    assert_equal counts.values.sum, tabler.total
    assert_operator tabler.total, :>, 6000
  end

  test "a set names the upstream commit its icons were vendored from" do
    assert_equal Poetry::Tabler.vendored_commit, Sets.find("tabler").vendored_commit
    assert_match(/\A\h{40}\z/, Sets.find("tabler").vendored_commit)
  end

  test "a set is found by its page's slug" do
    assert_equal "Hugeicons", Sets.find("hugeicons").title
    assert_nil Sets.find("feather")
  end
end
