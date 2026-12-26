# frozen_string_literal: true

# The dialog family: everything that opens as a native <dialog> and enters
# and leaves by the theme's keyframes. The Drawer moves by a transition
# and has a file of its own.
#
# A dialog the server opens is closed here by its own button, not by
# Escape: a browser does not let a page hold open a dialog it opened with
# no gesture, so until the person has pressed something Escape closes it
# at once, with motion on too, and no exit is there to be seen.
PoetryMotion.family "dialogs" do
  press = [:press, '[data-action*="dialog#open"]']
  escape = %i[key escape]
  dialog = 'dialog[data-slot="dialog-content"]'
  sheet = 'dialog[data-slot="sheet-content"]'

  opens "Dialog", page: "dialog/default", part: dialog, open: press, close: escape,
                  entry: "enter", exit: "exit", forms: %i[forced kept]
  opens "Dialog the server opens", page: "dialog/opened_by_the_server", part: dialog, open: [:arrival],
                                   close: [:press, '[data-slot="dialog-close"]'], entry: "enter", exit: "exit"
  opens "Command Dialog", page: "command/dialog/default", part: dialog, open: press, close: escape,
                          entry: "enter", exit: "exit"
  opens "Alert Dialog", page: "alert_dialog/destructive_confirm", part: 'dialog[data-slot="alert-dialog-content"]',
                        open: press, close: escape, entry: "enter", exit: "exit"

  { "right" => "default", "left" => "left", "top" => "top", "bottom" => "bottom" }.each do |side, example|
    opens "Sheet from the #{side}", page: "sheet/#{example}", part: sheet,
                                    open: [:press, '[data-action*="sheet#open"]'], close: escape,
                                    entry: "enter", exit: "exit"
  end
  opens "Sheet the server opens", page: "sheet/opened_by_the_server", part: sheet, open: [:arrival],
                                  close: [:press, '[data-slot="sheet-close"]'], entry: "enter", exit: "exit"

  # Under 768px the sidebar is a dialog that slides in as a sheet does.
  opens "Sidebar in a narrow window", page: "sidebar/default", part: 'dialog[data-slot="sidebar-mobile"]',
                                      viewport: [600, 768], open: [:press, '[data-slot="sidebar-trigger"]'],
                                      close: escape, entry: "enter", exit: "exit"
end
