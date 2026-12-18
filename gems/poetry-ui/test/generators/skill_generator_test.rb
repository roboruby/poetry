# frozen_string_literal: true

require "test_helper"
require "rails/generators"
require "rails/generators/test_case"
require "generators/poetry/skill/skill_generator"

module Poetry
  class SkillGeneratorTest < Rails::Generators::TestCase
    tests Poetry::SkillGenerator
    destination File.expand_path("../tmp/skill-dest", __dir__)
    setup :prepare_destination

    # The destination sits inside the gem's own checkout, whose .gitignore
    # covers test/tmp - `git init` makes it a repository of its own, so
    # the answer is the destination's, not the gem's.
    def test_says_so_when_the_host_ignores_the_skills_directory
      system("git", "init", "-q", destination_root, out: File::NULL, err: File::NULL)
      File.write(File.join(destination_root, ".gitignore"), ".claude/\n")

      output = run_generator

      assert_match(%r{\.claude/skills is gitignored here}, output)
      assert_match(%r{bin/rails g poetry:skill}, output)
      assert_file ".claude/skills/poetry/SKILL.md"
    end

    def test_stays_quiet_when_the_skills_directory_is_tracked
      system("git", "init", "-q", destination_root, out: File::NULL, err: File::NULL)
      File.write(File.join(destination_root, ".gitignore"), "/tmp/\n")

      output = run_generator

      refute_match(/gitignored/, output)
    end

    def test_installs_every_skill
      run_generator

      assert_file ".claude/skills/poetry/SKILL.md" do |content|
        assert_match(/^name: poetry$/, content)
        assert_match(%r{bin/rails g poetry:skill}, content, "the regeneration pointer ships")
      end
      assert_file ".claude/skills/poetry/references/forms.md"
      assert_file ".claude/skills/poetry/references/forms/button.md"
      assert_file ".claude/skills/poetry-design/SKILL.md" do |content|
        assert_match(/^name: poetry-design$/, content)
      end
      assert_file ".claude/skills/poetry-design/references/theme.md"
      assert_file ".claude/skills/poetry-design/references/compose.md"
      assert_file ".claude/skills/poetry-design/references/audit.md"
      assert_file ".claude/skills/poetry-design/references/study.md"
      assert_file ".claude/skills/poetry-component/SKILL.md" do |content|
        assert_match(/^name: poetry-component$/, content)
      end
      assert_file ".claude/skills/poetry-component/references/anatomy.md"
      assert_file ".claude/skills/poetry-component/references/documentation.md"
      assert_file ".claude/skills/poetry-component/references/checklist.md"
    end

    def test_other_agents_get_the_skills_when_asked_or_when_the_app_keeps_a_folder_for_them
      run_generator

      assert_no_file ".agents/skills/poetry/SKILL.md"

      run_generator %w[--agents-skills]

      claude = File.read(File.join(destination_root, ".claude/skills/poetry/SKILL.md"))

      assert_file ".agents/skills/poetry/SKILL.md", claude
      assert_file ".agents/skills/poetry-design/references/compose.md"
      assert_file ".agents/skills/poetry-component/SKILL.md"

      File.write(File.join(destination_root, ".agents/skills/poetry/SKILL.md"), "stale\n")
      run_generator

      assert_equal claude, File.read(File.join(destination_root, ".agents/skills/poetry/SKILL.md")),
                   "the folder's presence brings a later run back to it"
    end

    def test_usage_skill_regenerates_from_the_live_registry
      run_generator

      assert_file ".claude/skills/poetry/references/data/badge.md" do |content|
        assert_match(/## badge \(`poetry_badge`\)/, content)
        assert_match(/success/, content, "the registry's variant vocabulary ships")
      end
      assert_file ".claude/skills/poetry/references/data.md" do |content|
        assert_match(/^- badge \(`poetry_badge`\): /, content, "the family's file is an index")
      end
      assert_file ".claude/skills/poetry/references/blocks.md" do |content|
        Poetry::Ui.registry.blocks.each_key { |name| assert_match(/^- #{name}: /, content) }
      end
      Poetry::Ui.registry.blocks.each_key { |name| assert_file ".claude/skills/poetry/references/blocks/#{name}.md" }
    end

    # A family's folder is the generator's: a file there that this version
    # does not write is one an earlier version left. Nothing else under
    # references/ is: not a file beside the folders, a folder the app
    # added, a folder inside a family's, a file of another kind, or
    # another skill.
    def test_a_file_an_earlier_run_left_in_a_familys_folder_is_removed_and_the_run_says_so
      run_generator
      left = %w[references/forms/old_name.md references/blocks/old-block.md]
      kept = %w[old.md references/notes.md references/ours/guide.md references/forms/nested/deep.md
                references/forms/notes.txt]
      (left + kept).each { |relative| leave(".claude/skills/poetry/#{relative}") }
      leave(".claude/skills/poetry-design/references/ours.md")

      output = run_generator

      left.each do |relative|
        assert_no_file ".claude/skills/poetry/#{relative}"
        assert_match(%r{^ +remove  \.claude/skills/poetry/#{Regexp.escape(relative)}$}, output)
      end
      assert_equal left.size, output.scan(/^ +remove /).size, "nothing else is removed"
      kept.each { |relative| assert_file ".claude/skills/poetry/#{relative}", "left by another run\n" }
      assert_file ".claude/skills/poetry-design/references/ours.md"
      assert_file ".claude/skills/poetry/references/forms/button.md"
    end

    def test_a_first_run_and_a_run_over_its_own_files_remove_nothing
      assert_no_match(/^ +remove /, run_generator)
      assert_no_match(/^ +remove /, run_generator)
    end

    def test_a_pretend_run_names_the_removal_and_removes_nothing
      run_generator
      leave(".claude/skills/poetry/references/forms/old_name.md")

      output = run_generator %w[--pretend]

      assert_match(%r{^ +remove  \.claude/skills/poetry/references/forms/old_name\.md$}, output)
      assert_file ".claude/skills/poetry/references/forms/old_name.md"
    end

    def test_skip_leaves_every_file_as_it_was_one_left_behind_included
      run_generator
      leave(".claude/skills/poetry/references/forms/old_name.md")
      leave(".claude/skills/poetry/references/forms/button.md")

      output = run_generator %w[--skip]

      assert_no_match(/^ +remove /, output)
      assert_file ".claude/skills/poetry/references/forms/old_name.md"
      assert_file ".claude/skills/poetry/references/forms/button.md", "left by another run\n"
    end

    def test_the_folder_other_agents_read_is_cleared_the_same_way
      run_generator %w[--agents-skills]
      leave(".agents/skills/poetry/references/data/old_name.md")
      leave(".claude/skills/poetry/references/data/old_name.md")

      output = run_generator

      assert_no_file ".agents/skills/poetry/references/data/old_name.md"
      assert_no_file ".claude/skills/poetry/references/data/old_name.md"
      assert_match(%r{^ +remove  \.agents/skills/poetry/references/data/old_name\.md$}, output)
      assert_match(%r{^ +remove  \.claude/skills/poetry/references/data/old_name\.md$}, output)
    end

    # The app's own components are a family like the gem's: the dummy
    # host's demo_badge, then the same component under another name.
    def test_an_app_component_renamed_between_two_runs_leaves_no_file_behind
      run_generator

      assert_file ".claude/skills/poetry/references/app/demo_badge.md"

      entries = Poetry::Ui.host_registry.entries.transform_keys { |path| path.sub("demo/badge", "demo/pill") }
      renamed = Data.define(:entries, :blocks).new(entries: entries, blocks: {})
      output = with_host_registry(renamed) { run_generator }

      assert_file ".claude/skills/poetry/references/app/demo_pill.md"
      assert_no_file ".claude/skills/poetry/references/app/demo_badge.md"
      assert_match(%r{^ +remove  \.claude/skills/poetry/references/app/demo_badge\.md$}, output)
      assert_equal 1, output.scan(/^ +remove /).size
    end

    # The bound, held: a folder this run writes nothing into is not read,
    # so a family the bundle or the app no longer has keeps its files.
    def test_a_family_this_run_does_not_write_keeps_its_folder
      run_generator
      output = with_host_registry(nil) { run_generator }

      assert_no_match(/^ +remove /, output)
      assert_file ".claude/skills/poetry/references/app/demo_badge.md"
    end

    private

    # A file some other run or the app left in the destination.
    def leave(relative)
      path = File.join(destination_root, relative)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, "left by another run\n")
    end

    # The app's own components as the block's runs read them.
    def with_host_registry(registry)
      original = Poetry::Ui.method(:host_registry)
      Poetry::Ui.define_singleton_method(:host_registry) { registry }
      yield
    ensure
      Poetry::Ui.define_singleton_method(:host_registry, original)
    end
  end
end
