# frozen_string_literal: true

require "test_helper"
require "rails/generators"
require "open3"
require "fileutils"
require "generators/poetry/editor/editor_generator"

module Poetry
  # bin/poetry-check-hook, the script poetry:editor writes, driven the way
  # each editor drives it: the editor's payload on stdin, a stub
  # bin/poetry answering for `poetry check`, and the answer the editor reads.
  class CheckHookScriptTest < Rails::Generators::TestCase
    tests Poetry::EditorGenerator
    destination File.expand_path("../tmp/check-hook-dest", __dir__)
    setup :prepare_destination
    # The generator reads the shell for the agent that runs it; a test run
    # has to see the same nothing wherever it is run from.
    setup { Poetry::Generators::EditorChoice.environment = {} }
    teardown { Poetry::Generators::EditorChoice.environment = nil }

    def write_file(relative, content)
      path = File.join(destination_root, relative)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, content)
    end

    HOOK_ERB = "app/views/probe/_probe.html.erb"

    def claude_payload(relative)
      { "session_id" => "s", "hook_event_name" => "PostToolUse", "tool_name" => "Edit", "cwd" => destination_root,
        "tool_input" => { "file_path" => File.join(destination_root, relative) } }
    end

    def cursor_payload(relative)
      { "conversation_id" => "c", "hook_event_name" => "postToolUse", "tool_name" => "Write",
        "workspace_roots" => [destination_root],
        "tool_input" => { "file_path" => File.join(destination_root, relative) } }
    end

    # Runs the generated hook against a stub bin/poetry that prints a
    # canned answer of `bin/poetry check --json`, records each line it was
    # run with, and exits as asked. `check_json` is a list of findings: the
    # stub prints the command's document around it, and a finding that
    # names no file is the edited template's. Anything that is no list is
    # printed as it is (a check that could not run). `arguments` are the
    # ones the editor's registration passes (none: an install from before
    # the hook took them).
    def hook_run(payload, check_json:, check_exit: 0, arguments: [])
      run_generator
      FileUtils.mkdir_p(File.join(destination_root, File.dirname(HOOK_ERB)))
      File.write(File.join(destination_root, HOOK_ERB), "<div></div>\n")
      File.write(File.join(destination_root, "check-stdout.json"), check_answer(check_json))
      FileUtils.rm_f(File.join(destination_root, "check-was-called"))
      stub = File.join(destination_root, "bin/poetry")
      File.write(stub, "#!/bin/sh\necho \"$@\" >> check-was-called\ncat check-stdout.json\nexit #{check_exit}\n")
      File.chmod(0o755, stub)
      Open3.capture3({ "CLAUDE_PROJECT_DIR" => destination_root },
                     File.join(destination_root, "bin/poetry-check-hook"), *arguments,
                     stdin_data: JSON.generate(payload), chdir: destination_root)
    end

    # A list of findings as `bin/poetry check --json` answers with it.
    def check_answer(check_json)
      findings = JSON.parse(check_json)
      return check_json unless findings.is_a?(Array)

      findings = findings.map { |finding| { "file" => HOOK_ERB }.merge(finding) }
      JSON.generate("poetry" => 1, "type" => "check", "data" => { "findings" => findings })
    rescue JSON::ParserError
      check_json
    end

    # The lines the stub was run with, or nil when it never ran.
    def check_called
      path = File.join(destination_root, "check-was-called")
      File.exist?(path) ? File.read(path).lines.map(&:strip) : nil
    end

    def test_hook_feeds_errors_back_to_claude_code_as_a_blocking_report
      findings = [{ "rule" => "unknown-variant", "severity" => "error", "line" => 3, "suggestion" => "default",
                    "message" => "poetry_button has no variant primary" }]
      stdout, stderr, status = hook_run(claude_payload(HOOK_ERB), check_json: JSON.generate(findings), check_exit: 1)

      assert_equal 2, status.exitstatus
      assert_includes stderr, "1 error(s), 0 warning(s) in #{HOOK_ERB}"
      assert_includes stderr, "line 3: poetry_button has no variant primary (did you mean default?)"
      assert_empty stdout
      assert_equal ["check #{HOOK_ERB} --since HEAD --json"], check_called
    end

    def test_hook_hands_warnings_to_claude_code_as_additional_context
      findings = [{ "rule" => "raw-color", "severity" => "warning", "line" => 1,
                    "message" => "raw color class bg-red-500" }]
      stdout, _stderr, status = hook_run(claude_payload(HOOK_ERB), check_json: JSON.generate(findings))

      assert_equal 0, status.exitstatus
      context = JSON.parse(stdout).dig("hookSpecificOutput", "additionalContext")

      assert_includes context, "1 warning(s) in #{HOOK_ERB}"
      assert_includes context, "bg-red-500"
    end

    def test_hook_speaks_cursor_and_stays_silent_when_clean
      findings = [{ "rule" => "raw-color", "severity" => "warning", "line" => 1, "message" => "raw color" }]
      stdout, _stderr, status = hook_run(cursor_payload(HOOK_ERB), check_json: JSON.generate(findings))

      assert_equal 0, status.exitstatus
      assert_includes JSON.parse(stdout)["additional_context"], "1 warning(s)"

      stdout, _stderr, status = hook_run(claude_payload(HOOK_ERB), check_json: "[]")

      assert_equal 0, status.exitstatus
      assert_empty stdout
    end

    def test_hook_ignores_anything_but_app_templates_without_running_the_check
      stdout, _stderr, status = hook_run(claude_payload("app/models/user.rb"), check_json: "[]")

      assert_equal 0, status.exitstatus
      assert_empty stdout
      assert_nil check_called, "the check never ran"
    end

    # Codex hands the hook the patch it applied: every file it touched,
    # named from wherever the session was started.
    def codex_payload(patch, cwd: destination_root)
      { "session_id" => "s", "hook_event_name" => "PostToolUse", "tool_name" => "apply_patch", "cwd" => cwd,
        "turn_id" => "t", "tool_input" => { "command" => patch } }
    end

    def test_hook_reads_every_template_a_codex_patch_touched
      other = "app/views/probe/show.html.erb"
      patch = <<~PATCH
        *** Begin Patch
        *** Update File: #{HOOK_ERB}
        @@
        -<div></div>
        +<div>one</div>
        *** Add File: #{other}
        +<p>two</p>
        *** Update File: app/models/user.rb
        @@
        -a
        +b
        *** End Patch
      PATCH
      findings = [HOOK_ERB, other].map do |file|
        { "rule" => "unknown-variant", "severity" => "error", "line" => 1, "file" => file,
          "message" => "poetry_button has no variant primary" }
      end
      run_generator
      write_file other, "<p>two</p>\n"
      stdout, stderr, status = hook_run(codex_payload(patch), check_json: JSON.generate(findings), check_exit: 1)

      assert_equal 2, status.exitstatus
      assert_includes stderr, "1 error(s), 0 warning(s) in #{HOOK_ERB}"
      assert_includes stderr, "1 error(s), 0 warning(s) in #{other}"
      refute_includes stderr, "user.rb"
      assert_empty stdout
      assert_equal ["check #{HOOK_ERB} #{other} --since HEAD --json"], check_called, "one run for the whole patch"
    end

    # A run answers for the files it was handed and may answer for more: a
    # finding that names another file is not the edited template's.
    def test_hook_lists_under_a_template_only_what_names_it
      findings = [{ "rule" => "token-collision", "severity" => "warning", "line" => 4,
                    "file" => "app/assets/tailwind/application.css", "message" => "--primary is yours" }]
      stdout, stderr, status = hook_run(claude_payload(HOOK_ERB), check_json: JSON.generate(findings),
                                                                  arguments: %w[claude])

      assert_equal 0, status.exitstatus
      assert_empty stdout
      assert_empty stderr
    end

    def test_hook_finds_the_app_when_codex_was_started_in_a_folder_of_it
      patch = "*** Begin Patch\n*** Update File: probe/_probe.html.erb\n@@\n-a\n+b\n*** End Patch\n"
      findings = [{ "rule" => "raw-color", "severity" => "warning", "line" => 1, "message" => "raw color" }]
      stdout, _stderr, status = hook_run(codex_payload(patch, cwd: File.join(destination_root, "app/views")),
                                         check_json: JSON.generate(findings))

      assert_equal 0, status.exitstatus
      assert_includes JSON.parse(stdout).dig("hookSpecificOutput", "additionalContext"), "1 warning(s) in #{HOOK_ERB}"
    end

    def test_hook_is_silent_for_a_codex_patch_that_touches_no_template
      patch = "*** Begin Patch\n*** Delete File: #{HOOK_ERB}\n*** Update File: Gemfile\n@@\n-a\n+b\n*** End Patch\n"
      stdout, _stderr, status = hook_run(codex_payload(patch), check_json: "[]")

      assert_equal 0, status.exitstatus
      assert_empty stdout
      assert_nil check_called, "the check never ran"
    end

    def test_hook_fails_open_when_the_check_cannot_run
      stdout, stderr, status = hook_run(claude_payload(HOOK_ERB), check_json: "boom: herb missing", check_exit: 1)

      assert_equal 1, status.exitstatus
      assert_includes stderr, "did not run"
      assert_empty stdout
    end

    # The command line refuses in a document of its own: the hook passes
    # on what it said.
    def test_hook_passes_on_why_the_command_line_refused
      refusal = JSON.generate("poetry" => 1, "error" => "the herb gem is required to parse templates",
                              "code" => "ERR_COMMAND_FAILED", "suggestions" => [])
      _stdout, stderr, status = hook_run(claude_payload(HOOK_ERB), check_json: refusal, check_exit: 1)

      assert_equal 1, status.exitstatus
      assert_includes stderr, "the herb gem is required to parse templates"
    end

    # `check` comes with poetry-agent: the command line of a bundle
    # without the gem answers that it is no command. The hook names the gem
    # and the line that adds it, once, and holds nothing.
    NO_CHECK_COMMAND = JSON.generate("poetry" => 1, "error" => '"check" is not a command',
                                     "code" => "ERR_UNKNOWN_COMMAND",
                                     "suggestions" => [{ "run" => "bin/poetry help", "reason" => "every command" }])
    NOTHING_CHECKED = "poetry check hook: nothing was checked. `bin/poetry check` comes with the poetry-agent " \
                      "gem, which is not in this app's bundle: `bundle add poetry-agent` adds it, and until then " \
                      "`bin/rails poetry:check` makes the same run.\n"

    def test_hook_names_the_gem_a_bundle_without_the_check_command_lacks
      stdout, stderr, status = hook_run(claude_payload(HOOK_ERB), check_json: NO_CHECK_COMMAND, check_exit: 1,
                                                                  arguments: %w[claude])

      assert_equal 1, status.exitstatus, "no verdict, as for any check that cannot run"
      assert_empty stdout
      assert_equal NOTHING_CHECKED, stderr
    end

    def test_stop_names_the_missing_gem_once_and_does_not_ask_a_second_time
      payload = { "hook_event_name" => "Stop", "stop_hook_active" => false, "cwd" => destination_root }
      stdout, stderr, status = hook_run(payload, check_json: NO_CHECK_COMMAND, check_exit: 1,
                                                 arguments: %w[claude stop])

      assert_equal 0, status.exitstatus, "a stop is never held by a check that could not run"
      assert_equal "{}", stdout.strip
      assert_equal NOTHING_CHECKED, stderr
      assert_equal ["check --changed --boot --json"], check_called,
                   "the run from the committed files would be refused the same way, and is not made"
    end

    # An app whose launcher was removed is still checked, through Bundler.
    def test_hook_asks_through_bundler_where_the_launcher_is_gone
      run_generator
      FileUtils.mkdir_p(File.join(destination_root, File.dirname(HOOK_ERB)))
      File.write(File.join(destination_root, HOOK_ERB), "<div></div>\n")
      FileUtils.rm_f(File.join(destination_root, "bin/poetry"))
      shims = File.join(destination_root, "shims")
      FileUtils.mkdir_p(shims)
      File.write(File.join(shims, "bundle"), "#!/bin/sh\necho \"$@\" > bundle-was-called\n" \
                                             "echo '#{check_answer("[]")}'\n")
      File.chmod(0o755, File.join(shims, "bundle"))
      _stdout, _stderr, status = Open3.capture3(
        { "CLAUDE_PROJECT_DIR" => destination_root, "PATH" => "#{shims}:#{ENV.fetch("PATH")}" },
        File.join(destination_root, "bin/poetry-check-hook"), "claude",
        stdin_data: JSON.generate(claude_payload(HOOK_ERB)), chdir: destination_root
      )

      assert_equal 0, status.exitstatus
      assert_equal "exec poetry check #{HOOK_ERB} --since HEAD --json",
                   File.read(File.join(destination_root, "bundle-was-called")).strip
    end

    # --- only what the edit brought in ---

    def test_hook_sets_the_check_against_the_last_commit_and_boots_nothing
      hook_run(claude_payload(HOOK_ERB), check_json: "[]", arguments: %w[claude])

      assert_equal ["check #{HOOK_ERB} --since HEAD --json"], check_called
    end

    def test_hook_lists_the_warnings_an_edit_brought_in_and_counts_the_ones_already_there
      findings = [{ "rule" => "raw-color", "severity" => "warning", "line" => 1, "known" => true,
                    "message" => "raw color class bg-red-500" },
                  { "rule" => "raw-color", "severity" => "warning", "line" => 4,
                    "message" => "raw color class bg-blue-500" }]
      stdout, = hook_run(claude_payload(HOOK_ERB), check_json: JSON.generate(findings), arguments: %w[claude])
      context = JSON.parse(stdout).dig("hookSpecificOutput", "additionalContext")

      assert_includes context, "1 warning(s) in #{HOOK_ERB}"
      assert_includes context, "bg-blue-500"
      refute_includes context, "bg-red-500"
      assert_includes context, "(1 more warning(s) were in this file at the last commit and are not listed)"
    end

    def test_hook_says_nothing_when_every_warning_was_there_already
      findings = [{ "rule" => "raw-color", "severity" => "warning", "line" => 1, "known" => true, "message" => "raw" }]
      stdout, stderr, status = hook_run(claude_payload(HOOK_ERB), check_json: JSON.generate(findings),
                                                                  arguments: %w[claude])

      assert_equal 0, status.exitstatus
      assert_empty stdout
      assert_empty stderr
    end

    # --- whose registration made the call ---

    # Cursor runs the hooks in Claude Code's settings file as well as its
    # own: with both registered, the call Claude Code's file made is left
    # to Cursor's, so the check runs once.
    def test_a_cursor_call_from_claude_codes_registration_is_left_to_cursors_own
      findings = [{ "rule" => "raw-color", "severity" => "warning", "line" => 1, "message" => "raw color" }]
      stdout, _stderr, status = hook_run(cursor_payload(HOOK_ERB), check_json: JSON.generate(findings),
                                                                   arguments: %w[claude])

      assert_equal 0, status.exitstatus
      assert_equal "{}", stdout.strip
      assert_nil check_called, "the check never ran"
      stdout, = hook_run(cursor_payload(HOOK_ERB), check_json: JSON.generate(findings), arguments: %w[cursor])

      assert_includes JSON.parse(stdout)["additional_context"], "1 warning(s)"
    end

    def test_a_cursor_call_from_claude_codes_registration_is_answered_when_cursor_has_none_of_its_own
      findings = [{ "rule" => "raw-color", "severity" => "warning", "line" => 1, "message" => "raw color" }]
      run_generator
      FileUtils.rm_f(File.join(destination_root, ".cursor/hooks.json"))
      stdout, = Dir.chdir(destination_root) do
        File.write("check-stdout.json", check_answer(JSON.generate(findings)))
        File.write("bin/poetry", "#!/bin/sh\ncat check-stdout.json\n")
        File.chmod(0o755, "bin/poetry")
        FileUtils.mkdir_p(File.dirname(HOOK_ERB))
        File.write(HOOK_ERB, "<div></div>\n")
        Open3.capture3({ "CLAUDE_PROJECT_DIR" => destination_root }, "bin/poetry-check-hook", "claude",
                       stdin_data: JSON.generate(cursor_payload(HOOK_ERB)))
      end

      assert_includes JSON.parse(stdout)["additional_context"], "1 warning(s)"
    end

    def gemini_payload(relative)
      { "session_id" => "s", "hook_event_name" => "AfterTool", "tool_name" => "write_file", "cwd" => destination_root,
        "tool_input" => { "file_path" => File.join(destination_root, relative), "content" => "<div></div>" } }
    end

    # Gemini CLI appends context to the tool's result and reads nothing but
    # JSON from the hook, errors included: its stop is what holds a turn.
    def test_hook_speaks_gemini_cli
      findings = [{ "rule" => "unknown-variant", "severity" => "error", "line" => 3,
                    "message" => "poetry_button has no variant primary" }]
      stdout, stderr, status = hook_run(gemini_payload(HOOK_ERB), check_json: JSON.generate(findings), check_exit: 1,
                                                                  arguments: %w[gemini])

      assert_equal 0, status.exitstatus
      assert_empty stderr
      assert_includes JSON.parse(stdout).dig("hookSpecificOutput", "additionalContext"),
                      "1 error(s), 0 warning(s) in #{HOOK_ERB}"
      stdout, = hook_run(gemini_payload(HOOK_ERB), check_json: "[]", arguments: %w[gemini])

      assert_equal "{}", stdout.strip, "a clean template is an empty answer, never silence"
    end

    # --- about to finish ---

    def stop_findings(*severities)
      severities.each_with_index.map do |severity, index|
        { "rule" => "unknown-variant", "severity" => severity, "line" => index + 2,
          "file" => File.join(File.realpath(destination_root), HOOK_ERB),
          "message" => "poetry_button has no variant primary" }
      end
    end

    def test_stop_sends_claude_code_back_once_when_a_changed_template_has_errors
      payload = { "session_id" => "s", "hook_event_name" => "Stop", "stop_hook_active" => false,
                  "cwd" => destination_root }
      stdout, _stderr, status = hook_run(payload, check_json: JSON.generate(stop_findings("error", "warning")),
                                                  check_exit: 1, arguments: %w[claude stop])
      answer = JSON.parse(stdout)

      assert_equal 0, status.exitstatus
      assert_equal "block", answer["decision"]
      assert_includes answer["reason"], "1 error(s) in the templates changed since the last commit"
      assert_includes answer["reason"], "- [error] #{HOOK_ERB} line 2: poetry_button has no variant primary"
      refute_includes answer["reason"], "warning"
      assert_equal ["check --changed --boot --json"], check_called,
                   "what changed since the last commit, checked by the app itself"
      stdout, = hook_run(payload.merge("stop_hook_active" => true), check_json: JSON.generate(stop_findings("error")),
                                                                    check_exit: 1, arguments: %w[claude stop])

      assert_equal "{}", stdout.strip, "a turn the hook already continued is let go"
      assert_nil check_called, "and nothing is checked again"
    end

    def test_stop_lets_a_turn_go_with_warnings_alone_or_with_nothing_changed
      payload = { "hook_event_name" => "Stop", "stop_hook_active" => false, "cwd" => destination_root }
      stdout, = hook_run(payload, check_json: JSON.generate(stop_findings("warning")), arguments: %w[codex stop])

      assert_equal "{}", stdout.strip
      stdout, = hook_run(payload, check_json: "[]", arguments: %w[codex stop])

      assert_equal "{}", stdout.strip
    end

    def test_stop_reads_only_the_apps_own_templates
      elsewhere = [{ "rule" => "parse-error", "severity" => "error", "line" => 1, "message" => "bad",
                     "file" => "/gems/poetry-ui/app/components/poetry/ui/button/component.html.erb" }]
      payload = { "hook_event_name" => "Stop", "stop_hook_active" => false, "cwd" => destination_root }
      stdout, = hook_run(payload, check_json: JSON.generate(elsewhere), check_exit: 1, arguments: %w[claude stop])

      assert_equal "{}", stdout.strip
    end

    def test_stop_gives_cursor_a_follow_up_and_gemini_cli_a_refusal
      cursor = { "conversation_id" => "c", "hook_event_name" => "stop", "status" => "completed", "loop_count" => 0,
                 "workspace_roots" => [destination_root] }
      stdout, = hook_run(cursor, check_json: JSON.generate(stop_findings("error")), check_exit: 1,
                                 arguments: %w[cursor stop])

      assert_includes JSON.parse(stdout)["followup_message"], "1 error(s) in the templates changed"
      [cursor.merge("loop_count" => 1), cursor.merge("status" => "aborted")].each do |let_go|
        stdout, = hook_run(let_go, check_json: JSON.generate(stop_findings("error")), check_exit: 1,
                                   arguments: %w[cursor stop])

        assert_equal "{}", stdout.strip
      end
      gemini = { "hook_event_name" => "AfterAgent", "stop_hook_active" => false, "cwd" => destination_root,
                 "prompt" => "p", "prompt_response" => "r" }
      stdout, = hook_run(gemini, check_json: JSON.generate(stop_findings("error")), check_exit: 1,
                                 arguments: %w[gemini stop])

      assert_equal "block", JSON.parse(stdout)["decision"]
    end

    def test_stop_answers_with_nothing_when_the_check_cannot_run
      payload = { "hook_event_name" => "Stop", "stop_hook_active" => false, "cwd" => destination_root }
      stdout, stderr, status = hook_run(payload, check_json: "boom: herb missing", check_exit: 1,
                                                 arguments: %w[claude stop])

      assert_equal 0, status.exitstatus, "a stop is never held by a check that could not run"
      assert_equal "{}", stdout.strip
      assert_includes stderr, "did not run"
      assert_equal ["check --changed --boot --json", "check --changed --json"], check_called,
                   "the run that boots the app, then the run from the committed files"
    end

    # An app that cannot boot is still checked at a stop: the templates
    # had no part in why, and the run from the committed files reads them.
    def test_stop_is_answered_from_the_committed_files_when_the_app_cannot_boot
      payload = { "hook_event_name" => "Stop", "stop_hook_active" => false, "cwd" => destination_root }
      refusal = JSON.generate("poetry" => 1, "error" => "the app's own check did not run",
                              "code" => "ERR_COMMAND_FAILED", "suggestions" => [])
      run_generator
      stdout, = Dir.chdir(destination_root) do
        FileUtils.mkdir_p(File.dirname(HOOK_ERB))
        File.write(HOOK_ERB, "<div></div>\n")
        File.write("check-stdout.json", check_answer(JSON.generate(stop_findings("error"))))
        File.write("check-refusal.json", refusal)
        File.write("bin/poetry", "#!/bin/sh\necho \"$@\" >> check-was-called\n" \
                                 "case \"$*\" in *--boot*) cat check-refusal.json; exit 1;; esac\n" \
                                 "cat check-stdout.json\nexit 1\n")
        File.chmod(0o755, "bin/poetry")
        Open3.capture3({ "CLAUDE_PROJECT_DIR" => destination_root }, "bin/poetry-check-hook", "claude", "stop",
                       stdin_data: JSON.generate(payload))
      end

      assert_equal "block", JSON.parse(stdout)["decision"]
      assert_equal ["check --changed --boot --json", "check --changed --json"], check_called
    end
  end
end
