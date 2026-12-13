# frozen_string_literal: true

require "digest"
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
    # - `diff` reads the designer's edits in the library's file (the plugin's
    #   Review panel) and writes nothing to the app (Matt's "pull, capture,
    #   diff", 2026-12-12).
    # - `pull` turns them into proposals under tmp/poetry-figma/: the token
    #   file for `poetry:figma:import`, the component overrides, their
    #   declarations and the change requests. The app changes only when the
    #   developer takes them; `--apply` takes them (Matt's "Take a pull into
    #   the app", 2026-12-12): the token edits through poetry:figma:import,
    #   the overrides as the app's figma-overrides.css, declared in
    #   config/poetry_components.yml.
    # - `sync` goes both ways in one run (Matt's "--sync", 2026-12-13): the
    #   designer's edits into the app, then the library, with them, into the
    #   file. A value both sides changed since the last push stops it before
    #   anything is written, named; it is never settled here.
    # - `capture <path>` reads a page of the running app, signed in as
    #   `--user` when it needs one, and places it on the file's Screens page
    #   as instances of the library.
    #
    # Everything a push writes stays under the app's tmp/poetry-figma/.
    # Loading this file loads the door and nothing of the gem; a command
    # loads what it needs when it runs.
    module CLI
      # The words after `bin/poetry figma`.
      ACTIONS = %w[status bridge push diff pull capture sync].freeze
      # Where the app's Figma work is kept, from its root.
      HOME = "tmp/poetry-figma"
      # How long a started bridge has to answer.
      START_WAIT = 10
      # What `bin/poetry help figma` says it does.
      DESCRIPTION = "status reads the bridge the Figma plugin talks to. bridge starts it in the background " \
                    "(--stop stops it). push captures the app's library inside the app (its own stylesheet, " \
                    "through bin/rails; cuprite and Chrome in its bundle) and applies it to the file that " \
                    "holds the app's library, or to a new file the plugin is open in; --dry-run names what " \
                    "would change and leaves Figma alone. diff reads a designer's edits in the file; pull " \
                    "turns them into proposals (tokens, overrides, change requests) and changes nothing in " \
                    "the app. capture <path> places a page of the running app on the file's Screens page. " \
                    "sync takes a designer's edits into the app and pushes, and stops on a value both sides " \
                    "changed. " \
                    "What it writes stays under #{HOME}/.".freeze
      # Where the app keeps its design overrides (`poetry:install`).
      OVERRIDES = "app/assets/tailwind/poetry/design-overrides.css"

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
        when "diff" then diff(input)
        when "pull" then pull(input)
        when "capture" then capture_page(input)
        when "sync" then sync(input)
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
        out = File.join(home_dir, slug(mark))
        started = Time.now
        capture(out, input)
        plan = JSON.parse(File.read(File.join(out, "plan.json"), encoding: "UTF-8"))
        record_file = File.join(home_dir, "#{slug(mark)}.pushed.json")
        before = File.exist?(record_file) ? JSON.parse(File.read(record_file, encoding: "UTF-8")) : nil
        diff = PlanDiff.new(before, plan)
        captured = "Captured #{plan["components"].size} components " \
                   "(#{plan["components"].sum { it["variants"].size }} variants) in #{(Time.now - started).round} s."
        return dry_answer(captured, diff, before, mark) if dry

        report = goal.empty? ? first_apply(File.join(out, "plan.json"), plan, port, mark) : nil
        report ||= apply(File.join(out, "plan.json"), goal, port)
        record_push(mark, plan, out)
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
                "  #{variables_line(diff)}"].join("\n")
        result("figma push", text, "dry_run" => true, "library" => mark, "changes" => diff.changes,
                                   "unchanged" => diff.unchanged, "variables" => diff.changed_variables)
      end

      # What the push would do to the variables: the ones it would set, by name, a few at most.
      def variables_line(diff)
        return "leave the variables as they are" unless diff.variables_changed?

        changed = diff.changed_variables
        return "set the variables" if changed.empty?

        shown = changed.first(5).join(", ")
        "set #{changed.size} variable(s): #{shown}#{", ..." if changed.size > 5}"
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
                 "--out", out, *Array(input["names"])]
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

      # The library the file holds after this push, for pull and capture: the plan and its sources, merged over
      # the last push's (a push of named components replaces only theirs).
      def keep_library(mark, plan, out)
        plan_file, sources_file = library_files(mark)
        before = File.exist?(plan_file) ? JSON.parse(File.read(plan_file, encoding: "UTF-8")) : nil
        File.write(plan_file, JSON.generate(PlanDiff.merge(before, plan)))
        sources = File.join(out, "sources.json")
        kept = File.exist?(sources_file) ? JSON.parse(File.read(sources_file, encoding: "UTF-8")) : {}
        fresh = File.exist?(sources) ? JSON.parse(File.read(sources, encoding: "UTF-8")) : {}
        File.write(sources_file, JSON.generate(kept.merge(fresh)))
      end

      # What a push leaves: the record its dry runs and syncs compare with, and the library as the file now holds it.
      def record_push(mark, plan, out)
        record_file = File.join(home_dir, "#{slug(mark)}.pushed.json")
        before = File.exist?(record_file) ? JSON.parse(File.read(record_file, encoding: "UTF-8")) : nil
        File.write(record_file, JSON.pretty_generate(PlanDiff.record(plan, before)))
        keep_library(mark, plan, out)
      end

      # --- sync -----------------------------------------------------------

      # The designer's edits into the app (as `pull --apply`), then the library into the file (as `push`),
      # captured again when edits were taken so the push carries them and nothing is left waiting in the file.
      def sync(input)
        port = port_of(input)
        mark = mark_of(input)
        held!(port, mark)
        base, sources = pushed!(mark)
        out = File.join(home_dir, slug(mark))
        capture(out, input)
        plan = JSON.parse(File.read(File.join(out, "plan.json"), encoding: "UTF-8"))
        reviewed = review!(port, mark)
        overrides = File.join(root, OVERRIDES)
        host_css = File.exist?(overrides) ? File.read(overrides) : nil
        clashes = conflicts(reviewed[:review], plan, host_css)
        refuse_conflicts!(clashes, mark) unless clashes.empty?
        summary = reviewed[:summary]
        edits = summary["tokens"].size + summary["components"].size
        return sync_dry(summary, plan, mark, edits) if input["dry-run"]

        lines = review_lines(summary, mark)
        if edits.positive?
          pulled = File.join(home_dir, "#{slug(mark)}-pull")
          FileUtils.rm_rf(pulled)
          Review.new(reviewed[:review], plan: base, sources: sources, host_css: host_css).write(pulled)
          taken = apply_pull(pulled, mark, input)
          lines += ["Taken into the app:", *taken[:changes].map { |action, file| "  #{action.ljust(7)} #{file}" }]
          capture(out, input)
          plan = JSON.parse(File.read(File.join(out, "plan.json"), encoding: "UTF-8"))
        end
        report = apply(File.join(out, "plan.json"), mark, port)
        record_push(mark, plan, out)
        counts = report.slice("created", "updated", "unchanged", "removed")
        lines << "Pushed to #{mark}: #{counts.map { |key, value| "#{value} #{key}" }.join(", ")}."
        result("figma sync", lines.join("\n"), "library" => mark, "edits" => edits, "applied" => taken&.fetch(:changes),
                                               "report" => counts, "pending" => Array(report["pending"]))
      end

      # What a sync would do, with nothing written.
      def sync_dry(summary, plan, mark, edits)
        record_file = File.join(home_dir, "#{slug(mark)}.pushed.json")
        before = File.exist?(record_file) ? JSON.parse(File.read(record_file, encoding: "UTF-8")) : nil
        changed = PlanDiff.new(before, plan).changes.map { |change| "  #{change["action"].ljust(7)} #{change["id"]}" }
        lines = [*review_lines(summary, mark), "Dry run: nothing was written. No value changed on both sides. A sync " \
                                               "would take #{edits} edit(s) into the app, then push, changing in code:",
                 *(changed.empty? ? ["  nothing"] : changed)]
        result("figma sync", lines.join("\n"), "library" => mark, "dry_run" => true, "edits" => edits)
      end

      # The values both sides changed since the last push: each variant the designer edited whose code has changed it
      # since (its hash when built is not its hash now; a component this run did not capture is left alone), and each
      # token the app's overrides and the file both changed (TokenPull's conflicts).
      def conflicts(review, plan, host_css)
        hashes = PlanDiff.index(plan)
        variants = Array(review["components"]).flat_map do |component|
          next [] unless hashes.key?(component["id"])

          Array(component["edited"]).filter_map do |edited|
            next if hashes[component["id"]][edited["key"]] == edited["hash"]

            "#{component["id"]} · #{edited["key"]}: edited in the file, and changed in code since the last push"
          end
        end
        pull = TokenPull.new(review.fetch("tokens"), host_css: host_css)
        tokens = pull.changes.select { it.status == :conflict }
        named = tokens.map { "token #{it.name} (#{it.mode}): #{pull.show(it.to)} in the file, #{it.note}" }
        variants + named
      end

      def refuse_conflicts!(clashes, mark)
        raise Poetry::Core::CLI::Failure.new(
          "#{clashes.size} value(s) changed in code and in #{mark} since the last push; nothing was written:\n" \
          "#{clashes.map { "  #{it}" }.join("\n")}",
          code: "ERR_CONFLICT", suggestions: [suggest("bin/poetry figma pull", "the designer's edits as proposals"),
                                              suggest("bin/poetry figma push",
                                                      "the code's, the edits kept in the file")]
        )
      end

      # --- diff and pull --------------------------------------------------

      def diff(input)
        mark = mark_of(input)
        summary, path = review!(port_of(input), mark).values_at(:summary, :path)
        result("figma diff", [*review_lines(summary, mark), "The review: #{relative(path)}"].join("\n"),
               "library" => mark, "review" => relative(path), "summary" => summary)
      end

      def pull(input)
        mark = mark_of(input)
        plan, sources = pushed!(mark)
        review, summary, path = review!(port_of(input), mark).values_at(:review, :summary, :path)
        out = File.join(home_dir, "#{slug(mark)}-pull")
        FileUtils.rm_rf(out)
        overrides = File.join(root, OVERRIDES)
        host_css = File.exist?(overrides) ? File.read(overrides) : nil
        report = Review.new(review, plan: plan, sources: sources, host_css: host_css,
                                    force: input["force"] == true).write(out)
        files = Dir[File.join(out, "*")].map { relative(it) }
        taken = input["apply"] ? apply_pull(out, mark, input) : nil
        text = [*review_lines(summary, mark), "", report, "", *pull_close(out, taken, input)].join("\n")
        result("figma pull", text, "library" => mark, "review" => relative(path), "summary" => summary,
                                   "files" => files, "applied" => taken&.fetch(:changes))
      end

      def pull_close(out, taken, input)
        unless taken
          return ["Nothing in the app changed: the proposals are in #{relative(out)}/. Take them: " \
                  "bin/poetry figma pull --apply"]
        end
        return ["Nothing to take into the app."] if taken[:changes].empty?

        head = input["dry-run"] ? "Dry run: nothing was written. It would:" : "Taken into the app:"
        [head, *taken[:changes].map { |action, file| "  #{action.ljust(7)} #{file}" }, *taken[:output]]
      end

      # The proposals taken into the app: the token edits through `poetry:figma:import` (AA held at the door;
      # --force ships failing pairs), the overrides as the app's figma-overrides.css imported after its theme, each
      # rule declared in config/poetry_components.yml. A figma-overrides.css the app changed since a pull last wrote it
      # is a refusal before anything is written, unless --force.
      def apply_pull(out, mark, input)
        dry = input["dry-run"] == true
        tokens = File.join(out, "figma-tokens.json")
        design = "app/assets/tailwind/poetry/design-overrides.css"
        action = File.exist?(File.join(root, design)) ? "update" : "create"
        changes = File.exist?(tokens) ? [[action, design]] : []
        overrides = overrides_changes(out, mark, input["force"] == true)
        changes += overrides.map { |change| change.first(2) }
        return { changes: changes, output: [] } if dry

        output = File.exist?(tokens) ? [token_import(tokens, input["force"] == true)] : []
        # Read again after the import, which wires its own file into the same Tailwind entry.
        overrides = overrides_changes(out, mark, input["force"] == true)
        overrides.each { |_action, file, text| File.write(File.join(root, file), text) }
        css = overrides.find { |_action, file| file == ComponentPull::OVERRIDES_FILE }
        if css
          File.write(File.join(home_dir, "#{slug(mark)}.applied.json"), JSON.generate("css" => Digest::SHA256.hexdigest(css.last)))
        end
        { changes: changes, output: output }
      end

      # The files the overrides change, with their new text: the overrides file, the entry's import of it and the
      # declarations.
      def overrides_changes(out, mark, force)
        css = File.join(out, "figma-overrides.css")
        return [] unless File.exist?(css)

        wanted = File.read(css)
        target = File.join(root, ComponentPull::OVERRIDES_FILE)
        current = File.exist?(target) ? File.read(target) : nil
        refuse_changed!(current, mark) if current && current != wanted && !force
        changes = []
        changes << [current ? "update" : "create", ComponentPull::OVERRIDES_FILE, wanted] unless current == wanted
        entry = File.join(root, HostStylesheet::ENTRY)
        entry_text = File.read(entry)
        unless entry_text.include?(%("./figma-overrides.css"))
          changes << ["update", HostStylesheet::ENTRY, "#{entry_text.chomp}\n@import \"./figma-overrides.css\";\n"]
        end
        config = File.join(root, "config/poetry_components.yml")
        text = File.exist?(config) ? File.read(config) : ""
        declared = Declarations.write(text, Declarations.parse(File.read(File.join(out, "overrides.yml"))),
                                      file: ComponentPull::OVERRIDES_FILE)
        changes << [text.empty? ? "create" : "update", "config/poetry_components.yml", declared] unless declared == text
        changes
      end

      # The app's figma-overrides.css differs from what the last pull wrote: someone changed it there.
      def refuse_changed!(current, mark)
        record = File.join(home_dir, "#{slug(mark)}.applied.json")
        written = File.exist?(record) ? JSON.parse(File.read(record))["css"] : nil
        return if written == Digest::SHA256.hexdigest(current)

        raise Poetry::Core::CLI::Failure.new(
          "#{ComponentPull::OVERRIDES_FILE} changed in the app since a pull last wrote it; nothing was written",
          code: "ERR_CONFLICT", suggestions: [suggest("bin/poetry figma pull --apply --force", "overwrite it"),
                                              suggest("bin/poetry figma pull", "the proposals alone")]
        )
      end

      # The token edits through the app's importer, which holds them to AA.
      def token_import(tokens, force)
        env = force ? { "POETRY_DESIGN_FORCE" => "1" } : {}
        output, status = Open3.capture2e(env, "bin/rails", "poetry:figma:import[#{tokens}]", chdir: root)
        return output.strip if status.success?

        raise Poetry::Core::CLI::Failure.new("poetry:figma:import stopped: #{output.lines.last(3).join.strip}",
                                             code: "ERR_COMMAND_FAILED")
      end

      def review_lines(summary, mark)
        failing = summary["contrast"].to_a.reject { it["pass"] }
        lines = ["In #{mark}: #{summary["tokens"].size} token edit(s), #{summary["components"].size} edited " \
                 "variant(s), #{summary["strays"].size} new variable(s); #{failing.size} text pair(s) fail AA."]
        lines += summary["tokens"].map { "  token #{it["name"]} (#{it["mode"]}): #{it["from"]} -> #{it["to"]}" }
        lines += summary["components"].flat_map do |component|
          component["changes"].map { "  #{component["component"]} · #{component["variant"]}: #{it}" }
        end
        lines + failing.map { "  fails AA: #{it["label"]} #{it["ratio"]}:1" }
      end

      # The designer's review of the library's file, as the plugin's Review panel shows it
      # (`poetry-figma send review`).
      def review!(port, mark)
        held!(port, mark)
        path = File.join(home_dir, "#{slug(mark)}.review.json")
        summary = path.sub(/\.json\z/, ".summary.json")
        FileUtils.rm_f([path, summary])
        env = { "POETRY_FIGMA_FILE" => mark, "POETRY_FIGMA_PORT" => port.to_s }
        _out, err, status = Open3.capture3(env, RbConfig.ruby, executable, "send", "review", path)
        unless status.success? && File.exist?(summary)
          raise Poetry::Core::CLI::Failure.new("the review stopped: #{err.lines.last(3).join.strip}",
                                               code: "ERR_COMMAND_FAILED")
        end

        { review: JSON.parse(File.read(path, encoding: "UTF-8")),
          summary: JSON.parse(File.read(summary, encoding: "UTF-8")), path: path }
      end

      # --- capture --------------------------------------------------------

      # A page of the running app, in the app's own process and in development (its data, its sign-in), on the
      # file's Screens page.
      def capture_page(input)
        port = port_of(input)
        mark = mark_of(input)
        page = Array(input["names"]).first
        unless page
          raise Poetry::Core::CLI::Failure.new("capture takes the page's path (/orders)",
                                               code: "ERR_MISSING_ARGUMENT")
        end

        held!(port, mark)
        pushed!(mark)
        width = Integer(input["width"] || 1440)
        name = page.delete_prefix("/").tr("/", "_").then { it.empty? ? "home" : it }
        out = File.join(home_dir, "screens", "#{name}-#{width}")
        words = ["runner", page_script, page, "--library", library_files(mark).first, "--out", out,
                 "--fonts", File.join(home_dir, "fonts"), "--width", width.to_s, "--scheme", mode_of(input)]
        words += ["--user", input["user"]] if input["user"]
        output, status = Open3.capture2e("bin/rails", *words, chdir: root)
        unless status.success? && File.exist?(File.join(out, "plan.json"))
          raise Poetry::Core::CLI::Failure.new("the capture of #{page} stopped: #{output.lines.last(4).join.strip}",
                                               code: "ERR_COMMAND_FAILED")
        end

        placed = JSON.parse(File.read(File.join(out, "report.json"), encoding: "UTF-8"))
        applied = apply(File.join(out, "plan.json"), mark, port)
        made = applied.slice("created", "updated").map { |key, count| "#{count} #{key}" }.join(", ")
        text = "Captured #{page} at #{width} px: #{placed["placed"].values.sum} instances of " \
               "#{placed["placed"].size} components, #{placed["layers"].values.sum} kept as layers. " \
               "On the Screens page of #{mark}: #{made}."
        result("figma capture", text, "library" => mark, "page" => page, "width" => width,
                                      "placed" => placed["placed"], "layers" => placed["layers"],
                                      "report" => applied.slice("created", "updated", "unchanged"))
      end

      # The library's file must be open: diff, pull and capture work on what a push put there.
      def held!(port, mark)
        return if target!(port, mark) == mark

        push = suggest("bin/poetry figma push", "put the library in a file")
        raise Poetry::Core::CLI::Failure.new("no open file holds #{mark} yet", code: "ERR_COMMAND_FAILED",
                                                                               suggestions: [push])
      end

      # The library after the last push, and its sources.
      def pushed!(mark)
        plan_file, sources_file = library_files(mark)
        unless File.exist?(plan_file)
          raise Poetry::Core::CLI::Failure.new("#{mark} was never pushed from this app",
                                               code: "ERR_COMMAND_FAILED",
                                               suggestions: [suggest("bin/poetry figma push", "push it")])
        end

        [JSON.parse(File.read(plan_file, encoding: "UTF-8")),
         File.exist?(sources_file) ? JSON.parse(File.read(sources_file, encoding: "UTF-8")) : {}]
      end

      def library_files(mark)
        %w[plan sources].map { File.join(home_dir, "#{slug(mark)}.#{it}.json") }
      end

      def slug(mark)
        mark.tr("·", "-")
      end

      # The words after the action.
      def arguments
        cli = Poetry::Core::CLI
        [cli::Argument.new(name: "action", required: true, choices: ACTIONS, description: ACTIONS.join(", ")),
         cli::Argument.new(name: "names", required: false, rest: true, list: true,
                           description: "push: only these components (button dialog); capture: the page (/orders)")]
      end

      # The options, each for the actions that read it.
      def options
        {
          "dry-run" => [:boolean, "push: capture and compile, name what would change, leave Figma alone"],
          "mode" => [:string, "the color mode (light)", %w[light dark]],
          "name" => [:string, "the library's name (the app's folder)"],
          "port" => [:integer, "the bridge's port (4141)"],
          "stop" => [:boolean, "bridge: stop the bridge this app started"],
          "apply" => [:boolean, "pull: take the proposals into the app (with --dry-run: name the files)"],
          "force" => [:boolean, "pull: take the file's values where the app changed them too"],
          "user" => [:string, "capture: sign this user in (an id or an email)"],
          "width" => [:integer, "capture: the page's width (1440)"]
        }.map do |name, (type, description, choices)|
          Poetry::Core::CLI::Option.new(name: name, type: type, description: description, choices: choices)
        end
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
        file = File.join(root, HOME, "#{slug(mark_of(input))}.pushed.json")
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

      def page_script
        File.join(Poetry::Figma.root, "script/screens/capture_page.rb")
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
  command.summary = "The app's library in Figma: status, the bridge, push, a designer's edits (diff, pull), " \
                    "a page as a screen (capture)"
  command.description = Poetry::Figma::CLI::DESCRIPTION
  command.writes = true
  command.app = true
  command.arguments = Poetry::Figma::CLI.arguments
  command.options = Poetry::Figma::CLI.options
  command.examples = ["bin/poetry figma status", "bin/poetry figma bridge", "bin/poetry figma push --dry-run",
                      "bin/poetry figma push button dialog", "bin/poetry figma diff", "bin/poetry figma pull",
                      "bin/poetry figma capture /orders --user ada@example.com", "bin/poetry figma sync"]
  command.run = ->(input) { Poetry::Figma::CLI.run(input) }
end
