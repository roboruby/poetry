# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require_relative "../tools/mutation/runner"

# bin/mutation's own decisions: what a command line asks for, what a whole
# gem is, and which tests a gem's run may use (mutation_settings_test.rb has
# a gem's own settings, mutation_reading_test.rb the reading of a report).
# The run itself needs mutineer and a gem's bundle, and is proven on the gems.
class MutationTest < Minitest::Test
  GEMS = File.expand_path("../gems", __dir__)
  Settings = Mutation::Settings

  def test_a_command_line_names_the_gem_its_sources_and_the_changed_lines
    request = Mutation.parse(%w[poetry-core lib/a.rb app --since HEAD~1 --here -- --jobs 4])

    assert_equal ["poetry-core", %w[lib/a.rb app], "HEAD~1", false, true, %w[--jobs 4], nil], request.to_a
    assert_predicate request, :held?
  end

  def test_a_ref_with_no_gem_asks_what_the_change_owes_and_each_run_is_an_ordinary_one
    request = Mutation.parse(%w[--since HEAD~1 --here -- --jobs 3])
    bare = Mutation.parse(%w[--since HEAD~1])

    assert_equal [nil, [], "HEAD~1", false, true, %w[--jobs 3], nil], request.to_a
    asked = [%w[poetry-ui --since HEAD~1 --here -- --jobs 3],
             %w[poetry-ui --guarded --narrow HEAD~1 --here -- --jobs 3]]

    assert_equal(asked,
                 %i[since guarded].map { |kind| Mutation::Owed.argv(request, "poetry-ui", kind) })
    assert_equal %w[poetry-ui --guarded --narrow HEAD~1 --], Mutation::Owed.argv(bare, "poetry-ui", :guarded)
  end

  LOCK = "PATH\n  remote: /here/gems/poetry-core\n  specs:\n    poetry-core (0.2.0)\n\n" \
         "GEM\n  specs:\n    rails (8.1.4)\n"

  def test_a_run_that_takes_gems_out_of_the_lock_is_named_and_the_lock_is_put_back
    Dir.mktmpdir do |dir|
      lock = File.join(dir, "Gemfile.lock")
      File.write(lock, LOCK)
      lost = Mutation::Tree.lock_lost(dir) { File.write(lock, "GEM\n  specs:\n") }

      assert_equal [%w[poetry-core rails], LOCK], [lost, File.read(lock)]
    end
  end

  def test_a_lock_bundler_wrote_again_with_the_same_gems_is_left_as_it_is
    Dir.mktmpdir do |dir|
      lock = File.join(dir, "Gemfile.lock")
      File.write(lock, LOCK)
      moved = LOCK.sub("/here/", "/there/")

      assert_empty(Mutation::Tree.lock_lost(dir) { File.write(lock, moved) })
      assert_equal moved, File.read(lock)
      assert_empty(Mutation::Tree.lock_lost(Dir.mktmpdir) { nil })
    end
  end

  def test_a_bare_gem_is_the_whole_gem_as_a_report_in_a_tree_of_its_own
    request = Mutation.parse(%w[poetry-ui])

    assert_equal ["poetry-ui", [], nil, false, false, [], nil], request.to_a
    refute_predicate request, :held?
  end

  def test_guarded_files_are_held_and_take_the_place_of_named_sources
    request = Mutation.parse(%w[poetry-core --guarded])
    settings = Settings::Gem.new(%w[lib/a.rb], false, [])

    assert_predicate request, :held?
    assert_equal %w[lib/a.rb], Mutation.sources(GEMS, request, settings)
  end

  def test_a_whole_gem_is_its_lib_and_app_folders
    request = Mutation.parse(%w[fake])
    fake_gem do |dir|
      assert_equal %w[lib app], Mutation.sources(dir, request, Settings::Gem.new([], false, []))
      assert_equal %w[lib app], Mutation.sources(dir, request, Settings::Gem.new([], false, ["lib/none/**/*.rb"]))
    end
  end

  # What a generator copies into an app is the app's code: the gem's own
  # process cannot load it (a recipe's job inherits from the app's
  # ApplicationJob), and no test of the gem runs it.
  def test_a_whole_gem_is_its_files_without_the_ones_its_generators_copy_into_an_app
    copied = Settings::Gem.new([], false, ["lib/generators/**/templates/**/*.rb"])
    fake_gem do |dir|
      assert_equal %w[app/helpers/fake_helper.rb lib/fake.rb lib/generators/fake/install_generator.rb],
                   Mutation.sources(dir, Mutation.parse(%w[fake]), copied)
      assert_equal %w[lib/generators/fake/templates/job.rb],
                   Mutation.sources(dir, Mutation.parse(%w[fake lib/generators/fake/templates/job.rb]), copied),
                   "a file named on the command line is run as asked"
    end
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
    mapped = Settings::Gem.new([], true, [])
    dir = File.join(GEMS, "poetry-ui")

    assert_empty Mutation.tests(dir, Mutation.parse(%w[poetry-ui]), mapped)
    assert_equal ["--since-paired-tests"], Mutation.tests(dir, Mutation.parse(%w[poetry-ui --since HEAD~1]), mapped)
    assert_includes Mutation.tests(dir, Mutation.parse(%w[poetry-ui]), Settings::Gem.new([], false, [])), "--test"
  end

  private

  # A gem in a folder of its own, for the block: code, a generator, what the
  # generator copies into an app, and a test.
  def fake_gem
    Dir.mktmpdir do |dir|
      %w[lib/fake.rb lib/generators/fake/install_generator.rb lib/generators/fake/templates/job.rb
         lib/generators/fake/templates/view.html.erb app/helpers/fake_helper.rb test/fake_test.rb].each do |file|
        FileUtils.mkdir_p(File.join(dir, File.dirname(file)))
        File.write(File.join(dir, file), "")
      end
      yield dir
    end
  end
end
