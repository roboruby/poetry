# frozen_string_literal: true

# The backdrop behind a dialog fades in and out with it: on the theme's
# keyframes behind a Dialog, an Alert Dialog, a Sheet and the Sidebar's
# dialog in a narrow window, and by a transition from a starting style
# behind a Drawer. A row here reads what the browser computed for the
# ::backdrop: as the dialog stands closed, where its backdrop is told how
# to go, and as it stands open, on the previews that open one as the page
# arrives, where it is told how to come. With motion on it declares the
# fade, and under the preference none.
#
# That a backdrop runs nothing under the preference is also held where
# each dialog is opened and closed (dialogs.rb and drawer.rb): what a
# backdrop runs is counted there as its dialog's own, and a fade would
# fail the row. What a Drawer's backdrop does frame by frame, and under a
# swipe, is rake test:drawer's to hold.
PoetryMotion.family "backdrop" do
  { "Dialog" => ["dialog", "default", 'dialog[data-slot="dialog-content"]'],
    "Alert Dialog" => ["alert_dialog", "destructive_confirm", 'dialog[data-slot="alert-dialog-content"]'],
    "Sheet" => ["sheet", "default", 'dialog[data-slot="sheet-content"]'] }.each do |name, (page, closed, part)|
    declares "#{name}'s backdrop as it comes",
             page: "#{page}/opened_by_the_server", part: part, pseudo: "::backdrop", moves: "enter"
    declares "#{name}'s backdrop as it goes",
             page: "#{page}/#{closed}", part: part, pseudo: "::backdrop", moves: "exit"
  end

  # Under 768px the sidebar is a dialog; no preview opens it as the page
  # arrives, so its backdrop is read as it stands closed.
  declares "Sidebar's backdrop in a narrow window, as it goes",
           page: "sidebar/default", part: 'dialog[data-slot="sidebar-mobile"]', viewport: [600, 768],
           pseudo: "::backdrop", moves: "exit"

  drawer = 'dialog[data-slot="drawer-content"]'
  declares "Drawer's backdrop as it stands open",
           page: "drawer/opened_by_the_server", part: drawer, pseudo: "::backdrop", moves: "opacity"
  declares "Drawer's backdrop as it stands closed",
           page: "drawer/default", part: drawer, pseudo: "::backdrop", moves: "opacity"
end
