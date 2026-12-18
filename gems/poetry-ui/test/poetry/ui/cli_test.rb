# frozen_string_literal: true

require "test_helper"
require "poetry/ui/cli"
require "poetry/ui/jobs"

module Poetry
  module Ui
    # How a writing command of bin/poetry answers: the job's own words, then
    # the receipt. A job refused or stopped is the command's failure.
    class CLITest < Minitest::Test
      OUTPUT = "      create  app/components/button/component.rb\n"

      def outcome(**fields)
        Jobs::Outcome.new(line: "bin/rails g poetry:add button", output: OUTPUT, files: [], dry: false, ok: true,
                          conflicts: [], **fields)
      end

      def written(*paths) = paths.map { |path| { "action" => "create", "path" => path } }

      def answer(&) = CLI.answer("add", "bin/poetry add button", &)

      def failure(&)
        assert_raises(Poetry::Core::CLI::Failure) { answer(&) }
      end

      def test_a_run_that_wrote_names_the_files_after_the_jobs_words
        files = written("app/a.rb") + [{ "action" => "identical", "path" => "app/b.rb" }]
        result = answer { outcome(files: files) }

        assert_equal "#{OUTPUT.rstrip}\n\nWritten:\n  create  app/a.rb\n  identical app/b.rb", result.text
        assert_equal ["add", true], [result.type, result.ok]
        assert_equal({ "ran" => "bin/rails g poetry:add button", "dry_run" => false, "files" => files,
                       "conflicts" => [], "output" => OUTPUT }, result.data)
      end

      def test_a_run_that_wrote_nothing_says_so
        assert_equal "#{OUTPUT.rstrip}\n\nNothing was written.", answer { outcome }.text
      end

      def test_a_dry_run_names_what_it_would_write_and_what_would_refuse
        quiet = answer { outcome(dry: true) }
        plain = answer { outcome(dry: true, files: written("app/a.rb")) }
        refused = answer { outcome(dry: true, files: written("app/a.rb"), conflicts: %w[app/b.rb app/c.rb]) }

        assert_equal "#{OUTPUT.rstrip}\n\nDry run: it would write nothing.", quiet.text
        assert_equal "#{OUTPUT.rstrip}\n\nDry run: nothing was written. It would:\n  create  app/a.rb", plain.text
        assert_equal "#{OUTPUT.rstrip}\n\nDry run: nothing was written. It would:\n  create  app/a.rb\n" \
                     "It would refuse without --force: app/b.rb, app/c.rb differ from what it writes.", refused.text
      end

      def test_a_dry_run_that_would_refuse_over_one_file_says_it_in_the_singular
        refused = answer { outcome(dry: true, conflicts: %w[bin/poetry-check-hook]) }

        assert_equal "#{OUTPUT.rstrip}\n\nDry run: it would write nothing.\n" \
                     "It would refuse without --force: bin/poetry-check-hook differs from what it writes.",
                     refused.text
      end

      def test_a_conflict_is_a_refusal_that_names_the_two_ways_on
        error = failure { raise Jobs::Conflict, %w[app/a.rb] }
        ways = error.suggestions.map { |suggestion| [suggestion.run, suggestion.reason] }

        assert_equal "ERR_CONFLICT", error.code
        assert_equal "app/a.rb differs from what the command would write; nothing was written", error.message
        assert_equal [["bin/poetry add button --force", "overwrite them"],
                      ["bin/poetry add button --dry-run", "what it would write"]], ways
      end

      def test_a_job_that_stopped_says_what_it_left
        bare = failure { raise Jobs::Failed, "bin/rails exited 1" }
        partway = failure { raise Jobs::Failed.new("bin/rails exited 1", files: written("app/a.rb", "app/b.rb")) }

        assert_equal "ERR_COMMAND_FAILED", bare.code
        assert_equal "bin/rails exited 1 (nothing was written)", bare.message
        assert_equal "bin/rails exited 1 (2 file(s) were written before it stopped: app/a.rb, app/b.rb)",
                     partway.message
      end
    end
  end
end
