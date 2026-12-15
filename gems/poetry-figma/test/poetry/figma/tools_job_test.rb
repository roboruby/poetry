# frozen_string_literal: true

require "test_helper"
require "poetry/figma/tools"
require_relative "cli_fake_figma"

# The jobs figma_push and figma_sync start in the background: the command line each starts in the app, in a process
# group of its own, the jobs that let the next one start, and what figma_status says of a job and its answer.
class ToolsJobTest < Minitest::Test
  include CliFakeFigma

  TOOLS = Poetry::Figma::Tools
  RESULT = "tmp/poetry-figma/job.result.json"

  def gone_pid = Process.spawn("true").tap { Process.wait(it) }

  def alive?(pid)
    Process.kill(0, pid)
    true
  rescue Errno::ESRCH
    false
  end

  def job(app) = JSON.parse(app.read("tmp/poetry-figma/job.json"))

  def write_job(app, pid, started: "2026-12-12T10:00:00Z", line: "bin/poetry figma push")
    app.write("tmp/poetry-figma/job.json", JSON.generate("pid" => pid, "started" => started, "line" => line))
  end

  def write_result(app, exit: 0, finished: "2026-12-12T10:07:00Z", text: "Applied to shop·light: 3 updated.\n")
    app.write(RESULT, JSON.generate("exit" => exit, "text" => text, "finished" => finished))
  end

  # The started job's process group stopped, and the job reaped once it is gone. Never this process's own.
  def stop(pid)
    return if pid == Process.pid

    [-pid, pid].each do |target|
      Process.kill("TERM", target)
    rescue Errno::ESRCH, Errno::EPERM
      nil
    end
    deadline = Time.now + 5
    Thread.pass while alive?(pid) && Time.now < deadline
  end

  # A port is no argument of a tool: the bridge is on 4141, the one port the plugin reaches.
  def test_figma_push_starts_the_command_line_in_the_app_and_says_how_to_follow_it
    in_app do |app, _bridge|
      write_result(app, finished: "2000-01-01T00:00:00Z")
      answer = TOOLS.call("figma_push", "components" => ["button"], "dry_run" => true, "name" => "shop",
                                        "mode" => "dark", "port" => 5000)
      pid = job(app)["pid"]
      line = "bin/poetry figma push button --dry-run --name shop --mode dark"

      assert_equal "Started #{line} (pid #{pid}). It takes minutes: call figma_status to see when it is done and " \
                   "what it did.", answer
      assert_equal line, job(app)["line"]
      assert_match(/\A\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ\z/, job(app)["started"])
      assert_equal pid, Process.getpgid(pid)
      # The last job's answer is gone; this job may have written its own since.
      refute_equal "2000-01-01T00:00:00Z", app.exist?(RESULT) && JSON.parse(app.read(RESULT))["finished"]
      stop(pid)

      refute alive?(pid), "the job was not reaped"
    ensure
      stop(pid) if pid
    end
  end

  def test_figma_sync_with_no_arguments_starts_a_plain_sync
    in_app do |app, _bridge|
      TOOLS.call("figma_sync", {})
      pid = job(app)["pid"]

      assert_equal "bin/poetry figma sync", job(app)["line"]
    ensure
      stop(pid) if pid
    end
  end

  # A job whose process is gone, or one that answered, holds nothing back.
  def test_a_job_that_stopped_or_answered_lets_the_next_one_start
    in_app do |app, _bridge|
      gone = gone_pid
      [-> { write_job(app, gone) }, -> { write_job(app, Process.pid) && write_result(app) }].each do |before|
        before.call

        assert_match(%r{\AStarted bin/poetry figma push }, TOOLS.call("figma_push", {}))
        pid = job(app)["pid"]

        refute_includes [gone, Process.pid], pid
        stop(pid)
      end
    end
  end

  def test_with_no_job_status_says_only_what_the_bridge_sees
    in_app do |_app, _bridge|
      assert_equal [], TOOLS.job_lines
      status = Poetry::Figma::CLI.run("action" => "status").text

      assert_equal status, TOOLS.call("figma_status", {})
    end
  end

  def test_a_job_that_answered_as_it_started_is_done_and_one_that_failed_says_so
    in_app do |app, _bridge|
      write_job(app, gone_pid)
      write_result(app, finished: "2026-12-12T10:00:00Z")

      assert_includes TOOLS.job_lines, "bin/poetry figma push, started at 2026-12-12T10:00:00Z, is done, at " \
                                       "2026-12-12T10:00:00Z:"
      write_result(app, exit: 1, text: "the apply stopped: setup: no\n")

      assert_equal ["", "bin/poetry figma push, started at 2026-12-12T10:00:00Z, failed, at 2026-12-12T10:07:00Z:",
                    "the apply stopped: setup: no"], TOOLS.job_lines
    end
  end

  # The answer of the job before this one says nothing of this one.
  def test_a_running_job_is_not_done_by_the_last_jobs_answer
    in_app do |app, _bridge|
      write_job(app, Process.pid)
      write_result(app, finished: "2026-12-12T09:00:00Z")

      assert_equal ["", "Running: bin/poetry figma push, started at 2026-12-12T10:00:00Z (pid #{Process.pid})."],
                   TOOLS.job_lines
    end
  end

  # A pid of 0 would ask after the whole process group: a job with none stopped.
  def test_a_job_with_no_pid_stopped_and_a_gone_pid_is_not_running
    in_app do |app, _bridge|
      write_job(app, nil)

      assert_equal ["", "bin/poetry figma push, started at 2026-12-12T10:00:00Z, stopped with no answer; its log: " \
                        "tmp/poetry-figma/job.log"], TOOLS.job_lines
      assert_same false, TOOLS.running?(gone_pid)
    end
  end
end
