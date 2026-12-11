require "test_helper"

# The official registry (Poetry::Docs::RegistryIndex): one list of names
# across the UI gem, the charts gem and the recipes, an item from
# whichever of them holds it, and no name claimed twice.
class RegistryIndexTest < ActiveSupport::TestCase
  Index = Poetry::Docs::RegistryIndex

  # A registry that holds one item.
  Source = Struct.new(:name) do
    def names = [ name ]
    def item(asked) = ({ "name" => name } if asked == name)
  end

  test "an item comes from whichever gem holds it, and a name none holds is no item" do
    chart = Poetry::Charts.registry_items.names.first

    assert_equal chart, Index.item(chart).fetch("name")
    assert_equal "screen-chat", Index.item("screen-chat").fetch("name")
    assert_nil Index.item("no-such-item")
  end

  test "a name two registries claim is refused, even when asked for an item" do
    unmemoized(:@names) do
      with_sources(-> { [ Source.new("twice"), Source.new("twice") ] }) do
        assert_equal "official registry item name collision: twice", assert_raises(RuntimeError) { Index.names }.message
        assert_raises(RuntimeError) { Index.item("twice") }
      end
    end
  end

  private

  def unmemoized(name)
    kept = Index.instance_variable_get(name)
    Index.instance_variable_set(name, nil)
    yield
  ensure
    Index.instance_variable_set(name, kept)
  end

  # The index's registries, swapped for the block; private again after it.
  def with_sources(replacement)
    original = Index.method(:sources)
    Index.define_singleton_method(:sources, replacement)
    yield
  ensure
    Index.define_singleton_method(:sources, original)
    Index.singleton_class.send(:private, :sources)
  end
end
