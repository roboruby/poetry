# frozen_string_literal: true

require "test_helper"
require "poetry/figma/cli"
require_relative "cli_fake_figma"

# `bin/poetry figma status` and `bridge` in an app of their own (Matt's "status, bridge, push", 2026-12-11): the
# files a running bridge lists and which one a push would take, the app's last push, the port and mode an app
# gets when it names none, and a bridge started in the background and stopped again.
class CliStatusTest < Minitest::Test
  include CliFakeFigma

  CLI = Poetry::Figma::CLI

  def record(app)
    app.write("tmp/poetry-figma/shop-light.pushed.json",
              JSON.generate("library" => "shop", "pushed" => "2026-12-13T08:00:00Z",
                            "components" => { "poetry/ui/badge" => {}, "poetry/ui/card" => {} }))
  end

  def test_status_lists_the_files_the_plugin_is_open_in_and_the_last_push
    files = [open_file(""), open_file("shop·light"), open_file("blog·dark")]
    in_app(files: files) do |app, bridge|
      record(app)
      result = CLI.run("action" => "status", "port" => bridge.port, "name" => "shop")

      assert_equal ["The bridge answers on port #{bridge.port}.", "The plugin is open in 3 file(s):",
                    "  a file with no library (a push would put this app's library here)",
                    "  shop·light (this app's library)", "  blog·dark",
                    "Last push: 2026-12-13T08:00:00Z, 2 components."], result.text.lines(chomp: true)
      last = { "library" => "shop", "pushed" => "2026-12-13T08:00:00Z" }

      assert_equal({ "port" => bridge.port, "bridge" => true, "library" => "shop·light", "files" => files,
                     "target" => "shop·light", "last_push" => last }, result.data)
    end
  end

  def test_status_with_the_plugin_open_nowhere_says_where_to_open_it
    in_app do |_app, bridge|
      result = CLI.run("action" => "status", "port" => bridge.port, "name" => "shop")

      assert_equal ["The bridge answers on port #{bridge.port}.",
                    "The plugin is open in no file: open Poetry in Figma (Plugins > Development > Poetry).",
                    "No push yet."], result.text.lines(chomp: true)
      assert_equal [true, [], nil, nil], result.data.values_at("bridge", "files", "target", "last_push")
    end
  end

  def test_with_no_bridge_status_says_so_in_its_data_too
    in_app do |app, _bridge|
      record(app)
      result = CLI.run("action" => "status", "port" => 1, "name" => "shop")

      assert_equal [false, [], nil], result.data.values_at("bridge", "files", "target")
      assert_includes result.text, "Last push: 2026-12-13T08:00:00Z, 2 components."
    end
  end

  # The port the environment names, and the light mode, when the command line names neither.
  def test_an_app_that_names_no_port_or_mode_gets_the_environments_port_and_light
    in_app(files: [open_file("shop·light")]) do |_app, bridge|
      saved = ENV.fetch("POETRY_FIGMA_PORT", nil)
      ENV["POETRY_FIGMA_PORT"] = bridge.port.to_s
      result = CLI.run("action" => "status", "name" => "shop")

      assert_equal [bridge.port, "shop·light", "shop·light"], result.data.values_at("port", "library", "target")
    ensure
      ENV["POETRY_FIGMA_PORT"] = saved
    end
  end

  def alive?(pid)
    Process.kill(0, pid)
    true
  rescue Errno::ESRCH
    false
  end

  def free_port
    server = TCPServer.new("127.0.0.1", 0)
    server.addr[1]
  ensure
    server&.close
  end

  # A bridge of its own, in its own process group, answering before the wait is out; then stopped, and gone.
  def test_bridge_starts_one_in_the_background_and_stop_stops_it
    in_app do |app, _bridge|
      port = free_port
      started = Time.now
      result = CLI.run("action" => "bridge", "port" => port)

      assert_operator Time.now - started, :<, CLI::START_WAIT
      pid = result.data["pid"]

      assert_equal({ "port" => port, "pid" => pid, "started" => true, "log" => "tmp/poetry-figma/bridge.log" },
                   result.data)
      assert_equal "Started the bridge on port #{port} (pid #{pid}, log tmp/poetry-figma/bridge.log). " \
                   "Stop it: bin/poetry figma bridge --stop", result.text
      assert_equal pid, Process.getpgid(pid)
      assert_equal "#{pid}\n", app.read("tmp/poetry-figma/bridge.pid")
      again = CLI.run("action" => "bridge", "port" => port)

      assert_equal ["The bridge already answers on port #{port}.", { "port" => port, "started" => false }],
                   [again.text, again.data]
      stopped = CLI.run("action" => "bridge", "stop" => true, "port" => port)

      assert_equal ["Stopped the bridge (pid #{pid}).", { "stopped" => pid }], [stopped.text, stopped.data]
      refute app.exist?("tmp/poetry-figma/bridge.pid")
      deadline = Time.now + 5
      Thread.pass while alive?(pid) && Time.now < deadline

      refute alive?(pid), "the bridge still runs"
    ensure
      pid ||= app.exist?("tmp/poetry-figma/bridge.pid") && app.read("tmp/poetry-figma/bridge.pid").to_i
      Process.kill("TERM", pid) if pid && alive?(pid)
    end
  end

  def test_stop_with_no_bridge_started_or_one_gone_says_none_runs
    in_app do |app, _bridge|
      [nil, Process.spawn("true").tap { Process.wait(it) }].each do |gone|
        app.write("tmp/poetry-figma/bridge.pid", "#{gone}\n") if gone
        result = CLI.run("action" => "bridge", "stop" => true)

        assert_equal ["No bridge this app started is running.", { "stopped" => nil }], [result.text, result.data]
        refute app.exist?("tmp/poetry-figma/bridge.pid")
      end
    end
  end
end
