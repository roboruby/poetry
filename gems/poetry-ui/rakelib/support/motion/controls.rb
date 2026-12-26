# frozen_string_literal: true

# Parts that move or fade in place by one transition that is always
# declared: a thumb that slides, a chevron that turns, a fill that grows,
# an icon that swaps, a sidebar that narrows, and the colour and shadow
# fades of everything a person presses or types in. Nothing fades under
# the preference: a state change is drawn at once.
PoetryMotion.family "controls" do
  declares "Switch's thumb", page: "switch/default", part: '[data-slot="switch-thumb"]', moves: "transform"
  declares "Tabs trigger", page: "tabs/default", part: '[data-slot="tabs-trigger"]', moves: "all"
  declares "line under the active tab", page: "tabs/line_variant", part: '[data-slot="tabs-trigger"]',
                                        pseudo: "::after", moves: "opacity"
  declares "Accordion's chevron", page: "accordion/default", part: '[data-slot="accordion-trigger-icon"]',
                                  moves: "transform"
  declares "Tree's chevron", page: "tree/default", part: '[data-slot="tree-item-toggle"]', moves: "transform"
  # A step's line holds two icons under one name: its status, and the
  # chevron, the one that turns.
  declares "Trace step's chevron", page: "trace/with_detail",
                                   part: '[data-slot="trace-icon"][class~="transition-transform"]', moves: "transform"
  declares "Navigation Menu's chevron", page: "navigation_menu/default",
                                        part: '[data-slot="navigation-menu-trigger"] [data-slot="icon"]',
                                        moves: "transform"
  declares "Data Table's sort link", page: "data_table/default", part: '[data-slot="data-table-sort"]', moves: "all"
  declares "Message Scroller's button", page: "message_scroller/default",
                                        part: '[data-slot="message-scroller-button"]', moves: "translate"
  declares "Progress's fill", page: "progress/default", part: '[data-slot="progress-indicator"]', moves: "all"
  declares "Meter's fill", page: "meter/default", part: '[data-slot="meter-indicator"]', moves: "all"
  declares "Clipboard Text's icons", page: "clipboard_text/default",
                                     part: '[data-slot="clipboard-text-copy"] [data-slot="icon"]', moves: "all"
  declares "Code Block's copy icons", page: "code_block/default",
                                      part: '[data-slot="code-block-copy-button"] [data-slot="icon"]', moves: "all"
  declares "Sensitive Input's toggle", page: "sensitive_input/default",
                                       part: '[data-slot="sensitive-input-toggle"]', moves: "all"

  declares "Sidebar's gap", page: "sidebar/default", part: '[data-slot="sidebar-gap"]', moves: "width"
  declares "Sidebar's container", page: "sidebar/default", part: '[data-slot="sidebar-container"]', moves: "width"
  declares "Sidebar's group label", page: "sidebar/default", part: '[data-slot="sidebar-group-label"]',
                                    moves: "margin"
  declares "Sidebar's menu button", page: "sidebar/default", part: '[data-slot="sidebar-menu-button"]',
                                    moves: "width"

  declares "Button", page: "button/default", part: '[data-slot="button"]', moves: "all"
  declares "Input", page: "input/default", part: '[data-slot="input"]', moves: "box-shadow"
  declares "Textarea", page: "textarea/default", part: '[data-slot="textarea"]', moves: "box-shadow"
  declares "Select's trigger", page: "select/default", part: '[data-slot="select-trigger"]', moves: "box-shadow"
  declares "Checkbox", page: "checkbox/default", part: '[data-slot="checkbox"]', moves: "box-shadow"
  declares "Toggle", page: "toggle/default", part: '[data-slot="toggle"]', moves: "box-shadow"
  declares "Input OTP's slot", page: "input_otp/default", part: '[data-slot="input-otp-slot"]', moves: "all"
  declares "Link", page: "link/default", part: '[data-slot="link"]', moves: "color"
  declares "Table's row", page: "table/default", part: '[data-slot="table-row"]', moves: "background-color"
  declares "Pagination's link", page: "pagination/default", part: '[data-slot="pagination-link"]', moves: "all"
end
