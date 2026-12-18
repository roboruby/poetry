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

  # Every registry of the family is in the docs' bundle (the components,
  # the charts, the motion effects, the islands), so the whole cut is held
  # here: a file for each of them and for each block, an index for each
  # family, and a line in an index for every file.
  test "the usage skill has one file for every component of every registry and for every block" do
    files = Catalog.sets.fetch("poetry")
    components = [ Poetry::Ui, Poetry::Charts, Poetry::Motion, Poetry::Island ].sum { |gem| gem.registry.entries.size }
    indexes = files.keys.grep(%r{\Areferences/[a-z_]+\.md\z}) - [ "references/deciding.md" ]
    folders = Poetry::Ui::SKILL_FAMILIES.keys + %w[blocks charts motion islands]

    assert_equal folders.map { |folder| "references/#{folder}.md" }.sort, indexes.sort
    indexes.each do |index|
      folder = index.delete_suffix(".md")
      lines = files.fetch(index).lines.grep(/\A- /)

      assert_equal files.keys.select { |path| path.start_with?("#{folder}/") }.sort,
                   lines.map { |line| "#{folder}/#{line[/\A- ([a-z0-9_-]+)/, 1]}.md" }.sort,
                   "#{index} and the folder beside it name the same files"
    end
    # The form builder's rules are the one file that is neither.
    assert_equal components + Poetry::Ui.registry.blocks.size + 1, files.keys.grep(%r{\Areferences/[a-z_]+/}).size
    assert_equal components + Poetry::Ui.registry.blocks.size + 1 + indexes.size + 2, files.size
  end

  # A tar header holds a name of 100 characters, and a discovery client
  # writes each path under a folder of its own.
  test "no file of a skill has a path a tar header cannot hold" do
    Catalog.sets.each do |name, files|
      longest = files.keys.max_by(&:size)

      assert_operator longest.size, :<=, 100, "#{name}/#{longest}"
    end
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
