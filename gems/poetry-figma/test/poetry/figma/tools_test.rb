# frozen_string_literal: true

require "test_helper"
require "poetry/figma/tools"
require "tmpdir"

# poetry-agent's Figma tools (Matt's "The bridge as MCP tools", "Start, then poll" and "Allow apply", 2026-12-12):
# their hints, their arguments as the command line's input, a refusal's suggestions, and a push started in the
# background as figma_status tells it.
class ToolsTest < Minitest::Test
  TOOLS = Poetry::Figma::Tools

  # An app of its own: the command line's app is where the bundle's Gemfile is.
  def in_app
    gemfile = ENV.fetch("BUNDLE_GEMFILE", nil)
    Dir.mktmpdir("figma-app") do |dir|
      File.write(File.join(dir, "Gemfile"), "")
      ENV["BUNDLE_GEMFILE"] = File.join(dir, "Gemfile")
      yield File.join(dir, "tmp/poetry-figma")
    end
  ensure
    ENV["BUNDLE_GEMFILE"] = gemfile
  end

  def test_every_tool_is_open_world_and_only_pull_and_sync_write_the_app
    hints = TOOLS::DEFINITIONS.to_h { |tool| [tool["name"], tool["annotations"]] }

    assert_equal %w[figma_status figma_push figma_diff figma_pull figma_capture figma_sync], hints.keys
    assert(hints.values.all? { it["openWorldHint"] })
    assert_equal(%w[figma_status figma_diff], hints.select { |_, hint| hint["readOnlyHint"] }.keys)
    assert_equal(%w[figma_pull figma_sync], hints.select { |_, hint| hint["destructiveHint"] }.keys)
  end

  def test_a_tools_arguments_become_the_command_lines_input
    assert_equal({ "action" => "capture", "names" => ["/orders"], "user" => "ada@example.com", "width" => 1024 },
                 TOOLS.input_of({ "path" => "/orders", "user" => "ada@example.com", "width" => 1024 }, "capture"))
    assert_equal({ "action" => "pull", "names" => [], "apply" => true, "dry-run" => true },
                 TOOLS.input_of({ "apply" => true, "dry_run" => true }, "pull"))
    assert_equal ["button"], TOOLS.input_of({ "components" => ["button"] }, "push")["names"]
  end

  # The plugin reaches the bridge at localhost:4141 alone: no tool takes a port, and one an agent sends anyway is
  # not passed on.
  def test_no_tool_takes_a_port
    TOOLS::DEFINITIONS.each do |tool|
      refute_includes tool["inputSchema"]["properties"].keys, "port", tool["name"]
    end
    assert_equal({ "action" => "status", "names" => [] }, TOOLS.input_of({ "port" => 5000 }, "status"))
  end

  def test_a_refusal_comes_with_the_commands_that_would_work
    in_app do
      error = assert_raises(TOOLS::Error) { TOOLS.call("figma_diff", {}) }

      assert_includes error.message, "no bridge answers on port 1"
      assert_includes error.message, "bin/poetry figma bridge  (start it)"
    end
  end

  def test_pull_and_capture_refuse_through_the_command_line
    in_app do
      pull = assert_raises(TOOLS::Error) { TOOLS.call("figma_pull", {}) }
      capture = assert_raises(TOOLS::Error) { TOOLS.call("figma_capture", "path" => "/orders") }

      assert_match(%r{ was never pushed from this app\n  bin/poetry figma push  \(push it\)\z}, pull.message)
      assert_includes capture.message, "no bridge answers on port 1"
    end
  end

  def test_status_tells_a_push_that_runs_then_what_it_did
    in_app do |home|
      FileUtils.mkdir_p(home)
      job = { "pid" => Process.pid, "started" => "2026-12-12T10:00:00Z", "line" => "bin/poetry figma push button" }
      File.write(File.join(home, "job.json"), JSON.generate(job))

      assert_includes TOOLS.call("figma_status", {}), "Running: bin/poetry figma push button"
      error = assert_raises(TOOLS::Error) { TOOLS.call("figma_sync", {}) }

      assert_includes error.message, "still runs (pid #{Process.pid})"
      File.write(File.join(home, "job.result.json"),
                 JSON.generate("exit" => 0, "text" => "Applied to robosite·light: 3 updated.",
                               "finished" => "2026-12-12T10:07:00Z"))
      status = TOOLS.call("figma_status", {})

      assert_includes status, "is done, at 2026-12-12T10:07:00Z:\nApplied to robosite·light: 3 updated."
    end
  end

  def test_a_push_that_stopped_with_no_answer_points_at_its_log
    in_app do |home|
      FileUtils.mkdir_p(home)
      gone = Process.spawn("true").tap { Process.wait(it) }
      File.write(File.join(home, "job.json"),
                 JSON.generate("pid" => gone, "started" => "2026-12-12T10:00:00Z", "line" => "bin/poetry figma push"))

      assert_includes TOOLS.call("figma_status", {}),
                      "stopped with no answer; its log: tmp/poetry-figma/job.log"
    end
  end
end
