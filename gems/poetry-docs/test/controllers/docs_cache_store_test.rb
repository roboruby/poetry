# frozen_string_literal: true

require "test_helper"

# The docs cache in a store of their own: in the process by default, since a
# page reads 13 to 22 entries and a networked store makes each a round trip;
# a host may name another.
class DocsCacheStoreTest < ActionDispatch::IntegrationTest
  def with_store(store)
    kept = Poetry::Docs.config.cache_store
    Poetry::Docs.config.cache_store = store
    yield
  ensure
    Poetry::Docs.config.cache_store = kept
  end

  test "the default store is in the process" do
    assert_kind_of ActiveSupport::Cache::MemoryStore, Poetry::Docs::Configuration.new.cache_store
  end

  test "a docs page reads and writes its fragments in the docs' store, never the app's" do
    store = ActiveSupport::Cache::MemoryStore.new
    seen = []
    subscriber = ActiveSupport::Notifications.subscribe(/\Acache_(read|fetch_hit|write)\.active_support\z/) do |event|
      seen << event.payload[:store]
    end

    with_store(store) do
      2.times { get "/components/button" }

      assert_same store, Poetry::Docs::ComponentsController.new.cache_store
    end
    ActiveSupport::Notifications.unsubscribe(subscriber)

    assert_operator seen.size, :>=, 13
    assert_equal [ "ActiveSupport::Cache::MemoryStore" ], seen.uniq
    assert_operator store.instance_variable_get(:@data).size, :>, 0, "the page's fragments are in the docs' store"
  end
end
