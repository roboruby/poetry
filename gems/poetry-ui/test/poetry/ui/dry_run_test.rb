# frozen_string_literal: true

require "test_helper"
require "rake"
require "tmpdir"

module Poetry
  module Ui
    # A task's dry run: with DRY_RUN=1 a task that writes a file says what
    # it would do to it, in one wording, and writes nothing.
    class DryRunTest < Minitest::Test
      def teardown
        ENV.delete("DRY_RUN")
      end

      def test_a_file_is_created_updated_or_identical
        Dir.mktmpdir do |dir|
          path = Pathname(dir).join("config/thing.yml")

          assert_equal "would create config/thing.yml", DryRun.line(path, "a\n", root: dir)
          path.dirname.mkpath
          path.write("a\n")

          assert_equal "identical config/thing.yml", DryRun.line(path, "a\n", root: dir)
          assert_equal "would update config/thing.yml", DryRun.line(path, "b\n", root: dir)
          assert_equal :update, DryRun.state(path, nil), "content that is not known counts as a change"
        end
      end

      # A path may be a String, and one whose content is not known counts as
      # a change without being read: a directory is such a path.
      def test_a_path_whose_content_is_not_known_is_an_update_unread
        Dir.mktmpdir do |dir|
          assert_equal :update, DryRun.state(dir, nil)
        end
      end

      # A relative path reads from where the task runs, as the root does.
      def test_a_relative_path_is_named_from_the_root
        assert_equal "would create no/such/file.rb", DryRun.line("no/such/file.rb", "x", root: ".")
      end

      def test_the_switch_is_one_environment_variable
        refute_predicate DryRun, :on?
        ENV["DRY_RUN"] = "1"

        assert_predicate DryRun, :on?
      end

      # Each task that writes, run dry in the suite's own app: it names its
      # file and the app's files are as they were. (The design export and
      # the audit need an installed app: their dry runs are held to their
      # real runs on a copy of the reference app, as every command is.)
      def run_task(file, name)
        ENV["DRY_RUN"] = "1"
        capture_io do
          Rake.with_application do |rake|
            rake.define_task(Rake::Task, :environment)
            load File.expand_path("../../../lib/tasks/poetry/#{file}.rake", __dir__)
            rake[name].invoke
          end
        end.first
      end

      # Runs the block and checks these files of the dummy app are as they
      # were, then puts each back as it was: a run that does write (a
      # mutant's, under mutation testing) leaves the tree as it found it.
      def unchanged(*relative)
        before = relative.to_h { |one| [one, Rails.root.join(one).exist? && Rails.root.join(one).read] }
        yield
        relative.each do |one|
          now = Rails.root.join(one).exist? && Rails.root.join(one).read

          assert_equal before[one], now, "#{one} was written by a dry run"
        end
      ensure
        before&.each { |one, content| put_back(Rails.root.join(one), content) }
      end

      # The file as it was: its content, or no file.
      def put_back(file, content)
        if content
          file.write(content) unless file.exist? && file.read == content
        elsif file.exist?
          file.delete
        end
      end

      def test_the_registry_task_names_its_file_and_writes_nothing
        unchanged("config/component_registry.yml") do
          assert_match(%r{\Apoetry:registry: (would (create|update)|identical) config/component_registry\.yml$},
                       run_task("registry", "poetry:registry"))
        end
      end

      def test_the_controllers_manifest_task_names_its_file_and_writes_nothing
        unchanged("config/controllers_manifest.json") do
          said = run_task("stimulus", "poetry:stimulus:manifest")

          assert_match(/\Apoetry:stimulus:manifest: (would (create|update)|identical) /, said)
          assert_includes said, " config/controllers_manifest.json\n"
        end
      end
    end
  end
end
