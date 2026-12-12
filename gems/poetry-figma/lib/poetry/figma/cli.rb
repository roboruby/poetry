# frozen_string_literal: true

require "fileutils"
require "json"
require "net/http"
require "open3"
require "poetry/core/cli"
require "rbconfig"

module Poetry
  module Figma
    # What poetry-figma adds to `bin/poetry`: the app's library in Figma
    # (Matt's "status, bridge, push", 2026-12-11).
    #
    # - `status` reads the bridge: whether it runs, the files the plugin is
    #   open in and the library each holds, and the app's last push.
    # - `bridge` starts the bridge the plugin talks to, in the background
    #   (`--stop` stops it): the command line never waits on a server.
    # - `push` captures the app's library inside the app (its own stylesheet,
    #   through its `bin/rails`), compiles it, and applies it to the file
    #   that holds the app's library, or to a new file the plugin is open in.
    #   `--dry-run` captures and compiles, and names what would change against
    #   the last push without touching Figma.
    #
    # Everything a push writes stays under the app's tmp/poetry-figma/.
    # Loading this file loads the door and nothing of the gem; a command
    # loads what it needs when it runs.
    module CLI
      # The words after `bin/poetry figma`.
      ACTIONS = %w[status bridge push].freeze
      # Where the app's Figma work is kept, from its root.
      HOME = "tmp/poetry-figma"
      # How long a started bridge has to answer.
      START_WAIT = 10
      # What `bin/poetry help figma` says it does.
      DESCRIPTION = "status reads the bridge the Figma plugin talks to. bridge starts it in the background " \
                    "(--stop stops it). push captures the app's library inside the app (its own stylesheet, " \
                    "through bin/rails; cuprite and Chrome in its bundle) and applies it to the file that " \
                    "holds the app's library, or to a new file the plugin is open in; --dry-run names what " \
                    "would change and leaves Figma alone. What it writes stays under #{HOME}/.".freeze

      module_function

      # Runs one action.
      #
      # @param input [Hash] the parsed command line
      # @return [Poetry::Core::CLI::Result]
      def run(input)
        require_relative "../figma"
        case input["action"]
        when "status" then status(input)
        when "bridge" then input["stop"] ? stop_bridge : bridge(input)
        when "push" then push(input)
        end
      end

      # --- status ---------------------------------------------------------

      def status(input)
        port = port_of(input)
        mark = mark_of(input)
        files = health(port)
        record = last_push(input)
        lines = if files
                  ["The bridge answers on port #{port}.", *file_lines(files, mark)]
                else
                  ["No bridge answers on port #{port}. Start it: bin/poetry figma bridge"]
                end
        lines << (record ? "Last push: #{record["pushed"]}, #{record["components"].size} components." : "No push yet.")
        result("figma status", lines.join("\n"),
               "port" => port, "bridge" => !files.nil?, "library" => mark, "files" => files || [],
               "target" => files && target(files, mark), "last_push" => record&.except("components"))
      end

      def file_lines(files, mark)
        return ["The plugin is open in no file: open Poetry in Figma (Plugins > Development > Poetry)."] if files.empty?

        ["The plugin is open in #{files.size} file(s):"] + files.map do |file|
          name = file["file"].empty? ? "a file with no library" : file["file"]
          note = if file["file"] == mark then " (this app's library)"
                 elsif file["file"].empty? then " (a push would put this app's library here)"
                 else ""
                 end
          "  #{name}#{note}"
        end
      end

      # --- bridge ---------------------------------------------------------

      def bridge(input)
        port = port_of(input)
        if health(port)
          return result("figma bridge", "The bridge already answers on port #{port}.",
                        "port" => port, "started" => false)
        end

        home = home_dir
        log = File.join(home, "bridge.log")
        pid = Process.spawn(RbConfig.ruby, executable, "bridge", "--port", port.to_s, "--dir", home,
                            %i[out err] => [log, "a"], pgroup: true)
        Process.detach(pid)
        File.write(File.join(home, "bridge.pid"), "#{pid}\n")
        deadline = Time.now + START_WAIT
        sleep 0.2 until health(port) || Time.now > deadline
        unless health(port)
          raise Poetry::Core::CLI::Failure.new("the bridge did not answer on port #{port} within #{START_WAIT} s " \
                                               "(its log: #{log})", code: "ERR_COMMAND_FAILED")
        end

        result("figma bridge", "Started the bridge on port #{port} (pid #{pid}, log #{relative(log)}). " \
                               "Stop it: bin/poetry figma bridge --stop",
               "port" => port, "pid" => pid, "started" => true, "log" => relative(log))
      end

      def stop_bridge
        file = File.join(home_dir, "bridge.pid")
        pid = File.exist?(file) ? File.read(file).to_i : nil
        stopped = pid&.positive? && begin
          Process.kill("TERM", pid)
          true
        rescue Errno::ESRCH
          false
        end
        FileUtils.rm_f(file)
        text = stopped ? "Stopped the bridge (pid #{pid})." : "No bridge this app started is running."
        result("figma bridge", text, "stopped" => stopped ? pid : nil)
      end

      # --- push -----------------------------------------------------------

      def push(input)
        port = port_of(input)
        mark = mark_of(input)
        dry = input["dry-run"] == true
        goal = dry ? nil : target!(port, mark)
        out = File.join(home_dir, mark.tr("·", "-"))
        started = Time.now
        capture(out, input)
        plan = JSON.parse(File.read(File.join(out, "plan.json"), encoding: "UTF-8"))
        record_file = File.join(home_dir, "#{mark.tr("·", "-")}.pushed.json")
        before = File.exist?(record_file) ? JSON.parse(File.read(record_file, encoding: "UTF-8")) : nil
        diff = PlanDiff.new(before, plan)
        captured = "Captured #{plan["components"].size} components " \
                   "(#{plan["components"].sum { it["variants"].size }} variants) in #{(Time.now - started).round} s."
        return dry_answer(captured, diff, before, mark) if dry

        report = goal.empty? ? first_apply(File.join(out, "plan.json"), plan, port, mark) : nil
        report ||= apply(File.join(out, "plan.json"), goal, port)
        File.write(record_file, JSON.pretty_generate(PlanDiff.record(plan, before)))
        push_answer(captured, report, goal, mark)
      end

      def dry_answer(captured, diff, before, mark)
        since = before ? "against the last push (#{before["pushed"]})" : "into a file with no library yet"
        lines = diff.changes.map do |change|
          if change["action"] == "add"
            "  add     #{change["id"]} (#{change["variants"]} variants)"
          else
            "  update  #{change["id"]} (#{change["changed"]} changed, #{change["added"]} added, " \
              "#{change["gone"]} gone)"
          end
        end
        text = [captured, "Dry run: Figma was not touched. A push to #{mark}, #{since}, would:", *lines,
                "  leave   #{diff.unchanged} components as they are",
                "  #{diff.variables_changed? ? "set the variables" : "leave the variables as they are"}"].join("\n")
        result("figma push", text, "dry_run" => true, "library" => mark, "changes" => diff.changes,
                                   "unchanged" => diff.unchanged, "variables" => diff.variables_changed?)
      end

      def push_answer(captured, report, goal, mark)
        counts = report.slice("created", "updated", "unchanged", "removed")
        where = goal.empty? ? "a new file, now marked #{mark}" : mark
        lines = [captured, "Applied to #{where}: #{counts.map { |key, value| "#{value} #{key}" }.join(", ")}."]
        pending = Array(report["pending"])
        conflicts = Array(report["conflicts"])
        lines << "#{pending.size} edit(s) in the file wait to be pulled." unless pending.empty?
        lines << "#{conflicts.size} changed in code and in the file; the file's kept." unless conflicts.empty?
        result("figma push", lines.join("\n"),
               "dry_run" => false, "library" => mark, "file" => goal, "report" => counts,
               "pending" => pending, "conflicts" => conflicts)
      end

      # The capture, in the app's own process: `bin/rails runner` the library capture in host mode. In the
      # test environment unless RAILS_ENV says otherwise, as poetry-ui's own captures run: in development an
      # app rendered Button's 892 previews in 140 s against 4 (reloading, logging and template checks).
      def capture(out, input)
        words = ["runner", capture_script, "--host", "--name", library_of(input), "--mode", mode_of(input),
                 "--out", out, *Array(input["components"])]
        env = { "RAILS_ENV" => ENV.fetch("RAILS_ENV", "test") }
        output, status = Open3.capture2e(env, "bin/rails", *words, chdir: root)
        return if status.success? && File.exist?(File.join(out, "plan.json"))

        raise Poetry::Core::CLI::Failure.new("the capture stopped (bin/rails #{words.first(3).join(" ")} ...): " \
                                             "#{output.lines.last(4).join.strip}", code: "ERR_COMMAND_FAILED")
      end

      # A first push, into a file with no library. Its first command marks the file, and from then on the
      # plugin answers to the mark, not to the file with no library (the first live push stopped there,
      # 2026-12-11): the variables, text styles and icons go alone, then the whole plan to the mark.
      def first_apply(plan_path, plan, port, mark)
        setup = File.join(File.dirname(plan_path), "setup.json")
        File.write(setup, JSON.generate(plan.merge("components" => [], "screens" => [])))
        apply(setup, "", port)
        deadline = Time.now + (START_WAIT * 3)
        sleep 0.5 until target(health(port) || [], mark) == mark || Time.now > deadline
        unless target(health(port) || [], mark) == mark
          raise Poetry::Core::CLI::Failure.new("the file was set up, and its plugin did not come back as #{mark}",
                                               code: "ERR_COMMAND_FAILED")
        end

        apply(plan_path, mark, port)
      end

      # The plan applied through the bridge, sent as code a component at a time (`poetry-figma send apply --code`).
      def apply(plan_path, goal, port)
        env = { "POETRY_FIGMA_FILE" => goal, "POETRY_FIGMA_PORT" => port.to_s }
        out, err, status = Open3.capture3(env, RbConfig.ruby, executable, "send", "apply", plan_path, "--code")
        reply = JSON.parse(out[/^\{.*\}/m] || "{}")
        return reply.fetch("report") if status.success? && reply["ok"]

        errors = Array(reply.dig("report", "errors")).first(3).join("; ")
        errors = err.lines.last(3).join.strip if errors.empty?
        raise Poetry::Core::CLI::Failure.new("the apply stopped: #{errors}", code: "ERR_COMMAND_FAILED")
      end

      # The file a push goes to, or a refusal that says how to open one.
      def target!(port, mark)
        files = health(port)
        unless files
          raise Poetry::Core::CLI::Failure.new(
            "no bridge answers on port #{port}", code: "ERR_COMMAND_FAILED",
                                                 suggestions: [suggest("bin/poetry figma bridge", "start it")]
          )
        end

        target(files, mark) || raise(Poetry::Core::CLI::Failure.new(
                                       "the plugin is open in no file that holds #{mark} or no library " \
                                       "(open: #{files.map { it["file"] }.join(", ")})",
                                       code: "ERR_COMMAND_FAILED",
                                       suggestions: [suggest("bin/poetry figma status", "the files the plugin " \
                                                                                        "is open in")]
                                     ))
      end

      # The file that holds the library, else the one open file that holds none.
      #
      # @param files [Array<Hash>] the bridge's open files
      # @param mark [String] the library, "name·mode"
      # @return [String, nil] the file's mark ("" for a file with no library)
      def target(files, mark)
        open = files.select { it["open"] }
        return mark if open.any? { it["file"] == mark }

        open.one? { it["file"].empty? } ? "" : nil
      end

      # --- the app, the bridge --------------------------------------------

      # The files the plugin is open in, or nil when no bridge answers.
      def health(port)
        body = Net::HTTP.get(URI("http://127.0.0.1:#{port}/health"))
        JSON.parse(body).fetch("files")
      rescue SystemCallError, Net::OpenTimeout, Net::ReadTimeout, JSON::ParserError, KeyError
        nil
      end

      def last_push(input)
        file = File.join(root, HOME, "#{mark_of(input).tr("·", "-")}.pushed.json")
        File.exist?(file) ? JSON.parse(File.read(file, encoding: "UTF-8")) : nil
      end

      def port_of(input)
        Integer(input["port"] || ENV.fetch("POETRY_FIGMA_PORT", Bridge::PORT))
      end

      # The app's library: --name, else the app's folder.
      def library_of(input)
        input["name"] || File.basename(root)
      end

      def mode_of(input)
        input["mode"] || "light"
      end

      def mark_of(input)
        "#{library_of(input)}·#{mode_of(input)}"
      end

      def home_dir
        File.join(root, HOME).tap { FileUtils.mkdir_p(it) }
      end

      def root
        Poetry::Core::CLI.app_root
      end

      def relative(path)
        path.delete_prefix("#{root}/")
      end

      def executable
        File.join(Poetry::Figma.root, "exe/poetry-figma")
      end

      def capture_script
        File.join(Poetry::Figma.root, "script/library/capture.rb")
      end

      def suggest(run, reason)
        Poetry::Core::CLI::Suggestion.new(run: run, reason: reason)
      end

      def result(type, text, data)
        Poetry::Core::CLI::Result.new(type: type, text: text, data: data)
      end
    end
  end
end

Poetry::Core::CLI.command("figma") do |command|
  cli = Poetry::Core::CLI
  command.summary = "The app's library in Figma: the bridge's status, the bridge, and a push of the library"
  command.description = Poetry::Figma::CLI::DESCRIPTION
  command.writes = true
  command.app = true
  command.arguments = [
    cli::Argument.new(name: "action", required: true, choices: Poetry::Figma::CLI::ACTIONS,
                      description: "status, bridge or push"),
    cli::Argument.new(name: "components", required: false, rest: true, list: true,
                      description: "push only these components (button dialog)")
  ]
  command.options = [
    cli::Option.new(name: "dry-run", type: :boolean, description: "capture and compile, name what would change, " \
                                                                  "leave Figma alone"),
    cli::Option.new(name: "mode", type: :string, choices: %w[light dark], description: "the color mode (light)"),
    cli::Option.new(name: "name", type: :string, description: "the library's name (the app's folder)"),
    cli::Option.new(name: "port", type: :integer, description: "the bridge's port (4141)"),
    cli::Option.new(name: "stop", type: :boolean, description: "bridge: stop the bridge this app started")
  ]
  command.examples = ["bin/poetry figma status", "bin/poetry figma bridge", "bin/poetry figma push --dry-run",
                      "bin/poetry figma push button dialog", "bin/poetry figma push --mode dark"]
  command.run = ->(input) { Poetry::Figma::CLI.run(input) }
end
