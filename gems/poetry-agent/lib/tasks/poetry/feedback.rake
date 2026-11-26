# frozen_string_literal: true

# Something about Poetry that got in the way of a task, or that could be
# better, written up as a link that opens a prefilled issue:
# `bin/rails "poetry:feedback[Badge has no warning variant]"`. Nothing is
# sent; the link is printed for a person to open. KIND (one of
# Poetry::Agent::FeedbackReport::KINDS), COMPONENT, WANTED and WORKAROUND
# fill in the rest. The MCP server's report_feedback tool and
# `bin/poetry feedback` give the same report.
namespace :poetry do
  desc "Print a link that reports feedback on Poetry: bin/rails \"poetry:feedback[Badge has no warning variant]\""
  task :feedback, [:summary] do |_task, args|
    summary = [args[:summary], *args.extras].compact.join(", ").strip
    if summary.empty?
      abort %(poetry:feedback: say it in one line - bin/rails "poetry:feedback[Badge has no warning variant]")
    end

    puts Poetry::Agent::FeedbackReport.new(
      summary: summary, kind: ENV.fetch("KIND", "other"), component: ENV.fetch("COMPONENT", nil),
      wanted: ENV.fetch("WANTED", nil), workaround: ENV.fetch("WORKAROUND", nil), client: "the rake task"
    )
  end
end
