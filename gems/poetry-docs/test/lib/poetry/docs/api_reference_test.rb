require "test_helper"

# The API pages' data (Poetry::Docs::ApiReference): each gem's exported
# objects, in the order its page lists them, and one object by its path.
class ApiReferenceTest < ActiveSupport::TestCase
  Api = Poetry::Docs::ApiReference

  test "a gem's page lists its pinned objects first, in pin order, then the rest by path" do
    pins = Api::GEMS.dig("poetry-core", "pins") & Api.objects("poetry-core").map { |object| object["path"] }
    listed = Api.page_objects("poetry-core").map { |object| object["path"] }

    assert_operator pins.size, :>, 2
    refute_equal pins.sort, pins, "the pins are not already in path order"
    assert_equal pins, listed.first(pins.size)
    assert_equal listed.drop(pins.size).sort, listed.drop(pins.size)
    assert_equal Api.objects("poetry-core").size, listed.size
  end

  test "a gem's page leaves out the classes its gallery pages show" do
    skip_pattern = Api::GEMS.dig("poetry-ui", "skip")

    assert_operator Api.objects("poetry-ui").count { |object| object["path"].match?(skip_pattern) }, :>, 10
    assert_empty Api.page_objects("poetry-ui").select { |object| object["path"].match?(skip_pattern) }
  end

  test "one object is found by its path" do
    assert_equal "Poetry::Core::Component", Api.object("poetry-core", "Poetry::Core::Component")["path"]
    assert_nil Api.object("poetry-core", "Poetry::Core::Nothing")
  end

  test "the exports are read once, and again after a reset" do
    first = Api.objects("poetry-core")

    assert_same first, Api.objects("poetry-core")
    Api.reset!
    refute_same first, Api.objects("poetry-core")
    assert_equal first, Api.objects("poetry-core")
  end
end
