# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require_relative "../tools/mutation/runner"

# A gem's own settings for bin/mutation (tools/mutation/gems/<gem>.yml):
# what is written where mutineer reads it, what is ours alone, and that
# every file in the tree names what exists.
class MutationSettingsTest < Minitest::Test
  GEMS = File.expand_path("../gems", __dir__)
  Settings = Mutation::Settings
  # A map with one file named and an entry for the rest.
  REST = <<~YAML
    tests:
      - sources: lib/a.rb
        tests: test/a_test.rb
      - sources:
          - "lib/**/*.rb"
        tests: "test/**/*_test.rb"
        rest: true
  YAML

  def test_a_gem_s_settings_are_written_where_mutineer_reads_them_without_our_own_keys
    own = "guarded:\n  - lib/a.rb\ncopied:\n  - lib/templates/**/*.rb\n" \
          "floor:\n  files: 1\n  mutants: 9\n  ignores: 1\n" \
          "ignore:\n  - id: abc123abc123\n    reason: the two forms are equal\n"
    with_settings(own) do |dir|
      settings = Settings.install("fake", dir)

      assert_equal [%w[lib/a.rb], false, %w[lib/templates/**/*.rb], { "files" => 1, "mutants" => 9, "ignores" => 1 }],
                   settings.to_a
      assert_equal({ "ignore" => [{ "id" => "abc123abc123", "reason" => "the two forms are equal" }] },
                   YAML.safe_load_file(File.join(dir, ".mutineer.yml")))
    end
  end

  # A second judgement of a run's survivors (alone.rb) ignores every other
  # mutant of their files, and keeps the gem's map of tests.
  def test_ignore_entries_given_take_the_place_of_the_gem_s_own
    own = "#{REST}ignore:\n  - id: abc123abc123\n    reason: the two forms are equal\n"
    given = [{ "id" => "def456def456", "reason" => "settled" }]
    with_settings(own) do |dir|
      written = File.join(dir, ".mutineer.yml")

      assert_predicate Settings.install("fake", dir, ignore: given), :mapped
      assert_equal([given, 2], YAML.safe_load_file(written).then { |yaml| [yaml["ignore"], yaml["tests"].size] })
      Settings.install("no-such-gem", dir, ignore: given)

      assert_equal({ "ignore" => given }, YAML.safe_load_file(written))
    end
  end

  def test_a_gem_with_no_settings_leaves_no_file_from_an_earlier_run
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, ".mutineer.yml"), "ignore: []\n")

      assert_equal [[], false, [], nil], Settings.install("no-such-gem", dir).to_a
      refute_path_exists File.join(dir, ".mutineer.yml")
    end
  end

  # mutineer joins the tests of every entry a source matches. The entry
  # marked as the rest is written out without what the others name.
  def test_an_entry_marked_as_the_rest_judges_only_what_no_other_entry_names
    with_settings(REST) do |dir|
      touch(dir, "lib/a.rb", "lib/b.rb", "lib/deep/c.rb")
      Settings.install("fake", dir)

      assert_equal [{ "sources" => "lib/a.rb", "tests" => "test/a_test.rb" },
                    { "sources" => %w[lib/b.rb lib/deep/c.rb], "tests" => "test/**/*_test.rb" }],
                   YAML.safe_load_file(File.join(dir, ".mutineer.yml"))["tests"]
    end
  end

  def test_the_guarded_files_are_read_for_every_gem_that_holds_some
    guarded = Settings.guarded

    assert_includes guarded.fetch("poetry-ui"), "lib/poetry/ui/markdown_tail.rb"
    assert_empty(guarded.select { |_gem, files| files.empty? })
  end

  # Every settings file names a real gem, real guarded files and real tests.
  def test_the_settings_in_the_tree_name_what_exists
    Dir.glob(File.join(File.dirname(Settings.path("x")), "*.yml")).each do |file|
      gem_dir = File.join(GEMS, File.basename(file, ".yml"))

      assert_path_exists gem_dir, file
      assert_empty missing_from(gem_dir, YAML.safe_load_file(file)), file
    end
  end

  # A gem may leave some of its code to a test too slow for a mutant.
  # Asked for such a file, mutineer stops on a flag it was not given, and
  # the run says which file has no test instead.
  def test_a_named_file_no_test_is_mapped_to_is_named_when_a_run_writes_no_report
    controller = "app/controllers/poetry/docs/a2ui_controller.rb"
    mapped = "app/lib/poetry/docs/agui_replay.rb"

    assert_equal [controller], Settings.unmapped("poetry-docs", [mapped, controller])
    said = Mutation::Reading.silent(Mutation.parse(["poetry-docs", mapped, controller]))

    assert_includes said, "no test is mapped to #{controller}, so no mutant there can be judged: " \
                          "tools/mutation/gems/poetry-docs.yml says which"
  end

  def test_a_gem_with_no_map_or_a_run_with_no_file_leaves_nothing_unmapped
    assert_empty Settings.unmapped("no-such-gem", ["lib/a.rb"])
    assert_equal "poetry-docs: mutineer wrote no report (it says why above)",
                 Mutation::Reading.silent(Mutation.parse(%w[poetry-docs --guarded]))
  end

  private

  # The guarded files that are not there, and the globs that match nothing.
  def missing_from(gem_dir, own)
    Array(own["guarded"]).reject { |source| File.exist?(File.join(gem_dir, source)) } +
      globs_of(own).select { |glob| Dir.glob(glob, base: gem_dir).empty? }
  end

  # The globs a settings file holds: of the tests it maps, and of the files copied into an app.
  def globs_of(own)
    Array(own["tests"]).flat_map { |entry| Array(entry["tests"]) } + Array(own["copied"])
  end

  # Empty files at those paths under dir.
  def touch(dir, *files)
    files.each do |file|
      FileUtils.mkdir_p(File.join(dir, File.dirname(file)))
      FileUtils.touch(File.join(dir, file))
    end
  end

  # A settings file for a gem named fake, put where Settings looks, for the block.
  def with_settings(yaml, &)
    path = Settings.path("fake")
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, yaml)
    Dir.mktmpdir(&)
  ensure
    FileUtils.rm_f(path)
  end
end
