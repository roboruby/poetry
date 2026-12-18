require "test_helper"

# The skills the docs serve (Poetry::Docs::SkillCatalog): what a SKILL.md
# says it is for, and where an installer fetches it.
class SkillCatalogTest < ActiveSupport::TestCase
  Catalog = Poetry::Docs::SkillCatalog

  test "a description is read folded over lines, or on its own line, or is empty" do
    folded = "---\nname: x\ndescription: >-\n  Builds Rails screens\n    with Poetry.\nlicense: MIT\n---\nBody"

    assert_equal "Builds Rails screens with Poetry.", Catalog.description({ "SKILL.md" => folded })
    assert_equal "One line.", Catalog.description({ "SKILL.md" => "---\ndescription:  One line. \n---\n" })
    assert_equal "", Catalog.description({})
  end

  # The poetry skill is poetry-ui's, in the order that gem keeps.
  test "a skill read from a folder lists its files in path order, the SKILL.md with its references" do
    Catalog.sets.except("poetry").each_value do |files|
      assert_equal files.keys.sort, files.keys
      assert_includes files.keys, "SKILL.md"
    end
  end

  test "a lone SKILL.md is fetched as itself, and a skill with references as a tarball" do
    assert_equal "/agent-skills/solo/SKILL.md", Catalog.payload_path("solo", { "SKILL.md" => "x" })
    assert_equal "/agent-skills/kit.tar.gz", Catalog.payload_path("kit", { "SKILL.md" => "x", "references/a.md" => "y" })
  end

  test "the sets are built once per boot, and every caller is handed the same frozen ones" do
    built = 0
    usage = lambda do
      built += 1
      { "SKILL.md" => "usage" }
    end

    unmemoized do
      with_stub(Poetry::Ui, :skill_files, usage) do
        sets = Catalog.sets

        # By object id, so a failure prints two numbers and not every skill.
        assert_equal sets.object_id, Catalog.sets.object_id
        assert_equal 1, built
        assert_equal %w[poetry poetry-design poetry-component poetry-docs-site], sets.keys
        assert_equal({ "SKILL.md" => "usage" }, sets.fetch("poetry"))
        assert_predicate sets, :frozen?
        assert_equal [ true, true, true, true ], sets.values.map(&:frozen?)
      end
    end
  end

  private

  # The sets the catalog keeps once built, built afresh inside the block
  # and kept as they were after it.
  def unmemoized
    kept = Catalog.instance_variable_get(:@sets)
    Catalog.instance_variable_set(:@sets, nil)
    yield
  ensure
    Catalog.instance_variable_set(:@sets, kept)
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
