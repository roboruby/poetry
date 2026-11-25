# frozen_string_literal: true

require "json"
require "open3"

module Poetry
  module Agent
    module CLI
      # What `bin/poetry check` runs. The command and its options are
      # declared in poetry/agent/cli; this file is loaded when it runs.
      #
      # The run is the library's sweep (Poetry::Core::Check::Sweep), the one
      # `bin/rails poetry:check` and the MCP server's check tool make. By
      # default the app is never booted: the catalog comes from the
      # committed files, the same one the MCP server holds
      # ({MCP::Bundled.catalog}), and the gems load standing alone. With
      # `--boot` the run is handed to the app's own rake task, which knows
      # what only a booted app does: its components as loaded, every icon
      # set it registers, the compiler it renders with.
      #
      # @api private
      module Check
        # Characters a path cannot hold on its way through a rake argument.
        RAKE_UNSAFE = /[,\[\]]/
        # What a run that reads the committed registry adds when an error
        # names one of the app's own components.
        COMMITTED_NOTE = "The app's own components are checked against " \
                         "#{Poetry::Core::Registry::RELATIVE_PATH} as committed. After changing one, run " \
                         "`bin/rails poetry:registry`, or check with --boot.".freeze

        module_function

        # One run of the command.
        #
        # @param input [Hash] the command's parsed arguments and options
        # @return [Poetry::Core::CLI::Result]
        # @raise [Poetry::Core::CLI::Failure] for a path that names nothing,
        #   a revision that is not one, or a run that could not be made
        def run(input)
          return markup(input) if input["source"]

          root = Pathname.new(Poetry::Core::CLI.app_root).expand_path
          files = named(root, input["paths"])
          revision(root, input["since"])
          report = input["boot"] ? booted(root, input) : committed(root, files, input)
          result(report.merge(root: root, changed: input["changed"] == true))
        end

        # Markup that is in no file: the check tool's own answer.
        def markup(input)
          given = %w[paths since changed design boot].select { |name| input[name] }
          unless given.empty?
            raise refusal("--source is markup that is in no file, so it takes no #{given.join(", ")}",
                          code: "ERR_INVALID_ARGUMENT")
          end

          text = CLI.ask("check", { "source" => input["source"] })
          CLI.result("check", "check", text, passed: !text.start_with?("FAIL"))
        end

        # The files the paths name, absolute, or nil for the whole app. A
        # path that names nothing, or a file outside the app, is refused: a
        # typo must not pass as a clean check.
        def named(root, paths)
          return nil if paths.nil? || paths.empty?

          sweeps = Poetry::Core::Check::Sweep
          files, unmatched = sweeps.files(root: root, paths: paths)
          unless unmatched.empty?
            raise refusal("no such file in the app: #{unmatched.join(", ")}", code: "ERR_INVALID_ARGUMENT")
          end

          outside = sweeps.outside(root: root, files: files)
          return files if outside.empty?

          raise refusal("#{outside.join(", ")} is outside the app", code: "ERR_INVALID_ARGUMENT")
        end

        # Refuses a revision that is not one, before any run.
        def revision(root, since)
          Poetry::Core::Check::Since.new(root: root, revision: since) if since
        rescue ArgumentError => e
          raise refusal("--since #{e.message}", code: "ERR_INVALID_ARGUMENT")
        end

        # The run from the committed files, the app never booted.
        def committed(root, files, input)
          unless Poetry::Core::CSS::TemplateClasses.available?
            raise refusal("the herb gem is required to parse templates - `bin/rails g poetry:install` adds it to " \
                          "your development group (or add `gem \"herb\"` to the Gemfile yourself and bundle)")
          end

          require_relative "../mcp/bundled"
          sweep = begin
            MCP::Bundled.sweep(app_root: root.to_s)
          rescue ArgumentError
            raise refusal("no published component registry in the bundle - is poetry-ui in the Gemfile?")
          end
          run = sweep.run(files: files, since: input["since"], changed: input["changed"] == true,
                          design: input["design"] == true, app: files.nil?)
          { findings: run.findings.map { |finding| finding.to_h.transform_keys(&:to_s) },
            files: run.files.size, since: run.revision, booted: false }
        end

        # The run handed to the app's own rake task, which boots it.
        def booted(root, input)
          raise refusal("--boot runs the app's own bin/rails, and #{root} has none") unless root.join("bin/rails").file?

          paths = Array(input["paths"])
          if paths.any? { |path| path.match?(RAKE_UNSAFE) }
            raise refusal("--boot cannot name a path that holds a comma or a bracket; check it without --boot",
                          code: "ERR_INVALID_ARGUMENT")
          end

          env = { "POETRY_CHECK_JSON" => "1", "POETRY_CHECK_SINCE" => input["since"],
                  "POETRY_CHECK_CHANGED" => input["changed"] ? "1" : nil,
                  "POETRY_CHECK_DESIGN" => input["design"] ? "1" : nil }
          task = paths.empty? ? "poetry:check" : "poetry:check[#{paths.join(",")}]"
          out, err, status = Open3.capture3(env, "bin/rails", task, chdir: root.to_s)
          findings = parsed(out, status)
          unless findings
            raise refusal("the app's own check did not run (bin/rails #{task}, exit #{status.exitstatus}): " \
                          "#{err.lines.last(5).join.strip}")
          end

          { findings: findings, files: nil, since: input["since"] || ("HEAD" if input["changed"]), booted: true }
        end

        # The rake task's answer as a list of findings, or nil when it is
        # not one. A run that matched no file ends well, prints nothing and
        # found nothing.
        def parsed(out, status)
          return (status.success? ? [] : nil) if out.strip.empty?

          findings = JSON.parse(out)
          findings if findings.is_a?(Array) && findings.all?(Hash)
        rescue JSON::ParserError
          nil
        end

        # A run as the command's result: the verdict, each finding at its
        # file and line, and how many warnings were there already. `--json`
        # carries the same facts as fields.
        def result(report)
          root = report.fetch(:root)
          findings = report.fetch(:findings).map { |finding| placed(finding, root) }
          known, listed = findings.partition { |finding| finding["known"] }
          errors = listed.count { |finding| finding["severity"] == "error" }
          lines = ["#{errors.zero? ? "PASS" : "FAIL"} - #{errors} error(s), #{listed.size - errors} warning(s)"]
          lines.concat(listed.map { |finding| line_for(finding) })
          notes = notes_for(report, listed, known)
          text = (lines + notes).join("\n")
          commands = CLI.commands_named_in(text)
          Poetry::Core::CLI::Result.new(
            type: "check", ok: errors.zero?, text: commands.empty? ? text : "#{text}\n\n#{CLI.legend(commands)}",
            data: { "verdict" => errors.zero? ? "PASS" : "FAIL", "errors" => errors,
                    "warnings" => listed.size - errors, "known" => known.size, "files" => report[:files],
                    "since" => report[:since], "booted" => report[:booted], "findings" => findings,
                    "notes" => notes, "text" => text, "tool" => "check", "commands" => commands }
          )
        end

        # A finding with its severity as a word and its file as the app
        # names it. The app's own task names a file by the folder's real
        # path, which a linked folder spells another way.
        def placed(finding, root)
          real = root.exist? ? root.realpath : root
          file = [root, real].uniq.reduce(finding["file"].to_s) { |name, folder| name.delete_prefix("#{folder}/") }
          finding.merge("severity" => finding["severity"].to_s, "file" => file.empty? ? nil : file).compact
        end

        # One finding as a line: where, then what.
        def line_for(finding)
          place = [finding["file"], finding["line"]].compact.join(":")
          hint = finding["suggestion"] ? " (did you mean #{finding["suggestion"]}?)" : ""
          "- [#{finding["severity"]}] #{place}: #{finding["message"]}#{hint}"
        end

        # What a report says beyond its findings.
        def notes_for(report, listed, known)
          notes = []
          unless known.empty?
            notes << "(#{known.size} more warning(s) were there at #{report[:since]} and are not listed)"
          end
          notes << "No file changed since #{report[:since]}." if report[:changed] && report[:files]&.zero?
          notes << COMMITTED_NOTE if !report[:booted] && own_component_error?(report.fetch(:root), listed)
          notes
        end

        # Whether an error names one of the components the app committed a
        # registry for: the one place a run from the committed files can be
        # behind the app's code.
        def own_component_error?(root, listed)
          errors = listed.select { |finding| finding["severity"] == "error" }
          return false if errors.empty? || !Poetry::Core::Registry.published_at?(root)

          entries = Poetry::Core::Registry.committed(root).entries
          helpers = entries.filter_map { |path, entry| Poetry::Core::Registry.helper_for(path, entry) }
          errors.any? do |finding|
            helpers.any? do |helper|
              finding["message"].to_s.match?(/\b#{Regexp.escape(helper)}\b/)
            end
          end
        end

        # A refusal with the line that says what check takes.
        def refusal(message, code: "ERR_COMMAND_FAILED")
          Poetry::Core::CLI::Failure.new(message, code: code, suggestions: [CLI.help_for("check")])
        end
      end
    end
  end
end
