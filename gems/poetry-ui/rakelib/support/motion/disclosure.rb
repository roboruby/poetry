# frozen_string_literal: true

# What opens in place and pushes the page down: an Accordion's panel by
# the theme's height keyframes, a Collapsible's by the caller's own
# transition, a Trace step's detail by the transition in its dictionary.
# The Accordion and the Collapsible examples start open, so each row
# closes its panel first.
PoetryMotion.family "disclosure" do
  accordion = [:press, '[data-slot="accordion-trigger"]']
  collapsible = [:press, '[data-slot="collapsible-trigger"]']
  step = [:press, '[aria-controls$="step-2-content"]']

  opens "Accordion", page: "accordion/single_collapsible", part: '[data-slot="accordion-content"]',
                     before: [accordion], open: accordion, close: accordion,
                     entry: "accordion-down", exit: "accordion-up", forms: %i[forced kept]
  opens "Collapsible", page: "collapsible/animated", part: '[data-slot="collapsible-content"]',
                       before: [collapsible], open: collapsible, close: collapsible,
                       entry: { transition: "height" }, exit: { transition: "height" }, forms: %i[forced kept]
  opens "Trace step's detail", page: "trace/with_detail", part: '[id$="step-2-content"]',
                               open: step, close: step,
                               entry: { transition: "height" }, exit: { transition: "height" }
end
