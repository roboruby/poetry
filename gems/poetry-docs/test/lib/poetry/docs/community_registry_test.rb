require "test_helper"
require "tmpdir"

# The community registry's reader (Poetry::Docs::CommunityRegistry): an
# item's facts from its detail file, which detail files are items, the
# files served from inside the directory and nowhere else, and the items
# read once while the files stand.
class CommunityRegistryTest < ActiveSupport::TestCase
  Registry = Poetry::Docs::CommunityRegistry
  Item = Registry::Item

  test "an item's files are their targets, or their paths where they give none" do
    item = Item.new({ "name" => "x", "files" => [ { "target" => "a.rb", "path" => "src/a.rb" }, { "path" => "b.rb" }, { "type" => "x" }, "c.rb" ] })

    assert_equal %w[a.rb b.rb], item.files
  end

  test "an item's gems, blocks, looks and rules read as text, whatever the file holds" do
    item = Item.new({ "name" => "x", "dependencies" => [ "money", 2 ], "registryDependencies" => [ 3 ],
                      "meta" => { "traits" => [ 4 ], "component" => { "agent_rules" => [ 5 ] } } })

    assert_equal [ %w[money 2], %w[3], %w[4], %w[5] ], [ item.gems, item.needs, item.traits, item.agent_rules ]
  end

  test "a screenshot is an object whose path is a screenshot's, or none" do
    shot = { "path" => "screenshots/note-card.webp", "width" => 672 }

    assert_equal shot, screenshot(shot)
    [ "screenshots/note-card.webp", { "path" => "../secret.webp" }, { "path" => "screenshots/Note.png" }, nil ].each do |other|
      assert_nil screenshot(other), other.inspect
    end
  end

  test "the library is the first origin's registry, without its at sign" do
    item = Item.new({ "name" => "x", "meta" => { "sources" => [ { "registry" => "@acme" }, { "registry" => "@other" } ] } })

    assert_equal "acme", item.library
    assert_nil Item.new({ "name" => "x" }).library
  end

  test "a file is one inside the directory, never a folder and never one outside it" do
    Dir.mktmpdir do |tmp|
      root = File.join(tmp, "registry")
      FileUtils.mkdir_p(File.join(root, "screenshots"))
      File.write(File.join(root, "screenshots/a.webp"), "x")
      File.write(File.join(tmp, "secret.txt"), "x")

      with_registry(root) do
        assert_equal Pathname(root).join("screenshots/a.webp").expand_path, Registry.file("screenshots/a.webp")
        assert_nil Registry.file("../secret.txt")
        assert_nil Registry.file("screenshots")
        assert_nil Registry.file("screenshots/b.webp")
      end
    end
  end

  test "a detail file is an item only when it holds an object named for the file with a registry name" do
    details = { "kept" => { "name" => "kept" }, "other" => { "name" => "elsewhere" }, "Bad_Name" => { "name" => "Bad_Name" },
                "listed" => [ { "name" => "listed" } ], "said" => "said" }

    with_details(details) { assert_equal [ "kept" ], Registry.items.map(&:name) }
  end

  test "the items are read once while the files stand, and again when one changes" do
    with_details({ "kept" => { "name" => "kept", "description" => "One" } }) do |about|
      first = Registry.items

      assert_same first, Registry.items
      File.write(File.join(about, "kept.json"), JSON.generate({ "name" => "kept", "description" => "Two words" }))
      assert_equal "Two words", Registry.items.first.description
    end
  end

  private

  def screenshot(shot) = Item.new({ "name" => "x", "meta" => { "screenshot" => shot } }).screenshot

  def with_details(details)
    Dir.mktmpdir do |root|
      about = File.join(root, "about")
      FileUtils.mkdir_p(about)
      details.each { |name, body| File.write(File.join(about, "#{name}.json"), JSON.generate(body)) }
      with_registry(root) { yield about }
    end
  end

  def with_registry(dir)
    Poetry::Docs.config.community_registry = dir
    yield
  ensure
    Poetry::Docs.config.community_registry = nil
  end
end
