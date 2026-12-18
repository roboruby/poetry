# frozen_string_literal: true

require "poetry/core/cli"

module Poetry
  module Ui
    # What poetry-ui adds to `bin/poetry`: the commands that write (each a
    # generator or a rake task of this gem, run through the app's own
    # `bin/rails` by Poetry::Ui::Jobs, with a dry run, a receipt and never
    # a question), and the health check. Loading this file loads the door
    # and nothing of the gem; a command loads what it needs when it runs.
    module CLI
      # The option every writing command takes.
      DRY_RUN = Poetry::Core::CLI::Option.new(
        name: "dry-run", type: :boolean, description: "name the files it would write, and write none"
      )
      # The option of a command that can meet a file the app changed.
      FORCE = Poetry::Core::CLI::Option.new(
        name: "force", type: :boolean, description: "overwrite a file the app changed, where it would refuse"
      )
      # How a dry run of the rename task names a file it would change.
      RENAMED = /\A(\S+?):\d+: .+ -> /

      # The generators' own options a command passes on, by command: the
      # option here, then its description, its type, and the word the
      # generator takes for it.
      PASSED = {
        "install" => {
          "theme" => ["a theme to install or switch to (vega, nova, ...)", :string, "--theme"],
          "charts" => ["wire poetry-charts as well", :boolean, "--charts"],
          "motion" => ["wire poetry-motion as well", :boolean, "--motion"],
          "editor" => ["the editors to wire, comma-separated (claude,cursor,...; all; none)", :string, "--editor"],
          "no-preflight" => ["the app imports Tailwind without preflight: vendor the reset floor", :boolean,
                             "--no-preflight"],
          "skip-bundle" => ["do not run Bundler for the gems it adds", :boolean, "--skip-bundle"]
        },
        "editor" => {
          "editor" => ["the editors to wire, comma-separated (claude,cursor,...; all; none)", :string, "--editor"],
          "no-stop-gate" => ["leave out the check at the agent's finish", :boolean, "--no-stop-gate"]
        },
        "diff" => { "offline" => ["do not ask a registry for an item's current version", :boolean, "--offline"] }
      }.freeze

      module_function

      # A command's own options, as the door declares them.
      #
      # @param name [String] the command
      # @return [Array<Poetry::Core::CLI::Option>]
      def options_of(name)
        PASSED.fetch(name, {}).map do |option, (description, type, _word)|
          Poetry::Core::CLI::Option.new(name: option, type: type, description: description)
        end
      end

      # The words a generator is handed for the options given.
      #
      # @param name [String] the command
      # @param input [Hash] the command's parsed input
      # @return [Array<String>]
      def passed(name, input)
        PASSED.fetch(name, {}).flat_map do |option, (_description, type, word)|
          next [] unless input[option]

          type == :boolean ? [word] : [word, *input[option].to_s.split(/[,\s]+/)]
        end
      end

      # Runs a block that returns a Jobs::Outcome and answers with it: the
      # job's own words, then the receipt. A conflict or a job that stopped
      # is the command's refusal, with what was written before it stopped.
      #
      # @param type [String] the command
      # @param retry_with [String] the line to type again with --force
      # @yieldreturn [Poetry::Ui::Jobs::Outcome]
      # @return [Poetry::Core::CLI::Result]
      # @raise [Poetry::Core::CLI::Failure]
      def answer(type, retry_with)
        require "poetry/ui/jobs"
        outcome = yield
        Poetry::Core::CLI::Result.new(type: type, ok: outcome.ok, text: text_of(outcome), data: data_of(outcome))
      rescue Poetry::Ui::Jobs::Conflict => e
        again = Poetry::Core::CLI::Suggestion.new(run: "#{retry_with} --force", reason: "overwrite them")
        look = Poetry::Core::CLI::Suggestion.new(run: "#{retry_with} --dry-run", reason: "what it would write")
        raise Poetry::Core::CLI::Failure.new(e.message, code: "ERR_CONFLICT", suggestions: [again, look])
      rescue Poetry::Ui::Jobs::Failed => e
        raise Poetry::Core::CLI::Failure.new("#{e.message} (#{left_by(e)})", code: "ERR_COMMAND_FAILED")
      end

      # What a job that stopped left in the tree, in words.
      #
      # @param failure [Poetry::Ui::Jobs::Failed]
      # @return [String]
      def left_by(failure)
        return "nothing was written" if failure.files.empty?

        "#{failure.files.size} file(s) were written before it stopped: " \
          "#{failure.files.map { |file| file["path"] }.join(", ")}"
      end

      # An outcome as lines: what the job printed, then the receipt.
      #
      # @param outcome [Poetry::Ui::Jobs::Outcome]
      # @return [String]
      def text_of(outcome)
        files = outcome.files.map { |file| "  #{file["action"].ljust(7)} #{file["path"]}" }
        receipt = if outcome.dry
                    [files.empty? ? "Dry run: it would write nothing." : "Dry run: nothing was written. It would:",
                     *files, *refusal_of(outcome)]
                  elsif files.empty? then ["Nothing was written."]
                  else
                    ["Written:", *files]
                  end
        [outcome.output.rstrip, "", *receipt].join("\n")
      end

      # The line a dry run adds when the real run would be refused.
      #
      # @param outcome [Poetry::Ui::Jobs::Outcome]
      # @return [Array<String>]
      def refusal_of(outcome)
        return [] if outcome.conflicts.empty?

        differ = outcome.conflicts.size == 1 ? "differs" : "differ"
        ["It would refuse without --force: #{outcome.conflicts.join(", ")} #{differ} from what it writes."]
      end

      # An outcome as fields.
      #
      # @param outcome [Poetry::Ui::Jobs::Outcome]
      # @return [Hash]
      def data_of(outcome)
        { "ran" => outcome.line, "dry_run" => outcome.dry, "files" => outcome.files,
          "conflicts" => outcome.conflicts, "output" => outcome.output }
      end

      # The app the command line is working in.
      #
      # @return [String]
      def root
        Poetry::Core::CLI.app_root
      end
    end
  end
end

# What is still done through Rails: help lists each with the line that
# runs it, and typing the word answers with that line.
{
  "agents" => ["bin/rails g poetry:agents", "Refresh the Poetry section of AGENTS.md"],
  "block" => ["bin/rails g poetry:block <name>", "Copy a block's template into the app"],
  "import" => ["bin/rails \"poetry:design:import[<file>]\"",
               "Import a DESIGN.md, Figma or Paper theme as token overrides"]
}.each do |word, (run, summary)|
  Poetry::Core::CLI.elsewhere(word, run: run, summary: summary)
end

# --- the generators ---------------------------------------------------------

{
  "add" => ["poetry:add", "Copy a component or a block into the app, to own its source", "names", true,
            ["bin/poetry add button --dry-run", "bin/poetry add button dialog"]],
  "update" => ["poetry:update", "Bring copied registry items up to date, keeping what the app edited", "names", false,
               ["bin/poetry update --dry-run", "bin/poetry update button"]],
  "install" => ["poetry:install", "Install Poetry in the app, or refresh an install after a gem update", nil, false,
                ["bin/poetry install --dry-run", "bin/poetry install --theme nova"]],
  "editor" => ["poetry:editor", "Wire the editors in use: MCP config, the check hook, snippets", nil, false,
               ["bin/poetry editor --dry-run", "bin/poetry editor --editor claude,cursor"]]
}.each do |name, (generator, summary, rest, required, examples)|
  Poetry::Core::CLI.command(name) do |command|
    cli = Poetry::Ui::CLI
    command.summary = summary
    command.description = "Runs `bin/rails g #{generator}`, which boots the app. It never asks: a file the app " \
                          "changed that it would overwrite is a refusal before anything is written, and " \
                          "--force overwrites."
    command.writes = true
    command.app = true
    if rest
      command.arguments = [Poetry::Core::CLI::Argument.new(name: rest, required: required, rest: true, list: true,
                                                           description: "components, blocks or registry items")]
    end
    command.options = cli.options_of(name) + [cli::DRY_RUN, cli::FORCE]
    command.examples = examples
    command.run = lambda do |input|
      words = [generator, *Array(input[rest]), *cli.passed(name, input)]
      cli.answer(name, "bin/poetry #{name} #{Array(input[rest]).join(" ")}".strip) do
        Poetry::Ui::Jobs.generate(cli.root, words, dry: input["dry-run"] == true, force: input["force"] == true)
      end
    end
  end
end

# --- the tasks that write ---------------------------------------------------

Poetry::Core::CLI.command("rename") do |command|
  cli = Poetry::Ui::CLI
  command.summary = "Apply the renames check warns about: a retired option, a renamed icon"
  command.description = "Runs `bin/rails poetry:rename`, which boots the app."
  command.writes = true
  command.app = true
  command.arguments = [Poetry::Core::CLI::Argument.new(name: "glob", required: false,
                                                       description: "the files to read; the app's templates and " \
                                                                    "Ruby when left out")]
  command.options = [cli::DRY_RUN]
  command.examples = ["bin/poetry rename --dry-run", "bin/poetry rename"]
  command.run = lambda do |input|
    task = input["glob"] ? "poetry:rename[#{input["glob"]}]" : "poetry:rename"
    cli.answer("rename", "bin/poetry rename") do
      Poetry::Ui::Jobs.rake(cli.root, [task], dry: input["dry-run"] == true, changes: cli::RENAMED)
    end
  end
end

Poetry::Core::CLI.command("registry") do |command|
  cli = Poetry::Ui::CLI
  command.summary = "Write the app's own component registry and controllers manifest, for what does not boot the app"
  command.description = "Runs `bin/rails poetry:registry` and `bin/rails poetry:stimulus:manifest`, which boot " \
                        "the app. The MCP server and `bin/poetry check` read the two files; commit them."
  command.writes = true
  command.app = true
  command.options = [cli::DRY_RUN]
  command.examples = ["bin/poetry registry --dry-run", "bin/poetry registry"]
  command.run = lambda do |input|
    cli.answer("registry", "bin/poetry registry") do
      Poetry::Ui::Jobs.rake(cli.root, %w[poetry:registry poetry:stimulus:manifest], dry: input["dry-run"] == true)
    end
  end
end

Poetry::Core::CLI.command("audit") do |command|
  cli = Poetry::Ui::CLI
  command.summary = "What the app uses of Poetry, and what it still does by hand: a report under .poetry/audit/"
  command.description = "Runs `bin/rails poetry:audit`, which boots the app."
  command.writes = true
  command.app = true
  command.options = [cli::DRY_RUN]
  command.examples = ["bin/poetry audit --dry-run", "bin/poetry audit"]
  command.run = lambda do |input|
    cli.answer("audit", "bin/poetry audit") do
      Poetry::Ui::Jobs.rake(cli.root, ["poetry:audit"], dry: input["dry-run"] == true)
    end
  end
end

Poetry::Core::CLI.command("design") do |command|
  cli = Poetry::Ui::CLI
  command.summary = "The app's design as a file (export), or its CSS overrides against the declared ones (overrides)"
  command.description = "Runs `bin/rails poetry:design:export` or `poetry:design:overrides`, which boot the " \
                        "app. export writes DESIGN.md and refuses to replace one Poetry did not write unless " \
                        "--force is given; overrides only reports."
  command.writes = true
  command.app = true
  command.arguments = [Poetry::Core::CLI::Argument.new(name: "action", required: true, choices: %w[export overrides],
                                                       description: "export or overrides")]
  command.options = [cli::DRY_RUN, cli::FORCE]
  command.examples = ["bin/poetry design export --dry-run", "bin/poetry design overrides"]
  command.run = lambda do |input|
    cli.answer("design", "bin/poetry design #{input["action"]}") do
      next Poetry::Ui::Jobs.read(cli.root, ["poetry:design:overrides"]) if input["action"] == "overrides"

      env = input["force"] ? { "POETRY_DESIGN_FORCE" => "1" } : {}
      Poetry::Ui::Jobs.rake(cli.root, ["poetry:design:export"], dry: input["dry-run"] == true, env: env)
    end
  end
end

# --- the jobs that only read, and boot the app to do it ---------------------

{
  "diff" => [%w[g poetry:diff], "The app's copied files against what the gems ship",
             ["bin/poetry diff", "bin/poetry diff --offline"]],
  "verify" => [["poetry:verify"], "Component classes against the compiled CSS, and the committed files against " \
                                  "the app's classes", ["bin/poetry verify"]]
}.each do |name, (words, summary, examples)|
  Poetry::Core::CLI.command(name) do |command|
    cli = Poetry::Ui::CLI
    command.summary = summary
    command.description = "Runs `bin/rails #{words.join(" ")}`, which boots the app. It writes nothing; the " \
                          "exit status is the job's own."
    command.app = true
    command.options = cli.options_of(name)
    command.examples = examples
    command.run = lambda do |input|
      cli.answer(name, "bin/poetry #{name}") { Poetry::Ui::Jobs.read(cli.root, words + cli.passed(name, input)) }
    end
  end
end

# --- the health check -------------------------------------------------------

# It reads what the generators wrote back against what this version would
# write, so it lives with them; the checks are in poetry/ui/doctor.
Poetry::Core::CLI.command("doctor") do |command|
  command.summary = "The install's health: one line for each thing checked, with the line that fixes it"
  command.description = "Reads and never writes, and does not boot the app. It fails (exit 1) only where " \
                        "something is broken or behind this version: gems of two versions, a committed " \
                        "registry or controllers manifest behind the app's files, an MCP server that does " \
                        "not answer, a check hook or agents' text from an earlier version, a check hook in a " \
                        "bundle without poetry-agent (the check it runs is that gem's), a Content Security " \
                        "Policy that refuses style attributes, optimistic forms without morphing refreshes. " \
                        "It warns, and does not fail, where an MCP App links the app's assets and nothing " \
                        "in config/ answers them with CORS headers."
  command.examples = ["bin/poetry doctor", "bin/poetry doctor --json"]
  command.run = lambda do |_input|
    require "poetry/core/standalone"
    require "poetry/ui"
    require "poetry/ui/doctor"
    report = Poetry::Ui::Doctor.report(Poetry::Ui::Doctor.new(root: Poetry::Core::CLI.app_root).run)
    Poetry::Core::CLI::Result.new(type: "doctor", ok: report.fetch(:ok), text: report.fetch(:text),
                                  data: report.fetch(:data))
  end
end

Poetry::Core::CLI.also_called("health" => "doctor", "diagnose" => "doctor", "status" => "doctor",
                              "copy" => "add", "upgrade" => "update", "setup" => "install", "init" => "install",
                              "migrate" => "rename")
