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
end
