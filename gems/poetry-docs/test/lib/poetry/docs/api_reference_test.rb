require "test_helper"

# The API pages' data (Poetry::Docs::ApiReference): each gem's exported
# objects, in the order its page lists them, one object by its path, and
# the digest of an export that its page is cached under.
class ApiReferenceTest < ActiveSupport::TestCase
  Api = Poetry::Docs::ApiReference

  # The time a test writes its export at, in whole seconds, so new bytes
  # leave the file's time exactly where it was.
  WRITTEN = Time.at(1_700_000_000)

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

  test "a Stimulus controller is documented on its own gem's controllers page" do
    assert_equal "poetry-controllers", Api.controller_page("poetry--core--dialog")
    assert_equal "poetry-charts-controllers", Api.controller_page("poetry--charts--fit")
    assert_equal "poetry-motion-controllers", Api.controller_page("poetry--motion--globe")
    assert_equal "poetry-agent-controllers", Api.controller_page("poetry--agent--mcp-app-host")
    assert_nil Api.controller_page("docs-search")
    assert_nil Api.controller_page("Poetry::Core::Component"), "a class on a gem's own page is no controller"
  end

  test "the controllers page quotes poetry-core's count from its manifest" do
    count = JSON.parse(Poetry::Core.root.join("config/controllers_manifest.json").read).size

    assert_includes Api.meta("poetry-controllers")["description"], "the #{count} Stimulus controllers"
  end

  test "the exports are read once, and again after a reset" do
    first = Api.objects("poetry-core")

    assert_same first, Api.objects("poetry-core")
    Api.reset!
    refute_same first, Api.objects("poetry-core")
    assert_equal first, Api.objects("poetry-core")
  end

  test "a reset forgets which page documents each controller, and reads the exports again" do
    assert_equal "poetry-controllers", Api.controller_page("poetry--core--dialog")
    Api.reset!
    with_stub(Api, :slugs, -> { [] }) do
      assert_nil Api.controller_page("poetry--core--dialog")
    end
  ensure
    Api.reset!
  end

  test "an export's digest is kept while its file's time stands, and read again when the time moves" do
    with_export("first") do |file|
      first = Api.digest("sample")

      assert_equal Digest::SHA256.hexdigest("first")[0, 16], first
      assert_equal first, Api.digest("sample")

      write(file, "second")

      assert_equal first, Api.digest("sample"), "the file's time stands, so it is not read again"

      write(file, "second", at: WRITTEN + 1)

      assert_equal Digest::SHA256.hexdigest("second")[0, 16], Api.digest("sample")
    end
  end

  test "a reset forgets the digests, so a file is read again though its time stands" do
    with_export("first") do |file|
      first = Api.digest("sample")
      write(file, "second")

      assert_equal first, Api.digest("sample")
      Api.reset!

      assert_equal Digest::SHA256.hexdigest("second")[0, 16], Api.digest("sample")
    end
  end

  private

  # An export of the test's own, sample.json, under a root of the test's own.
  def with_export(bytes)
    Dir.mktmpdir do |root|
      file = Pathname(root).join("data/api/sample.json")
      file.dirname.mkpath
      write(file, bytes)
      with_stub(Poetry::Docs, :root, -> { Pathname(root) }) { yield file }
    end
  ensure
    Api.reset!
  end

  def write(file, bytes, at: WRITTEN)
    file.write(bytes)
    File.utime(at, at, file)
  end

  # minitest 6 no longer bundles minitest/mock; swapping the singleton
  # method directly keeps the stub dependency-free.
  def with_stub(mod, name, replacement)
    original = mod.method(name)
    mod.define_singleton_method(name, replacement)
    yield
  ensure
    mod.define_singleton_method(name, original)
  end
end
