# frozen_string_literal: true

# What goes on running under the preference: the parts that say work is
# going on, and the fades that follow a scroll under the person's own
# hand. A rule that stilled these would leave a page that looks stuck.
PoetryMotion.family "kept" do
  keeps "Spinner", page: "spinner/default", part: '[data-slot="spinner"]', runs: "spin"
  keeps "Spinner in a loading Button", page: "button/loading", part: '[data-slot="button"]', runs: "spin"
  keeps "Spinner in a Composer that is stopping", page: "composer/stopping", part: '[data-slot="spinner"]',
                                                  runs: "spin"
  keeps "loading Toast's icon", page: "toast/loading", part: '[data-slot="toast-icon"]', runs: "spin"
  # An indeterminate Progress travels with motion on and pulses in place
  # where a person asked for less: its own classes say which, and their
  # motion-off: reads the page's data-motion before the system.
  keeps "indeterminate Progress, pulsing in place", page: "progress/indeterminate",
                                                    part: '[data-slot="progress-indicator"]', runs: "pulse",
                                                    states: %i[preference forced]
  keeps "indeterminate Progress, travelling", page: "progress/indeterminate",
                                              part: '[data-slot="progress-indicator"]', runs: "enter",
                                              states: %i[motion kept]
  keeps "Skeleton", page: "skeleton/line", part: '[data-slot="skeleton"]', runs: "pulse"
  keeps "Deferred's placeholder", page: "deferred/default", part: '[data-slot="skeleton"]', runs: "pulse"
  keeps "Input OTP's caret", page: "input_otp/default", part: '[data-slot="input-otp-caret"]:not([hidden])',
                             before: [[:focus, 'input[data-slot="input-otp"]']], runs: "caret-blink"
  keeps "Message Scroller's fade at its edge", page: "message_scroller/default",
                                               part: '[data-slot="message-scroller-viewport"]',
                                               runs: "scroll-fade-reveal-b"
  keeps "Code Block's fade at its edge", page: "code_block/default", part: '[data-slot="code-block-content"]',
                                         runs: "scroll-fade-reveal-e"
end
