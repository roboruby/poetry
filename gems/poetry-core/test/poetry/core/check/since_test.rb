# frozen_string_literal: true

require "test_helper"
require "open3"

module Poetry
  module Core
    module Check
      # Findings set against an earlier revision, in a real repository made
      # for each test: which files changed, what the files held then, and
      # which of today's warnings were there already.
      class SinceTest < Minitest::Test
        def setup
          @root = Pathname(Dir.mktmpdir("since")).realpath
          git "init", "-q"
          git "config", "user.email", "test@example.invalid"
          git "config", "user.name", "Test"
          git "config", "commit.gpgsign", "false"
          # Git looks after a repository in the background once it is committed to,
          # and the folder is removed when the test ends.
          git "config", "maintenance.auto", "false"
        end

        def teardown
          FileUtils.remove_entry(@root)
        end

        def git(*arguments)
          out, status = Open3.capture2e("git", *arguments, chdir: @root.to_s)
          raise "git #{arguments.join(" ")} failed: #{out}" unless status.success?

          out
        end

        def write(name, text)
          path = @root.join(name)
          path.dirname.mkpath
          path.write(text)
          path.to_s
        end

        def commit
          git "add", "-A"
          git "commit", "-q", "-m", "a commit"
        end

        def warning(file, message, rule: "raw-color", line: 1)
          Finding.new(rule: rule, severity: :warning, message: message, file: file, line: line)
        end

        def error(file, message)
          Finding.new(rule: "unknown-variant", severity: :error, message: message, file: file, line: 1)
        end

        # --- which files changed ---

        def test_changed_lists_the_edited_and_the_untracked_and_leaves_the_rest
          same = write("app/views/a.html.erb", "a")
          edited = write("app/views/b.html.erb", "b")
          commit
          File.write(edited, "b, edited")
          fresh = write("app/views/c.html.erb", "c")

          assert_equal [edited, fresh], Since.new(root: @root).changed([same, edited, fresh])
        end

        def test_changed_is_read_from_the_root_when_the_app_sits_inside_the_repository
          app = @root.join("apps/shop")
          edited = write("apps/shop/app/views/b.html.erb", "b")
          commit
          File.write(edited, "b, edited")

          assert_equal [edited], Since.new(root: app).changed([edited])
        end

        def test_outside_a_repository_every_file_is_changed_and_nothing_is_known
          Dir.mktmpdir("no-repository") do |dir|
            path = File.join(dir, "a.html.erb")
            File.write(path, "a")
            since = Since.new(root: dir)

            assert_equal [path], since.changed([path])
            since.earlier([path]) { |_root, files| assert_empty files }
          end
        end

        # --- what the files held ---

        def test_earlier_writes_each_file_as_the_revision_had_it_at_the_same_path
          path = write("app/views/user_mailer/welcome.html.erb", "then")
          fresh = write("app/views/new.html.erb", "new")
          git "add", "app/views/user_mailer/welcome.html.erb"
          git "commit", "-q", "-m", "a commit"
          File.write(path, "now")

          Since.new(root: @root).earlier([path, fresh]) do |earlier_root, files|
            assert_equal [earlier_root.join("app/views/user_mailer/welcome.html.erb").to_s], files,
                         "a file the revision does not have is left out"
            assert_equal "then", File.read(files.first)
            refute_equal @root, earlier_root
          end
          assert_equal "now", File.read(path), "the working file is never touched"
        end

        def test_another_revision_can_be_named
          path = write("a.html.erb", "first")
          commit
          File.write(path, "second")
          commit
          File.write(path, "third")

          Since.new(root: @root, revision: "HEAD~1").earlier([path]) do |_root, files|
            assert_equal "first", File.read(files.first)
          end
        end

        # A value that git would read as an option, or that is no revision
        # at all, stops the run: a typo must not quietly check nothing.
        def test_a_revision_that_is_not_one_is_refused
          ["--output=/tmp/x", "-n", "HEAD; rm -rf .", "", "a b"].each do |revision|
            error = assert_raises(ArgumentError) { Since.new(root: @root, revision: revision) }

            assert_match(/is not a git revision/, error.message)
          end
          assert_equal "origin/main", Since.new(root: @root, revision: "origin/main").revision
        end

        # --- which warnings were there ---

        def test_a_warning_the_earlier_file_held_is_known_whatever_its_line
          file = @root.join("a.html.erb").to_s
          now = [warning(file, "raw color class \"bg-red-500\"", line: 9)]
          then_ = [warning("/elsewhere/a.html.erb", "raw color class \"bg-red-500\"", line: 2)]

          Since.new(root: @root).mark(now, then_, earlier_root: "/elsewhere")

          assert now.first.known
        end

        def test_the_match_is_counted_so_one_more_of_the_same_is_one_new_warning
          file = @root.join("a.html.erb").to_s
          now = Array.new(3) { |index| warning(file, "raw color class \"bg-red-500\"", line: index + 1) }
          then_ = Array.new(2) { warning("/elsewhere/a.html.erb", "raw color class \"bg-red-500\"") }

          Since.new(root: @root).mark(now, then_, earlier_root: "/elsewhere")

          assert_equal [true, true, nil], now.map(&:known)
        end

        def test_another_file_another_rule_and_other_words_are_all_new
          file = @root.join("a.html.erb").to_s
          now = [warning(file, "raw color class \"bg-red-500\""),
                 warning(file, "raw color class \"bg-blue-500\""),
                 warning(file, "raw color class \"bg-red-500\"", rule: "important-modifier")]
          then_ = [warning("/elsewhere/b.html.erb", "raw color class \"bg-red-500\"")]

          Since.new(root: @root).mark(now, then_, earlier_root: "/elsewhere")

          assert_equal [nil, nil, nil], now.map(&:known)
        end

        def test_an_error_is_never_known_and_never_excuses_a_warning
          file = @root.join("a.html.erb").to_s
          now = [error(file, "unknown variant"), warning(file, "unknown variant")]
          then_ = [error("/elsewhere/a.html.erb", "unknown variant")]

          Since.new(root: @root).mark(now, then_, earlier_root: "/elsewhere")

          assert_equal [nil, nil], now.map(&:known)
        end

        def test_words_that_name_the_file_match_across_the_two_roots
          file = @root.join("a.html.erb").to_s
          now = [warning(file, "#{file} could not be read")]
          then_ = [warning("/elsewhere/a.html.erb", "/elsewhere/a.html.erb could not be read")]

          Since.new(root: @root).mark(now, then_, earlier_root: "/elsewhere")

          assert now.first.known
        end

        # --- how a run says it ---

        def test_a_known_warning_is_counted_in_the_text_and_flagged_in_the_hash
          known = warning("a.html.erb", "raw color class \"bg-red-500\"").tap { |finding| finding.known = true }
          fresh = warning("a.html.erb", "raw color class \"bg-blue-500\"", line: 4)

          text = Check.to_text([known, fresh], since: "HEAD")

          assert_includes text, "bg-blue-500"
          refute_includes text, "bg-red-500"
          assert_includes text, "0 error(s), 1 warning(s)"
          assert_includes text, "1 warning(s) were already there at HEAD and are not listed"
          assert known.to_h[:known]
          refute fresh.to_h.key?(:known), "a finding that is not known says nothing of it"
        end

        def test_a_run_with_only_known_warnings_says_so_and_never_reads_as_spotless
          known = warning("a.html.erb", "raw color").tap { |finding| finding.known = true }

          assert_equal "poetry check: no issues found - 1 warning(s) were already there at HEAD and are not listed",
                       Check.to_text([known], since: "HEAD")
          assert_equal "poetry check: no issues found", Check.to_text([])
        end
      end
    end
  end
end
