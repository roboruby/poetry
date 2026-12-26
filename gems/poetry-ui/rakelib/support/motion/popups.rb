# frozen_string_literal: true

# The popups that stand beside what opened them and enter and leave by the
# theme's keyframes. A Hover Card and a Tooltip wait before they open and
# before they close; the waits are theirs to keep, and what is held is
# that nothing is drawn of them once they are told to go.
PoetryMotion.family "popups" do
  popover = '[data-slot="popover-content"]'
  press = [:press, '[data-slot="popover-trigger"]']
  escape = %i[key escape]

  opens "Popover", page: "popover/default", part: popover, open: press, close: escape,
                   entry: "enter", exit: "exit", forms: %i[forced kept]
  opens "Date Picker's calendar", page: "date_picker/default", part: popover, open: press, close: escape,
                                  entry: "enter", exit: "exit"
  opens "Hover Card", page: "hover_card/default", part: '[data-slot="hover-card-content"]',
                      open: [:hover, '[data-slot="hover-card-trigger"]'], close: [:away],
                      entry: "enter", exit: "exit"
  opens "Tooltip", page: "tooltip/default", part: '[data-slot="tooltip-content"]',
                   open: [:hover, '[data-slot="tooltip-trigger"]'], close: [:away],
                   entry: "enter", exit: "exit"
end
