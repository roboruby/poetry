# frozen_string_literal: true

require "test_helper"
require "poetry/ui/jobs"
require "poetry/core/cli"
require "poetry/ui/cli"
require "json"
require "stringio"
require "tmpdir"

module Poetry
  module Ui
    # The writing commands of bin/poetry, against an app whose bin/rails is
    # a stand-in that behaves as a generator and a task do: it prints
    # Thor's status lines, asks about a file that differs, honours
    # --pretend, --force and DRY_RUN, and writes down how it was called.
    class JobsTest < Minitest::Test
      RAILS = <<~'RUBY'
        #!/usr/bin/env ruby
        require "fileutils"
        FileUtils.mkdir_p("tmp")
        File.write("tmp/calls", "#{ARGV.join(" ")} force=#{ENV["POETRY_DESIGN_FORCE"]} dry=#{ENV["DRY_RUN"]}\n", mode: "a")
        if ARGV.first == "g"
          pretend = ARGV.include?("--pretend")
          target = "app/components/pill.rb"
          wanted = "the gem's pill\n"
          puts "    conflict  AGENTS.md has a broken poetry marker pair - fix it manually" if ARGV.include?("broken")
          write = lambda do
            FileUtils.mkdir_p(File.dirname(target))
            File.write(target, wanted) unless pretend
          end
          if !File.exist?(target)
            puts "      create  #{target}"
            write.call
          elsif File.read(target) == wanted
            puts "   identical  #{target}"
          elsif ARGV.include?("--force")
            puts "       force  #{target}"
            write.call
          else
            puts "    conflict  #{target}"
            print "Overwrite #{target}? [Ynaqdhm] "
            if $stdin.gets.to_s.strip == "n"
              puts "        skip  #{target}"
            else
              puts "       force  #{target}"
              write.call
            end
          end
          puts "        note  restart your server so the local copies take precedence"
          puts "         run  bundle install"
          exit(ARGV.include?("stops") ? 3 : 0)
        elsif ARGV.first.start_with?("poetry:rename")
          puts "app/views/orders/index.html.erb:3: icon: :alert-circle -> :circle-alert"
          puts "poetry:rename: 1 rename #{ENV["DRY_RUN"] == "1" ? "to make" : "made"}"
          File.write("app/views/orders/index.html.erb", "renamed\n") unless ENV["DRY_RUN"] == "1"
        elsif ARGV.first == "poetry:verify"
          puts "poetry:verify: 2 classes missing from the compiled CSS"
          exit 1
        else
          file = ARGV.first == "poetry:registry" ? "config/component_registry.yml" : "config/controllers_manifest.json"
          if ENV["DRY_RUN"] == "1"
            puts "#{ARGV.first}: would create #{file}"
          else
            FileUtils.mkdir_p("config")
            File.write(file, "written\n")
            puts "#{ARGV.first}: wrote #{file}"
          end
        end
      RUBY

      def setup
        @root = Pathname(Dir.mktmpdir("jobs")).realpath
        write("bin/rails", RAILS, mode: 0o755)
        write("Gemfile", "")
        write("app/views/orders/index.html.erb", "<p>x</p>\n")
        write("tmp/cache/noise", "before")
        # The stand-in is run as an app's bin/rails is: the app's own
        # Gemfile named, and nothing of the suite's bundle handed down (its
        # lockfile, or Bundler's setup on every ruby the run starts).
        @environment = ENV.to_h.slice("BUNDLE_GEMFILE", "BUNDLE_LOCKFILE", "RUBYOPT", "RUBYLIB")
        ENV["BUNDLE_GEMFILE"] = @root.join("Gemfile").to_s
        %w[BUNDLE_LOCKFILE RUBYOPT RUBYLIB].each { |name| ENV.delete(name) }
      end

      def teardown
        %w[BUNDLE_GEMFILE BUNDLE_LOCKFILE RUBYOPT RUBYLIB].each { |name| ENV[name] = @environment[name] }
        FileUtils.remove_entry(@root)
      end

      def write(name, text, mode: nil)
        path = @root.join(name)
        path.dirname.mkpath
        path.write(text)
        path.chmod(mode) if mode
        path
      end

      def calls = @root.join("tmp/calls").read.lines.map(&:strip)

      def pill = @root.join("app/components/pill.rb")

      def created = [{ "action" => "create", "path" => "app/components/pill.rb" }]

      # --- a generator ---

      def test_a_dry_run_names_the_files_and_writes_none
        outcome = Jobs.generate(@root, %w[poetry:add pill], dry: true)

        assert_equal [true, true, created, []], [outcome.dry, outcome.ok, outcome.files, outcome.conflicts]
        assert_equal "bin/rails g poetry:add pill", outcome.line
        refute_path_exists pill
        assert_equal ["g poetry:add pill --pretend force= dry="], calls
      end

      def test_a_real_run_answers_with_what_changed_in_the_tree_and_agrees_with_its_dry_run
        dry = Jobs.generate(@root, %w[poetry:add pill], dry: true)
        write("tmp/cache/noise", "a folder a receipt does not read")
        real = Jobs.generate(@root, %w[poetry:add pill])

        assert_equal dry.files, real.files
        assert_equal "the gem's pill\n", pill.read
        refute real.dry
        assert_empty Jobs.generate(@root, %w[poetry:add pill]).files, "a second run finds it identical"
      end

      def test_a_file_the_app_changed_is_a_refusal_before_anything_is_written
        write("app/components/pill.rb", "the app's pill\n")
        dry = Jobs.generate(@root, %w[poetry:add pill], dry: true)
        refusal = assert_raises(Jobs::Conflict) { Jobs.generate(@root, %w[poetry:add pill]) }

        assert_equal ["app/components/pill.rb"], dry.conflicts
        assert_equal ["app/components/pill.rb"], refusal.paths
        assert_includes refusal.message, "differs from what the command would write; nothing was written"
        assert_equal "the app's pill\n", pill.read
        assert_equal 2, calls.size, "the real run never started"
      end

      def test_force_overwrites_and_says_so_in_the_receipt
        write("app/components/pill.rb", "the app's pill\n")
        outcome = Jobs.generate(@root, %w[poetry:add pill], force: true)

        assert_equal [{ "action" => "update", "path" => "app/components/pill.rb" }], outcome.files
        assert_equal "the gem's pill\n", pill.read
        assert_equal "g poetry:add pill --force force= dry=", calls.last
      end

      # A generator names a conflict of its own that --force does not
      # settle (a marker pair the app broke), so the plan of a forced run
      # can still hold one. Told to force, the run goes ahead and the
      # generator says what it left; not told, it is refused.
      def test_a_forced_run_goes_ahead_over_a_conflict_force_does_not_settle
        refused = assert_raises(Jobs::Conflict) { Jobs.generate(@root, %w[poetry:add pill broken]) }
        outcome = Jobs.generate(@root, %w[poetry:add pill broken], force: true)

        assert_equal ["AGENTS.md"], refused.paths
        assert_equal created, outcome.files
        assert_includes outcome.output, "conflict  AGENTS.md has a broken poetry marker pair"
        assert_equal ["g poetry:add pill broken --pretend force= dry=",
                      "g poetry:add pill broken --pretend --force force= dry=",
                      "g poetry:add pill broken --force force= dry="], calls
      end

      # A dry run told --force is planned as that run is made: the file it
      # would overwrite is named as written, and nothing is a refusal.
      def test_a_dry_run_told_to_force_names_the_file_it_would_overwrite_and_refuses_nothing
        write("app/components/pill.rb", "the app's pill\n")
        outcome = Jobs.generate(@root, %w[poetry:add pill], dry: true, force: true)

        assert_equal [{ "action" => "update", "path" => "app/components/pill.rb" }], outcome.files
        assert_empty outcome.conflicts
        assert outcome.dry
        assert_equal "the app's pill\n", pill.read
        assert_equal ["g poetry:add pill --pretend --force force= dry="], calls
      end

      # A file that came to differ between the dry pass and the run is
      # asked about, and the answer is no: kept, and nobody is waited on.
      def test_a_question_the_run_would_ask_is_answered_no
        Jobs.generate(@root, %w[poetry:add pill], dry: true)
        write("app/components/pill.rb", "changed in between\n")
        outcome = Jobs.send(:receipt, @root, "typed") do
          Jobs.send(:rails, @root, %w[g poetry:add pill], "typed", stdin: Jobs::NO)
        end

        assert_empty outcome.files
        assert_includes outcome.output, "skip  app/components/pill.rb"
        assert_equal "changed in between\n", pill.read
      end

      def test_a_generator_that_stops_says_what_it_left_behind
        failure = assert_raises(Jobs::Failed) { Jobs.generate(@root, %w[poetry:add pill stops]) }

        assert_includes failure.message, "bin/rails g poetry:add pill stops stopped (exit 3)"
        assert_empty failure.files, "it stopped in the dry pass, before anything was written"
        @root.join("bin/rails").delete
        missing = assert_raises(Jobs::Failed) { Jobs.generate(@root, %w[poetry:add pill]) }

        assert_includes missing.message, "needs the app's own bin/rails"
      end

      def test_the_lines_a_generator_prints_are_read_for_what_they_write
        output = <<~OUT
          poetry:editor - the check hook:
                create  bin/poetry
                 force  config/poetry_components.yml
                update  .claude/settings.json (the poetry check hook)
                  gsub  AGENTS.md
             identical  .mcp.json
                exists  config/initializers/poetry.rb
                  skip  opencode.jsonc is JSONC - add the poetry server by hand
                   run  bundle install
                  note  restart your server
                create  bin/poetry
                remove  .claude/skills/poetry/references/forms/old_name.md
        OUT

        assert_equal([%w[create bin/poetry], %w[update config/poetry_components.yml],
                      %w[update .claude/settings.json], %w[update AGENTS.md],
                      %w[remove .claude/skills/poetry/references/forms/old_name.md]],
                     Jobs.written(Jobs.statuses(output)).map { |file| file.values_at("action", "path") })
      end

      # --- a task ---

      def test_tasks_run_in_order_dry_and_for_real_and_agree
        tasks = %w[poetry:registry poetry:stimulus:manifest]
        dry = Jobs.rake(@root, tasks, dry: true)
        real = Jobs.rake(@root, tasks)
        files = %w[config/component_registry.yml config/controllers_manifest.json]

        assert_equal(files, dry.files.map { |file| file["path"] })
        assert_equal dry.files, real.files
        assert_equal "bin/rails poetry:registry && bin/rails poetry:stimulus:manifest", real.line
        assert_equal ["poetry:registry force= dry=1", "poetry:stimulus:manifest force= dry=1",
                      "poetry:registry force= dry=", "poetry:stimulus:manifest force= dry="], calls
      end

      def test_a_task_that_names_its_changes_its_own_way_is_read_that_way
        dry = Jobs.rake(@root, ["poetry:rename"], dry: true, changes: Poetry::Ui::CLI::RENAMED)
        real = Jobs.rake(@root, ["poetry:rename"], changes: Poetry::Ui::CLI::RENAMED)

        assert_equal [{ "action" => "update", "path" => "app/views/orders/index.html.erb" }], dry.files
        assert_equal dry.files, real.files
      end

      def test_a_job_that_only_reads_answers_with_its_own_verdict
        outcome = Jobs.read(@root, ["poetry:verify"])

        assert_equal [false, false, []], [outcome.ok, outcome.dry, outcome.files]
        assert_includes outcome.output, "2 classes missing"
      end

      # --- the edges ---

      # A bin/rails that prints six lines, then does what the block's text says, and stops with the code given.
      def stand_in(code, work = "")
        script = "#!/usr/bin/env ruby\n6.times { |n| puts \"line \#{n + 1}\" }\n#{work}\nexit #{code}\n"
        write("bin/rails", script, mode: 0o755)
      end

      def test_a_run_that_stops_says_its_last_four_lines_and_keeps_all_of_its_output
        stand_in(2)
        failure = assert_raises(Jobs::Failed) { Jobs.rake(@root, ["poetry:registry"], dry: true) }

        assert_equal "bin/rails poetry:registry stopped (exit 2): line 3\nline 4\nline 5\nline 6", failure.message
        assert_equal "line 1\nline 2\nline 3\nline 4\nline 5\nline 6\n", failure.output
      end

      # The dry pass comes first, as in a job: on a machine whose ruby loads
      # Bundler by itself, the first run writes the stand-in app's lockfile.
      def test_a_run_that_stops_part_way_names_what_it_had_written_and_removed
        Jobs.rake(@root, ["poetry:registry"], dry: true)
        stand_in(4, 'File.write("config.yml", "half"); File.delete("app/views/orders/index.html.erb")')
        failure = assert_raises(Jobs::Failed) { Jobs.rake(@root, ["poetry:registry"]) }

        assert_equal [{ "action" => "remove", "path" => "app/views/orders/index.html.erb" },
                      { "action" => "create", "path" => "config.yml" }], failure.files
        assert_includes failure.message, "stopped (exit 4): line 3"
        assert_includes failure.output, "line 1\n"
      end

      def test_a_refusal_counts_the_files_it_names
        ending = "from what the command would write; nothing was written"

        assert_equal "a.rb differs #{ending}", Jobs::Conflict.new(%w[a.rb]).message
        assert_equal "a.rb, b.rb differ #{ending}", Jobs::Conflict.new(%w[a.rb b.rb]).message
      end

      def test_a_run_is_forced_only_when_asked
        Jobs.generate(@root, %w[poetry:add pill])

        assert_equal "g poetry:add pill force= dry=", calls.last
      end

      def test_a_dry_task_with_no_way_of_its_own_to_name_changes_names_only_what_it_would_write
        outcome = Jobs.rake(@root, ["poetry:rename"], dry: true)

        assert_equal [true, []], [outcome.dry, outcome.files]
        assert_includes outcome.output, "1 rename to make"
      end

      def test_a_link_in_the_app_is_not_followed_for_the_receipt
        File.symlink("nowhere", @root.join("dangling"))
        File.symlink(Dir.tmpdir, @root.join("outside"))

        assert_equal created, Jobs.generate(@root, %w[poetry:add pill]).files
      end

      # --- the commands ---

      def run_line(*words)
        out = StringIO.new
        status = Poetry::Core::CLI.run(words, out: out, err: StringIO.new)
        [status, out.string]
      end

      def run_json(*words)
        status, out = run_line(*words, "--json")
        [status, JSON.parse(out)]
      end

      def test_a_writing_command_prints_the_jobs_words_and_then_the_receipt
        _status, dry = run_line("add", "pill", "--dry-run")
        status, real = run_line("add", "pill")

        assert_match(
          %r{create  app/components/pill\.rb\n.*\n\nDry run: nothing was written\. It would:\n  create  app}m, dry
        )
        assert_equal 0, status
        assert_match(%r{\n\nWritten:\n  create  app/components/pill\.rb\z}, real.chomp)
        assert_match(/\n\nNothing was written\.\z/, run_line("add", "pill").last.chomp)
      end

      def test_a_conflict_is_the_commands_refusal_with_its_own_code_and_the_line_that_overwrites
        write("app/components/pill.rb", "the app's pill\n")
        status, refused = run_json("add", "pill")
        _status, dry = run_json("add", "pill", "--dry-run")
        forced, done = run_json("add", "pill", "--force")

        assert_equal [1, "ERR_CONFLICT"], [status, refused["code"]]
        assert_includes refused["error"], "nothing was written"
        assert_equal(["bin/poetry add pill --force", "bin/poetry add pill --dry-run"],
                     refused["suggestions"].map { |one| one["run"] })
        assert_equal [true, ["app/components/pill.rb"]], dry.fetch("data").values_at("dry_run", "conflicts")
        assert_equal 0, forced
        assert_equal [false, "bin/rails g poetry:add pill"], done.fetch("data").values_at("dry_run", "ran")
        assert_includes Poetry::Core::CLI::ERROR_CODES.keys, "ERR_CONFLICT"
      end

      def test_a_commands_options_reach_the_generator_as_its_own
        run_line("editor", "--editor", "claude,cursor", "--no-stop-gate", "--dry-run")
        run_line("install", "--theme", "nova", "--charts", "--dry-run")
        run_line("design", "export", "--force")
        run_line("diff", "--offline")

        assert_equal ["g poetry:editor --editor claude cursor --no-stop-gate --pretend force= dry=",
                      "g poetry:install --theme nova --charts --pretend force= dry=",
                      "poetry:design:export force=1 dry=", "g poetry:diff --offline force= dry="], calls
      end

      def test_a_job_that_stops_and_a_verdict_that_fails_both_exit_1_and_only_one_is_an_error
        stopped, refusal = run_json("add", "pill", "stops")
        failed, verdict = run_json("verify")

        assert_equal [1, "ERR_COMMAND_FAILED"], [stopped, refusal["code"]]
        assert_includes refusal["error"], "(nothing was written)"
        assert_equal [1, "verify", false], [failed, verdict["type"], verdict.dig("meta", "ok")]
        assert_includes verdict.dig("data", "output"), "2 classes missing"
      end

      def test_every_example_of_a_command_that_boots_the_app_runs_as_printed
        commands = Poetry::Core::CLI.commands.select { |_name, command| command.app }

        assert_equal %w[add audit design diff editor install registry rename update verify], commands.keys.sort
        commands.except("verify").each_value do |command|
          command.examples.each do |example|
            status, out = run_line(*example.split.drop(1))

            assert_equal 0, status, "#{example}: #{out}"
          end
        end
      end

      def test_what_is_still_done_through_rails_is_named_with_its_line
        status, answer = run_json("import", "theme.css")

        assert_equal 1, status
        assert_equal "bin/rails \"poetry:design:import[<file>]\"", answer.dig("suggestions", 0, "run")
        assert_equal "bin/poetry add button", run_json("copy", "button").last.dig("suggestions", 0, "run")
      end
    end
  end
end
