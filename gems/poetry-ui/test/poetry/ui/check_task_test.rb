# frozen_string_literal: true

require "test_helper"
require "rake"
require "json"

module Poetry
  module Ui
    # `bin/rails poetry:check` set against an earlier revision:
    # POETRY_CHECK_SINCE counts the warnings a file already held without
    # listing them, POETRY_CHECK_CHANGED=1 sweeps only what changed. What
    # git answers is the core class's own test; here the revision's side is
    # stood in for, so the task's wiring is what is proved.
    class CheckTaskTest < Minitest::Test
      SWITCHES = %w[POETRY_CHECK_SINCE POETRY_CHECK_CHANGED POETRY_CHECK_JSON POETRY_CHECK_DESIGN].freeze

      # A folder of this process's own: processes that run these tests at
      # once, as a mutation run's workers do, would otherwise share one.
      def setup
        @relative = "tmp/check_task_test/process-#{Process.pid}"
        @dir = Rails.root.join(@relative)
        @dir.mkpath
        @file = @dir.join("show.html.erb")
        @file.write(%(<div class="bg-red-500">Late</div>\n<p class="text-blue-600">Note</p>\n))
      end

      def teardown
        FileUtils.remove_entry(@dir)
        SWITCHES.each { |name| ENV.delete(name) }
      end

      def glob
        "#{@relative}/*.html.erb"
      end

      def run_task(*globs)
        globs = [glob] if globs.empty?
        capture_io do
          Rake.with_application do |rake|
            rake.define_task(Rake::Task, :environment)
            load File.expand_path("../../../lib/tasks/poetry/check.rake", __dir__)
            rake["poetry:check"].invoke(*globs)
          end
        rescue SystemExit => e
          @status = e.status
        end
      end

      # The task's run is the library's sweep: what it lists is what the
      # sweep finds with the catalog a booted app has.
      def test_the_task_lists_what_the_sweep_finds
        ENV["POETRY_CHECK_JSON"] = "1"
        output, = run_task
        sweep = Poetry::Core::Check::Sweep.new(root: Rails.root, catalog: CheckCatalog.build(root: Rails.root),
                                               compile: Poetry::Core::Check::Compile.tier,
                                               shipped: Poetry::Core::Registry.roots, live: true,
                                               tiers: CheckCatalog.tiers)
        found = sweep.run(files: sweep.expand([glob]).first).findings

        assert_equal JSON.parse(Poetry::Core::Check.to_json(found)), JSON.parse(output)
        assert_equal Poetry::Core::Check::Sweep::PATTERNS, CheckCatalog::PATTERNS
      end

      def test_several_paths_are_several_arguments
        other = @dir.join("index.html.erb")
        other.write(%(<p class="text-green-600">Paid</p>\n))
        ENV["POETRY_CHECK_JSON"] = "1"
        output, = run_task("#{@relative}/show.html.erb", "#{@relative}/index.html.erb")
        files = JSON.parse(output).filter_map { |finding| finding["file"] }.map { |file| File.basename(file) }

        assert_includes files, "show.html.erb"
        assert_includes files, "index.html.erb"
      end

      # The one finding of the whole app this gem owns: a Tailwind entry
      # with neither preflight nor the reset floor.
      def test_the_reset_floor_is_this_gems_finding_of_the_whole_app
        Dir.mktmpdir do |dir|
          tier = CheckCatalog.tiers.first

          assert_empty tier.call(dir), "an app with no Tailwind entry is not told of one"
          entry = Pathname(dir).join("app/assets/tailwind/application.css")
          entry.dirname.mkpath
          entry.write(%(@import "tailwindcss/theme.css";\n@import "tailwindcss/utilities.css";\n))
          found = tier.call(dir)

          assert_equal([["preflight-missing", :warning, "app/assets/tailwind/application.css"]],
                       found.map { |finding| [finding.rule, finding.severity, finding.file] })
          entry.write(%(@import "tailwindcss";\n))

          assert_empty tier.call(dir)
        end
      end

      # A revision whose every file held `earlier` (nil: it had none of
      # them), and whose changed files are the ones named.
      def revision(earlier: nil, changed: nil)
        Class.new(Poetry::Core::Check::Since) do
          define_method(:show) { |_file| earlier }
          define_method(:changed) do |paths|
            changed ? paths.select { |path| changed.include?(File.basename(path)) } : paths
          end
        end.new(root: Rails.root)
      end

      # Runs the block with the task handed this revision, whatever it asks for.
      def with_revision(since)
        Poetry::Core::Check::Since.define_singleton_method(:new) { |**| since }
        yield
      ensure
        Poetry::Core::Check::Since.singleton_class.send(:remove_method, :new)
      end

      def test_without_a_revision_every_warning_is_listed_and_nothing_is_said_of_one
        output, = run_task

        assert_includes output, "bg-red-500"
        assert_includes output, "text-blue-600"
        refute_includes output, "already there"
      end

      def test_a_file_the_revision_does_not_have_keeps_every_warning
        ENV["POETRY_CHECK_SINCE"] = "HEAD"
        output, = run_task

        assert_includes output, "bg-red-500", "tmp/ is not in the repository, so nothing is known"
        refute_includes output, "already there"
      end

      def test_warnings_the_file_held_at_the_revision_are_counted_and_not_listed
        ENV["POETRY_CHECK_SINCE"] = "HEAD"
        earlier = %(<div class="bg-red-500">Late</div>\n)
        output, = with_revision(revision(earlier: earlier)) { run_task }

        refute_includes output, "bg-red-500", "it was there at the revision"
        assert_includes output, "text-blue-600", "this edit brought it in"
        assert_includes output, "1 warning(s) were already there at HEAD and are not listed"
      end

      def test_json_keeps_every_finding_and_flags_the_known_ones
        ENV["POETRY_CHECK_SINCE"] = "HEAD"
        ENV["POETRY_CHECK_JSON"] = "1"
        earlier = %(<div class="bg-red-500">Late</div>\n)
        output, = with_revision(revision(earlier: earlier)) { run_task }
        colors = JSON.parse(output).select { |finding| finding["rule"] == "raw-color" }

        assert_equal([true, nil], colors.sort_by { |finding| finding["line"] }.map { |finding| finding["known"] })
      end

      def test_the_design_tier_is_set_against_the_revision_too
        ENV["POETRY_CHECK_SINCE"] = "HEAD"
        ENV["POETRY_CHECK_DESIGN"] = "1"
        @file.write(%(<h1>Orders</h1>\n<h3>Late</h3>\n))
        output, = with_revision(revision(earlier: @file.read)) { run_task }

        refute_includes output, "heading-skip"
        assert_match(/warning\(s\) were already there at HEAD/, output)
      end

      def test_changed_sweeps_only_the_files_changed_since_the_revision
        ENV["POETRY_CHECK_CHANGED"] = "1"
        @dir.join("other.html.erb").write(%(<div class="bg-green-500">Paid</div>\n))
        output, = with_revision(revision(changed: ["other.html.erb"])) { run_task }

        assert_includes output, "bg-green-500"
        refute_includes output, "bg-red-500", "show.html.erb did not change"
        refute_includes output, "already there", "without POETRY_CHECK_SINCE nothing is set aside"
      end

      def test_nothing_changed_is_said_plainly_and_is_an_empty_list_as_json
        ENV["POETRY_CHECK_CHANGED"] = "1"
        output, = with_revision(revision(changed: [])) { run_task }

        assert_equal "poetry check: no files changed since HEAD\n", output
        assert_equal 0, @status
        ENV["POETRY_CHECK_JSON"] = "1"
        output, = with_revision(revision(changed: [])) { run_task }

        assert_empty JSON.parse(output)
      end

      def test_a_value_that_is_no_revision_stops_the_run
        ENV["POETRY_CHECK_SINCE"] = "--output=x"
        _output, errors = run_task

        assert_equal 1, @status
        assert_includes errors, "poetry:check: POETRY_CHECK_SINCE"
        assert_includes errors, "is not a git revision"
      end
    end
  end
end
