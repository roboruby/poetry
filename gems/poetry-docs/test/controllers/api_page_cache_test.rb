# frozen_string_literal: true

require "test_helper"

# An API reference page renders its objects once for its export and
# Poetry's markup (the fragment cache in api/show), not on every request.
class ApiPageCacheTest < ActionDispatch::IntegrationTest
  setup { Poetry::Docs.config.cache_store.clear }

  def object_renders
    count = 0
    subscriber = ActiveSupport::Notifications.subscribe(/render_(partial|collection)\.action_view/) do |event|
      count += 1 if event.payload[:identifier].to_s.end_with?("api/_object.html.erb")
    end
    yield
    count
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber)
  end

  # The cached part of the page: everything after the page header, from the "On this page" nav on.
  def reference(html)
    Nokogiri::HTML5(html).at_css(%(nav[aria-label="On this page"])).parent.element_children.drop(1).map(&:to_html).join
  end

  test "the second request draws the reference from the cache, byte for byte" do
    first = object_renders { get "/api/poetry-core" }
    body = response.body
    second = object_renders { get "/api/poetry-core" }

    assert_response :success
    assert_operator first, :>, 0
    assert_equal 0, second
    # The layout around it mints its own ids on every request; the reference is the cached part.
    assert_equal reference(body), reference(response.body)
  end

  test "an export's digest follows its file" do
    digest = Poetry::Docs::ApiReference.digest("poetry-core")

    assert_match(/\A\h{16}\z/, digest)
    Poetry::Docs::ApiReference.instance_variable_get(:@digests)["poetry-core"][0] = Time.at(0)

    assert_equal digest, Poetry::Docs::ApiReference.digest("poetry-core"), "the same bytes, the same digest"
    refute_equal digest, Poetry::Docs::ApiReference.digest("poetry-ui")
  end
end
