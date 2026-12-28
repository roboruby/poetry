# frozen_string_literal: true

# The shimmer on text that is loading: a utility that comes with a stop of
# its own, written for the system's preference alone. tokens/aliases.css
# has it follow data-motion on <html> first. What the words look like in
# each state is a proof in rake test:testers.
PoetryMotion.family "shimmer" do
  declares "Attachment's title while it uploads", page: "attachment/uploading",
                                                  part: '[data-slot="attachment-title"]', moves: "tw-shimmer"
  declares "Trace step's title while it runs",
           page: "trace/default", part: '[data-slot="trace-line"][data-status="running"] > [data-slot="trace-title"]',
           moves: "tw-shimmer"
end
