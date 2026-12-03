# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require_relative "../tools/mutation/runner"

# bin/mutation's own decisions: what a command line asks for, which tests a
# gem's run may use, and a gem's own settings (mutation_reading_test.rb has
# the reading of a report). The run itself needs mutineer and a gem's
# bundle, and is proven on the gems.
class MutationTest < Minitest::Test
  GEMS = File.expand_path("../gems", __dir__)
  Settings = Mutation::Settings

  def test_a_command_line_names_the_gem_its_sources_and_the_changed_lines
    request = Mutation.parse(%w[poetry-core lib/a.rb app --since HEAD~1 --here -- --jobs 4])

    assert_equal ["poetry-core", %w[lib/a.rb app], "HEAD~1", false, true, %w[--jobs 4]], request.to_a
    assert_predicate request, :held?
  end

  def test_a_bare_gem_is_the_whole_gem_as_a_report_in_a_tree_of_its_own
    request = Mutation.parse(%w[poetry-ui])

    assert_equal ["poetry-ui", [], nil, false, false, []], request.to_a
    refute_predicate request, :held?
  end

  def test_guarded_files_are_held_and_take_the_place_of_named_sources
    request = Mutation.parse(%w[poetry-core --guarded])
    settings = Settings::Gem.new(%w[lib/a.rb], false)

    assert_predicate request, :held?
    assert_equal %w[lib/a.rb], Mutation.sources(GEMS, request, settings)
  end

  def test_the_tests_are_the_ones_the_gem_s_rake_task_runs
    narrowed = %(Minitest::TestTask.create do |t|\n  t.test_globs = ["test/{components,poetry}/**/*_test.rb"]\nend\n)

    assert_equal ["test/{components,poetry}/**/*_test.rb"], Mutation.test_globs(narrowed)
    assert_equal ["test"], Mutation.test_globs("Minitest::TestTask.create\n")
  end

  # A Rakefile written another way would fall back to the whole test folder
  # without a word, and the apps a generator test leaves behind would be
  # run as tests.
  def test_every_gem_that_narrows_its_tests_is_read
    narrowing = Dir.glob(File.join(GEMS, "*/Rakefile")).select { |rakefile| File.read(rakefile).include?("test_globs") }

    refute_empty narrowing
    narrowing.each do |rakefile|
      globs = Mutation.test_globs(File.read(rakefile))

      refute_equal ["test"], globs, rakefile
      globs.each { |glob| refute_empty Dir.glob(glob, base: File.dirname(rakefile)), "#{rakefile}: #{glob}" }
    end
  end

  # A gem with a map lets mutineer pair each source with its tests; changed
  # lines then run only the tests of the changed sources.
  def test_a_gem_with_a_map_of_its_own_names_no_tests_to_mutineer
    mapped = Settings::Gem.new([], true)
    dir = File.join(GEMS, "poetry-ui")

    assert_empty Mutation.tests(dir, Mutation.parse(%w[poetry-ui]), mapped)
    assert_equal ["--since-paired-tests"], Mutation.tests(dir, Mutation.parse(%w[poetry-ui --since HEAD~1]), mapped)
    assert_includes Mutation.tests(dir, Mutation.parse(%w[poetry-ui]), Settings::Gem.new([], false)), "--test"
  end

  def test_a_gem_s_settings_are_written_where_mutineer_reads_them_without_our_own_key
    own = "guarded:\n  - lib/a.rb\nignore:\n  - id: abc123abc123\n    reason: the two forms are equal\n"
    with_settings(own) do |dir|
      settings = Settings.install("fake", dir)

      assert_equal [%w[lib/a.rb], false], settings.to_a
      assert_equal({ "ignore" => [{ "id" => "abc123abc123", "reason" => "the two forms are equal" }] },
                   YAML.safe_load_file(File.join(dir, ".mutineer.yml")))
    end
  end

  def test_a_gem_with_no_settings_leaves_no_file_from_an_earlier_run
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, ".mutineer.yml"), "ignore: []\n")

      assert_equal [[], false], Settings.install("no-such-gem", dir).to_a
      refute_path_exists File.join(dir, ".mutineer.yml")
    end
  end

  # Every settings file names a real gem, real guarded files and real tests.
  def test_the_settings_in_the_tree_name_what_exists
    Dir.glob(File.join(File.dirname(Settings.path("x")), "*.yml")).each do |file|
      gem_dir = File.join(GEMS, File.basename(file, ".yml"))

      assert_path_exists gem_dir, file
      assert_empty missing_from(gem_dir, YAML.safe_load_file(file)), file
    end
  end

  private

  # The guarded files that are not there, and the mapped test globs that match nothing.
  def missing_from(gem_dir, own)
    tests = Array(own["tests"]).flat_map { |entry| Array(entry["tests"]) }
    Array(own["guarded"]).reject { |source| File.exist?(File.join(gem_dir, source)) } +
      tests.select { |glob| Dir.glob(glob, base: gem_dir).empty? }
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
