# frozen_string_literal: true

require "fileutils"
require "json"
require "rbconfig"
require_relative "cli"

module Poetry
  module Figma
    # The Figma tools of poetry-agent's MCP server (Matt's "The bridge as MCP
    # tools", 2026-12-12): what `bin/poetry figma` does, for an agent, answered
    # with the command line's own text. `poetry/figma/mcp` registers them when
    # the bundle holds both gems.
    #
    # A push takes minutes, longer than some clients wait for a tool, so
    # figma_push starts it in the background and answers at once, and
    # figma_status says when it is done and what it did (Matt's "Start, then
    # poll"); figma_sync, a capture or two and a push, runs the same way
    # (Matt's "sync as an MCP tool", 2026-12-13), one job at a time.
    # figma_pull takes the proposals into the app when asked (Matt's "Allow
    # apply"), and figma_sync takes the edits in: the two tools that write the
    # app's files.
    module Tools
      # Figma is outside the app, so every tool is open world. These read.
      LOOKS = { "readOnlyHint" => true, "destructiveHint" => false, "idempotentHint" => true,
                "openWorldHint" => true }.freeze
      # A push rebuilds the file's components, a capture places a screen: they change the Figma file, not the app.
      CHANGES = LOOKS.merge("readOnlyHint" => false).freeze
      # A pull with apply, or a sync, writes the app's files over what a pull wrote before.
      WRITES = CHANGES.merge("destructiveHint" => true).freeze
      # The options every tool takes: which of the app's libraries.
      LIBRARY = {
        "name" => { "type" => "string", "description" => "the library's name (default: the app's folder)" },
        "mode" => { "type" => "string", "enum" => %w[light dark], "description" => "the color mode (default light)" }
      }.freeze
      # The tools, shaped as poetry-agent's own (Poetry::Agent::MCP::TOOLS).
      DEFINITIONS = [
        { "name" => "figma_status",
          "description" => "What the Figma bridge sees: whether it runs, the files the Poetry plugin is open in " \
                           "and the library each holds, this app's last push, and the push or sync figma_push " \
                           "or figma_sync started (running, done or failed, with what it did).",
          "inputSchema" => { "type" => "object", "properties" => LIBRARY },
          "annotations" => LOOKS },
        { "name" => "figma_push",
          "description" => "Push this app's component library into Figma: captured inside the app with its own " \
                           "stylesheet, applied to the file that holds the app's library, or to a new file the " \
                           "plugin is open in. It takes minutes: this starts it and answers at once; call " \
                           "figma_status to see when it is done and what it did. dry_run names what would change " \
                           "and leaves Figma alone.",
          "inputSchema" => { "type" => "object", "properties" => LIBRARY.merge(
            "components" => { "type" => "array", "items" => { "type" => "string" },
                              "description" => "only these components (button, dialog); default: all" },
            "dry_run" => { "type" => "boolean", "description" => "name what would change, leave Figma alone" }
          ) },
          "annotations" => CHANGES },
        { "name" => "figma_diff",
          "description" => "What designers changed in this app's Figma file since the last push: token edits, " \
                           "edited variants, new variables, text pairs that fail AA. Writes nothing to the app.",
          "inputSchema" => { "type" => "object", "properties" => LIBRARY },
          "annotations" => LOOKS },
        { "name" => "figma_pull",
          "description" => "Designers' edits in this app's Figma file as proposals under tmp/poetry-figma/: the " \
                           "token file for poetry:figma:import, the component overrides, their declarations and " \
                           "change requests. With apply, takes them into the app: the token edits through the " \
                           "importer (AA held), the overrides as app/assets/tailwind/figma-overrides.css, " \
                           "declared in config/poetry_components.yml; refused where the app changed that file " \
                           "since the last pull, unless force. With apply and dry_run, names the files.",
          "inputSchema" => { "type" => "object", "properties" => LIBRARY.merge(
            "apply" => { "type" => "boolean", "description" => "take the proposals into the app's files" },
            "force" => { "type" => "boolean", "description" => "take the file's values where the app changed them" },
            "dry_run" => { "type" => "boolean", "description" => "with apply: name the files, write none" }
          ) },
          "annotations" => WRITES },
        { "name" => "figma_capture",
          "description" => "Place a page of the running app on the Figma file's Screens page, as instances of " \
                           "this app's library: give its path (/orders); user signs one of the app's users in " \
                           "(an id or an email). The library has to be pushed first.",
          "inputSchema" => { "type" => "object", "properties" => LIBRARY.merge(
            "path" => { "type" => "string", "description" => "the page's path on the app (/orders)" },
            "user" => { "type" => "string", "description" => "sign this user in: an id or an email" },
            "width" => { "type" => "integer", "description" => "the page's width in pixels (default 1440)" }
          ), "required" => ["path"] },
          "annotations" => CHANGES },
        { "name" => "figma_sync",
          "description" => "Both ways in one run: designers' edits in this app's Figma file into the app (as " \
                           "figma_pull with apply), then the library, with them, into the file (as figma_push). " \
                           "A value both sides changed since the last push stops it before anything is written, " \
                           "named; settle it with figma_pull or figma_push. It takes minutes: this starts it and " \
                           "answers at once; call figma_status to see when it is done and what it did. dry_run " \
                           "says what it would do and writes nothing.",
          "inputSchema" => { "type" => "object", "properties" => LIBRARY.merge(
            "components" => { "type" => "array", "items" => { "type" => "string" },
                              "description" => "only these components (button, dialog); default: all" },
            "dry_run" => { "type" => "boolean", "description" => "say what it would do, write nothing" }
          ) },
          "annotations" => WRITES }
      ].freeze
      # The job started in the background: `bin/poetry figma push` or `sync` run whole, its answer kept for
      # figma_status.
      RUNNER = <<~RUBY
        require "json"
        require "stringio"
        require "poetry/core/cli"
        out = StringIO.new
        code = Poetry::Core::CLI.run(ARGV, out: out, err: out)
        File.write(ENV.fetch("POETRY_FIGMA_RESULT"),
                   JSON.generate("exit" => code, "text" => out.string, "finished" => Time.now.utc.iso8601))
        exit code
      RUBY

      # A tool's refusal, with the commands that would work.
      class Error < StandardError; end

      module_function

      # One tool's answer.
      #
      # @param name [String] the tool
      # @param arguments [Hash{String => Object}]
      # @return [String]
      # @raise [Error] when the command line refuses
      def call(name, arguments)
        case name
        when "figma_status" then [CLI.run(input_of(arguments, "status")).text, *job_lines].join("\n")
        when "figma_push" then start_job("push", arguments)
        when "figma_sync" then start_job("sync", arguments)
        when "figma_diff" then CLI.run(input_of(arguments, "diff")).text
        when "figma_pull" then CLI.run(input_of(arguments, "pull")).text
        when "figma_capture" then CLI.run(input_of(arguments, "capture")).text
        else raise Error, "no tool #{name}"
        end
      rescue Poetry::Core::CLI::Failure => e
        raise Error, [e.message, *e.suggestions.map { |suggestion| "  #{suggestion.run}  (#{suggestion.reason})" }]
          .join("\n")
      end

      # The command line's input for a tool's arguments.
      #
      # @param arguments [Hash{String => Object}]
      # @param action [String]
      # @return [Hash]
      def input_of(arguments, action)
        names = action == "capture" ? [arguments["path"]].compact : Array(arguments["components"])
        { "action" => action, "names" => names, "name" => arguments["name"], "mode" => arguments["mode"],
          "dry-run" => arguments["dry_run"], "apply" => arguments["apply"], "force" => arguments["force"],
          "user" => arguments["user"], "width" => arguments["width"], "port" => arguments["port"] }.compact
      end

      # Starts `bin/poetry figma push` or `sync` in the background, in the app, unless a job still runs.
      def start_job(action, arguments)
        job = read(job_file)
        if job && running?(job["pid"]) && !File.exist?(result_file)
          raise Error, "#{job["line"]}, started at #{job["started"]}, still runs (pid #{job["pid"]}); " \
                       "figma_status says when it is done"
        end

        FileUtils.rm_f(result_file)
        words = ["figma", action, *Array(arguments["components"]), *flags(arguments)]
        env = { "POETRY_FIGMA_RESULT" => result_file, "BUNDLE_GEMFILE" => File.join(CLI.root, "Gemfile") }
        pid = Process.spawn(env, RbConfig.ruby, "-rbundler/setup", "-e", RUNNER, *words,
                            chdir: CLI.root, %i[out err] => [log_file, "w"], pgroup: true)
        Process.detach(pid)
        line = "bin/poetry #{words.join(" ")}"
        File.write(job_file, JSON.generate("pid" => pid, "started" => Time.now.utc.iso8601, "line" => line))
        "Started #{line} (pid #{pid}). It takes minutes: call figma_status to see when it is done and what it " \
          "did."
      end

      def flags(arguments)
        words = arguments["dry_run"] ? ["--dry-run"] : []
        words += ["--name", arguments["name"]] if arguments["name"]
        words += ["--mode", arguments["mode"]] if arguments["mode"]
        words += ["--port", arguments["port"].to_s] if arguments["port"]
        words
      end

      # The job figma_push or figma_sync started: running, done, or stopped with no answer.
      #
      # @return [Array<String>]
      def job_lines
        job = read(job_file)
        return [] unless job

        result = read(result_file)
        if result && result["finished"].to_s >= job["started"].to_s
          verdict = result["exit"].to_i.zero? ? "is done" : "failed"
          ["", "#{job["line"]}, started at #{job["started"]}, #{verdict}, at #{result["finished"]}:",
           result["text"].to_s.strip]
        elsif running?(job["pid"])
          ["", "Running: #{job["line"]}, started at #{job["started"]} (pid #{job["pid"]})."]
        else
          ["", "#{job["line"]}, started at #{job["started"]}, stopped with no answer; its log: " \
               "#{CLI.relative(log_file)}"]
        end
      end

      def running?(pid)
        pid.to_i.positive? && Process.kill(0, pid.to_i) == 1
      rescue SystemCallError
        false
      end

      def read(path)
        File.exist?(path) ? JSON.parse(File.read(path, encoding: "UTF-8")) : nil
      end

      def job_file
        File.join(CLI.home_dir, "job.json")
      end

      def result_file
        File.join(CLI.home_dir, "job.result.json")
      end

      def log_file
        File.join(CLI.home_dir, "job.log")
      end
    end
  end
end
