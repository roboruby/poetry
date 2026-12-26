# frozen_string_literal: true

# The shimmer on text that is loading: a utility that comes with a stop of
# its own, written for the system's preference. Under that preference the
# stop holds whatever an app says, so data-motion="full" is not among
# these rows' states; where an app says data-motion="reduce" with the
# system's motion on, it is the rule every part is stilled by that stops it.
PoetryMotion.family "shimmer" do
  declares "Attachment's title while it uploads", page: "attachment/uploading",
                                                  part: '[data-slot="attachment-title"]', moves: "tw-shimmer",
                                                  states: %i[preference motion forced]
  declares "Trace step's title while it runs",
           page: "trace/default", part: '[data-slot="trace-line"][data-status="running"] > [data-slot="trace-title"]',
           moves: "tw-shimmer", states: %i[preference motion forced]
end
