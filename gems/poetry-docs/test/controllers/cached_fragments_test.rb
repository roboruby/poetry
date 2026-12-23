require "test_helper"

# The two fragment caches (highlighted example sources, sidebar item lists)
# run here the way production runs them, with a real memory store and
# controller caching on, so a cached sidebar must still mark the right page
# active and a cached code block must not repeat an id across the page.
class CachedFragmentsTest < ActionDispatch::IntegrationTest
  # The docs cache in a store of their own (Poetry::Docs.config.cache_store),
  # swapped here with the app's two for a fresh one.
  def with_caching
    store, controller_store, caching = Rails.cache, ActionController::Base.cache_store, ActionController::Base.perform_caching
    docs_store = Poetry::Docs.config.cache_store
    memory = ActiveSupport::Cache::MemoryStore.new
    Poetry::Docs.config.cache_store = memory
    Rails.cache = memory
    ActionController::Base.cache_store = memory
    ActionController::Base.perform_caching = true
    yield
  ensure
    Rails.cache = store
    Poetry::Docs.config.cache_store = docs_store
    ActionController::Base.cache_store = controller_store
    ActionController::Base.perform_caching = caching
  end

  def active_links
    Nokogiri::HTML5(response.body).css("[data-slot='sidebar-menu-button'][aria-current='page']").map { |n| n["href"] }
  end

  test "the cached sidebar still marks each page's own item active" do
    with_caching do
      get component_path("button")

      assert_equal [ component_path("button") ], active_links

      get component_path("badge")

      assert_equal [ component_path("badge") ], active_links

      get component_path("button")

      assert_equal [ component_path("button") ], active_links, "a cache hit must return the page's own sidebar"
    end
  end

test "the cached palette keeps every item and its ids stay unique on any page" do
  with_caching do
    get component_path("button")
    first = Nokogiri::HTML5(response.body).css("[data-component=command-dialog]").first.to_html
    items = Nokogiri::HTML5(first).css("[data-slot=command-item]").size

    assert_operator items, :>, Poetry::Docs::DocsCatalog.components.size, "the palette lists the catalog and the index headings"

    get introduction_path
    doc = Nokogiri::HTML5(response.body)

    assert_equal first, doc.css("[data-component=command-dialog]").first.to_html, "the palette is one cached fragment"
    ids = doc.css("[id]").map { |n| n["id"] }
    assert_empty ids.tally.select { |_, count| count > 1 }, "duplicate ids on a cached render"
  end
end

  test "cached code blocks are stable across renders and never duplicate an id" do
    with_caching do
      get component_path("button")
      first = Nokogiri::HTML5(response.body)
      blocks = first.css("[data-component='code_block']").map(&:to_html)

      assert_operator blocks.size, :>=, 5, "the button page carries several example sources"

      get component_path("button")
      second = Nokogiri::HTML5(response.body)

      assert_equal blocks, second.css("[data-component='code_block']").map(&:to_html)
      ids = second.css("[id]").map { |n| n["id"] }
      assert_empty ids.tally.select { |_, count| count > 1 }, "duplicate ids on a cached render"
    end
  end
end
