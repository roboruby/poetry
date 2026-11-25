# frozen_string_literal: true

require "poetry/core/cli"

# What poetry-ui adds to `bin/poetry`: for now, where its own jobs are done.
# The generators and rake tasks below have no command of their own yet, so
# help lists each with the line that runs it today, and typing one of the
# words (`bin/poetry add button`) answers with that line.
{
  "install" => ["bin/rails g poetry:install", "Install Poetry in the app, or refresh an install"],
  "editor" => ["bin/rails g poetry:editor", "Wire the editors in use: MCP config, the check hook, snippets"],
  "add" => ["bin/rails g poetry:add <name>", "Copy a component or a block into the app, to own its source"],
  "diff" => ["bin/rails g poetry:diff", "The app's copied files against what the gems ship"],
  "update" => ["bin/rails g poetry:update", "Bring copied registry items up to date, keeping what the app edited"],
  "rename" => ["bin/rails poetry:rename", "Apply the renames check warns about (DRY_RUN=1 only lists them)"],
  "registry" => ["bin/rails poetry:registry", "Write the app's own component registry (the MCP server reads it)"],
  "verify" => ["bin/rails poetry:verify", "Component classes against the compiled CSS"],
  "audit" => ["bin/rails poetry:audit", "What the app uses of Poetry, and what it still does by hand"]
}.each do |word, (run, summary)|
  Poetry::Core::CLI.elsewhere(word, run: run, summary: summary)
end

# The one command of this gem's own: the install's health. It reads what
# the generators wrote back against what this version would write, so it
# lives with them; the checks are in poetry/ui/doctor, loaded when it runs.
Poetry::Core::CLI.command("doctor") do |command|
  command.summary = "The install's health: one line for each thing checked, with the line that fixes it"
  command.description = "Reads and never writes, and does not boot the app. It fails (exit 1) only where " \
                        "something is broken or behind this version: gems of two versions, a committed " \
                        "registry or controllers manifest behind the app's files, an MCP server that does " \
                        "not answer, a check hook or agents' text from an earlier version, a Content Security " \
                        "Policy that refuses style attributes, optimistic forms without morphing refreshes."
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

Poetry::Core::CLI.also_called("health" => "doctor", "diagnose" => "doctor", "status" => "doctor")
