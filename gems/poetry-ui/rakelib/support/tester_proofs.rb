# frozen_string_literal: true

require "tmpdir"
require_relative "motion_rows"
require_relative "hooked_entry"
require_relative "viewport_popup"

# The shipped interaction testers (lib/poetry/ui/testing) proven against
# poetry's own preview pages (and, for what needs Turbo, the dummy host's
# composer menu gate): one method per proof, each driving a
# component through the tester consumers will use and raising on any
# outcome the dommy tier pins - if a controller contract drifts, the
# tester (and every consumer test written through it) fails here first.
class PoetryTesterProofs
  # Each proof method with the name its result prints under.
  PROOFS = {
    select_mouse_sequence: "select drives the full mouse sequence",
    select_popup_height: "select popup opens to its list, never the trigger height",
    select_keyboard_sequence: "select drives the keyboard sequence",
    select_holds_several: "select on multiple adds options by pointer and by keyboard, stays open, lets one go " \
                          "and leaves alone an option already as asked",
    select_found_whatever_its_id: "select is found and driven whatever id it was given: one with a dot, a " \
                                  "bracket, a colon, a quote or a digit first",
    selects_keep_focus_after_a_press_outside: "select closed by a press outside leaves focus on its trigger, " \
                                              "under a modal one whatever the press was aimed at, and on the " \
                                              "control pressed beside one that is not modal",
    selects_open_on_the_chosen_option_under_a_resting_pointer: "select opened from the keyboard while the pointer " \
                                                               "rests where its list opens lands on the chosen " \
                                                               "option, and the pointer's first movement takes " \
                                                               "the highlight",
    selects_cut_a_long_value_with_an_ellipsis: "select cuts a value too long for its trigger with an ellipsis, " \
                                               "one label or several joined, in a trigger no taller than a " \
                                               "short value's, with the text at the start edge in either " \
                                               "direction",
    popovers_keep_focus_after_a_press_outside: "popover closed by a press outside leaves focus on its trigger " \
                                               "when the press lands on nothing that holds focus, and on the " \
                                               "control pressed beside one that is not modal",
    comboboxes_keep_focus_after_a_press_outside: "combobox closed by a press outside leaves focus on its trigger, " \
                                                 "or on its field where it holds several, when the press lands " \
                                                 "on nothing that holds focus, and on the control pressed beside it",
    menu_sequence: "menu opens, activates by pointer and by keyboard, and closes",
    menu_found_whatever_its_id: "menu is found and driven whatever id it was given: one with a dot, a bracket, " \
                                "a colon, a quote or a digit first",
    menu_chooses_the_item_named: "menu chooses the item whose label is the name given, beside items that hold the " \
                                 "name in theirs, takes part of a label only one item holds, and names the items " \
                                 "where several hold it or none does",
    menus_with_no_row_to_focus: "menu whose rows are all disabled takes focus itself from the keyboard, as a " \
                                "submenu whose rows are does, and the keys that close each still do",
    menus_open_on_their_first_row_under_a_resting_pointer: "menu opened from the keyboard while the pointer rests " \
                                                           "where a row opens lands on its first row and leaves " \
                                                           "a submenu there closed, and the pointer's first " \
                                                           "movement takes the highlight and opens it: a dropdown " \
                                                           "menu, a menubar and a context menu",
    menus_keep_focus_after_a_press_outside: "menu closed by a press outside leaves focus on its trigger when the " \
                                            "press lands on nothing that holds focus, and on the control pressed " \
                                            "beside a menu that is not modal",
    menus_rows_in_focus_hold_contrast: "menu rows in focus hold 4.5:1 for every word on them, in light and in " \
                                       "dark: an item, a checkbox item, a destructive item and a submenu's rows",
    popover_opens_against_a_trigger_given_an_id: "popover opens against its trigger whatever id the trigger was " \
                                                 "given: a word, an id a selector has to quote, a composed " \
                                                 "control's",
    dates_give_a_press_on_their_label_to_the_first_segment: "date, time and date-time field give a press on " \
                                                            "their label to the first segment, where the next " \
                                                            "key is typed, and a disabled one takes no focus",
    dialogs_play_their_exit_on_a_page_no_one_has_touched: "dialog the server opened, closed by Escape before " \
                                                          "anything else was pressed, plays its exit, and stays " \
                                                          "where an app refuses the Escape: a dialog, an alert " \
                                                          "dialog, a sheet and a drawer",
    dialog_keyboard_and_escape: "dialog opens by keyboard, Escape returns focus to the trigger",
    combobox_filter_and_commit: "combobox filters, commits by pointer and by keyboard, and closes",
    combobox_holds_several: "combobox on multiple opens from its chips, filters, picks and removes a chip",
    combobox_removes_the_chip_named: "combobox removes the chip whose text is the one given, beside a chip that " \
                                     "holds it in its own, and names the chips where none is",
    combobox_found_whatever_its_id: "combobox is found and driven whatever id it was given, for one value and for " \
                                    "several: one with a dot, a bracket, a colon, a quote or a digit first",
    checkbox_toggles_by_keyboard_and_pointer: "checkbox checks by keyboard, unchecks by pointer, reports its value",
    checkbox_is_pressed_below_the_fold: "checkbox takes the pointer's press from below the window's edge, on a " \
                                        "page that scrolls smoothly",
    checkbox_reports_what_the_form_submits: "checkbox reports what the form submits: in a field, disabled, " \
                                            "visual-only",
    composer_writes_and_sends: "composer writes its text, reflects emptiness and submits by key and by button",
    composer_reads_the_status: "composer reads idle, running and stopping from the slot, and presses Stop",
    composer_attaches_files: "composer attaches a file, lists it and removes it",
    composer_removes_the_chip_named: "composer removes the file and the reference whose name is the one given, " \
                                     "beside a chip that holds the name in its own, and a name that is no " \
                                     "chip's removes nothing and says which there are",
    composer_hands_focus_on_when_an_attachment_is_removed: "composer hands focus on when an attachment is removed " \
                                                           "from the keyboard, to the next chip's Remove and last " \
                                                           "to the paperclip; a pointer's press moves it to no " \
                                                           "control",
    file_input_hands_focus_on_when_a_chip_is_removed: "file input hands focus on when a chip is removed from the " \
                                                      "keyboard, to the next chip's Remove, the one before after " \
                                                      "the last, and the input when none is left; a pointer's " \
                                                      "press moves it to no control",
    file_input_hands_focus_on_when_the_selection_is_cleared: "file input hands focus to the native input when " \
                                                             "Clear selection is pressed with Enter or Space, a " \
                                                             "refused file's alone too; a pointer's press moves " \
                                                             "it to no control",
    composer_chooses_from_menus: "composer chooses a mention by keyboard and a reference by pointer",
    composer_chooses_an_option_whatever_its_name: "composer chooses an option whatever its name holds: an " \
                                                  "apostrophe, double quotes, both, a bracket or a backslash",
    composer_chooses_from_a_server_fed_menu: "composer chooses from a menu the server feeds: its answer as it " \
                                             "came, the newest word's, and options the page rendered",
    composer_keeps_the_page_when_a_menus_server_fails: "composer keeps the page and the draft when a menu's " \
                                                       "server answers with an error or without the frame",
    composer_takes_a_suggested_prompt: "composer takes a suggested prompt: one writes and sends, one only writes",
    composer_dictates_at_the_caret: "composer dictation writes what a scripted recognizer hears at the caret, " \
                                    "keeps focus in the field, wakes Send and stops on a second press",
    composer_dictation_yields_and_says_why: "composer dictation ends when the field is typed in, and says on the " \
                                            "page why it cannot listen",
    radio_group_chooses_by_keyboard_and_pointer: "radio group chooses by arrow key and by pointer, and reports " \
                                                 "what the form submits",
    radio_group_refuses_a_disabled_item: "radio group refuses a disabled item and names a value it does not have",
    radio_group_chooses_among_described_rows: "radio group with descriptions chooses by arrow key and by a label, " \
                                              "and a press on a description chooses nothing",
    tabs_activate_by_keyboard_and_pointer: "tabs activate by arrow key and by pointer, by value or by label, and " \
                                           "show the active panel",
    tabs_walk_a_vertical_list_past_a_disabled_tab: "tabs walk a vertical list past a disabled tab",
    tabs_found_whatever_their_ids: "tabs find the active panel whatever id the set and its values were given: one " \
                                   "with a dot, a bracket, a colon, a quote or a digit first",
    tree_opens_and_closes_a_parent: "tree opens a parent by keyboard and closes it by its toggle, showing and " \
                                    "hiding the rows under it",
    tree_selects_rows: "tree selects a row by keyboard and by its checkbox, a Shift range of showing rows, and " \
                       "refuses a disabled row",
    tree_keeps_one_row: "tree with a single selection lets the first row go when another is selected",
    tree_moves_a_row_by_button_and_keyboard: "tree moves a row among its siblings by button and by keyboard, " \
                                             "keeps focus on the row and a closed folder closed, and the " \
                                             "order on the page is the server's",
    tree_drags_a_row_and_refuses: "tree drags a row by its grip to a line among its siblings, and leaves " \
                                  "where it was a row the server refuses to move, saying so",
    tree_moves_a_row_to_another_parent: "tree moves a row to another parent by its Indent and Outdent buttons, " \
                                        "by their keys, by a drag onto a folder and by a drag to a line at a " \
                                        "level, and the server keeps each",
    tree_keeps_what_a_refusal_with_a_stream_says: "tree keeps what a refused move says, and what the server's " \
                                                  "stream wrote with it, when a refusal carries a Turbo " \
                                                  "Stream: no refresh follows, as one does after a bare refusal",
    tree_moves_a_row_the_server_answers_with_nothing: "tree moves a row when the server takes the move and " \
                                                      "answers 200 with nothing in it: it asks for the page, as " \
                                                      "after a 204, and says where the row went",
    tree_drags_a_row_to_a_level_in_right_to_left: "tree drags a row to a deeper and to a shallower level where " \
                                                  "text runs right to left, the pointer travelling toward the " \
                                                  "indent for deeper",
    trees_indent_from_the_start_edge: "tree rows indent from the edge text starts at, left to right and right to " \
                                      "left, in a plain tree and a grouped one: a closed parent's chevron points " \
                                      "the way the text runs and an open one's points down",
    trees_keep_their_parts_at_the_start_and_the_end: "reorderable tree keeps each row's grip at the start edge " \
                                                     "and its moves at the end edge in both directions, and " \
                                                     "starts the line a drag draws at the level's own indent",
    trees_forget_a_folder_that_lost_its_last_row: "tree row a person closed, or closed and opened again, says " \
                                                  "nothing of open or closed once its last child moved out, and " \
                                                  "is an open folder when a row goes under it again",
    trees_draw_a_folder_as_a_person_left_it: "tree draws a folder a person closed, or opened, as it says it is " \
                                             "once a refresh has morphed the page: its open mark and its " \
                                             "chevron's word go with aria-expanded",
    trees_keep_a_folder_closed_when_a_row_moves_past: "tree keeps a folder a person closed closed, and on the same " \
                                                      "node, when a row or a folder is moved past it, and opens " \
                                                      "and closes no other",
    trees_show_new_rows_as_their_folder_says: "tree hides a row the server adds under a folder a person closed, " \
                                              "shows one it adds under a folder they opened, and keeps one Tab " \
                                              "stop when the row that had it is gone, though no row can be moved",
    trees_keep_what_a_person_did_with_its_row: "tree keeps a folder a person closed closed, and no other, when the " \
                                               "server adds a row above it: a plain tree and a grouped one",
    trees_keep_focus_and_tab_on_a_persons_row: "tree keeps focus, and its one Tab stop, on the row a person is on " \
                                               "when the server adds a row above it or names another current",
    trees_post_the_rows_they_draw_selected: "tree posts the rows it draws selected after a refresh: the ones a " \
                                            "person selected with a row added above them, the one they chose " \
                                            "where a tree takes one and the server selects another, and the " \
                                            "server's on rows they left alone",
    trees_go_into_an_open_folder: "tree's opening arrow opens a closed row and, on an open one, goes to its first " \
                                  "child: a plain tree, a reorderable, a selecting and a grouped one, in both " \
                                  "reading directions",
    trees_leave_a_modified_arrow_to_the_browser: "tree leaves an arrow with Alt, Ctrl or Meta held to the browser: " \
                                                 "no focus moves and nothing opens or closes, in a plain tree and " \
                                                 "a reorderable one, and the arrow alone still does both",
    accordion_opens_one_and_closes_the_other: "accordion opens an item by keyboard and closes the one that was " \
                                              "open; a single one keeps its open item open",
    accordion_holds_several_open: "accordion on multiple holds several items open and closes one by pointer",
    data_table_selects_rows: "data table selects a row by keyboard, a Shift range and every row, and reads the " \
                             "header's mixed state",
    data_table_follows_sort_and_filter: "data table reads the sorted column, follows a heading's link and " \
                                        "submits the filter",
    tables_handles_say_the_width_drawn: "table handles say the width their column is drawn at: all of them when " \
                                        "the window narrows, the ones not used once one is, and the last " \
                                        "column's when the window widens again",
    tables_last_handle_moves_what_is_drawn: "table's last handle says a width between the bounds it says, to a " \
                                            "screen reader too, when its column is drawn past its maximum; a key " \
                                            "or a drag inward tells the page nothing while the container gives " \
                                            "the column that room, and one outward widens what is drawn",
    tables_select_all_draws_what_it_says: "data table's select-all box draws what it says: nothing with no " \
                                          "row chosen, a dash with some, a tick with all, and a press on the " \
                                          "dash chooses every row; a checkbox rendered mixed draws a tick " \
                                          "once it is pressed",
    tables_headings_start_where_their_cells_do: "table headings start on the side their cells start from, " \
                                                "left to right and right to left: a plain table's, a data " \
                                                "table's sort links and a resizable table's, and the " \
                                                "amounts end where text ends",
    tables_select_column_keeps_its_side: "table's select column keeps its boxes as far from the side a row " \
                                         "starts from, the header's in line with the rows', left to right " \
                                         "and right to left",
    text_sides_follow_the_direction: "words start on the side text starts from, left to right and right to " \
                                     "left: an accordion's trigger, the headers of a dialog and of a drawer, " \
                                     "an item's description, a marker, a select's value, an alert, a " \
                                     "field's description, a sidebar's button, a trace's line, a bubble's " \
                                     "button and an alert dialog's header",
    text_sides_sidebar_keeps_its_room: "sidebar's column stands over the room kept for it and beside the " \
                                       "page, and a row's badge at its end, left to right and right to left",
    text_sides_sidebar_takes_either_side: "sidebar on the right is the mirror of one on the left, its column, the " \
                                          "room kept for it, its rail and the page, its column covers none of " \
                                          "the page and its rail none of its rows: " \
                                          "each variant, each collapse mode, open and collapsed, left to right " \
                                          "and right to left",
    text_sides_parts_are_mirrored: "parts drawn right to left are the mirror of themselves left to right: " \
                                   "their padding, borders, corners, margins and places, in button groups, " \
                                   "toggle groups, inputs, tabs, an alert's action, a calendar's range, " \
                                   "pagination, a dialog, timelines, a reorderable list's rows, tags and an " \
                                   "avatar's badge",
    text_sides_submenus_open_where_they_point: "submenu's row points to the side its rows open on, stands its " \
                                               "chevron at the row's end, and opens at the arrow key of that " \
                                               "side and closes at the other, left to right and right to left: a " \
                                               "dropdown menu, a context menu and a menubar",
    text_sides_navigation_menu_turns_round: "navigation menu's panels hang from the edge text starts from, one " \
                                            "that leaves a shared popup too, and an arrow key goes to the " \
                                            "trigger on its side, left to right and right to left",
    text_sides_carousel_turns_round: "carousel's buttons and arrow keys go to the slide on their side, left to " \
                                     "right and right to left, and the slide comes to rest flush with the " \
                                     "edge text starts from",
    text_sides_pagers_point_outward: "pager's two chevrons each point to the side they stand on, Previous on " \
                                     "the side text starts from, left to right and right to left: a calendar " \
                                     "of one month and of two, a date picker, a pagination and a carousel",
    text_sides_calendar_keys_go_to_their_side: "calendar's arrow key goes to the day on its side, over the edge " \
                                               "of a month too, left to right and right to left",
    text_sides_questionnaire_keys_go_to_their_side: "questionnaire's arrow key does what the button on its side " \
                                                    "does, left to right and right to left",
    text_sides_resizable_goes_to_the_side_sent: "resizable's handle goes to the side of the arrow key pressed and " \
                                                "with the pointer that drags it, as far as it goes, and says " \
                                                "the size its first panel is drawn at, Home and End too, " \
                                                "left to right and right to left; a vertical one goes up " \
                                                "and down",
    text_sides_combobox_chips_keys_go_to_their_side: "combobox's arrow key goes to the chip on its side, from " \
                                                     "the input and from chip to chip, and the other one moves " \
                                                     "the caret in what is typed, left to right and right to left",
    text_sides_context_menu_opens_along_the_line: "context menu opens from the pointer towards the end of the " \
                                                  "line, and from the surface when the keyboard opens it, and " \
                                                  "to the other side at the window's edge, left to right and " \
                                                  "right to left; a side the caller names is the window's",
    reorderable_list_moves_by_button_and_keyboard: "reorderable list moves a row by button and by keyboard, " \
                                                   "keeps focus, and the order on the page is the server's",
    reorderable_list_drags_and_refuses: "reorderable list drags a row by its grip, and puts back a move the " \
                                        "server refuses, saying so",
    reorderable_list_keeps_what_a_refusal_with_a_stream_says: "reorderable list keeps what a refused move says, " \
                                                              "and what the server's stream wrote with it, " \
                                                              "when a refusal carries a Turbo Stream: no " \
                                                              "refresh follows, as one does after a bare refusal",
    reorderable_list_moves_a_row_the_server_answers_with_nothing: "reorderable list moves a row when the server " \
                                                                  "takes the move and answers 200 with nothing " \
                                                                  "in it: it asks for the page, as after a 204, " \
                                                                  "and says where the row went",
    moves_keep_a_tree_busy_until_a_refusal_is_written: "moves keep a tree busy until what a refused move says is " \
                                                       "on its status row: through the morph of a refresh no " \
                                                       "frame reads it as no longer busy with the row still empty",
    moves_keep_a_list_busy_until_a_refusal_is_written: "moves keep a reorderable list busy until what a refused " \
                                                       "move says is on its status line: through the morph of a " \
                                                       "refresh no frame reads it as no longer busy with the " \
                                                       "line still empty",
    motion_carousel_asks_for_no_smooth_scroll: "carousel asks the browser for a smooth scroll where motion is " \
                                               "allowed and for none where it is reduced, by the system or by " \
                                               "data-motion on <html>, and goes to its next slide either way",
    motion_message_scroller_jumps_at_once: "message scroller's own button jumps to the end smoothly where motion " \
                                           "is allowed and at once where it is reduced, by the system or by " \
                                           "data-motion on <html>",
    motion_list_slides_no_row_that_makes_way: "reorderable list slides the rows that make way for a held row " \
                                              "where motion is allowed and moves them at once where it is " \
                                              "reduced, by the system or by data-motion on <html>",
    motion_drawer_does_not_give: "drawer pulled up against its open edge gives where motion is allowed and stays " \
                                 "where it is where motion is reduced, by the system or by data-motion on <html>",
    motion_variants_follow_the_page: "motion variants follow the page: an app's own element wearing motion-off: " \
                                     "is stilled where motion is reduced and nowhere else, by the system or by " \
                                     "data-motion on <html>",
    motion_loading_text_shimmers_as_the_page_says: "motion of loading text: a trace step's title, an " \
                                                   "attachment's and an app's own words shimmer where motion is " \
                                                   "allowed and are plain text where it is reduced, by the " \
                                                   "system or by data-motion on <html>",
    sheets_enter_from_their_starting_style: "sheet styled through the starting-style hook comes in from where " \
                                            "that style puts it, and never steps away from rest on the way",
    sidebars_enter_from_their_starting_style: "sidebar's dialog for a narrow window, styled through the " \
                                              "starting-style hook, comes in from where that style puts it",
    navigation_menus_ease_their_popup_in: "navigation menu's popup comes in from the starting style a theme " \
                                          "gives it, by one whole transition of its opacity and one of its " \
                                          "scale, and stands still on a cold open where a theme gives it none",
    navigation_menus_keep_their_popup_drawn_through_a_change: "navigation menu's popup goes from the size it " \
                                                              "had to the size of the panel that takes the " \
                                                              "first one's place, and is never drawn smaller " \
                                                              "than both",
    navigation_menus_ease_their_popup_out: "navigation menu's popup leaves in the ending style a theme gives it, " \
                                           "at the size it had, by one whole transition of its opacity and one " \
                                           "of its scale as long as the theme says, and is gone at once " \
                                           "where a theme gives it none",
    navigation_menus_move_as_long_as_the_theme_says: "navigation menu's panel, its viewport's positioner and its " \
                                                     "trigger's chevron move " \
                                                     "for as long as a theme says, and for their own length " \
                                                     "where a theme names none",
    navigation_menus_stay_open_through_a_press: "navigation menu stays open at a trigger pressed by the pointer " \
                                                "that came to it, from another panel or from none, in the " \
                                                "viewport and under each trigger, and the next press closes it",
    registration_guard_passes: "registration guard finds every poetry controller registered",
    registration_guard_names_the_stray: "registration guard names an unregistered poetry controller"
  }.freeze

  # A theme's own length for a navigation menu's panel, its viewport's
  # positioner and its trigger's chevron, in the layer a theme is in,
  # written as duration-150 compiles; the ported themes' rule for a panel
  # names one, which this has to outweigh.
  THEMED_LENGTH_CSS = <<~CSS
    @layer base {
      nav [data-slot]:is([data-slot="navigation-menu-content"], [data-slot="navigation-menu-positioner"]),
      .cn-navigation-menu-trigger-icon {
        --tw-duration: 150ms; transition-duration: 150ms;
      }
    }
  CSS

  # A navigation menu's chevron, which goes by an icon's name inside its trigger.
  CHEVRON = 'navigation-menu-trigger"] [data-slot="icon'

  # The parts whose words a theme places, each with a page that shows it.
  TEXT_PARTS = {
    "accordion/default" => ".cn-accordion-trigger", "dialog/default" => ".cn-dialog-header",
    "drawer/default" => ".cn-drawer-header", "item/default" => ".cn-item-description",
    "marker/default" => ".cn-marker", "select/default" => ".cn-select-value",
    "alert/default" => ".cn-alert", "fieldset/default" => ".cn-field-description",
    "sidebar/default" => ".cn-sidebar-menu-button", "trace/with_detail" => "[data-slot='trace-collapsible-trigger']",
    "bubble/quick_reply_button" => "[data-slot='bubble-content']",
    "alert_dialog/destructive_confirm" => ".cn-alert-dialog-header"
  }.freeze

  # The previews whose parts are the mirror of themselves right to left,
  # and which of their parts are read.
  MIRRORED_PARTS = {
    "button_group/default" => "[data-slot]", "button_group/with_text_prefix" => "[data-slot]",
    "toggle_group/segmented" => "[data-slot]", "native_select/default" => "[data-slot], svg",
    "input_group/default" => "[data-slot]", "tabs/vertical_with_disabled" => "[data-slot]",
    "alert/with_action" => "[data-slot]", "calendar/range" => "[data-slot], button",
    "pagination/default" => "[data-slot]", "dialog/default" => "[data-slot]",
    "bubble/with_reactions" => "[data-slot]",
    "carousel/spacing" => "[data-slot]",
    "timeline/default" => "[data-slot]", "timeline/horizontal" => "[data-slot]",
    "reorderable_list/default" => "[data-slot]", "tag_group/default" => "[data-slot]",
    "avatar/small_with_badge" => "[data-slot]"
  }.freeze

  # The menus that have submenus: the preview, the press that opens the
  # menu, and the family's part names.
  SUBMENUS = {
    "dropdown_menu/default" => [:click, "dropdown-menu"], "context_menu/default" => [:right_click, "context-menu"],
    "menubar/default" => [:click, "menubar"]
  }.freeze

  # The arrow key that goes on and the one that goes back, by direction.
  ARROWS = { "ltr" => %i[right left], "rtl" => %i[left right] }.freeze

  # The pages with a Previous and a Next that are chevrons, and what is
  # pressed first to show them.
  PAGERS = {
    "calendar/default" => nil, "calendar/two_months" => nil,
    "date_picker/default" => "[data-slot='popover-trigger']", "pagination/default" => nil,
    "carousel/spacing" => nil
  }.freeze

  # Every shell the sidebar gate draws on one side.
  SIDEBARS = %w[sidebar floating inset].product(%w[offcanvas icon none], %w[true false]).freeze

  # A point of the previews' window that no preview draws on.
  NOWHERE = [700, 500].freeze

  # Ids an app writes that are not one word: a record's path, a form
  # field's name, a namespace, a number first, and every mark at once.
  QUOTED_IDS = ["user.plan", "user[plan]", "account:plan", "1st", "o'neil \"b\" c\\d"].freeze

  # Proofs driven through the browser session.
  def initialize(session)
    @session = session
  end

  # The select through its mouse sequence: closed at birth, options listed, a pick commits.
  def select_mouse_sequence
    visit("/previews/poetry/ui/select/default")
    select = Poetry::Ui::Testing::Select.new(root_for("select"), session: @session)

    count_input
    raise "born open" if select.open?
    raise "options #{select.options}" unless select.options == %w[Apple Banana Blueberry Grapes Pineapple]
    raise "an open select's open did not answer the tester" unless select.open.equal?(select)

    # Another option's text holds "Apple" too: the pick is the option whose whole text it is.
    relabel("[data-value='banana'] [data-slot='select-item-text']", "Not Apple")
    raise "a pick did not answer the tester" unless select.select_option("Apple").equal?(select)
    raise "a pick returned before the popup had closed" unless now?("[data-slot='select-content'][data-closed]")
    raise "native value #{select.value.inspect}" unless select.value == "apple"
    raise "value text #{select.text.inspect}" unless select.text == "Apple"
    raise "a pick by pointer sent keys: #{input_seen}" unless input_seen.first.zero?
  end

  # The open popup sizes to its list. Five ~32px items cannot fit a
  # trigger-height popup (the collapse class, a hard height on the
  # viewport). Goldens never see open popups; this proof does.
  def select_popup_height
    visit("/previews/poetry/ui/select/default")
    select = Poetry::Ui::Testing::Select.new(root_for("select"), session: @session)

    raise "open did not answer the tester" unless select.open.equal?(select)
    raise "open returned before the popup was open and placed" unless
      now?("[data-slot='select-content'][data-open][data-side]")

    popup_height, item_count = @session.evaluate_script(<<~JS)
      [document.querySelector('[data-slot="select-content"][data-open]')?.getBoundingClientRect()?.height || 0,
       document.querySelectorAll('[data-slot="select-item"]').length]
    JS
    raise "popup #{popup_height}px for #{item_count} items - collapsed to trigger height" if popup_height < 100

    count_input
    raise "close did not answer the tester" unless select.close.equal?(select)
    raise "close returned before the popup had closed" unless now?("[data-slot='select-content'][data-closed]")
    raise "still open" if select.open?
    raise "a closed select's close did not answer the tester" unless select.close.equal?(select)
    raise "closing sent #{input_seen.first} keys, where one Escape closes it" unless input_seen.first == 1
  end

  # The select through its keyboard sequence.
  def select_keyboard_sequence
    visit("/previews/poetry/ui/select/default")
    select = Poetry::Ui::Testing::Select.new(root_for("select"), session: @session)

    count_input
    select.select_option("Blueberry", via: :keyboard)
    raise "native value #{select.value.inspect}" unless select.value == "blueberry"
    raise "a pick by keyboard pressed the pointer: #{input_seen}" unless input_seen.last.zero?

    # The last of three, none disabled: a walk one press short does not reach it.
    visit("/previews/poetry/ui/select/small")
    small = Poetry::Ui::Testing::Select.new(root_for("select"), session: @session)
    small.select_option("50", via: :keyboard)
    raise "native value #{small.value.inspect}" unless small.value == "50"

    said = refusal(Capybara::ElementNotFound) { small.select_option("75", via: :keyboard) }
    raise "an option that is not there: #{said.inspect}" unless
      said == 'no option "75" reached by the arrow keys - options: ["10", "25", "50"]'

    # An open list starts on the chosen option and does not wrap: one before it is walked up to.
    visit("/previews/poetry/ui/select/valued")
    valued = Poetry::Ui::Testing::Select.new(root_for("select"), session: @session)
    valued.select_option("Apple", via: :keyboard)
    raise "native value #{valued.value.inspect}" unless valued.value == "apple"
  end

  # A select, by pointer and by keyboard, under each id a selector has to
  # quote. The popup's id is made from the select's, and the tester finds
  # the popup by it.
  def select_found_whatever_its_id
    each_quoted_id("select", <<~ERB) do |root, given|
      <%= poetry_select(id: given, name: "plan", "aria-label": "Plan") do |select| %>
        <% select.with_item(value: "free") { "Free" } %>
        <% select.with_item(value: "pro") { "Pro" } %>
      <% end %>
    ERB
      select = Poetry::Ui::Testing::Select.new(root, session: @session)
      picked = [select.select_option("Pro").value, select.select_option("Free", via: :keyboard).value]
      raise "#{given}: picked #{picked}" unless picked == %w[pro free]
      raise "#{given}: options #{select.options}" unless select.options == %w[Free Pro]
      raise "#{given}: still open" if select.close.open?
    end
  end

  # A select that takes several: a pick joins the list and leaves the popup
  # up, an option is let go again, and one already as asked is not pressed.
  def select_holds_several
    visit("/previews/poetry/ui/select/multiple")
    select = Poetry::Ui::Testing::Select.new(root_for("select"), session: @session)
    chosen = ->(value, said) { "[data-slot='select-item'][data-value='#{value}'][aria-selected='#{said}']" }
    raise "one value at birth: #{select.multiple?.inspect}" unless select.multiple? == true
    raise "value at birth: #{select.value}" unless select.value == %w[cat dog]
    raise "text at birth: #{select.text.inspect}" unless select.text == "Dog, Cat"

    # Another option's text holds "Kangaroo" too: the pick is the option whose whole text it is.
    count_input
    relabel("[data-value='cat'] [data-slot='select-item-text']", "Not Kangaroo")
    raise "a pick did not answer the tester" unless select.select_option("Kangaroo").equal?(select)
    raise "a pick returned before the option was chosen" unless now?(chosen.call("kangaroo", true))
    raise "closed after a pick" unless select.open?
    raise "value #{select.value}" unless select.value == %w[cat dog kangaroo]
    raise "text #{select.text.inspect}" unless select.text == "Dog, Not Kangaroo, Kangaroo"
    raise "a pick by pointer, the trigger then the option: #{input_seen}" unless input_seen == [0, 2]

    # An option already as asked is not pressed: a press would toggle it.
    select.select_option("Dog")
    raise "an option in the list was pressed: #{input_seen}" unless input_seen == [0, 2]
    raise "letting an option go did not answer the tester" unless select.deselect_option("Dog").equal?(select)
    raise "letting go returned before the option was out" unless now?(chosen.call("dog", false))
    raise "value #{select.value}" unless select.value == %w[cat kangaroo]
    raise "closed after letting an option go" unless select.open?

    select.deselect_option("Dog")
    raise "an option already out was pressed: #{input_seen}" unless input_seen == [0, 3]
    raise "value #{select.value}" unless select.value == %w[cat kangaroo]

    # Closed, it is opened first, and the keyboard walks to the option and toggles it with Enter.
    select.close
    raise "letting go by keyboard did not answer the tester" unless
      select.deselect_option("Kangaroo", via: :keyboard).equal?(select)
    raise "value #{select.value}" unless select.value == %w[cat]

    select.select_option("Dog", via: :keyboard)
    raise "value #{select.value}" unless select.value == %w[cat dog]
    raise "text #{select.text.inspect}" unless select.text == "Not Kangaroo, Dog"
    raise "moves by keyboard pressed the pointer: #{input_seen}" unless input_seen.last == 3
    raise "closed after a pick by keyboard" unless select.open?

    # Closed again, the pointer opens it to let an option go.
    select.close
    select.deselect_option("Not Kangaroo")
    raise "value #{select.value}" unless select.value == %w[dog]

    select.close
    raise "still open" if select.open?

    # A select of one value lets none go, and says so before it presses anything.
    visit("/previews/poetry/ui/select/valued")
    one = Poetry::Ui::Testing::Select.new(root_for("select"), session: @session)
    said = refusal(Capybara::ExpectationNotMet) { one.deselect_option("Banana") }
    raise "letting go of the one value: #{said.inspect}" unless
      said == "the select takes one value and lets none go - select another option in its place"
    raise "it opened to say so" if one.open?
    raise "value #{one.value.inspect}" unless one.value == "banana"
  end

  # Where focus is once a press outside has closed a select. A select is
  # modal unless told otherwise: the page takes no press under it, so every
  # press outside lands on nothing and focus stays with the trigger, as it
  # does after Escape, and the control aimed at is not pressed. One that is
  # not modal lets the press through: a control takes focus and keeps it,
  # and a press on nothing leaves focus on the trigger. Left to the
  # browser, each press on nothing ended with focus on the page body. No
  # preview renders a select that is not modal, so the proof writes the
  # controller's value before it opens one.
  def selects_keep_focus_after_a_press_outside
    closed = "[data-slot='select-content'][data-closed]"
    visit("/previews/poetry/ui/select/valued")
    select = Poetry::Ui::Testing::Select.new(root_for("select"), session: @session)
    add_a_button_beside
    count_presses_of_the_button_beside

    %i[mouse keyboard].each do |via|
      unfocus
      select.open(via: via)
      press_at(*NOWHERE)
      @session.assert_selector(closed, visible: :all)
      raise "opened by #{via}, a press on nothing left focus on #{focused}" unless focus_reaches?("select-trigger")
    end

    select.open
    press_at(*centre_of("#beside"))
    @session.assert_selector(closed, visible: :all)
    raise "a press on a button under a modal select left focus on #{focused}" unless
      focus_reaches?("select-trigger")
    raise "a button under a modal select was pressed" unless presses_of_the_button_beside.zero?
    raise "a press outside changed the value to #{select.value.inspect}" unless select.value == "banana"

    visit("/previews/poetry/ui/select/multiple")
    several = Poetry::Ui::Testing::Select.new(root_for("select"), session: @session)
    several.select_option("Kangaroo")
    press_at(*NOWHERE)
    @session.assert_selector(closed, visible: :all)
    raise "a press outside a select of several left focus on #{focused}" unless focus_reaches?("select-trigger")
    raise "a press outside a select of several left #{several.value}" unless several.value == %w[cat dog kangaroo]

    visit("/previews/poetry/ui/select/valued")
    @session.execute_script(<<~JS)
      document.querySelector("[data-slot='select']").setAttribute("data-poetry--core--select-modal-value", "false")
    JS
    plain = Poetry::Ui::Testing::Select.new(root_for("select"), session: @session)
    add_a_button_beside
    count_presses_of_the_button_beside
    plain.open
    press_at(*NOWHERE)
    @session.assert_selector(closed, visible: :all)
    raise "a press on nothing beside a select that is not modal left focus on #{focused}" unless
      focus_reaches?("select-trigger")

    plain.open
    press_at(*centre_of("#beside"))
    @session.assert_selector(closed, visible: :all)
    raise "a press on a button beside a select that is not modal left focus on #{focused}" unless
      @session.has_selector?("#beside:focus")
    raise "the button beside a select that is not modal was pressed #{presses_of_the_button_beside} times" unless
      presses_of_the_button_beside == 1
  end

  # A select opened from the keyboard while the pointer rests where its
  # list opens. A browser sends the row that comes to stand under a resting
  # pointer the events of a pointer entering it, with no movement, and the
  # select followed them: focus went to that row, where it goes to the
  # chosen option when the pointer is away. The proof waits for the browser
  # to have sent the row its event before it reads where focus is, and then
  # moves the pointer three pixels within the row, which takes the
  # highlight as any movement onto a row does.
  def selects_open_on_the_chosen_option_under_a_resting_pointer
    visit("/previews/poetry/ui/select/valued")
    select = Poetry::Ui::Testing::Select.new(root_for("select"), session: @session)
    mouse = @session.driver.browser.mouse
    row = "[data-slot='select-item'][data-value='blueberry']"
    on_option = -> { @session.evaluate_script("document.activeElement.getAttribute('data-value')") }
    @session.execute_script(<<~JS)
      window.__entered = []
      document.addEventListener("pointerover", (event) => {
        const option = event.target.closest("[data-slot='select-item']")
        if (option) window.__entered.push(option.getAttribute("data-value"))
      }, true)
    JS

    mouse.move(x: 900, y: 600)
    select.open(via: :keyboard)
    raise "opened with the pointer away, focus was on #{on_option.call.inspect}" unless on_option.call == "banana"

    left, top = centre_of(row)
    select.close
    raise "a row took the pointer's events with the pointer away" unless
      @session.evaluate_script("window.__entered").empty?

    mouse.move(x: left, y: top)
    select.open(via: :keyboard)
    entered = Timeout.timeout(Capybara.default_max_wait_time) do
      sleep 0.05 until @session.evaluate_script("window.__entered").include?("blueberry")
      true
    rescue Timeout::Error
      false
    end
    raise "the browser sent the row under the resting pointer no event: the proof saw nothing" unless entered
    raise "opened under a resting pointer, focus was on #{on_option.call.inspect}" unless on_option.call == "banana"

    mouse.move(x: left + 3, y: top + 1)
    raise "the pointer's first movement left focus on #{on_option.call.inspect}" unless
      @session.has_selector?("#{row}:focus")

    selects_keep_the_keyboards_row_when_the_list_scrolls_under_the_pointer(mouse, on_option)
  end

  # The other way a row comes to stand under a pointer that is not moving:
  # the arrow keys scroll the list. In a window too short for the list, the
  # pointer moves onto the second row, which takes the highlight, and rests
  # there while six arrows walk down: the list scrolls, the browser sends
  # the row now under the pointer the events of a pointer entering it, and
  # focus stays where the keys put it. The select followed those events and
  # threw the keyboard back to the row under the pointer.
  def selects_keep_the_keyboards_row_when_the_list_scrolls_under_the_pointer(mouse, on_option)
    window = @session.driver.browser
    window.resize(width: POETRY_BROWSER_VIEWPORT.first, height: 330)
    visit("/previews/poetry/ui/select/scrollable")
    select = Poetry::Ui::Testing::Select.new(root_for("select"), session: @session)
    @session.execute_script(<<~JS)
      window.__entered = []
      document.addEventListener("pointerover", (event) => {
        const option = event.target.closest("[data-slot='select-item']")
        if (option) window.__entered.push(option.getAttribute("data-value"))
      }, true)
    JS
    mouse.move(x: 900, y: 300)
    select.open(via: :keyboard)
    left, top = centre_of("[data-slot='select-item'][data-value='cst']")
    mouse.move(x: left - 2, y: top)
    mouse.move(x: left, y: top)
    raise "the pointer moved onto a row and focus was on #{on_option.call.inspect}" unless
      @session.has_selector?("[data-slot='select-item'][data-value='cst']:focus")

    @session.execute_script("window.__entered = []")
    walked = %w[mst pst gmt cet eet west].map do |value|
      type(:down)
      @session.has_selector?("[data-slot='select-item'][data-value='#{value}']:focus", wait: 1) || on_option.call
    end
    sent = Timeout.timeout(Capybara.default_max_wait_time) do
      sleep 0.05 while @session.evaluate_script("window.__entered").empty?
      true
    rescue Timeout::Error
      false
    end
    raise "the list never scrolled a row under the resting pointer: the proof saw nothing" unless sent
    raise "six arrows down from the second row were thrown back by a resting pointer: #{walked}" unless
      walked.all?(true) && on_option.call == "west"
  ensure
    window&.resize(width: POETRY_BROWSER_VIEWPORT.first, height: POETRY_BROWSER_VIEWPORT.last)
  end

  # A value too long for its trigger. The value span was a flex box clamped
  # to one line: the trigger never wraps, so there was no second line to
  # elide, and the text was clipped bare. It is a block that truncates: the
  # proof reads the styles a browser needs to draw the ellipsis, that the
  # text really is cut, and that the trigger is as tall and as wide as it
  # was told. The pictures of the same preview show the ellipsis itself.
  # In a right-to-left select the text still starts at the right edge.
  def selects_cut_a_long_value_with_an_ellipsis
    visit("/previews/poetry/ui/select/valued")
    short = select_values_read.first
    raise "a short value is cut: #{short}" if short["cut"]

    visit("/previews/poetry/ui/select/long_value")
    read = select_values_read
    raise "the preview holds #{read.size} selects" unless read.size == 2

    read.each do |value|
      drawn = value.values_at("display", "overflow", "textOverflow", "whiteSpace")
      raise "#{value["text"].inspect} is styled #{drawn}" unless drawn == %w[block hidden ellipsis nowrap]
      raise "#{value["text"].inspect} is not cut in a trigger #{value["width"]} wide" unless value["cut"]
      next if [value["width"], value["height"]] == [192, short["height"]]

      raise "the trigger of #{value["text"].inspect} is #{value["width"]} by #{value["height"]}, a short value's " \
            "is #{short["height"]} tall"
    end

    visit("/previews/poetry/ui/select/rtl")
    @session.execute_script("document.querySelector('[data-slot=\"select-trigger\"]').style.width = '12rem'")
    rtl = select_values_read.first
    raise "right to left, the text ends #{rtl["gapAtRight"]}px from the value's right edge" unless
      rtl["gapAtRight"].abs < 1 && rtl["gapAtLeft"] > 20
  end

  # A sheet given an entry of its own through the starting-style hook: a
  # transition from its own width outside the window. With motion on, the
  # first frame draws it there and no frame after is further from rest
  # than the one before; one transition runs whole. With the attribute put
  # on after showModal() it was drawn at rest, dipped toward its starting
  # style and was back two frames later (rakelib/support/hooked_entry.rb
  # says how the page is dressed and judged).
  def sheets_enter_from_their_starting_style
    PoetryHookedEntry.new(@session).hold("/previews/poetry/ui/sheet/default", slot: "sheet-content", from: "100%",
                                                                              opener: '[data-action*="sheet#open"]')
  end

  # The sidebar's dialog for a narrow window is shown as a sheet is, from
  # the left edge, and holds the same.
  def sidebars_enter_from_their_starting_style
    PoetryHookedEntry.new(@session).hold("/previews/poetry/ui/sidebar/default",
                                         slot: "sidebar-mobile", from: "-100%",
                                         opener: '[data-slot="sidebar-trigger"]', window: [600, 768])
  end

  # The popup of a navigation menu's viewport on a cold open. The eight
  # ported themes start it at nine tenths of its size and transparent, and
  # it wears that for its first two frames; what eases it from there is
  # the dictionary's transition, which named the popup's width and height
  # alone, so the popup stood two frames transparent and was then at rest
  # at once. The proof holds, with motion on, that the first frame draws
  # it at the starting style, that no frame after is fainter or smaller
  # than the one before, and that its opacity and its scale each run one
  # transition, whole. In a theme that gives the popup no starting style
  # it holds first that nothing moves, and then the entry on a page
  # dressed as a ported theme dresses it; run with a ported theme's assets
  # (POETRY_THEME=luma) it holds the theme's own entry
  # (rakelib/support/viewport_popup.rb).
  def navigation_menus_ease_their_popup_in
    PoetryViewportPopup.new(@session).enters
  end

  # The popup of a navigation menu's viewport while a second panel takes
  # the first one's place. The popup is as large as the panel it shows,
  # and eases from one size to the other. It read the size it had after
  # the panel that was leaving had been lifted out of flow, when a popup
  # sized by its panel measures nothing: every change began at 0 by 0, and
  # the popup grew out of nothing over the panel coming in. With motion on,
  # no frame of the change draws the popup narrower than the narrower of
  # the two sizes or shorter than the shorter.
  def navigation_menus_keep_their_popup_drawn_through_a_change
    PoetryViewportPopup.new(@session).keeps_its_size_through_a_change
  end

  # The popup of a navigation menu's viewport as the menu closes. The
  # eight ported themes end it at nine tenths of its size and transparent,
  # and its positioner was hidden in the same breath as it was told to
  # close, so no frame ever drew that. The proof holds, with motion on,
  # that the popup is drawn on its way out, fainter and smaller with every
  # frame and never fallen in on itself as the panel in it is lifted out
  # of flow, and that its opacity and its scale each run one transition,
  # whole, over the theme's own 0.15 s and not the dictionary's 0.35. In a
  # theme that gives the popup no ending style it holds first that the
  # popup is gone at once, and then the exit on a page dressed as a ported
  # theme dresses it (rakelib/support/viewport_popup.rb).
  def navigation_menus_ease_their_popup_out
    PoetryViewportPopup.new(@session).leaves
  end

  # How long a navigation menu's panel, its viewport's positioner and its
  # trigger's chevron take is the theme's to say, as its popup's length
  # is: theirs won over any a theme gave. With motion on the proof reads
  # what the browser computed, first with the lengths the component has
  # where a theme names none (a panel under its trigger, 0.3 s by
  # transition and by keyframes; in the viewport, 0.35 s; the chevron,
  # 0.3 s), then with a theme's own.
  def navigation_menus_move_as_long_as_the_theme_says
    prefer("no-preference")
    { "default" => ["navigation-menu-content", "0.3s", "0.3s"],
      "viewport" => ["navigation-menu-content", "0.35s", nil] }.each do |page, (part, transition, keyframes)|
      visit("/previews/poetry/ui/navigation_menu/#{page}")
      lasts!(page, part, transition, keyframes)
      lasts!(page, "navigation-menu-positioner", "0.35s", nil) if page == "viewport"
      lasts!(page, CHEVRON, "0.3s", nil)
      @session.execute_script(PoetryHookedEntry::DRESS_JS, THEMED_LENGTH_CSS)
      lasts!("themed #{page}", part, "0.15s", ("0.15s" if keyframes))
      lasts!("themed #{page}", "navigation-menu-positioner", "0.15s", nil) if page == "viewport"
      lasts!("themed #{page}", CHEVRON, "0.15s", nil)
    end
  ensure
    prefer("reduce")
  end

  # A press on a trigger as a hand makes one: the pointer comes to it,
  # stays a moment and presses. Its arrival has opened the panel by then,
  # and the press closed it again: whoever pressed a second trigger to see
  # its panel was left with no menu at all. The press now leaves the panel
  # open and the one after it closes it. Enter on a trigger has no arrival
  # behind it: it closes the panel it finds open.
  def navigation_menus_stay_open_through_a_press
    products = '[aria-controls$="panel-products"]'
    company = '[aria-controls$="panel-company"]'
    visit("/previews/poetry/ui/navigation_menu/viewport")
    [[products, "from none"], [company, "from another panel"]].each do |trigger, from|
      press_as_a_hand(trigger)
      raise "#{trigger}, #{from}, was closed by the press that asked for it" unless expanded == [trigger]
    end
    @session.find(company).click
    raise "a second press left #{expanded.inspect} open" unless wait_for { expanded.empty? }

    visit("/previews/poetry/ui/navigation_menu/default")
    first = "[data-slot='navigation-menu-trigger']"
    press_as_a_hand(first)
    raise "a panel under its trigger was closed by the press that asked for it" unless
      @session.has_selector?("#{first}[aria-expanded='true']")

    type(:enter)
    raise "Enter left the panel open" unless @session.has_selector?("#{first}[aria-expanded='false']")
  end

  # Where focus is once a press outside has closed a popover. A popover is
  # not modal unless told so: the press reaches the page, a control takes
  # focus and keeps it, and a press on nothing leaves focus on the trigger.
  # Under a modal one the page takes no press, so every press outside lands
  # on nothing: focus stays with the trigger, as it does after Escape, and
  # the control aimed at is not pressed. Left to the browser, each press on
  # nothing ended with focus on the page body.
  def popovers_keep_focus_after_a_press_outside
    trigger = "[data-slot='popover-trigger']"
    open = "[data-slot='popover-content'][data-open]"
    closed = "[data-slot='popover-content'][data-closed]"
    opened = lambda do
      press_at(*centre_of(trigger))
      @session.assert_selector(open)
      raise "an open popover left focus on #{focused}" unless
        @session.has_selector?("[data-slot='popover-content'] :focus")
    end

    visit("/previews/poetry/ui/popover/default")
    add_a_button_beside
    count_presses_of_the_button_beside
    opened.call
    press_at(*NOWHERE)
    @session.assert_selector(closed, visible: :all)
    raise "a press on nothing beside a popover left focus on #{focused}" unless focus_reaches?("popover-trigger")

    opened.call
    press_at(*centre_of("#beside"))
    @session.assert_selector(closed, visible: :all)
    raise "a press on a button beside a popover left focus on #{focused}" unless
      @session.has_selector?("#beside:focus")
    raise "the button beside a popover was pressed #{presses_of_the_button_beside} times" unless
      presses_of_the_button_beside == 1

    visit("/previews/poetry/ui/popover/modal")
    add_a_button_beside
    count_presses_of_the_button_beside
    opened.call
    press_at(*NOWHERE)
    @session.assert_selector(closed, visible: :all)
    raise "a press on nothing under a modal popover left focus on #{focused}" unless
      focus_reaches?("popover-trigger")

    @session.execute_script("document.querySelector(arguments[0]).focus()", trigger)
    type(:Enter)
    @session.assert_selector(open)
    press_at(*centre_of("#beside"))
    @session.assert_selector(closed, visible: :all)
    raise "opened by keyboard, a press on a button under a modal popover left focus on #{focused}" unless
      focus_reaches?("popover-trigger")
    raise "a button under a modal popover was pressed" unless presses_of_the_button_beside.zero?
  end

  # Where focus is once a press outside has closed a combobox. It is not
  # modal unless told so: the press reaches the page, a control takes focus
  # and keeps it, and a press on nothing leaves focus on the trigger, or on
  # the field's own input where the combobox holds several values and has
  # no trigger. That is where Escape leaves it. Left to the browser, a
  # press on nothing ended with focus on the page body.
  def comboboxes_keep_focus_after_a_press_outside
    closed = "[data-slot='combobox-content'][data-closed]"
    { "default" => "combobox-trigger", "multiple" => "combobox-chip-input" }.each do |example, holder|
      visit("/previews/poetry/ui/combobox/#{example}")
      combobox = Poetry::Ui::Testing::Combobox.new(root_for("combobox"), session: @session)
      add_a_button_beside
      count_presses_of_the_button_beside
      chosen = combobox.value

      combobox.open
      press_at(*NOWHERE)
      @session.assert_selector(closed, visible: :all)
      raise "#{example}: a press on nothing left focus on #{focused}" unless focus_reaches?(holder)
      raise "#{example}: focus back on the field opened it again" if combobox.open?

      combobox.open
      press_at(*centre_of("#beside"))
      @session.assert_selector(closed, visible: :all)
      raise "#{example}: a press on a button beside left focus on #{focused}" unless
        @session.has_selector?("#beside:focus")
      raise "#{example}: the button beside was pressed #{presses_of_the_button_beside} times" unless
        presses_of_the_button_beside == 1
      raise "#{example}: a press outside changed the value to #{combobox.value.inspect}" unless combobox.value == chosen
    end
  end

  # The menu activates an item by pointer and by keyboard, lists its
  # items, and settles closed.
  def menu_sequence
    visit("/previews/poetry/ui/dropdown_menu/default")
    menu = Poetry::Ui::Testing::Menu.new(root_for("dropdown_menu"), session: @session)
    count_input
    record_menu_choices

    raise "born open" if menu.open?
    raise "a closed menu's close did not answer the tester" unless menu.close.equal?(menu)
    raise "closing a closed menu sent keys: #{input_seen}" unless input_seen.first.zero?

    # A choice opens the closed menu itself.
    raise "a choice did not answer the tester" unless menu.choose("Billing").equal?(menu)
    raise "chose #{menu_choices}" unless menu_choices == ["Billing"]
    raise "a choice by pointer sent keys: #{input_seen}" unless input_seen.first.zero?
    raise "still open after a choice" if menu.open?

    items = menu.items
    labels = items.map { |item| item.lines.first.strip }
    raise "items #{items}" unless labels == ["Profile", "Billing", "Settings", "API", "Log out"]
    raise "an open menu's open did not answer the tester" unless menu.open.equal?(menu)
    raise "close did not answer the tester" unless menu.close.equal?(menu)
    raise "close returned before the menu had closed" unless now?("[data-slot='dropdown-menu-content'][data-closed]")

    count_input
    unfocus
    raise "opening by keyboard did not answer the tester" unless menu.open(via: :keyboard).equal?(menu)
    raise "open returned before the menu was open and placed" unless
      now?("[data-slot='dropdown-menu-content'][data-open][data-side]")

    # An item with a shortcut is named by its label, as the pointer finds it.
    menu.choose("Settings", via: :keyboard)
    raise "chose #{menu_choices}" unless menu_choices == %w[Billing Settings]
    raise "a choice by keyboard pressed the pointer: #{input_seen}" unless input_seen.last.zero?

    # The arrows pass a disabled item.
    said = refusal(Capybara::ElementNotFound) { menu.choose("API", via: :keyboard) }
    raise "a disabled item: #{said.inspect}" unless
      said == "no option \"API\" reached by the arrow keys - options: #{items.inspect}"
  end

  # A menu under each id a selector has to quote, as the select above.
  def menu_found_whatever_its_id
    each_quoted_id("dropdown-menu", <<~ERB) do |root, given|
      <%= poetry_dropdown_menu(id: given) do |menu| %>
        <% menu.with_trigger { "Open" } %>
        <% menu.with_item { "Rename" } %>
        <% menu.with_item { "Archive" } %>
      <% end %>
    ERB
      menu = Poetry::Ui::Testing::Menu.new(root, session: @session)
      record_menu_choices
      menu.choose("Archive").choose("Rename", via: :keyboard)
      raise "#{given}: chose #{menu_choices}" unless menu_choices == %w[Archive Rename]
      raise "#{given}: items #{menu.items}" unless menu.items == %w[Rename Archive]
      raise "#{given}: still open" if menu.close.open?
    end
  end

  # Items that hold one another's names, the one asked for after the
  # others: its label is its name, with or without a shortcut beside it, and
  # an item that holds the name in its own label or in the line under it is
  # passed by. "Inb" stands in one item alone, whose label a badge follows.
  def menu_chooses_the_item_named
    each_quoted_id("dropdown-menu", <<~ERB, ids: ["row"]) do |root, _given|
      <%= poetry_dropdown_menu(id: given) do |menu| %>
        <% menu.with_trigger { "Open" } %>
        <% menu.with_item(description: "Archive under another name") { "Rename" } %>
        <% menu.with_item { "Unarchive and Archive" } %>
        <% menu.with_item(shortcut: "⌘A") { "Archive" } %>
        <% menu.with_item { safe_join(["Inbox", tag.span("12")]) } %>
      <% end %>
    ERB
      menu = Poetry::Ui::Testing::Menu.new(root, session: @session)
      no_items_name = %w[Arch Print]
      record_menu_choices
      %i[mouse keyboard].each do |via|
        menu.choose("Archive", via: via)
        menu.choose("Inb", via: via)
        raise "by #{via}: chose #{menu_choices}" unless menu_choices.last(2) == %w[Archive Inbox]

        said = no_items_name.map { |name| refusal(Capybara::ElementNotFound) { menu.choose(name, via: via) } }
        raise "by #{via}: #{said}" unless
          said == ["\"Arch\" is part of several menu items and the label of none - items: #{menu.items.inspect}",
                   "\"Print\" is no menu item - items: #{menu.items.inspect}"]

        menu.close
      end
      raise "chose #{menu_choices}" unless menu_choices == %w[Archive Inbox] * 2
    end
  end

  # A menu whose rows are all disabled (a list with nothing in it yet is
  # drawn as one), then a submenu whose rows are. The key that opens each
  # puts focus on the level itself: left where it was, the arrows and the
  # arrow that closes a submenu would go to the level above.
  def menus_with_no_row_to_focus
    visit("/previews/poetry/ui/dropdown_menu/default")
    menu = Poetry::Ui::Testing::Menu.new(root_for("dropdown_menu"), session: @session)
    disable_rows("[data-slot='dropdown-menu-content'] [data-poetry-collection-item]")
    unfocus

    menu.open(via: :keyboard)
    raise "a menu with no row to focus left focus on #{focused_slot}" unless focus_reaches?("dropdown-menu-content")

    type(:down, :up)
    raise "an arrow moved focus to #{focused_slot}" unless focused_slot == "dropdown-menu-content"

    menu.close
    raise "Escape left focus on #{focused_slot}" unless focus_reaches?("dropdown-menu-trigger")

    visit("/previews/poetry/ui/dropdown_menu/default")
    menu = Poetry::Ui::Testing::Menu.new(root_for("dropdown_menu"), session: @session)
    disable_rows("[data-slot='dropdown-menu-sub-content'] [data-poetry-collection-item]")
    unfocus
    menu.open(via: :keyboard)
    type(:down, :down, :down)
    raise "three arrows reached #{focused_slot}" unless focused_slot == "dropdown-menu-sub-trigger"

    type(:right)
    @session.assert_selector("[data-slot='dropdown-menu-sub-content'][data-open]")
    raise "a submenu with no row to focus left focus on #{focused_slot}" unless
      focus_reaches?("dropdown-menu-sub-content")

    type(:left)
    @session.assert_no_selector("[data-slot='dropdown-menu-sub-content'][data-open]")
    raise "the arrow that closes a submenu left focus on #{focused_slot}" unless
      focus_reaches?("dropdown-menu-sub-trigger")
    raise "the arrow that closes a submenu closed the menu" unless menu.open?
  end

  # A menu opened from the keyboard while the pointer rests where one of
  # its rows opens. A browser sends the row that comes to stand under a
  # resting pointer the events of a pointer entering it, with no movement,
  # and the menus followed them: focus went to that row, where it goes to
  # the first when the pointer is away, and a submenu's row opened its
  # submenu. The row here is a submenu's, so both are read. The proof waits
  # for the browser to have sent the row its event, and a while longer than
  # a submenu waits for the pointer to stay; then it moves the pointer
  # three pixels within the row.
  def menus_open_on_their_first_row_under_a_resting_pointer
    %w[dropdown-menu menubar context-menu].each do |menu|
      visit("/previews/poetry/ui/#{menu.tr("-", "_")}/default")
      mouse = @session.driver.browser.mouse
      row = "[data-slot='#{menu}-content'][data-open] [data-slot='#{menu}-sub-trigger']"
      submenu = "[data-slot='#{menu}-sub-content'][data-open]"
      note_rows_entered
      mouse.move(x: 1000, y: 740)
      open_menu_by_keyboard(menu)
      first = focused_row
      left, top = centre_of(row)
      raise "#{menu}: a row took the pointer's events with the pointer away" unless rows_entered.empty?

      type(:Escape)
      @session.assert_no_selector("[data-slot='#{menu}-content'][data-open]")

      mouse.move(x: left, y: top)
      open_menu_by_keyboard(menu)
      raise "#{menu}: the browser sent the row under the resting pointer no event: the proof saw nothing" unless
        wait_for { rows_entered.include?(@session.find(row).text) }

      sleep 0.3
      raise "#{menu}: opened under a resting pointer, focus is on #{focused_row.inspect}, not #{first.inspect}" unless
        focused_row == first
      raise "#{menu}: a resting pointer opened a submenu" if @session.has_selector?(submenu, wait: 0)

      mouse.move(x: left + 3, y: top + 1)
      raise "#{menu}: the pointer's first movement left focus on #{focused_row.inspect}" unless
        @session.has_selector?("#{row}:focus")
      raise "#{menu}: a pointer that moved onto a submenu's row did not open it" unless @session.has_selector?(submenu)
    end
  end

  # Where focus is once a press outside has closed a menu. A modal menu
  # (the dropdown's default) lets the page take no press, so every press
  # outside it lands on nothing and focus stays with the trigger, as it
  # does after Escape. A menu that is not modal (a menubar's) lets the
  # press through: a control takes focus, and a press on nothing leaves
  # it on the trigger. Left to the browser, each press on nothing ended
  # with focus on the page body.
  def menus_keep_focus_after_a_press_outside
    visit("/previews/poetry/ui/dropdown_menu/default")
    menu = Poetry::Ui::Testing::Menu.new(root_for("dropdown_menu"), session: @session)
    add_a_button_beside

    %i[mouse keyboard].each do |via|
      unfocus
      menu.open(via: via)
      press_at(*NOWHERE)
      raise "a press outside left the menu open" if menu.open?(wait: 2)
      raise "opened by #{via}, a press on nothing left focus on #{focused}" unless
        focus_reaches?("dropdown-menu-trigger")
    end

    menu.open
    press_at(*centre_of("#beside"))
    raise "a press on a button under a modal menu left it open" if menu.open?(wait: 2)
    raise "a press on a button under a modal menu left focus on #{focused}" unless
      focus_reaches?("dropdown-menu-trigger")

    visit("/previews/poetry/ui/menubar/default")
    add_a_button_beside
    file = "[data-slot='menubar-trigger'][aria-expanded='true']"
    press_at(*centre_of("[data-slot='menubar-trigger']"))
    @session.assert_selector("[data-slot='menubar-content'][data-open]")
    press_at(*NOWHERE)
    @session.assert_no_selector(file)
    raise "a press on nothing beside a menubar left focus on #{focused}" unless focus_reaches?("menubar-trigger")

    press_at(*centre_of("[data-slot='menubar-trigger']"))
    @session.assert_selector("[data-slot='menubar-content'][data-open]")
    type(:down)
    press_at(*centre_of("#beside"))
    @session.assert_no_selector(file)
    raise "a press on a button beside a menubar left focus on #{focused}" unless
      @session.has_selector?("#beside:focus")
  end

  # The words on a row in focus, against the fill the row wears then. The
  # accessibility walk reads every preview at rest and never puts focus
  # on a row, so a hint or a destructive label too faint on that fill
  # passed it: in the default theme the hint was 3.96:1 and the
  # destructive label 3.82:1 in light mode. Here each row of an open menu
  # takes focus in turn, and of a submenu, and axe reads the contrast of
  # the menu with it there, in light and then in dark.
  def menus_rows_in_focus_hold_contrast
    low = []
    visit("/previews/poetry/ui/dropdown_menu/default")
    Poetry::Ui::Testing::Menu.new(root_for("dropdown_menu"), session: @session).open
    low.concat(faint_rows("dropdown menu"))
    press_at(*centre_of("[data-slot='dropdown-menu-sub-trigger']"))
    @session.assert_selector("[data-slot='dropdown-menu-sub-content'][data-open]")
    low.concat(faint_rows("dropdown menu's submenu", "[data-slot='dropdown-menu-sub-content'][data-open]"))

    %w[default destructive].each do |example|
      visit("/previews/poetry/ui/context_menu/#{example}")
      left, top = centre_of("[data-slot='context-menu-trigger']")
      @session.driver.browser.mouse.click(x: left, y: top, button: :right)
      @session.assert_selector("[data-slot='context-menu-content'][data-open]")
      low.concat(faint_rows("context menu (#{example})"))
    end

    visit("/previews/poetry/ui/menubar/default")
    press_at(*centre_of("[data-slot='menubar-trigger']"))
    @session.assert_selector("[data-slot='menubar-content'][data-open]")
    low.concat(faint_rows("menubar"))

    raise "too faint on a row in focus: #{low.join("; ")}" unless low.empty?
  end

  # A Popover whose trigger was given an id of the caller's. The popper
  # finds the trigger by a selector written from its id, so the panel opens
  # where it opens for a trigger left the id the Popover gives it: under
  # the trigger, centred on it. With a selector that found nothing the
  # panel opened at the window's edge. No preview gives a trigger an id,
  # so each Popover is rendered here and put on a preview's page.
  def popover_opens_against_a_trigger_given_an_id
    plain = popover_against_trigger("popover.with_trigger(variant: :outline) { \"Open\" }")
    raise "a popover with no id of the caller's opened #{plain.inspect} from its trigger" unless
      plain[0].between?(1, 12) && plain[1].zero?

    {
      "a word" => "popover.with_trigger(id: \"account\", variant: :outline) { \"Open\" }",
      "an id with a dot and a colon" => "popover.with_trigger(id: \"account.menu:1\", variant: :outline) { \"Open\" }",
      "an id that begins with a digit" => "popover.with_trigger(\"id\" => \"1st\", variant: :outline) { \"Open\" }"
    }.each do |id, trigger|
      placed = popover_against_trigger(trigger)
      raise "given #{id}, the panel opened #{placed.inspect} from its trigger, not #{plain.inspect}" unless
        placed == plain
    end

    button = "popover.with_trigger(compose: true%s) { |wiring| tag.button(\"Open\", type: \"button\", **wiring) }"
    composed = popover_against_trigger(format(button, ""))
    placed = popover_against_trigger(format(button, ", id: \"workspace\""))
    raise "composed and given an id, the panel opened #{placed.inspect} from its trigger, not #{composed.inspect}" if
      placed != composed
    raise "a composed trigger's panel opened #{composed.inspect} from it" unless
      composed[0].between?(1, 12) && composed[1].zero?
  end

  # A press on the field's label. The label names the native input, which
  # holds the form's value out of sight, so the browser gives focus to it:
  # focus was nowhere a person could see and a typed digit went nowhere.
  # The first segment takes it, and the digit is typed there. No preview
  # draws a label, so one is put on the page for the field's input. A
  # disabled input takes no focus from its label, nor do its segments.
  def dates_give_a_press_on_their_label_to_the_first_segment
    { "date_field/default" => "month", "date_field/with_value" => "month", "date_field/localized" => "day",
      "time_field/default" => "hour", "date_time_field/default" => "month",
      "date_field/disabled" => nil }.each do |example, first|
      visit("/previews/poetry/ui/#{example}")
      @session.execute_script(<<~JS)
        const input = document.querySelector("[data-slot$='-field-input']")
        document.body.insertAdjacentHTML("beforeend",
          `<label id="label" for="${input.id}" style="position: fixed; right: 40px; bottom: 40px">When</label>`)
      JS
      press_at(*centre_of("#label"))
      if first.nil?
        raise "#{example}: a press on the label left focus on #{focused}" unless focused == "the page body"

        next
      end

      segment = "[data-slot='date-field-segment'][data-type='#{first}']"
      raise "#{example}: a press on the label left focus on #{focused}" unless
        @session.has_selector?("#{segment}:focus")

      type("2")
      typed = @session.find(segment).text
      raise "#{example}: 2 typed after a press on the label reads #{typed.inspect}" unless typed.to_i == 2
    end
  end

  # A dialog the server opened, and Escape as the first thing a person
  # does. Until something else was pressed on a page a browser lets no
  # script refuse the cancel an Escape sends, so it closed the dialog at
  # once and the exit never ran. Motion is on here: under the preference
  # there is no exit to miss. Each frame says whether the dialog is still
  # open while it says closed, which is the exit under way. Then the same
  # with an app that refuses the cancel, as it can on any other page.
  def dialogs_play_their_exit_on_a_page_no_one_has_touched
    prefer("no-preference")
    { "dialog" => "dialog-content", "alert_dialog" => "alert-dialog-content", "sheet" => "sheet-content",
      "drawer" => "drawer-content" }.each do |example, slot|
      dialog = "dialog[data-slot='#{slot}']"
      visit("/previews/poetry/ui/#{example}/opened_by_the_server")
      @session.assert_selector("#{dialog}[open][data-open]")
      sleep 0.6 # its entrance
      note_frames_leaving(dialog)
      raise "#{example}: the page was touched: the proof sees nothing" if
        @session.evaluate_script("navigator.userActivation.hasBeenActive")

      type(:Escape)
      @session.assert_selector("#{dialog}:not([open])", visible: :all)
      frames = @session.evaluate_script("window.__leaving")
      raise "#{example}: Escape closed it with no exit: #{frames} frames of it leaving" unless frames > 3
      raise "#{example}: the page is still locked" if
        @session.evaluate_script("document.body.style.overflow") == "hidden"

      visit("/previews/poetry/ui/#{example}/opened_by_the_server")
      @session.assert_selector("#{dialog}[open][data-open]")
      @session.execute_script(<<~JS, dialog)
        document.querySelector(arguments[0]).addEventListener("cancel", (event) => {
          event.preventDefault()
          event.stopImmediatePropagation()
        }, true)
      JS
      type(:Escape)
      sleep 0.5
      raise "#{example}: an app refused the Escape and it closed" unless
        @session.has_selector?("#{dialog}[open][data-open]")
    end
  ensure
    prefer("reduce")
  end

  # Counts, from here on, the frames that draw a dialog open while its
  # state says closed.
  def note_frames_leaving(dialog)
    @session.execute_script(<<~JS, dialog)
      const dialog = document.querySelector(arguments[0])
      window.__leaving = 0
      const frame = () => {
        if (dialog.open && dialog.hasAttribute("data-closed")) window.__leaving += 1
        requestAnimationFrame(frame)
      }
      requestAnimationFrame(frame)
    JS
  end

  # The dialog opens from the keyboard and Escape hands focus back to the trigger.
  def dialog_keyboard_and_escape
    visit("/previews/poetry/ui/dialog/default")
    dialog = Poetry::Ui::Testing::Dialog.new(root_for("dialog"), session: @session)

    chained(dialog, dialog.open(via: :keyboard))
    raise "not open" unless dialog.open?

    chained(dialog, dialog.close)
    focused_action = @session.evaluate_script(
      "document.activeElement && document.activeElement.getAttribute('data-action')"
    )
    raise "focus not returned to the trigger" unless focused_action.to_s.include?("#open")
  end

  # The mouse is given a place in the window, so the scroll that brings the
  # box there is done before the place is read. Ferrum's Chrome scrolls at
  # once whatever a page asks for: here a scroll that does not say it is to
  # be at once comes later, as a smooth one does in a person's.
  def checkbox_is_pressed_below_the_fold
    visit("/previews/poetry/ui/checkbox/default")
    @session.execute_script(<<~JS)
      for (const side of ["afterbegin", "beforeend"]) document.body.insertAdjacentHTML(side, "<div style='height: 3000px'></div>")
      const scroll = Element.prototype.scrollIntoView
      Element.prototype.scrollIntoView = function (how) {
        how?.behavior === "instant" ? scroll.call(this, how) : setTimeout(() => scroll.call(this, how), 200)
      }
    JS
    checkbox = Poetry::Ui::Testing::Checkbox.new(root_for("checkbox"), session: @session)
    checkbox.check
    raise "a press on a box below the window's edge did not check it" unless checkbox.checked?
  end

  # The checkbox checks from the keyboard (Space), unchecks from the
  # pointer, and reports what the form would submit either way.
  def checkbox_toggles_by_keyboard_and_pointer
    visit("/previews/poetry/ui/checkbox/default")
    checkbox = Poetry::Ui::Testing::Checkbox.new(root_for("checkbox"), session: @session)

    raise "checked at birth" if checkbox.checked?

    chained(checkbox, checkbox.check(via: :keyboard))
    raise "not checked after Space" unless checkbox.checked?
    raise "checked value #{checkbox.value.inspect}" unless checkbox.value == "1"

    chained(checkbox, checkbox.uncheck)
    raise "still checked after the press" if checkbox.checked?
    raise "unchecked value #{checkbox.value.inspect}" unless checkbox.value == "0"

    chained(checkbox, checkbox.toggle)
    raise "a toggle left it unchecked" unless checkbox.checked?
  end

  # The value is what the form submits: the same answers when the root is
  # an element around the control, nothing from a disabled control (checked
  # or not), nothing from a control with no input behind it.
  def checkbox_reports_what_the_form_submits
    visit("/previews/poetry/ui/checkbox/in_a_field")
    field = Poetry::Ui::Testing::Checkbox.new("[data-slot='field']", session: @session)
    raise "field: checked value #{field.value.inspect}" unless field.value == "1"

    field.uncheck
    raise "field: unchecked value #{field.value.inspect}" unless field.value == "0"

    visit("/previews/poetry/ui/checkbox/disabled_checked")
    locked = Poetry::Ui::Testing::Checkbox.new(root_for("checkbox"), session: @session)
    raise "disabled and checked reads as unchecked" unless locked.checked?
    raise "disabled value #{locked.value.inspect}" unless locked.value.nil?

    visit("/previews/poetry/ui/checkbox/visual_only")
    bare = Poetry::Ui::Testing::Checkbox.new(root_for("checkbox"), session: @session)
    raise "visual-only value #{bare.value.inspect}" unless bare.value.nil?
  end

  # The combobox filters on typed text and commits the pick to the native value.
  def combobox_filter_and_commit
    visit("/previews/poetry/ui/combobox/default")
    combobox = Poetry::Ui::Testing::Combobox.new(root_for("combobox"), session: @session)

    count_input
    raise "born open" if combobox.open?
    raise "a closed combobox's close did not answer the tester" unless combobox.close.equal?(combobox)

    # Filtering opens the closed popup itself, and narrows what it shows.
    raise "filtering did not answer the tester" unless combobox.filter("re").equal?(combobox)
    raise "shown after filtering: #{combobox_shown}" unless combobox_shown == ["Remix"]

    # Another option's text holds "Remix" too: the pick is the option whose whole text it is.
    combobox.filter("")
    relabel("[data-slot='combobox-item'][data-value='astro'] [data-slot='combobox-item-text']", "Not Remix")
    raise "a pick did not answer the tester" unless combobox.select_option("Remix").equal?(combobox)
    raise "native value #{combobox.value.inspect}" unless combobox.value == "remix"
    raise "a pick by pointer sent keys beyond the two typed: #{input_seen}" unless input_seen.first == 2

    raise "opening did not answer the tester" unless combobox.open.equal?(combobox)
    raise "open returned before the popup was open and placed" unless
      now?("[data-slot='combobox-content'][data-open][data-side]")
    raise "an open combobox's open did not answer the tester" unless combobox.open.equal?(combobox)
    raise "close did not answer the tester" unless combobox.close.equal?(combobox)
    raise "close returned before the popup had closed" unless now?("[data-slot='combobox-content'][data-closed]")

    # By keyboard, to an option before the chosen one: the list opens on "Remix".
    count_input
    unfocus
    combobox.select_option("SvelteKit", via: :keyboard)
    raise "native value #{combobox.value.inspect}" unless combobox.value == "sveltekit"
    raise "a pick by keyboard pressed the pointer: #{input_seen}" unless input_seen.last.zero?

    said = refusal(Capybara::ElementNotFound) { combobox.select_option("Rails", via: :keyboard) }
    raise "an option that is not there: #{said.inspect}" unless
      said == "no option \"Rails\" reached by the arrow keys - options: #{combobox_shown.inspect}"
  end

  # A multiple combobox has no trigger button: its chips' inline input
  # opens it and filters it, a pick adds a chip and leaves the popup up.
  def combobox_holds_several
    visit("/previews/poetry/ui/combobox/multiple")
    combobox = Poetry::Ui::Testing::Combobox.new(root_for("combobox"), session: @session)
    raise "chips at birth: #{combobox.chips}" unless combobox.chips == %w[SvelteKit Remix]
    raise "value at birth: #{combobox.value}" unless combobox.value == %w[sveltekit remix]

    combobox.filter("a")
    raise "shown after filtering: #{combobox_shown}" unless combobox_shown == ["Astro"]

    combobox.select_option("Astro")
    raise "chips #{combobox.chips}" unless combobox.chips == %w[SvelteKit Remix Astro]
    raise "closed after a pick" unless combobox.open?

    raise "removing a chip did not answer the tester" unless combobox.remove_chip("Remix").equal?(combobox)
    raise "chips #{combobox.chips}" unless combobox.chips == %w[SvelteKit Astro]
    raise "value #{combobox.value}" unless combobox.value == %w[sveltekit astro]

    combobox.close
    combobox.select_option("Nuxt.js", via: :keyboard)
    raise "value #{combobox.value}" unless combobox.value.sort == %w[astro nuxt.js sveltekit]
  end

  # Another chip holds "Remix" in its own text: the one removed is the chip
  # whose whole text it is, and a part of a text removes nothing.
  def combobox_removes_the_chip_named
    visit("/previews/poetry/ui/combobox/multiple")
    combobox = Poetry::Ui::Testing::Combobox.new(root_for("combobox"), session: @session)
    @session.execute_script("document.querySelector(arguments[0]).firstChild.textContent = 'Not Remix'",
                            "[data-slot='combobox-chip'][data-value='sveltekit']")
    raise "chips #{combobox.chips}" unless combobox.chips == ["Not Remix", "Remix"]

    combobox.remove_chip("Remix")
    raise "value #{combobox.value}" unless combobox.value == %w[sveltekit]

    said = refusal(Capybara::ElementNotFound) { combobox.remove_chip("Remix") }
    raise "a chip that is gone: #{said.inspect}" unless said == 'no chip "Remix" - chips: ["SvelteKit"]'
    raise "value #{combobox.value}" unless combobox.value == %w[sveltekit]
  end

  # A combobox of one value and of several under each id a selector has to
  # quote: the tester finds the list by its id, and the popup from it.
  def combobox_found_whatever_its_id
    [false, true].each do |several|
      each_quoted_id("combobox", <<~ERB) do |root, given|
        <%= poetry_combobox(id: given, name: "plan", multiple: #{several}, "aria-label": "Plan") do |combobox| %>
          <% combobox.with_item(value: "free") { "Free" } %>
          <% combobox.with_item(value: "pro") { "Pro" } %>
        <% end %>
      ERB
        combobox = Poetry::Ui::Testing::Combobox.new(root, session: @session)
        combobox.select_option("Pro").select_option("Free", via: :keyboard)
        wanted = several ? %w[free pro] : "free"
        raise "#{given}: picked #{combobox.value.inspect}" unless wait_for { combobox.value == wanted }
        raise "#{given}: still open" if combobox.close.open?
      end
    end
  end

  # The composer takes text, follows it with its emptiness, and both
  # ways of sending reach the message form once each.
  def composer_writes_and_sends
    visit("/previews/poetry/ui/composer/default")
    composer = Poetry::Ui::Testing::Composer.new(root_for("composer"), session: @session)
    raise "empty at birth expected" unless composer.empty? && composer.status == :idle

    chained(composer, composer.write("Hello there"))
    raise "text #{composer.text.inspect}" unless composer.text == "Hello there"
    raise "still empty with text" if composer.empty?

    # A send by keyboard gives the field focus itself.
    count_composer_submits
    unfocus
    chained(composer, composer.send_message)
    chained(composer, composer.send_message(via: :mouse))
    submits = @session.evaluate_script("window.__composerSubmits")
    raise "submits #{submits.inspect}" unless submits == %w[composer-form composer-form]

    chained(composer, composer.write(""))
    raise "not empty after clearing" unless composer.empty?
  end

  # The slot's three states read back, and Stop submits its own form.
  def composer_reads_the_status
    visit("/previews/poetry/ui/composer/stopping")
    stopping = Poetry::Ui::Testing::Composer.new(root_for("composer"), session: @session)
    raise "stopping read as #{stopping.status.inspect}" unless stopping.status == :stopping

    visit("/previews/poetry/ui/composer/running")
    composer = Poetry::Ui::Testing::Composer.new(root_for("composer"), session: @session)
    raise "running read as #{composer.status.inspect}" unless composer.status == :running && composer.running?
    raise "idle? while running" if composer.idle?

    count_composer_submits
    chained(composer, composer.stop)
    submits = @session.evaluate_script("window.__composerSubmits")
    raise "stop submitted #{submits.inspect}" unless submits == ["composer-running-stop"]

    visit("/previews/poetry/ui/composer/running")
    again = Poetry::Ui::Testing::Composer.new(root_for("composer"), session: @session)
    count_composer_submits
    count_input
    chained(again, again.stop(via: :keyboard))
    submits = @session.evaluate_script("window.__composerSubmits")
    raise "stop by keyboard submitted #{submits.inspect}" unless submits == ["composer-running-stop"]
    raise "stop by keyboard pressed the pointer: #{input_seen}" unless input_seen.last.zero?
  end

  # A file attached through the composer's input shows as a chip, makes
  # the message sendable, and leaves by its remove button.
  def composer_attaches_files
    visit("/previews/poetry/ui/composer/with_attachments")
    composer = Poetry::Ui::Testing::Composer.new(root_for("composer"), session: @session)

    Dir.mktmpdir("poetry-composer") do |dir|
      file = File.join(dir, "plan.pdf")
      File.binwrite(file, "%PDF-1.4\n%%EOF\n")
      chained(composer, composer.attach([Pathname(file)]))
    end
    raise "attachments #{composer.attachments.inspect}" unless composer.attachments == ["plan.pdf"]
    raise "files alone should not be empty" if composer.empty?

    chained(composer, composer.remove_attachment("plan.pdf"))
    raise "still attached: #{composer.attachments.inspect}" unless composer.attachments.empty? && composer.empty?
  end

  # Chips that hold one another's names, the one asked for last.
  def composer_removes_the_chip_named
    visit("/previews/poetry/ui/composer/with_attachments")
    composer = Poetry::Ui::Testing::Composer.new(root_for("composer"), session: @session)
    drop_files("[data-slot='composer']", "old plan.pdf", "plan.pdf")
    composer.remove_attachment("plan.pdf")
    raise "attachments #{composer.attachments.inspect}" unless composer.attachments == ["old plan.pdf"]

    said = refusal(Capybara::ElementNotFound) { composer.remove_attachment("plan.pdf") }
    raise "a file that is gone: #{said.inspect}" unless said == 'no chip "plan.pdf" - chips: ["old plan.pdf"]'
    raise "attachments #{composer.attachments.inspect}" unless composer.attachments == ["old plan.pdf"]

    composer.remove_attachment("old plan.pdf")
    said = refusal(Capybara::ElementNotFound) { composer.remove_attachment("plan.pdf") }
    raise "with no file left: #{said.inspect}" unless said == 'no chip "plan.pdf" - chips: []'

    drop_files("[data-slot='composer']", "plan.pdf", "notes.pdf", "plan.pdf")
    chained(composer, composer.remove_attachment("plan.pdf"))
    raise "one of two files of one name: #{composer.attachments.inspect}" unless
      composer.attachments == ["notes.pdf", "plan.pdf"]

    visit("/previews/poetry/ui/composer/with_menus")
    composer = Poetry::Ui::Testing::Composer.new(root_for("composer"), session: @session)
    composer.choose("#", "Q3 plan.pdf")
    relabel("[data-slot='composer-references'] [data-slot='attachment-title']", "Old Roadmap.md")
    composer.choose("#", "Roadmap.md").remove_reference("Roadmap.md")
    raise "references #{composer.references.inspect}" unless composer.references == ["Old Roadmap.md"]

    composer.choose("#", "Q3 plan.pdf")
    relabel("[data-slot='composer-references'] [data-slot='attachment-title']", "Roadmap.md")
    composer.choose("#", "Roadmap.md")
    names = composer.references
    chained(composer, composer.remove_reference("Roadmap.md"))
    raise "one of two references of one name: #{names.inspect}, then #{composer.references.inspect}" unless
      names.count("Roadmap.md") > 1 && composer.references.count("Roadmap.md") == names.count("Roadmap.md") - 1
  end

  # A chip's Remove pressed from the keyboard goes with its chip, and a
  # removed element drops focus to the page: it is handed on instead, to
  # the Remove of the chip that follows and, with none left, to the
  # paperclip (the composer's file input is hidden). A pointer's press
  # hands nothing on: focus hidden on the next Remove would let a stray
  # Space take that file too.
  def composer_hands_focus_on_when_an_attachment_is_removed
    visit("/previews/poetry/ui/composer/with_attachments")
    composer = Poetry::Ui::Testing::Composer.new(root_for("composer"), session: @session)
    root = "[data-slot='composer']"
    drop_files(root, "plan.pdf", "notes.pdf")
    raise "attachments #{composer.attachments.inspect}" unless composer.attachments == %w[plan.pdf notes.pdf]

    focus_remove_of(root, "plan.pdf")
    type_key(:enter)
    focus_rests_on("remove of notes.pdf", "Enter on the first chip's Remove")
    type_key(:space)
    focus_rests_on("composer-attach", "Space on the only chip's Remove")
    raise "still attached: #{composer.attachments.inspect}" unless composer.attachments.empty?

    drop_files(root, "plan.pdf", "notes.pdf")
    @session.execute_script("document.querySelector(arguments[0] + ' textarea').focus()", root)
    press_remove_of(root, "plan.pdf")
    raise "the press removed #{composer.attachments.inspect}" unless composer.attachments == ["notes.pdf"]

    focus_rests_on("the page", "a pointer's press on a chip's Remove")
  end

  # The File Input has no tester: the page is driven as a person drives
  # it, files by a drop and the chips' buttons by Tab, Enter and Space.
  # Focus is handed on from a chip removed by keyboard: to the Remove of
  # the chip that follows, to the one before when the last chip went, and
  # to the native input when none is left. A pointer's press hands
  # nothing on.
  def file_input_hands_focus_on_when_a_chip_is_removed
    visit("/previews/poetry/ui/file_input/dropzone")
    zone = "[data-slot='file-input']"
    drop_files(zone, "a.png", "b.png", "c.png")

    @session.execute_script("document.querySelector(arguments[0] + ' input[type=file]').focus()", zone)
    type_key(:tab)
    focus_rests_on("remove of a.png", "Tab from the native input")
    type_key(:enter)
    focus_rests_on("remove of b.png", "Enter on the first chip's Remove")
    type_key(:tab)
    focus_rests_on("remove of c.png", "Tab from the first chip's Remove")
    type_key(:space)
    focus_rests_on("remove of b.png", "Space on the last chip's Remove")
    type_key(:enter)
    focus_rests_on("file-input-control", "Enter on the only chip's Remove")
    raise "chips left: #{chip_names(zone).inspect}" unless chip_names(zone).empty?

    drop_files(zone, "a.png", "b.png")
    press_remove_of(zone, "a.png")
    raise "the press left #{chip_names(zone).inspect}" unless chip_names(zone) == ["b.png"]

    focus_rests_on("the page", "a pointer's press on a chip's Remove")
  end

  # "Clear selection" goes with the selection it clears, hidden until
  # there is one again, and a hidden button drops focus to the page as a
  # removed one does. Pressed from the keyboard it hands focus to the
  # native input, the control that adds files, as the Remove of the only
  # chip does: with files chosen, and with a refused file listed alone. A
  # pointer's press hands nothing on, as on a chip.
  def file_input_hands_focus_on_when_the_selection_is_cleared
    zone = "[data-slot='file-input']"
    clear = "#{zone} [data-slot='file-input-clear']"
    keys = { enter: "Enter", space: "Space" }
    { "dropzone" => %w[a.png b.png], "dropzone_rejection_chips" => %w[plan.pdf] }.each do |page, files|
      visit("/previews/poetry/ui/file_input/#{page}")
      keys.each do |key, name|
        drop_files(zone, *files)
        @session.execute_script("document.querySelector(arguments[0]).focus()", clear)
        focus_rests_on("file-input-clear", "focus is put on Clear selection (#{page})")
        type_key(key)
        raise "#{name} on Clear selection left #{chip_names(zone).inspect} (#{page})" unless
          wait_for { chip_names(zone).empty? }

        focus_rests_on("file-input-control", "#{name} on Clear selection (#{page})")
      end
    end

    drop_files(zone, "plan.pdf")
    press_at(*centre_of(clear))
    raise "a press on Clear selection left #{chip_names(zone).inspect}" unless wait_for { chip_names(zone).empty? }

    focus_rests_on("the page", "a pointer's press on Clear selection")
  end

  # A typed trigger opens its menu; the keyboard writes a mention as
  # text, and the pointer adds a reference as a chip.
  def composer_chooses_from_menus
    visit("/previews/poetry/ui/composer/with_menus")
    composer = Poetry::Ui::Testing::Composer.new(root_for("composer"), session: @session)

    chained(composer, composer.choose("@", "Jordan Lee"))
    raise "mention text #{composer.text.inspect}" unless composer.text == "@jordan "
    raise "menu left open" if composer.menu_open?

    chained(composer, composer.choose("#", "Roadmap.md", via: :mouse))
    raise "references #{composer.references.inspect}" unless composer.references == ["Roadmap.md"]
    raise "text after a chip #{composer.text.inspect}" unless composer.text == "@jordan "

    chained(composer, composer.remove_reference("Roadmap.md"))
    raise "still referenced: #{composer.references.inspect}" unless composer.references.empty?
  end

  # An option's name is a person's or a file's, so it holds whatever they
  # do. The preview's second person is given each name in turn.
  def composer_chooses_an_option_whatever_its_name
    names = ["Siobhán O'Brien", 'Ana "Bee" Diaz', %q(O'Brien "Bee"), "plan [v2].md", 'C:\plans']
    names.product(%i[keyboard mouse]).each do |name, via|
      visit("/previews/poetry/ui/composer/with_menus")
      @session.execute_script(<<~JS, name)
        document.querySelector("[data-slot='composer-menu-option'][data-label='Jordan Lee']")
          .setAttribute("data-label", arguments[0])
      JS
      composer = Poetry::Ui::Testing::Composer.new(root_for("composer"), session: @session)
      composer.choose("@", name, via: via)
      raise "#{name.inspect} by #{via}: #{composer.text.inspect}" unless composer.text == "@jordan "
    end
  end

  # A menu the server feeds, under real Turbo. A match by an address the
  # page never holds proves the answer is shown as it came. The word "r"
  # is answered late: the request for it is dropped when "ro" is asked
  # about, so the list is the newer word's and stays so. Options the page
  # rendered answer the bare trigger with no request.
  def composer_chooses_from_a_server_fed_menu
    visit("/cgate")
    composer = Poetry::Ui::Testing::Composer.new(@session.find("#people-composer"), session: @session)

    chained(composer, composer.choose("@pri", "Priya Shah"))
    raise "mention text #{composer.text.inspect}" unless composer.text == "@priya "

    chained(composer, composer.choose("@acme", "Jordan Lee", via: :mouse))
    raise "text after a match by address #{composer.text.inspect}" unless composer.text == "@priya @jordan "

    chained(composer, composer.write(""))
    field = @session.find("#people-composer textarea")
    field.send_keys("@r")
    sleep 0.3
    field.send_keys("o")
    newest = composer.options
    raise "the newer word's answer #{newest.inspect}" unless newest == ["Rosa Park", "Rob Lin"]

    sleep 0.8
    raise "a dropped answer landed: #{composer.options.inspect}" unless composer.options == newest

    recent = Poetry::Ui::Testing::Composer.new(@session.find("#recent-composer"), session: @session)
    asked = "performance.getEntriesByType('resource').filter((entry) => entry.name.includes('/cgate/people')).length"
    requests = -> { @session.evaluate_script(asked) }
    before = requests.call
    @session.find("#recent-composer textarea").send_keys("@")
    raise "rendered options #{recent.options.inspect}" unless recent.options == ["Ana Diaz", "Rob Lin"]
    raise "the bare trigger asked the server" unless requests.call == before

    recent.write("")
    recent.choose("@rosa", "Rosa Park")
    raise "a server's person in a menu with rendered options #{recent.text.inspect}" unless recent.text == "@rosa "
  end

  # A menu whose server fails. Left to Turbo, an error page that asks for
  # a full visit (Rails' own, in development) takes the page and the draft
  # with it, and an answer with no frame puts "Content missing" where the
  # options go. Neither happens: the page and the draft stay, the list
  # holds nothing, and no list opens.
  def composer_keeps_the_page_when_a_menus_server_fails
    visit("/cgate")
    composer = Poetry::Ui::Testing::Composer.new(@session.find("#broken-composer"), session: @session)
    field = @session.find("#broken-composer textarea")

    { "@" => "an error answer", "#" => "an answer without the frame" }.each do |trigger, answer|
      chained(composer, composer.write(""))
      field.send_keys("#{trigger}ana")
      @session.assert_no_selector("#broken-composer [data-slot='composer-menu'][data-loading]", visible: :all)
      sleep 0.3
      raise "#{answer}: path #{@session.current_path.inspect}" unless @session.current_path == "/cgate"
      raise "#{answer}: draft #{composer.text.inspect}" unless composer.text == "#{trigger}ana"
      raise "#{answer} opened a list" if composer.menu_open?

      written = @session.evaluate_script(
        "Array.from(document.querySelectorAll('#broken-composer [role=listbox]'))" \
        ".map((list) => list.textContent.trim()).join('')"
      )
      raise "#{answer}: Turbo wrote #{written.inspect} into a list" unless written.empty?
    end
  end

  # Suggested prompts, buttons outside the composer: the first writes its
  # text and sends it; the second only writes and leaves the caret in the
  # field after the text.
  def composer_takes_a_suggested_prompt
    visit("/previews/poetry/ui/composer/with_prompts")
    composer = Poetry::Ui::Testing::Composer.new(root_for("composer"), session: @session)
    sends, writes = @session.all("button[data-slot='composer-prompt']").to_a

    count_composer_submits
    sends.click
    submits = @session.evaluate_script("window.__composerSubmits")
    sent = "Summarize the open pull requests"
    raise "the sending prompt's text #{composer.text.inspect}" unless composer.text == sent
    raise "the sending prompt's submits #{submits.inspect}" unless submits == %w[composer-prompts-form]

    writes.click
    raise "the writing prompt's text #{composer.text.inspect}" unless composer.text == "Compare "
    raise "the writing prompt sent" unless @session.evaluate_script("window.__composerSubmits").size == 1

    caret = @session.evaluate_script(<<~JS)
      (() => { const f = document.activeElement; return f.tagName === "TEXTAREA" ? [f.selectionStart, f.selectionEnd] : null })()
    JS
    raise "the caret after a writing prompt #{caret.inspect}" unless caret == [8, 8]
  end

  # A recognizer the proof scripts, in the place the browser's own would
  # be: the controller takes whichever the page has when the button is
  # pressed. Real speech cannot be proven here; what the controller does
  # with what a recognizer reports can.
  SCRIPTED_RECOGNIZER = <<~JS
    window.SpeechRecognition = class {
      constructor() { window.__recognizer = this; this.calls = [] }
      start() { this.calls.push("start") }
      stop() { this.calls.push("stop") }
      abort() { this.calls.push("abort") }
      hears(...phrases) {
        this.onresult({ results: phrases.map(([transcript, isFinal]) => Object.assign([{ transcript }], { isFinal })) })
      }
    }
  JS

  # Dictation with a scripted recognizer: the microphone shows, a pointer
  # press leaves focus in the field, the words land where the caret was
  # and wake Send, and a second press stops.
  def composer_dictates_at_the_caret
    visit("/previews/poetry/ui/composer/with_dictation")
    composer = Poetry::Ui::Testing::Composer.new("#composer-dictation", session: @session)
    mic = @session.find("[data-slot='composer-dictate']")
    field = @session.find("#composer-dictation textarea")
    raise "the microphone is born pressed" unless mic["aria-pressed"] == "false"

    @session.execute_script(SCRIPTED_RECOGNIZER)
    chained(composer, composer.write("Call Lumen about the delay"))
    @session.execute_script("arguments[0].setSelectionRange(10, 10)", field)
    mic.click
    held = @session.evaluate_script("document.activeElement === arguments[0]", field)
    raise "a press took focus from the field" unless held
    raise "pressed before the recognizer listens" unless mic["aria-pressed"] == "false"

    @session.execute_script("window.__recognizer.onstart()")
    raise "not pressed while listening" unless mic["aria-pressed"] == "true"

    @session.execute_script("window.__recognizer.hears(['labs', false])")
    @session.execute_script("window.__recognizer.hears(['Labs today', true])")
    raise "the field holds #{field.value.inspect}" unless field.value == "Call Lumen Labs today about the delay"

    caret = @session.evaluate_script("arguments[0].selectionStart", field)
    raise "the caret is at #{caret}" unless field.value[0, caret] == "Call Lumen Labs today"

    chained(composer, composer.write(""))
    @session.execute_script("window.__recognizer.onend()")
    mic.click
    @session.execute_script("window.__recognizer.onstart(); window.__recognizer.hears(['two orders are late', true])")
    raise "dictated words did not wake Send" if @session.has_css?("#composer-dictation[data-empty]", wait: 0)

    mic.click
    calls = @session.evaluate_script("window.__recognizer.calls")
    raise "a second press did not stop: #{calls.inspect}" unless calls == %w[start stop]

    @session.execute_script("window.__recognizer.onend()")
    raise "still pressed after it stopped" unless mic["aria-pressed"] == "false"
    raise "stopping lost the words: #{field.value.inspect}" unless field.value == "two orders are late"
  end

  # Typing while it listens ends dictation and keeps what was typed; a
  # microphone the browser refuses is said on the page, and the next
  # press clears it.
  def composer_dictation_yields_and_says_why
    visit("/previews/poetry/ui/composer/with_dictation")
    mic = @session.find("[data-slot='composer-dictate']")
    field = @session.find("#composer-dictation textarea")
    status = @session.find("[data-slot='composer-dictation-status']", visible: :all)

    @session.execute_script(SCRIPTED_RECOGNIZER)
    mic.click
    @session.execute_script("window.__recognizer.onstart(); window.__recognizer.hears(['call the', false])")
    field.send_keys(" warehouse")
    calls = @session.evaluate_script("window.__recognizer.calls")
    raise "typing did not end it: #{calls.inspect}" unless calls == %w[start abort] && mic["aria-pressed"] == "false"

    @session.execute_script("window.__recognizer.hears(['call the office', true])")
    raise "a late phrase wrote over what was typed: #{field.value.inspect}" unless field.value == "call the warehouse"

    mic.click
    @session.execute_script("window.__recognizer.onerror({ error: 'not-allowed' }); window.__recognizer.onend()")
    raise "a refused microphone is not said: #{status.text(:all).inspect}" unless
      status.visible? && status.text.include?("not allowed") && status["role"] == "alert"
    raise "pressed with nothing listening" unless mic["aria-pressed"] == "false"

    mic.click
    raise "the reason outlived the next press" if status.visible?
  end

  # The radio group through both paths: the arrow keys choose as they
  # move, a press chooses the pressed item, and the native radio follows.
  def radio_group_chooses_by_keyboard_and_pointer
    visit("/previews/poetry/ui/radio_group/default")
    group = Poetry::Ui::Testing::RadioGroup.new(root_for("radio_group"), session: @session)

    raise "values #{group.values.inspect}" unless group.values == %w[default comfortable compact]
    raise "born with #{group.value.inspect}" unless group.value == "comfortable" && group.submitted == "comfortable"

    group.choose("compact", via: :keyboard)
    raise "keyboard left #{group.value.inspect}, form #{group.submitted.inspect}" unless group.submitted == "compact"

    group.choose("default", via: :keyboard)
    raise "the arrows did not wrap to #{group.value.inspect}" unless group.value == "default"

    group.choose(:comfortable)
    raise "pointer left #{group.value.inspect}, form #{group.submitted.inspect}" unless group.submitted == "comfortable"
  end

  # A disabled item is reported, not pressed; a value that is not there is named.
  def radio_group_refuses_a_disabled_item
    visit("/previews/poetry/ui/radio_group/disabled_item")
    group = Poetry::Ui::Testing::RadioGroup.new(root_for("radio_group"), session: @session)
    locked = group.values.find { |value| group.disabled?(value) } or raise "the preview has no disabled item"
    before = group.value

    refused = begin
      group.choose(locked)
      false
    rescue Capybara::ExpectationNotMet => e
      e.message.include?("disabled")
    end
    raise "a disabled item was chosen" unless refused && group.value == before

    named = begin
      group.choose("nowhere")
      false
    rescue Capybara::ElementNotFound => e
      e.message.include?(group.values.inspect)
    end
    raise "a missing value did not list the values" unless named
  end

  # Rows with a description under the label: the radios are found where
  # they sit, the arrows pass each description and the disabled row, a
  # label chooses its radio, and a press on a description, which is no
  # part of the label, chooses nothing.
  def radio_group_chooses_among_described_rows
    visit("/previews/poetry/ui/radio_group/with_descriptions")
    group = Poetry::Ui::Testing::RadioGroup.new(root_for("radio_group"), session: @session)

    raise "values #{group.values.inspect}" unless group.values == %w[standard express overnight]
    raise "born with #{group.value.inspect}" unless group.value == "standard" && group.disabled?("overnight")

    group.choose("express", via: :keyboard)
    raise "keyboard left #{group.value.inspect}, form #{group.submitted.inspect}" unless group.submitted == "express"

    group.choose("standard", via: :keyboard)
    raise "the arrows did not pass the disabled row to #{group.value.inspect}" unless group.value == "standard"

    @session.find("[data-slot='radio-group-item-description']", text: "2 to 3 business days").click
    raise "a press on a description chose #{group.value.inspect}" unless group.submitted == "standard"

    @session.find("label", text: "Express").click
    raise "the label left #{group.value.inspect}, form #{group.submitted.inspect}" unless group.submitted == "express"
  end

  # The tabs through both paths, a tab named by value and by label.
  def tabs_activate_by_keyboard_and_pointer
    visit("/previews/poetry/ui/tabs/default")
    tabs = Poetry::Ui::Testing::Tabs.new(root_for("tabs"), session: @session)

    raise "labels #{tabs.labels.inspect}" unless tabs.labels == %w[Account Password]
    raise "born on #{tabs.active.inspect}" unless tabs.active == "account"
    raise "account panel #{tabs.panel_text.inspect}" unless tabs.panel_text.include?("account")

    tabs.activate("Password", via: :keyboard)
    raise "keyboard left #{tabs.active.inspect}" unless tabs.active == "password"
    raise "password panel #{tabs.panel_text.inspect}" unless tabs.panel_text.include?("password")

    tabs.activate("account")
    raise "pointer left #{tabs.active.inspect}" unless tabs.active == "account"
    raise "the other panel is still showing" if @session.has_text?("Change your password here.", wait: 0)
  end

  # A tab set and a tab's value under each id a selector has to quote: a
  # panel's id is made from both, and the tester finds the panel by it.
  def tabs_found_whatever_their_ids
    each_quoted_id("tabs", <<~ERB) do |root, given|
      <%= poetry_tabs(id: given, label: "Plan", default: "free") do |tabs| %>
        <% tabs.with_tab("Free", value: "free") { "Nothing to pay" } %>
        <% tabs.with_tab("Pro", value: given) { "Ten a month" } %>
      <% end %>
    ERB
      tabs = Poetry::Ui::Testing::Tabs.new(root, session: @session)
      read = [tabs.panel_text, tabs.activate("Pro").panel_text, tabs.activate("Free", via: :keyboard).panel_text]
      raise "#{given}: panels #{read}" unless read == ["Nothing to pay", "Ten a month", "Nothing to pay"]
    end
  end

  # A vertical list moves on Down, and the walk steps over a disabled tab.
  def tabs_walk_a_vertical_list_past_a_disabled_tab
    visit("/previews/poetry/ui/tabs/vertical_with_disabled")
    tabs = Poetry::Ui::Testing::Tabs.new(root_for("tabs"), session: @session)
    locked = tabs.values.find { |value| tabs.disabled?(value) } or raise "the preview has no disabled tab"
    last = (tabs.values - [locked]).last
    raise "the disabled tab is not between two others: #{tabs.values.inspect}" if last == tabs.active

    tabs.activate(last, via: :keyboard)
    raise "the walk ended on #{tabs.active.inspect}" unless tabs.active == last

    refused = begin
      tabs.activate(locked)
      false
    rescue Capybara::ExpectationNotMet
      true
    end
    raise "a disabled tab was activated" unless refused && tabs.active == last
  end

  # The tree: a closed parent hides its rows, opens from the keyboard and
  # closes from its toggle.
  # The gate keeps the order and answers a move with 204, so the list asks
  # for a refresh and the morph brings the server's order back.
  def reorderable_list_moves_by_button_and_keyboard
    visit("/rgate/reset")
    slides = Poetry::Ui::Testing::ReorderableList.new("#slides", session: @session)

    raise "rows #{slides.labels.inspect}" unless slides.labels == %w[Intro Pricing Demo Thanks Pinned]
    raise "keys #{slides.row_keys.inspect}" unless slides.row_keys == %w[intro pricing demo thanks pinned]
    raise "Intro can #{slides.moves("Intro").inspect}" unless slides.moves("Intro") == %i[down bottom]

    slides.move("Demo", :up)
    raise "after Demo up: #{slides.labels.inspect}" unless slides.labels == %w[Intro Demo Pricing Thanks Pinned]
    raise "said #{slides.announced.inspect}" unless slides.announced.include?("Demo moved before Pricing.")

    slides.move("Intro", :down, via: :keyboard)
    order = %w[Demo Intro Pricing Thanks Pinned]
    raise "after Intro down: #{slides.labels.inspect}" unless slides.labels == order

    focused = @session.evaluate_script("document.activeElement?.getAttribute('aria-label')")
    raise "focus is on #{focused.inspect}" unless focused == "Move Intro down"

    visit("/rgate")
    raise "the server kept #{slides.labels.inspect}" unless slides.labels == order
  end

  # A drag by the grip sends one move; the gate refuses to move "Pinned".
  def reorderable_list_drags_and_refuses
    visit("/rgate/reset")
    slides = Poetry::Ui::Testing::ReorderableList.new("#slides", session: @session)

    slides.drag("Thanks", before: "Intro")
    raise "after the drag up: #{slides.labels.inspect}" unless slides.labels == %w[Thanks Intro Pricing Demo Pinned]

    slides.drag("Intro", after: "Demo")
    order = %w[Thanks Pricing Demo Intro Pinned]
    raise "after the drag down: #{slides.labels.inspect}" unless slides.labels == order

    slides.move("Pinned", :top)
    raise "a refused move moved: #{slides.labels.inspect}" unless slides.labels == order
    raise "status #{slides.status.inspect}" unless slides.status.start_with?("Pinned could not be moved.")

    visit("/rgate")
    raise "the server kept #{slides.labels.inspect}" unless slides.labels == order
  end

  # A refusal that carries a Turbo Stream is answered by it: the gate,
  # reset to carry one, writes why in the page's notice, the list says
  # the move was refused, and no refresh follows to take either away.
  # After a bare refusal the list asks for the page once.
  def reorderable_list_keeps_what_a_refusal_with_a_stream_says
    visit("/rgate/reset?refusal=stream")
    slides = Poetry::Ui::Testing::ReorderableList.new("#slides", session: @session)
    order = slides.labels
    count_visits

    slides.move("Pinned", :top)
    refused_with_a_stream(slides.labels == order, slides.announced) { slides.status }

    visit("/rgate/reset")
    count_visits
    slides.move("Pinned", :top)
    refused_bare(slides.announced) { slides.status }
  end

  # What a script moves, no stylesheet can still, and the motion gate's
  # table reads parts that open, declare or keep running, not what a
  # script asks the browser for. So these proofs take each of the four
  # states of that table in turn (the system's preference, and what
  # <html> says in data-motion) and read what was asked.
  #
  # The carousel's Next asks for a scroll: a smooth one where motion is
  # allowed, and one with no motion of its own where it is reduced. A
  # browser with no window animates neither, so what is asked is what
  # can be held; the slide changes in every state.
  def motion_carousel_asks_for_no_smooth_scroll
    in_each_motion_state("/previews/poetry/ui/carousel/default") do |facts|
      note_asked("scrollBy", "given[0] && given[0].behavior")
      @session.find("[data-slot='carousel-next']").click
      asked!(facts, "Next", [facts[:still] ? "auto" : "smooth"])
      came!(facts, "the carousel did not go to its next slide") do
        @session.evaluate_script("document.querySelector(\"[data-slot='carousel-content']\").scrollLeft").positive?
      end
    end
  end

  # An element of the app's own, with no part name, so Poetry's rule never
  # reaches it: only the variant says where it stands. The class is one
  # the progress bar wears, so the previews' stylesheet holds it, and it
  # is a place and not a movement, which the previews' layout would switch off.
  def motion_variants_follow_the_page
    in_each_motion_state("/previews/poetry/ui/progress/indeterminate") do |facts|
      left = @session.evaluate_script(<<~JS)
        (() => {
          const box = document.createElement("div");
          box.style.cssText = "position: relative; width: 200px";
          box.innerHTML = '<div class="absolute start-full motion-off:start-[30%]"></div>';
          document.body.append(box);
          return getComputedStyle(box.firstElementChild).left;
        })()
      JS
      wanted = facts[:still] ? "60px" : "200px"
      raise "#{facts[:label]}, motion-off: put it at #{left}, not #{wanted}" unless left == wanted
    end
  end

  # Loading text shimmers by a gradient that travels behind letters that
  # are not filled. Stilled, it has to be plain text again, whole: letters
  # with no fill over no gradient would not be seen, and a gradient that
  # stands still is not the text's colour everywhere. The app's own words
  # have no part name, so Poetry's rule never reaches them.
  def motion_loading_text_shimmers_as_the_page_says
    { "trace/default" => '[data-slot="trace-line"][data-status="running"] > [data-slot="trace-title"]',
      "attachment/uploading" => '[data-slot="attachment-title"]' }.each do |page, title|
      in_each_motion_state("/previews/poetry/ui/#{page}") do |facts|
        @session.execute_script(<<~JS)
          document.body.insertAdjacentHTML("beforeend", `<div class="group/attachment" data-upload-state="uploading">
            <span id="own-words" class="group-data-[upload-state=uploading]/attachment:shimmer">Loading</span></div>`)
        JS
        [title, "#own-words"].each { |words| shimmers!(facts, words) }
      end
    end
  end

  # A message scroller's own button asks for a smooth scroll where motion
  # is allowed and for one at once where it is reduced; it asked for one at
  # once whatever was set. The reader wheels away from the end first, as a
  # person does: the scroller goes on following through a scroll a script
  # makes.
  def motion_message_scroller_jumps_at_once
    in_each_motion_state("/previews/poetry/ui/message_scroller/default") do |facts|
      button = @session.find("[data-slot='message-scroller-button']", visible: :all)
      wheel("[data-slot='message-scroller-viewport']", -600)
      came!(facts, "the jump button never came") { button["data-active"] == "true" }
      note_asked("scrollTo", "given[0] && given[0].behavior")
      button.click
      asked!(facts, "the jump", [facts[:still] ? "auto" : "smooth"])
      came!(facts, "the jump never reached the end") { button["data-active"] == "false" }
    end
  end

  # A row held past two others: both make way in every state, and each
  # is slid into its new place only where motion is allowed. Escape puts
  # the held row back, so the gate's server hears nothing.
  def motion_list_slides_no_row_that_makes_way
    in_each_motion_state("/rgate/reset") do |facts|
      note_asked("animate", "this.getAttribute('data-key')")
      pointer = @session.driver.browser.page.mouse
      grip_x, grip_y = middle_of("#slides [data-key='intro'] [data-slot='reorderable-list-grip']")
      pointer.move(x: grip_x, y: grip_y)
      pointer.down
      pointer.move(x: grip_x, y: middle_of("#slides [data-key='demo']").last + 4, steps: 10)
      slid = asked
      made_way = @session.evaluate_script(<<~JS)
        [...document.querySelectorAll("#slides [data-slot='reorderable-list-item']")].map((row) => row.dataset.key)
      JS
      @session.send_keys(:escape)
      pointer.up
      raise "#{facts[:label]}, the rows stood #{made_way.inspect} under the held row" unless
        made_way == %w[pricing demo intro thanks pinned]

      wanted = facts[:still] ? [] : %w[pricing demo]
      raise "#{facts[:label]}, the list slid the rows #{slid.inspect}, not #{wanted.inspect}" unless slid == wanted
    end
  end

  # A drawer that gives, its handle pulled 100px up against its open edge:
  # it follows by the square root of that, 10px, where motion is allowed,
  # and stands where it stood where motion is reduced. It decides as the
  # press lands, so the page says its word before that.
  def motion_drawer_does_not_give
    in_each_motion_state("/previews/poetry/ui/drawer/overscroll") do |facts|
      @session.find('[data-action*="drawer#open"]').click
      came!(facts, "the drawer never came to rest") { drawer_at_rest? }
      rest = drawer_top
      pointer = @session.driver.browser.page.mouse
      x, y = middle_of("[data-slot='drawer-swipe-handle']")
      pointer.move(x: x, y: y)
      pointer.down
      pointer.move(x: x, y: y - 100, steps: 10)
      gave = rest - drawer_top
      pointer.up
      wanted = facts[:still] ? 0 : 10
      raise "#{facts[:label]}, the drawer stood #{gave.round(1)}px above its rest, not #{wanted}px" unless
        (gave - wanted).abs < 0.6
    end
  end

  # From the press to the line every frame of the page is read, and none
  # shows a list that is no longer busy and does not yet say what became
  # of the move. A morphing refresh puts the server's attributes back,
  # the busy mark not among them, a frame before the line is written,
  # and a tester's move returns when the mark goes: so the status is
  # read straight after the move, with nothing waited for. Three times.
  def moves_keep_a_list_busy_until_a_refusal_is_written
    3.times do
      visit("/rgate/reset")
      slides = Poetry::Ui::Testing::ReorderableList.new("#slides", session: @session)
      watch_frames("#slides", "[data-slot='reorderable-list-status']")
      slides.move("Pinned", :top)
      busy_until_written(slides.status, "Pinned could not be moved.")
    end
  end

  # The same, on a tree.
  def moves_keep_a_tree_busy_until_a_refusal_is_written
    3.times do
      visit("/tgate/reset")
      files = Poetry::Ui::Testing::Tree.new("#files", session: @session)
      watch_frames("#files", "[data-slot='tree-status-text']")
      files.move("pinned", :up)
      busy_until_written(files.status, "Pinned could not be moved.")
    end
  end

  # A move the server takes may be answered with nothing to draw: a 200
  # typed as a Turbo Stream with an empty body, which is what a bare
  # `head :ok` sends to a Turbo form. The list asks for the page, as it
  # does after a 204: the move returns at once, the order on the page is
  # the server's, and the move is said to have been made.
  def reorderable_list_moves_a_row_the_server_answers_with_nothing
    visit("/rgate/reset?accepted=empty")
    slides = Poetry::Ui::Testing::ReorderableList.new("#slides", session: @session)
    count_visits

    slides.move("Demo", :up)
    moved_on_an_empty_answer(slides.labels, %w[Intro Demo Pricing Thanks Pinned], slides.announced,
                             "Demo moved before Pricing.") { slides.status }
    visit("/rgate/reset")
  end

  # The same, on a tree.
  def tree_moves_a_row_the_server_answers_with_nothing
    visit("/tgate/reset?accepted=empty")
    files = Poetry::Ui::Testing::Tree.new("#files", session: @session)
    count_visits

    files.move("notes", :up)
    moved_on_an_empty_answer(files.rows, %w[Documents Report Budget Contract Notes Photos Beach Pinned],
                             files.announced, "Notes moved before Photos.") { files.status }
    visit("/tgate/reset")
  end

  # The same, on a tree.
  def tree_keeps_what_a_refusal_with_a_stream_says
    visit("/tgate/reset?refusal=stream")
    files = Poetry::Ui::Testing::Tree.new("#files", session: @session)
    order = files.rows
    count_visits

    files.move("pinned", :up)
    refused_with_a_stream(files.rows == order, files.announced) { files.status }

    visit("/tgate/reset")
    count_visits
    files.move("pinned", :up)
    refused_bare(files.announced) { files.status }
  end

  def tree_opens_and_closes_a_parent
    visit("/previews/poetry/ui/tree/default")
    tree = Poetry::Ui::Testing::Tree.new(root_for("tree"), session: @session)

    raise "rows #{tree.rows.inspect}" unless tree.rows == %w[docs guides README.md src LICENSE]
    raise "src is not a closed parent" unless tree.parent?("src") && !tree.expanded?("src")
    raise "main.rb shows under a closed parent" if tree.showing?("main")
    raise "levels #{[tree.level("docs"), tree.level("guides"), tree.level("intro")].inspect}" unless
      [tree.level("docs"), tree.level("guides"), tree.level("intro")] == [1, 2, 3]

    tree.expand("src", via: :keyboard)
    raise "src did not open: #{tree.rows.inspect}" unless tree.expanded?("src") && tree.rows.include?("main.rb")

    tree.collapse("docs")
    raise "docs did not close: #{tree.rows.inspect}" unless tree.rows == %w[docs src main.rb LICENSE]

    tree.expand("docs").expand("guides", via: :keyboard).collapse("guides", via: :keyboard)
    raise "guides did not close: #{tree.rows.inspect}" if tree.showing?("intro")

    leaf = begin
      tree.expand("LICENSE")
      false
    rescue Capybara::ExpectationNotMet => e
      e.message.include?("no rows under it")
    end
    raise "a row with nothing under it was opened" unless leaf
  end

  # A tree that takes several rows: the server's selection is read, hidden
  # row included; Space on a row and a press on its box select and let go
  # without opening or closing a parent; a Shift range takes the showing
  # rows between; a disabled row is refused.
  def tree_selects_rows
    visit("/previews/poetry/ui/tree/selection")
    tree = Poetry::Ui::Testing::Tree.new(root_for("tree"), session: @session)

    raise "born with #{tree.selected.inspect}" unless tree.selected == %w[report budget archive-2024 notes template]
    raise "a hidden row does not read as selected" unless tree.selected?("2024") && !tree.showing?("2024")

    count_input
    chained(tree, tree.select("report", "Budget").deselect("contract"))
    raise "rows already as asked were pressed: #{input_seen}" unless input_seen == [0, 0]

    tree.select("documents", via: :keyboard)
    raise "Space did not select: #{tree.selected.inspect}" unless tree.selected?("documents")
    raise "selecting a parent closed it" unless tree.expanded?("documents")
    raise "the row lost focus to its box" unless
      @session.evaluate_script("document.activeElement.getAttribute('data-value')") == "documents"

    tree.deselect("documents", "report", "budget", "notes")
    raise "let go: #{tree.selected.inspect}" unless tree.selected == %w[archive-2024 template]
    raise "a press on a box moved focus off its row" unless
      @session.evaluate_script("document.activeElement.getAttribute('data-value')") == "notes"

    chained(tree, tree.select_range("report", "notes"))
    raise "the range: #{tree.selected.inspect}" unless
      tree.selected == %w[report budget contract archive archive-2024 notes template]

    tree.select_range("budget", "contract")
    raise "a second range: #{tree.selected.inspect}" unless
      tree.selected == %w[report budget contract archive archive-2024 notes template]

    tree.collapse("documents").deselect("archive", via: :keyboard)
    raise "a row let go under a closed parent: #{tree.selected.inspect}" unless
      tree.selected == %w[report budget contract archive-2024 notes template]

    locked = refusal(Capybara::ExpectationNotMet) { tree.select("shared") }
    hidden = refusal(Capybara::ExpectationNotMet) { tree.deselect("report") }
    raise "a disabled row: #{locked.inspect}" unless locked == 'the row "shared" is disabled'
    raise "a hidden row: #{hidden.inspect}" unless hidden == 'the row "report" is not showing'
  end

  # A tree that takes one row: selecting another lets the first go, by the
  # box and by the keyboard, and the selected row can be let go.
  def tree_keeps_one_row
    visit("/previews/poetry/ui/tree/single_selection")
    tree = Poetry::Ui::Testing::Tree.new(root_for("tree"), session: @session)

    raise "born with #{tree.selected.inspect}" unless tree.selected == %w[team]

    tree.select("personal")
    raise "by its box: #{tree.selected.inspect}" unless tree.selected == %w[personal]

    tree.select("Enterprise", via: :keyboard)
    raise "by keyboard: #{tree.selected.inspect}" unless tree.selected == %w[enterprise]

    chained(tree, tree.deselect("enterprise"))
    raise "let go: #{tree.selected.inspect}" unless tree.selected.empty?
  end

  # The gate keeps each row under its parent and answers a move with 204,
  # so the tree asks for a refresh and the morph brings the server's
  # order back.
  def tree_moves_a_row_by_button_and_keyboard
    visit("/tgate/reset")
    files = Poetry::Ui::Testing::Tree.new("#files", session: @session)

    raise "rows #{files.rows.inspect}" unless files.rows == %w[Documents Report Budget Contract Photos Beach Notes
                                                               Pinned]
    raise "Report can #{files.moves("report").inspect}" unless files.moves("report") == %i[down outdent]
    raise "Budget can #{files.moves("budget").inspect}" unless files.moves("budget") == %i[up down outdent indent]
    raise "Beach, alone under Photos, can #{files.moves("beach").inspect}" unless files.moves("beach") == %i[outdent]
    raise "Documents, first at the top, can #{files.moves("docs").inspect}" unless files.moves("docs") == %i[down]

    raise "something was announced before any move: #{files.announced.inspect}" unless files.announced == ""

    count_moves
    files.collapse("photos")
    chained(files, files.move("budget", :up))
    order = %w[Documents Budget Report Contract Photos Notes Pinned]
    raise "after Budget up: #{files.rows.inspect}" unless files.rows == order
    raise "said #{files.announced.inspect}" unless files.announced.include?("Budget moved before Report.")
    raise "the refresh opened a folder a person had closed" if files.expanded?("photos")
    raise "a move by its button: #{moves_seen.inspect} [keys, presses]" unless moves_seen == [0, 1]

    chained(files, files.move("Documents", :down, via: :keyboard))
    order = %w[Photos Documents Budget Report Contract Notes Pinned]
    raise "after Documents down: #{files.rows.inspect}" unless files.rows == order
    raise "said #{files.announced.inspect}" unless files.announced.include?("Documents moved after Photos.")
    raise "a move from the keyboard: #{moves_seen.inspect} [keys, presses]" unless moves_seen == [1, 1]

    focused = @session.evaluate_script("document.activeElement?.getAttribute('data-value')")
    raise "focus is on #{focused.inspect}" unless focused == "docs"

    off = begin
      files.move("Documents", :down)
      files.move("Documents", :down)
      files.move("Documents", :down)
      false
    rescue Capybara::ExpectationNotMet => e
      e.message.include?("cannot move down now")
    end
    raise "a row at the end of its siblings was moved down" unless off

    visit("/tgate")
    raise "the server kept #{files.rows.inspect}" unless
      files.rows == %w[Photos Beach Notes Pinned Documents Budget Report Contract]
  end

  # A drag by the grip sends one move; the gate refuses to move "Pinned".
  def tree_drags_a_row_and_refuses
    visit("/tgate/reset")
    files = Poetry::Ui::Testing::Tree.new("#files", session: @session)

    chained(files, files.drag("notes", before: "docs"))
    raise "after the drag up: #{files.rows.inspect}" unless
      files.rows == %w[Notes Documents Report Budget Contract Photos Beach Pinned]

    files.drag("docs", after: "photos")
    raise "after the drag past a folder: #{files.rows.inspect}" unless
      files.rows == %w[Notes Photos Beach Documents Report Budget Contract Pinned]

    files.drag("report", after: "contract")
    order = %w[Notes Photos Beach Documents Budget Contract Report Pinned]
    raise "after the drag inside a folder: #{files.rows.inspect}" unless files.rows == order
    raise "the drag took Report out of its folder, to level #{files.level("report")}" unless files.level("report") == 2

    files.move("pinned", :up)
    raise "a refused move moved: #{files.rows.inspect}" unless files.rows == order
    raise "status #{files.status.inspect}" unless files.status.start_with?("Pinned could not be moved.")

    visit("/tgate")
    raise "the server kept #{files.rows.inspect}" unless files.rows == order
  end

  # Every way a row changes parent, each kept by the gate, which answers
  # 204: the tree asks for a refresh and the morph brings back the row
  # under its new parent, at its new depth.
  def tree_moves_a_row_to_another_parent
    visit("/tgate/reset")
    files = Poetry::Ui::Testing::Tree.new("#files", session: @session)

    files.move("budget", :indent)
    raise "after Budget in: #{files.rows.inspect}" unless
      files.rows == %w[Documents Report Budget Contract Photos Beach Notes Pinned]
    raise "Budget is at level #{files.level("budget")}" unless files.level("budget") == 3
    raise "said #{files.announced.inspect}" unless files.announced.include?("Budget moved into Report.")

    files.move("budget", :outdent, via: :keyboard)
    raise "after Budget out: #{files.rows.inspect}" unless
      files.rows == %w[Documents Report Budget Contract Photos Beach Notes Pinned] && files.level("budget") == 2
    raise "said #{files.announced.inspect}" unless files.announced.include?("Budget moved after Report.")

    focused = @session.evaluate_script("document.activeElement?.getAttribute('data-value')")
    raise "focus is on #{focused.inspect}" unless focused == "budget"

    files.collapse("photos")
    files.move("notes", :indent, via: :keyboard)
    raise "after Notes in, under a closed folder: #{files.rows.inspect}" unless
      files.rows == %w[Documents Report Budget Contract Photos Beach Notes Pinned]
    raise "the folder Notes went under did not open" unless files.expanded?("photos") && files.level("notes") == 2

    files.drag("contract", onto: "photos")
    raise "after Contract onto Photos: #{files.rows.inspect}" unless
      files.rows == %w[Documents Report Budget Photos Beach Notes Contract Pinned]
    raise "said #{files.announced.inspect}" unless files.announced.include?("Contract moved into Photos.")

    files.drag("pinned", after: "report")
    raise "the row the gate never moves moved: #{files.rows.inspect}" unless
      files.rows == %w[Documents Report Budget Photos Beach Notes Contract Pinned]
    raise "status #{files.status.inspect}" unless files.status.start_with?("Pinned could not be moved.")

    files.drag("beach", after: "docs")
    order = %w[Documents Report Budget Beach Photos Notes Contract Pinned]
    raise "after Beach to the top level, after Documents: #{files.rows.inspect}" unless
      files.rows == order && files.level("beach") == 1

    files.drag("notes", before: "report")
    order = %w[Documents Notes Report Budget Beach Photos Contract Pinned]
    raise "after Notes to the head of Documents: #{files.rows.inspect}" unless
      files.rows == order && files.level("notes") == 2

    visit("/tgate")
    raise "the server kept #{files.rows.inspect}" unless files.rows == order
  end

  # A drag chooses its level by the pointer's sideways travel, measured
  # between two grips on the page. Where text runs right to left the
  # rows indent from the right, so the tester's drag travels left for a
  # deeper level and right for a shallower one, and the gate keeps both.
  def tree_drags_a_row_to_a_level_in_right_to_left
    visit("/tgate/reset")
    files = Poetry::Ui::Testing::Tree.new("#files", session: @session)

    right_to_left
    files.drag("notes", after: "contract")
    order = %w[Documents Report Budget Contract Notes Photos Beach Pinned]
    raise "Notes to Contract's level, after it: #{files.rows.inspect}, at level #{files.level("notes")}" unless
      files.rows == order && files.level("notes") == 2

    right_to_left
    files.drag("report", after: "docs")
    order = %w[Documents Budget Contract Notes Report Photos Beach Pinned]
    raise "Report to Documents' level, after its rows: #{files.rows.inspect}, at level #{files.level("report")}" unless
      files.rows == order && files.level("report") == 1

    visit("/tgate")
    raise "the server kept #{files.rows.inspect}" unless files.rows == order
  end

  # Every level stands one indent further from the edge text starts at,
  # whichever way the text runs: the same indent in both directions, in
  # a plain tree and in a grouped one. A closed parent's chevron points
  # the way the text runs, an open one's points down.
  def trees_indent_from_the_start_edge
    directions = %w[ltr rtl]
    indents = %w[default groups].flat_map do |example|
      directions.map { |direction| tree_indent("/previews/poetry/ui/tree/#{example}", direction) }
    end
    raise "an indent is not the same in every tree and direction: #{indents.inspect}px" unless indents.uniq.size == 1
  end

  # In a reorderable tree the grip leads the row and the moves close it,
  # whichever way the text runs: both stand as far from their edge right
  # to left as left to right. The line a drag draws starts where a row
  # of its level starts and ends where the rows end.
  def trees_keep_their_parts_at_the_start_and_the_end
    read = %w[ltr rtl].map do |direction|
      visit("/previews/poetry/ui/tree/reorderable")
      write_direction(direction)
      rows = tree_rows_from_the_start
      deeper = rows.find { |row| row["level"] == 2 }.fetch("grip") - rows.first.fetch("grip")
      raise "#{direction}: a grip of level 2 stands #{deeper}px further in than one of level 1" unless deeper.positive?

      [rows.map { |row| row.values_at("value", "grip", "moves") }, tree_drop_line("budget", 2)]
    end
    parts, lines = read.transpose
    raise "the moves do not all end at one place: #{parts.first.inspect}" unless parts.first.map(&:last).uniq.size == 1
    raise "grips and moves stand differently in the two directions: #{parts.inspect}" unless parts.uniq.size == 1
    raise "a drag's line at level 2 starts and ends #{lines.inspect}px from its row's start and end" unless
      lines.uniq.size == 1 && lines.first.first > lines.first.last
  end

  # The arrow that opens a row, on a row already open: it goes on to the
  # row's first child, and stays put on a leaf. It did nothing on an open
  # row. The arrow is Right where text runs left to right and Left where it
  # runs right to left. The first press of each pair closes and opens the
  # row, so both of the key's moves are read.
  def trees_go_into_an_open_folder
    %w[default reorderable selection groups].product(%w[ltr rtl]).each do |example, direction|
      visit("/previews/poetry/ui/tree/#{example}")
      write_direction(direction)
      opening, closing = direction == "rtl" ? %i[left right] : %i[right left]
      keyboard = @session.driver.browser.keyboard
      parent, child = @session.evaluate_script(<<~JS)
        (() => {
          const row = document.querySelector("[data-slot='tree-item'][aria-expanded='true']")
          return [row.dataset.value, row.nextElementSibling.dataset.value]
        })()
      JS

      tree_focus(parent)
      open = tree_focus_and_open.last
      keyboard.type(closing, opening)
      raise "#{example}, #{direction}: closed and opened, #{tree_focus_and_open.inspect}" unless
        tree_focus_and_open == [parent, open]

      keyboard.type(opening)
      raise "#{example}, #{direction}: #{opening} on the open row left #{tree_focus_and_open.inspect}" unless
        tree_focus_and_open == [child, open]
    end
  end

  # A folder a person closed keeps that through the morph a move brings,
  # which is right while it is a folder. When its last child moves out the
  # server renders a row with no aria-expanded and no chevron: kept, the
  # attribute told a screen reader of a closed folder that nothing could
  # open. The gate's Photos holds Beach alone. The row must be the same
  # node all along, or the morph would have forgotten it by itself. The
  # button is pressed by script: Beach is hidden while Photos is closed.
  def trees_forget_a_folder_that_lost_its_last_row
    photos = "document.querySelector(\"#files [data-value='photos']\")"
    [%i[collapse], %i[collapse expand]].each do |touches|
      visit("/tgate/reset")
      files = Poetry::Ui::Testing::Tree.new("#files", session: @session)
      touches.each { |touch| files.public_send(touch, "photos") }
      @session.execute_script("#{photos}.__same = true")

      @session.execute_script("document.querySelector(\"#files [data-value='beach'] [data-move='outdent']\").click()")
      @session.assert_selector("#files:not([aria-busy]) [data-value='beach'][aria-level='1']")
      left = @session.evaluate_script("[#{photos}.__same, #{photos}.getAttribute('aria-expanded'), " \
                                      "#{photos}.querySelector(\"[data-slot='tree-item-toggle']\") === null]")
      raise "#{touches.join(" and ")}, then its last row out: [same node, aria-expanded, no chevron] #{left.inspect}" \
        unless left == [true, nil, true]

      files.move("beach", :indent)
      raise "a row went under Photos again and it is not open" unless
        files.expanded?("photos") && files.showing?("beach")
    end
    visit("/tgate/reset")
  end

  # A morph writes the server's data-expanded and the server's word on
  # the chevron, and leaves aria-expanded as the person did: a folder they
  # closed was drawn open and offered "Collapse", and one they opened was
  # drawn closed. The tree is not reorderable, so no move of its own puts
  # anything right.
  def trees_draw_a_folder_as_a_person_left_it
    rows = [["docs", { expanded: true }, [["report"]]], ["photos", {}, [["beach"]]]]
    files = kept_tree(rows)
    files.collapse("docs").expand("photos")
    refresh_kept_tree(rows)

    said = kept_rows.filter_map { |row| row.values_at("value", "said", "drawn", "word") if row["said"] }
    raise "each folder is, says it is, is drawn and offers: #{said.inspect}" unless
      said == [["docs", "false", false, "Expand"], ["photos", "true", true, "Collapse"]]
  end

  # A morph that moves one row up puts the rows it passed aside and looks
  # for each again. The tree's status row had no id, so it was taken for
  # the first of them: that row was made anew, a folder open as the
  # server renders it. Each move passes a closed folder; Photos is a
  # folder in one and passes another in the other.
  def trees_keep_a_folder_closed_when_a_row_moves_past
    rows = "[...document.querySelectorAll(\"#files [data-slot='tree-item']\")]"
    { "notes" => %w[photos], "photos" => %w[docs], "docs" => [] }.each do |moved, closed|
      visit("/tgate/reset")
      files = Poetry::Ui::Testing::Tree.new("#files", session: @session)
      closed.each { |folder| files.collapse(folder) }
      @session.execute_script("#{rows}.forEach((row) => { row.__same = true })")
      files.move(moved, moved == "docs" ? :down : :up)

      left = @session.evaluate_script("#{rows}.filter((row) => row.getAttribute('aria-expanded') === 'false')" \
                                      ".map((row) => row.dataset.value)")
      raise "#{moved} moved, closed: #{left.inspect}, not #{closed.inspect}" unless left == closed

      anew = @session.evaluate_script("#{rows}.filter((row) => !row.__same).map((row) => row.dataset.value)")
      raise "#{moved} moved, and the page has new rows for #{anew.inspect}" unless anew.empty?
    end
    visit("/tgate/reset")
  end

  # The server renders the rows under its own open folders showing and
  # those under its closed ones hidden. In a tree with no moves to settle
  # nothing read them again: a new row stood under a closed folder, and
  # one under a folder the person had opened could not be seen.
  def trees_show_new_rows_as_their_folder_says
    rows = [["photos", { expanded: true }, [["beach"]]], ["docs", {}, [["report"]]], ["notes"]]
    files = kept_tree(rows)
    files.expand("docs").collapse("photos")
    tree_focus("notes")
    @session.driver.browser.keyboard.type(:end)
    @session.execute_script("document.activeElement.blur()")
    refresh_kept_tree([["photos", { expanded: true }, [["beach"]]], ["docs", {}, [["report"], ["budget"]]]])

    raise "a row under an open folder does not show: #{files.rows.inspect}" unless
      files.rows == %w[photos docs report budget]

    refresh_kept_tree([["photos", { expanded: true }, [["beach"], ["city"]]]])
    raise "a row under a closed folder shows: #{files.rows.inspect}" unless files.rows == %w[photos]

    stops = @session.evaluate_script("[...document.querySelectorAll(\"#kept [tabindex='0']\")]" \
                                     ".map((row) => row.dataset.value)")
    raise "Tab stops at #{stops.inspect}" unless stops == %w[photos]
  end

  # A tree that is not reorderable gives each row an id by its place, so
  # with a row added above a morph keeps each element for the row below
  # the one it was. What the person did went with the element: the folder
  # they closed was open again, and its own row was hidden with it.
  def trees_keep_what_a_person_did_with_its_row
    rows = [["docs", { expanded: true }, [["report"]]], ["photos", { expanded: true }, [["beach"]]], ["notes"]]
    plain = ->(more) { [*more, *rows] }
    grouped = ->(more) { [[nil, { heading: "One" }, [*more, ["inbox"]]], [nil, { heading: "Two" }, rows]] }
    orders = { plain => %w[new docs report photos notes], grouped => %w[new inbox docs report photos notes] }
    orders.each do |tree, order|
      files = kept_tree(tree.call([]))
      files.collapse("photos")
      refresh_kept_tree(tree.call([["new"]]))

      raise "with a row above, showing #{files.rows.inspect}" unless files.rows == order
      raise "Photos opened, or Docs closed" unless files.expanded?("docs") && !files.expanded?("photos")

      refresh_kept_tree(tree.call([]))
      raise "and with it gone again, #{files.rows.inspect}" unless files.rows == order - %w[new]
    end
  end

  # The row a person is on. With a row added above, focus stayed on the
  # element and so went to the row above theirs, where the next key
  # opened, closed or followed another row; and with another row current
  # the tree took Tab twice.
  def trees_keep_focus_and_tab_on_a_persons_row
    rows = ->(current) { %w[docs photos notes trash].map { |name| [name, { current: name == current }] } }
    kept_tree(rows.call("docs"))
    tree_focus("docs")
    @session.driver.browser.keyboard.type(:down)
    read = <<~JS
      [document.activeElement.dataset.value ?? null,
       [...document.querySelectorAll("#kept [tabindex='0']")].map((row) => row.dataset.value)]
    JS

    refresh_kept_tree([["new"], *rows.call("docs")])
    found = @session.evaluate_script(read)
    raise "with a row above, focus and Tab are on #{found.inspect}" unless found == ["photos", %w[photos]]

    @session.execute_script("document.activeElement.blur()")
    refresh_kept_tree(rows.call("trash"))
    found = @session.evaluate_script(read)
    raise "with Trash current, focus and Tab are on #{found.inspect}" unless found == [nil, %w[photos]]
  end

  # A row's box holds the value it posts, and a box a person had changed
  # kept both from the morph: with a row added above, the box drawn
  # selected beside one row posted the row below it. A box no one had
  # touched was drawn as the server said and went on posting what it had
  # at first.
  def trees_post_the_rows_they_draw_selected
    several = { selection_mode: "multiple", selection_name: "ids" }
    rows = [["report"], ["budget"], ["notes"]]
    files = kept_tree(rows, **several)
    files.select("budget")
    refresh_kept_tree([["new"], *rows], **several)
    drawn_and_posted("a row added above Budget", files, %w[budget])

    files = kept_tree(rows, **several, selected: %w[report])
    refresh_kept_tree(rows, **several, selected: %w[notes])
    drawn_and_posted("the server's selection changed", files, %w[notes])

    one = { selection_mode: "single", selection_name: "id" }
    files = kept_tree(rows, **one, selected: %w[report])
    files.select("budget")
    refresh_kept_tree(rows, **one, selected: %w[notes])
    drawn_and_posted("one row, theirs Budget, the server's Notes", files, %w[budget])
  end

  # A chord is not the bare key. With Alt, Ctrl or Meta held an arrow is
  # the browser's (Alt with ArrowLeft is its Back): the tree moves no
  # focus, opens and closes nothing and does not take the key. Down
  # would have moved focus and Left would have closed the open parent,
  # as each alone still does. A reorderable tree keeps its own four
  # chords, which this proof leaves out: each would send a move.
  def trees_leave_a_modified_arrow_to_the_browser
    chords = %i[alt control meta].product(%i[down left])
    trees = { "default" => ["docs", "guides", chords],
              "reorderable" => ["documents", "report", chords - [%i[alt down]]] }
    trees.each do |example, (parent, child, held)|
      visit("/previews/poetry/ui/tree/#{example}")
      note_arrows_taken
      held.each do |chord|
        tree_focus(parent)
        @session.driver.browser.keyboard.type(chord)
        raise "#{example}: #{chord.join(" with ")} left #{tree_focus_and_open.inspect}" unless
          tree_focus_and_open == [parent, [parent]]
      end
      raise "#{example}: the tree took #{arrows_taken} of #{held.size} chords for itself" unless arrows_taken.zero?

      tree_focus(parent)
      @session.driver.browser.keyboard.type(:left)
      raise "#{example}: Left alone left #{tree_focus_and_open.inspect}" unless tree_focus_and_open == [parent, []]

      @session.driver.browser.keyboard.type(:right, :down)
      raise "#{example}: Right and Down alone left #{tree_focus_and_open.inspect}" unless
        tree_focus_and_open == [child, [parent]]
      raise "#{example}: the tree took #{arrows_taken} of the 3 arrows pressed alone" unless arrows_taken == 3
    end
  end

  # A single accordion: opening one closes the other, and the open one
  # stays open when it is pressed again.
  def accordion_opens_one_and_closes_the_other
    visit("/previews/poetry/ui/accordion/default")
    accordion = Poetry::Ui::Testing::Accordion.new(root_for("accordion"), session: @session)

    raise "values #{accordion.values.inspect}" unless accordion.values == %w[shipping returns warranty]
    raise "born with #{accordion.open.inspect} open" unless accordion.open == %w[shipping]

    chained(accordion, accordion.expand("returns", via: :keyboard))
    raise "keyboard left #{accordion.open.inspect} open" unless accordion.open == %w[returns]
    raise "the panel has no text" if accordion.panel_text("returns").empty?

    kept = begin
      chained(accordion, accordion.collapse("returns"))
      false
    rescue Capybara::ExpectationNotMet => e
      e.message.include?("collapsible")
    end
    raise "a single accordion let its open item close" unless kept && accordion.open?("returns")

    chained(accordion, accordion.expand(accordion.labels.last))
    raise "a label did not name the item: #{accordion.open.inspect}" unless accordion.open == %w[warranty]
  end

  # On multiple, items open beside each other and close one at a time.
  def accordion_holds_several_open
    visit("/previews/poetry/ui/accordion/multiple")
    accordion = Poetry::Ui::Testing::Accordion.new(root_for("accordion"), session: @session)
    values = accordion.values

    values.each { |value| accordion.expand(value, via: :keyboard) }
    raise "not every item opened: #{accordion.open.inspect}" unless accordion.open == values

    chained(accordion, accordion.collapse(values.first))
    raise "closing one left #{accordion.open.inspect}" unless accordion.open == values.drop(1)
  end

  # Selection: one row from the keyboard, a Shift range, every row, none.
  def data_table_selects_rows
    visit("/previews/poetry/ui/data_table/selectable")
    table = Poetry::Ui::Testing::DataTable.new(root_for("data_table"), session: @session)

    raise "headers #{table.headers.inspect}" unless table.headers == %w[Invoice Customer Amount]
    raise "rows #{table.rows.inspect}" unless table.rows.first == ["INV-001", "Acme", "$250.00"]
    raise "born with #{table.selected.inspect}" unless table.selected.empty? && table.all_state == "false"

    count_input
    chained(table, table.deselect_all)
    raise "clearing an empty selection pressed: #{input_seen}" unless input_seen == [0, 0]

    table.select("INV-002", via: :keyboard)
    raise "one row: #{table.selected.inspect}, header #{table.all_state}" unless
      table.selected == %w[INV-002] && table.all_state == "mixed"
    raise "the row does not say it is selected" unless @session.has_css?("tr[aria-selected='true']", count: 1)

    table.deselect("INV-002").select_range("INV-001", "INV-003")
    raise "the range: #{table.selected.inspect}" unless table.selected == %w[INV-001 INV-002 INV-003]
    raise "the header over every row: #{table.all_state}" unless table.all_state == "true"

    table.deselect("INV-002")
    chained(table, table.deselect_all)
    raise "cleared: #{table.selected.inspect}, header #{table.all_state}" unless
      table.selected.empty? && table.all_state == "false"

    chained(table, table.select_all(via: :keyboard))
    raise "every row: #{table.selected.inspect}" unless table.selected.size == 3

    count_input
    chained(table, table.select_all)
    raise "selecting every row again pressed: #{input_seen}" unless input_seen == [0, 0] && table.selected.size == 3
  end

  # The server's half: the sorted column is read from the headings, a
  # heading's link is followed and the filter submitted, each to the
  # address it names.
  def data_table_follows_sort_and_filter
    visit("/previews/poetry/ui/data_table/default")
    table = Poetry::Ui::Testing::DataTable.new(root_for("data_table"), session: @session)

    raise "sorted #{table.sorted.inspect}" unless table.sorted == %w[Invoice ascending]

    table.sort_by("Customer")
    raise "the address after sorting: #{@session.current_url}" unless
      @session.current_url.include?("sort=customer") && @session.current_url.include?("dir=asc")

    stands_on_the_page(table)

    chained(table, table.filter("acme"))
    raise "the address after filtering: #{@session.current_url}" unless @session.current_url.include?("q=acme")

    stands_on_the_page(table)
    unknown = begin
      table.sort_by("Amount")
      false
    rescue Capybara::ElementNotFound => e
      e.message.include?("no sortable column")
    end
    raise "a column with no sort link was sorted" unless unknown

    # A page that comes later than Capybara would wait is waited for, as
    # the page after a heading's press is.
    late = ActiveSupport::Notifications.subscribe("start_processing.action_controller") do |event|
      sleep 1 if event.payload[:path].include?("q=globex")
    end
    Capybara.using_wait_time(0.3) { chained(table, table.filter("globex")) }
    stands_on_the_page(table)

    # A filter the page does not answer is said, not taken as done.
    @session.execute_script("addEventListener('submit', (event) => { event.preventDefault(); " \
                            "event.stopImmediatePropagation() }, true)")
    unanswered = begin
      Capybara.using_wait_time(0.5) { table.filter("nobody") }
      "nothing"
    rescue Capybara::ExpectationNotMet => e
      e.message
    end
    raise "a filter with no answer said #{unanswered}" unless
      unanswered == 'the address never carried q="nobody" after filtering'
  ensure
    ActiveSupport::Notifications.unsubscribe(late) if late
  end

  # The widths a resizable table's handles say, while the window changes
  # under them. A screen reader reads a handle's aria-valuenow whenever
  # its reader comes to it, with focus on it or not. The widths were
  # written when the page loaded, and for a handle as it was used: a
  # window that narrowed left every handle saying the wide page's widths,
  # the first use of one handle left the others saying them still, and
  # the last column, which takes the room the others leave, said a width
  # it was no longer drawn at. Here the window narrows, a handle takes a
  # key and the window widens again. Each time the proof first sees the
  # columns move, and then every handle says the width its column is
  # drawn at. It proves the controller, not a tester's moves, so its test
  # sits outside test/browser/testers, as the menus' do.
  def tables_handles_say_the_width_drawn
    %w[table/resizable data_table/resizable_columns].each do |page|
      visit("/previews/poetry/ui/#{page}")
      loaded = handles_say_the_width_drawn("#{page} as loaded")

      @session.current_window.resize_to(560, POETRY_BROWSER_VIEWPORT.last)
      raise "#{page}: the columns did not narrow with the window" unless wait_for { head_widths.first < loaded.first }

      narrowed = handles_say_the_width_drawn("#{page} once the window narrowed")

      @session.execute_script("document.querySelector(\"[data-slot='table-resizer']\").focus()")
      type(:right)
      raise "#{page}: Right did not widen the first column by 10 pixels" unless
        wait_for { head_widths.first == narrowed.first + 10 }

      sized = handles_say_the_width_drawn("#{page} once the first handle took a key")

      @session.current_window.resize_to(*POETRY_BROWSER_VIEWPORT)
      raise "#{page}: the last column did not take the room of the wider window" unless
        wait_for { head_widths.last > sized.last }

      handles_say_the_width_drawn("#{page} once the window widened again")
    end
  ensure
    @session.current_window.resize_to(*POETRY_BROWSER_VIEWPORT)
  end

  # The last column of a table whose columns add up to less than its
  # container. It is drawn in the room they leave, past its own maximum in
  # a wide window, where its handle said a number above its aria-valuemax
  # and Chrome told a screen reader the maximum. A key or a drag on it
  # moved the width written on the table, under the container's: nothing on
  # the page moved, and the page was told of a width no one could see. Here
  # the first column goes to its narrowest in a wide window, and each move
  # of the last one is read as drawn, as said, as Chrome hands it to a
  # screen reader and as the page is told of it.
  def tables_last_handle_moves_what_is_drawn
    @session.current_window.resize_to(1700, POETRY_BROWSER_VIEWPORT.last)
    visit("/previews/poetry/ui/table/resizable")
    @session.execute_script(<<~JS)
      for (let box = document.querySelector("table").parentElement; box !== document.body; box = box.parentElement) {
        box.style.maxWidth = "none"
        box.style.width = "100%"
      }
      window.__told = []
      document.addEventListener("poetry:table:resize", (event) => window.__told.push(event.detail.width))
    JS
    first, last = @session.all("[data-slot='table-resizer']").to_a.values_at(0, -1)
    told = -> { @session.evaluate_script("window.__told.splice(0)") }
    type_on = lambda do |handle, *keys|
      @session.execute_script("arguments[0].focus()", handle)
      type(*keys)
    end

    type_on.call(first, :home)
    handles_say_the_width_drawn("the first column at its narrowest")
    drawn = head_widths.last
    raise "the last column is drawn #{drawn} wide, not past its 800: the proof saw nothing" unless drawn > 800
    raise "the handle says a maximum of #{last["aria-valuemax"]} for #{drawn}" unless
      last["aria-valuemax"] == drawn.to_s
    raise "a screen reader is told #{width_told_a_screen_reader} for #{drawn}" unless
      width_told_a_screen_reader == drawn

    told.call
    type_on.call(last, :left, :right, :end, :home, :enter)
    left, top = middle_of("th:last-child [data-slot='table-resizer']")
    @session.driver.browser.mouse.move(x: left, y: top).down.move(x: left - 40, y: top).up
    raise "a move no one can see told the page #{said}" unless (said = told.call).empty?
    raise "the last column went to #{head_widths.last} from #{drawn}" unless head_widths.last == drawn

    @session.current_window.resize_to(*POETRY_BROWSER_VIEWPORT)
    raise "the last column kept its #{drawn} in a narrower window" unless wait_for { head_widths.last < 790 }

    narrowed = head_widths.last
    type_on.call(last, :right)
    raise "Right took #{narrowed} to #{head_widths.last}" unless wait_for { head_widths.last == narrowed + 10 }
    raise "Right told the page #{said}, not #{narrowed + 10}" unless (said = told.call) == [narrowed + 10]

    handles_say_the_width_drawn("the last column a step wider")
    raise "the handle says a maximum of #{last["aria-valuemax"]}, not 800" unless last["aria-valuemax"] == "800"
  ensure
    @session.current_window.resize_to(*POETRY_BROWSER_VIEWPORT)
  end

  # What a selectable Data Table's header box draws. With some rows chosen
  # and not all it says mixed, which the Data Table tester's proof reads;
  # what it drew was a tick. A Checkbox held the one glyph it was rendered
  # with, and its state changes in the browser: the header box is rendered
  # empty and turns mixed there, and a box rendered mixed is checked by a
  # press, after which it drew a dash. No picture saw either, since a
  # preview is drawn at rest. Here rows are chosen and let go with a real
  # pointer, and after each press the box draws what it says: nothing, a
  # dash or a tick, and never two glyphs. A press on the dash chooses
  # every row, as the Data Table guide says. Then the Checkbox by itself,
  # rendered mixed and pressed once.
  def tables_select_all_draws_what_it_says
    visit("/previews/poetry/ui/data_table/selectable")
    all = "[data-slot='data-table-select-all']"
    row = "[data-slot='data-table-select-row']"

    box_draws(all, "false", [], "with no row chosen")
    press_at(*centre_of(row))
    box_draws(all, "mixed", %w[dash], "with one row of three chosen")

    press_at(*centre_of(all))
    box_draws(all, "true", %w[tick], "once the dash was pressed")
    raise "a press on the dash did not choose every row" unless
      @session.has_css?("#{row}[aria-checked='true']", count: 3)

    press_at(*centre_of(row))
    box_draws(all, "mixed", %w[dash], "with one row of three let go again")
    press_at(*centre_of(row))
    box_draws(all, "true", %w[tick], "with that row chosen again")
    press_at(*centre_of(all))
    box_draws(all, "false", [], "once the tick was pressed")

    visit("/previews/poetry/ui/checkbox/indeterminate")
    box_draws("[data-slot='checkbox']", "mixed", %w[dash], "a checkbox rendered mixed")
    press_at(*centre_of("[data-slot='checkbox']"))
    box_draws("[data-slot='checkbox']", "true", %w[tick], "a checkbox rendered mixed, once pressed")
  end

  # Which side of its column a Table's heading sits on. The themes pinned
  # a heading to the left, so where text runs right to left it sat at the
  # far side of the column from the cells under it, which follow the
  # direction; the pictures are drawn left to right and never saw it.
  # Here each page is read left to right and then right to left: the
  # words of every heading sit on the side of the column the words of
  # its first cell sit on, and the first column's are on the side text
  # starts from. The amounts, which each page aligns itself, sit on the
  # side text ends on, heading and cells alike.
  def tables_headings_start_where_their_cells_do
    starts = { "ltr" => "left", "rtl" => "right" }
    %w[table/default data_table/default table/resizable].each do |page|
      visit("/previews/poetry/ui/#{page}")
      starts.each do |direction, start|
        @session.execute_script("document.documentElement.setAttribute('dir', arguments[0])", direction)
        columns = column_sides
        raise "#{page}, #{direction}: no column with words in its heading and its first cell" if columns.empty?

        apart = columns.reject { |_, head, cell| head == cell }
        unless apart.empty?
          raise "#{page}, #{direction}: " + apart.map { |name, head, cell|
            "the heading #{name} sits on the #{head} of its column and its cells on the #{cell}"
          }.join(", ")
        end
        raise "#{page}, #{direction}: the first column's heading sits on the #{columns.first[1]}" unless
          columns.first[1] == start
        raise "#{page}, #{direction}: the amounts sit on the #{columns.last[2]}, the side text starts from" if
          columns.last[2] == start
      end
    end
  end

  # Where the boxes of a selectable Data Table's first column sit. A head
  # or a cell that holds a checkbox drops the padding of one side, so the
  # column is no wider than its box needs. The themes dropped it on the
  # right, which is the side a row ends on left to right and the side it
  # starts from right to left: there the rows' boxes stood against the
  # table's edge, and the header's, which was pinned to the left, stood
  # out of line with them. Here the header's box and the first row's are
  # measured from the edge of their cells a row starts from, both ways
  # round: the four distances are one, and it is not nothing.
  def tables_select_column_keeps_its_side
    visit("/previews/poetry/ui/data_table/selectable")
    gaps = %w[ltr rtl].to_h do |direction|
      @session.execute_script("document.documentElement.setAttribute('dir', arguments[0])", direction)
      [direction, select_box_gaps]
    end
    raise "no box in the select column: #{gaps}" unless gaps.values.all? { |pair| pair.size == 2 }
    return if gaps.values.flatten.uniq.size == 1 && gaps["ltr"].first.positive?

    raise "the select column's boxes, the header's and then a row's, in pixels from the edge of their cell a " \
          "row starts from: #{gaps["ltr"].inspect} left to right and #{gaps["rtl"].inspect} right to left"
  end

  # The side a part's words start from. Six theme rules named the left,
  # which left to right is the side text starts from, so no picture saw
  # them; right to left the words stood on the far side of their part.
  # Each part is read as the browser computed it, both ways round, in the
  # window the previews are drawn in, which is wide enough for the two
  # headers to leave the middle.
  def text_sides_follow_the_direction
    far = { "ltr" => %w[right end center], "rtl" => %w[left end center] }
    TEXT_PARTS.each do |page, part|
      visit("/previews/poetry/ui/#{page}")
      far.each do |direction, sides|
        write_direction(direction)
        side = @session.evaluate_script(<<~JS, part)
          (() => { const found = document.querySelector(arguments[0]); return found && getComputedStyle(found).textAlign })()
        JS
        raise "#{page} has no #{part}" unless side
        raise "#{page}, #{direction}: the words of #{part} stand at the #{side}" if sides.include?(side)
      end
    end
  end

  # What a part keeps on each of its sides is on the other side right to
  # left. The themes named the left and the right, so a page read right
  # to left had a group's outer corners rounded in its middle, a select's
  # arrow over its words and a dialog's close button over its title. Each
  # part's two sides are read as the browser computed them, both ways
  # round.
  def text_sides_parts_are_mirrored
    MIRRORED_PARTS.each do |page, parts|
      visit("/previews/poetry/ui/#{page}")
      write_direction("ltr")
      ltr = part_sides(parts)
      write_direction("rtl")
      rtl = part_sides(parts)
      raise "#{page} has no part to read" if ltr.empty?

      apart = ltr.zip(rtl).reject { |one, other| one == other }
      raise "#{page}, from the start of the line: #{apart.first(3).map { |pair| pair.join(" but right to left ") }}" if
        apart.any?
    end
  end

  # A sidebar's column is fixed over the room its shell keeps in the row.
  # The room leads the row, so right to left it lay on the right, and a
  # column on the left stood over the page. A row's badge was pinned to
  # the right, where its icon is there. The preview's frame is a pixel
  # wide, so the row starts a pixel inside the column.
  def text_sides_sidebar_keeps_its_room
    visit("/previews/poetry/ui/sidebar/default")
    %w[ltr rtl].each do |direction|
      write_direction(direction)
      gap = edges_of("[data-slot='sidebar-gap']")
      column = edges_of("[data-slot='sidebar-container']")
      page = edges_of("[data-slot='sidebar-inset']")
      raise "#{direction}: the room is at #{gap} and the column at #{column}" unless
        gap.zip(column).all? { |one, other| (one - other).abs <= 1 }
      raise "#{direction}: the column ends at #{column.last} and the page starts at #{page.first}" unless
        (column.last - page.first).abs <= 1

      icon = edges_of("[data-slot='sidebar-menu-item']:has([data-slot='sidebar-menu-badge']) svg").first
      badge = edges_of("[data-slot='sidebar-menu-badge']").first
      raise "#{direction}: the badge stands at #{badge} and the icon at #{icon}" unless
        direction == "ltr" ? icon < badge : badge < icon
    end
  end

  # A carousel's slides run the way text does. Right to left its buttons
  # and its arrow keys stayed as they were, so each sent the strip away
  # from the side it stood on. A slide's picture is measured from the edge
  # of the view text starts from, where it comes to rest. The strip is
  # scrolled by script at once (reduced motion), so no scroll is waited on.
  def text_sides_carousel_turns_round
    %w[ltr rtl].each do |direction|
      visit("/previews/poetry/ui/carousel/spacing")
      write_direction(direction)
      @session.execute_script("document.documentElement.setAttribute('data-motion', 'reduce')")
      on, back = direction == "ltr" ? %i[right left] : %i[left right]
      view = @session.find("[data-slot='carousel-content']")
      { on => 1, back => 0 }.each do |key, slide|
        view.send_keys(key)
        raise "#{direction}: the #{key} arrow left slide #{slide + 1} at #{carousel_rest(slide)}px from its edge" unless
          wait_for { carousel_rest(slide).abs <= 1 }
      end
      previous = edges_of("[data-slot='carousel-previous']").first
      following = edges_of("[data-slot='carousel-next']").first
      raise "#{direction}: Previous stands at #{previous} and Next at #{following}" unless
        direction == "ltr" ? previous < following : following < previous
    end
  end

  # A sidebar on the right kept its room on the left: the room led the row
  # whichever edge the column hung on, so the column stood over the page
  # and an empty strip lay on the other side. Everything one on the left
  # is, one on the right is mirrored. A floating column in icon mode is
  # two pixels wider than its room, on either side. The rail on the right
  # lay inside the column, over the ends of its rows, and left the window
  # with a column that closed.
  def text_sides_sidebar_takes_either_side
    SIDEBARS.each do |variant, collapsible, open|
      shell = "variant=#{variant}&collapsible=#{collapsible}&open=#{open}"
      left = sidebar_both_ways("side=left&#{shell}")
      right = sidebar_both_ways("side=right&#{shell}")
      ARROWS.each_key { |direction| hold_mirrored("#{direction}, #{shell}", left[direction], right[direction]) }
    end
  end

  # Previous stands where text starts and Next where it ends, so right to
  # left the two change places. A calendar's chevrons kept their pictures
  # there and each pointed in, at the month's name. The direction is read
  # from where the drawn line's tip lands, so a chevron turned twice, or
  # by any other class, is caught.
  def text_sides_pagers_point_outward
    PAGERS.each do |page, opener|
      ARROWS.each do |direction, (onward, back)|
        visit("/previews/poetry/ui/#{page}")
        write_direction(direction)
        @session.find(opener, match: :first).click if opener
        raise "#{page}, #{direction}: no pair of chevrons" unless wait_for { chevrons_drawn.size == 2 }

        (previous, previous_at), (following, following_at) = chevrons_drawn
        raise "#{page}, #{direction}: Previous points #{previous} and Next #{following}" unless
          [previous, following] == [back.to_s, onward.to_s]
        raise "#{page}, #{direction}: Previous stands at #{previous_at} and Next at #{following_at}" unless
          direction == "ltr" ? previous_at < following_at : following_at < previous_at
      end
    end
  end

  # A week runs the way text does, and an arrow key went by the date: right
  # to left the left arrow went to the day on the right.
  def text_sides_calendar_keys_go_to_their_side
    ARROWS.each do |direction, (onward, back)|
      visit("/previews/poetry/ui/calendar/default")
      write_direction(direction)
      { onward => %w[2026-06-16 2026-06-17], back => %w[2026-06-16 2026-06-15] }.each do |key, (from, to)|
        start = calendar_day_focused(from)
        @session.active_element.send_keys(key)
        day, place = calendar_day_focused
        raise "#{direction}: the #{key} arrow went from #{from} to #{day}" unless day == to
        raise "#{direction}: the #{key} arrow went from #{start.last}px to #{place}px" unless
          key == :right ? place > start.last : place < start.last
      end

      calendar_day_focused("2026-06-30")
      @session.active_element.send_keys(onward)
      raise "#{direction}: the #{onward} arrow went from the month's last day to #{calendar_day_focused.first}" unless
        calendar_day_focused.first == "2026-07-01"
    end
  end

  # A questionnaire's Previous stands where text starts, and its arrow keys
  # stayed as they were: right to left the right arrow, on Previous's side,
  # went on.
  def text_sides_questionnaire_keys_go_to_their_side
    ARROWS.each do |direction, (onward, back)|
      visit("/previews/poetry/ui/questionnaire/default")
      write_direction(direction)
      first = questionnaire_title
      @session.find("[data-slot='questionnaire-item']:not([hidden]) [data-slot='questionnaire-choice']",
                    match: :first).click
      { back => true, onward => false, back.to_sym => true }.each do |key, stays|
        @session.find_button("Next").send_keys(key)
        raise "#{direction}: the #{key} arrow left #{questionnaire_title.inspect} on show" unless
          (questionnaire_title == first) == stays
      end
    end
  end

  # Right to left a group's first panel is on the right, and the handle went
  # the other way: an arrow key moved it from the side pressed, and a drag
  # from the pointer. Sizes of 25 and 50 add up to 75: a drag of 80px moved
  # the handle 106.
  def text_sides_resizable_goes_to_the_side_sent
    ARROWS.each do |direction, (onward, back)|
      visit("/previews/poetry/ui/resizable/default")
      write_direction(direction)
      { right: :>, left: :<, home: onward == :right ? :< : :>, end: onward == :right ? :> : :< }.each do |key, side|
        resizable_moves("#{direction}, #{key}", side) { |handle| handle.send_keys(key) }
      end
      toward = back == :left ? -80 : 80
      visit("/previews/poetry/ui/resizable/default")
      write_direction(direction)
      @session.execute_script(<<~JS)
        [...document.querySelectorAll("[data-slot=resizable-panel]")].forEach((panel, at) => { panel.style.flexGrow = [25, 50][at] })
      JS
      moved = resizable_moves("#{direction}, a drag of #{toward}px", toward.positive? ? :> : :<) do |handle|
        drag_across(handle, toward)
      end
      raise "#{direction}: a drag of #{toward}px moved the handle #{moved}px" unless (moved - toward).abs <= 1
    end
    resizable_stays_vertical
  end

  # The chips run the way text does, and the keys went by their order: right
  # to left the left arrow went from the input to the chip on its right, and
  # took from the text its key onward.
  def text_sides_combobox_chips_keys_go_to_their_side
    ARROWS.each do |direction, (onward, back)|
      visit("/previews/poetry/ui/combobox/multiple")
      write_direction(direction)
      @session.execute_script("document.querySelector('[data-slot=combobox-chip-input]').focus()")
      stops = [back, back, onward].map { |key| chip_focused_by(key) }
      raise "#{direction}: #{back}, #{back} and #{onward} went to #{stops}" unless
        stops.map(&:first) == %w[remix sveltekit remix]
      raise "#{direction}: the chips stand at #{stops}" unless
        (stops[1].last < stops[0].last) == (back == :left)

      combobox_caret_goes_on(direction, onward, back)
    end
  end

  # A context menu opened to the pointer's right whichever way text ran,
  # over what a person reading right to left had yet to read. The surface
  # is laid over the window, so the pointer has room on both sides, and
  # then none on the side the menu opens to.
  def text_sides_context_menu_opens_along_the_line
    ARROWS.each do |direction, (onward, back)|
      width = context_menu_surface(direction)
      { width / 2 => onward, (direction == "ltr" ? width - 6 : 6) => back }.each do |left, side|
        @session.driver.browser.mouse.click(x: left, y: 100, button: :right)
        raise "#{direction}: from a pointer at #{left} the menu opened at #{context_menu_edges}, not #{side}" unless
          wait_for { context_menu_beside?(left, side) }

        @session.active_element.send_keys(:escape)
        @session.assert_selector("[data-slot='context-menu-content'][data-closed]", visible: :all)
      end

      context_menu_surface(direction, "position: fixed; left: 40%; width: 20%; top: 100px; height: 100px")
      surface = edges_of("[data-slot='context-menu-trigger']")
      open_context_menu_by_key
      edge = onward == :right ? surface.last : surface.first
      raise "#{direction}: the keyboard opened the menu at #{context_menu_edges} by a surface at #{surface}" unless
        wait_for { context_menu_beside?(edge, onward) }

      width = context_menu_surface(direction)
      @session.execute_script("document.querySelector(\"[data-slot='context-menu']\")" \
                              ".setAttribute('data-poetry--core--popper-side-value', 'right')")
      @session.driver.browser.mouse.click(x: width / 2, y: 100, button: :right)
      raise "#{direction}: side: :right opened the menu at #{context_menu_edges}" unless
        wait_for { context_menu_beside?(width / 2, :right) }
    end
  end

  # A submenu opens after its row: on the right left to right, on the left
  # right to left. On a page read right to left the arrow keys were turned
  # and nothing else was: the chevron pointed right, against the row's
  # words, and the rows opened there too wherever they had room, so the
  # menu is stood in the middle of the window, with room on both sides.
  def text_sides_submenus_open_where_they_point
    SUBMENUS.each do |page, (press, family)|
      ARROWS.each do |direction, (onward, back)|
        visit("/previews/poetry/ui/#{page}")
        write_direction(direction)
        @session.execute_script("document.body.style.paddingInline = '360px'")
        @session.find("[data-slot='#{family}-trigger']", match: :first).public_send(press)
        row = @session.find("[data-slot='#{family}-sub-trigger']", match: :first)
        @session.execute_script("arguments[0].focus()", row)
        row.send_keys(onward)
        raise "#{page}, #{direction}: the #{onward} arrow opened no submenu" unless
          @session.has_css?("[data-slot='#{family}-sub-content'][data-open][data-side]")

        # The page was turned after its poppers had placed their closed
        # rows, so the rows' place is read once the popper has placed them open.
        seen = nil
        raise "#{page}, #{direction}: #{seen}, and the #{onward} arrow opened it" unless
          wait_for { (seen = submenu_sides(row)).values.uniq == [onward.to_s] }

        @session.active_element.send_keys(back)
        raise "#{page}, #{direction}: the #{back} arrow closed no submenu" unless
          @session.has_no_css?("[data-slot='#{family}-sub-content'][data-open]")
      end
    end
  end

  # A navigation menu's own panel hung from its trigger's left edge and an
  # arrow key went by the order of the triggers, so right to left the
  # panel ran off to the wrong side and the left arrow went right. A panel
  # that leaves a shared popup is lifted out of the flow for its exit: it
  # is held in one here, in a popup made wider than it, to read its edge.
  def text_sides_navigation_menu_turns_round
    ARROWS.each do |direction, (onward, back)|
      start = direction == "ltr" ? :first : :last
      visit("/previews/poetry/ui/navigation_menu/default")
      write_direction(direction)
      trigger = @session.find("[data-slot='navigation-menu-trigger']", match: :first)
      trigger.send_keys(:down)
      raise "#{direction}: no panel opened" unless @session.has_css?("[data-slot='navigation-menu-content'][data-open]")

      from = edges_of("[data-slot='navigation-menu-trigger']").public_send(start)
      panel = edges_of("[data-slot='navigation-menu-content']").public_send(start)
      raise "#{direction}: the trigger starts at #{from} and its panel at #{panel}" unless from == panel

      visit("/previews/poetry/ui/navigation_menu/viewport")
      write_direction(direction)
      first, second = @session.all("[data-slot='navigation-menu-trigger']", minimum: 2).first(2)
      { onward => [first, second], back => [second, first] }.each do |key, (from, to)|
        from.send_keys(key)
        raise "#{direction}: the #{key} arrow did not go from #{from.text} to #{to.text}" unless
          @session.active_element == to
      end
      first.send_keys(:down)
      raise "#{direction}: no popup opened" unless
        @session.has_css?("[data-slot='navigation-menu-viewport'] [data-slot='navigation-menu-content'][data-open]")

      view, panel = leaving_panel.map(&start)
      raise "#{direction}: the popup starts at #{view} and the panel leaving it at #{panel}" unless view == panel
    end
  end

  # The registration guard finds nothing missing on a healthy page.
  def registration_guard_passes
    visit("/previews/poetry/ui/dialog/default")
    testing = Object.new.extend(Poetry::Ui::Testing)
    missing = testing.poetry_unregistered_controllers(session: @session)
    raise "unregistered on a healthy page: #{missing.inspect}" unless missing.empty?
    raise "assertion did not pass" unless testing.assert_poetry_controllers_registered(session: @session)
  end

  # The registration guard names an injected unregistered poetry controller.
  def registration_guard_names_the_stray
    visit("/previews/poetry/ui/dialog/default")
    @session.execute_script(<<~JS)
      document.body.insertAdjacentHTML("beforeend", '<div data-controller="poetry--core--nope host--fine"></div>')
    JS
    testing = Object.new.extend(Poetry::Ui::Testing)
    missing = testing.poetry_unregistered_controllers(session: @session)
    raise "expected the injected identifier, got #{missing.inspect}" unless missing == ["poetry--core--nope"]

    begin
      testing.assert_poetry_controllers_registered(session: @session)
      raise "assertion passed with an unregistered controller on the page"
    rescue Poetry::Ui::Testing::RegistrationError => e
      raise "message lacks the identifier: #{e.message}" unless e.message.include?("poetry--core--nope")
    end
  end

  private

  # Records each form submission's form id and holds it there, so a
  # preview page (which has no server behind its forms) stays put.
  def count_composer_submits
    @session.execute_script(<<~JS)
      window.__composerSubmits = []
      document.addEventListener("submit", (event) => {
        window.__composerSubmits.push(event.target.id)
        event.preventDefault()
      }, true)
    JS
  end

  # Counts the keys and the pointer presses the page sees from here on.
  def count_input
    @session.execute_script(<<~JS)
      window.__input = { keys: 0, presses: 0 }
      document.addEventListener("keydown", () => { window.__input.keys += 1 }, true)
      document.addEventListener("pointerdown", () => { window.__input.presses += 1 }, true)
    JS
  end

  # The keys and the pointer presses the page has seen since count_input.
  def input_seen
    @session.evaluate_script("[window.__input.keys, window.__input.presses]")
  end

  # Drops files on a zone, as a drag from the desktop ends: the files are
  # made in the page, each a few bytes of the type its name says, and the
  # zone's chips are waited for.
  def drop_files(zone, *names)
    before = chip_names(zone)
    @session.execute_script(<<~JS, zone, names)
      (() => {
        const types = { png: "image/png", pdf: "application/pdf" };
        const transfer = new DataTransfer();
        for (const name of arguments[1]) {
          transfer.items.add(new File(["poetry"], name, { type: types[name.split(".").pop()], lastModified: 0 }));
        }
        document.querySelector(arguments[0])
          .dispatchEvent(new DragEvent("drop", { bubbles: true, cancelable: true, dataTransfer: transfer }));
      })()
    JS
    settled = wait_for { chip_names(zone) == before + names }
    raise "dropped #{names.inspect} on #{before.inspect}, the chips are #{chip_names(zone).inspect}" unless settled
  end

  # The names on a zone's chips, in the order the list shows them.
  def chip_names(zone)
    @session.evaluate_script(<<~JS, zone)
      Array.from(document.querySelectorAll(arguments[0] + " [data-slot=attachment-title]"), (title) => title.textContent)
    JS
  end

  # The script that finds the Remove button of the chip with that name: an
  # expression over a zone's selector and the name, its two arguments.
  def chip_remove_js
    <<~JS.strip
      Array.from(document.querySelectorAll(arguments[0] + " [data-slot=attachment]"))
        .find((chip) => chip.querySelector("[data-slot=attachment-title]").textContent === arguments[1])
        .querySelector("[data-upload-action=remove]")
    JS
  end

  # Puts focus on a chip's Remove, where Tab would bring it.
  def focus_remove_of(zone, name)
    @session.execute_script("#{chip_remove_js}.focus()", zone, name)
  end

  # A real pointer press on a chip's Remove, at the button's live centre.
  def press_remove_of(zone, name)
    x, y = @session.evaluate_script(<<~JS, zone, name)
      (() => {
        const button = #{chip_remove_js};
        button.scrollIntoView({ block: "center" });
        const box = button.getBoundingClientRect();
        return [box.x + box.width / 2, box.y + box.height / 2];
      })()
    JS
    @session.driver.browser.mouse.click(x: x, y: y)
  end

  # One key, to whatever holds focus.
  def type_key(key)
    @session.driver.browser.keyboard.type(key)
  end

  # What holds focus, as a person would name it: a chip's button by what
  # it does and the chip's file, another part by its slot, or the page.
  def focus_now
    @session.evaluate_script(<<~JS)
      (() => {
        const active = document.activeElement;
        if (!active || active === document.body) return "the page";
        const title = active.closest("[data-slot=attachment]")?.querySelector("[data-slot=attachment-title]");
        if (title) return `${active.getAttribute("data-upload-action")} of ${title.textContent}`;
        return active.getAttribute("data-slot") || active.tagName.toLowerCase();
      })()
    JS
  end

  # Waits for focus to rest where it is expected, and says where it is when it never does.
  def focus_rests_on(expected, after)
    raise "after #{after} focus is on #{focus_now}, not on #{expected}" unless wait_for { focus_now == expected }
  end

  # Renders a component under each id a selector has to quote, the id as
  # `given`, puts it alone on a preview's page and hands over its root once
  # its controllers have connected, with the id. No preview gives such an id.
  def each_quoted_id(slot, erb, ids: QUOTED_IDS)
    ids.each do |given|
      visit("/previews/poetry/ui/separator/horizontal")
      html = ApplicationController.render(inline: erb, locals: { given: given })
      @session.execute_script("document.body.innerHTML = arguments[0]", "<div style=\"padding: 60px\">#{html}</div>")
      root = @session.find("[data-slot='#{slot}']")
      connected = wait_for { @session.evaluate_script(<<~JS, root) }
        arguments[0].getAttribute("data-controller").split(" ").every((name) =>
          window.Stimulus.getControllerForElementAndIdentifier(arguments[0], name))
      JS
      raise "#{given}: the #{slot} put on the page never connected" unless connected

      yield root, given
    end
  end

  # Renders a Popover around the trigger written, puts it alone on a
  # preview's page, away from the window's edges, opens it with a press and
  # answers where its panel came to rest: how far under the trigger, and
  # how far its middle is from the trigger's, in whole pixels.
  def popover_against_trigger(trigger)
    visit("/previews/poetry/ui/separator/horizontal")
    html = ApplicationController.render(inline: <<~ERB)
      <div style="padding: 120px 0 0 320px">
        <%= poetry_popover(label: "Panel") do |popover| %>
          <% #{trigger} %>
          <p>Body</p>
        <% end %>
      </div>
    ERB
    @session.execute_script("document.body.innerHTML = arguments[0]", html)
    connected = wait_for do
      @session.evaluate_script(<<~JS)
        Boolean(window.Stimulus.getControllerForElementAndIdentifier(
          document.querySelector("[data-slot='popover']"), "poetry--core--popper"))
      JS
    end
    raise "the popover put on the page never connected" unless connected

    press_at(*centre_of("[data-slot='popover-trigger']"))
    @session.assert_selector("[data-slot='popover-content'][data-open][data-side]")
    measure = <<~JS
      (() => {
        const trigger = document.querySelector("[data-slot='popover-trigger']").getBoundingClientRect();
        const panel = document.querySelector("[data-slot='popover-content']").getBoundingClientRect();
        return [Math.round(panel.top - trigger.bottom),
                Math.round((panel.left + panel.width / 2) - (trigger.left + trigger.width / 2))];
      })()
    JS
    wait_for { @session.evaluate_script(measure)[1].zero? }
    @session.evaluate_script(measure)
  end

  # Brings the pointer to a navigation menu's trigger from outside the
  # menu's bar or from another trigger, lets its arrival open the panel,
  # and presses.
  def press_as_a_hand(trigger)
    @session.find(trigger, match: :first).hover
    raise "the pointer's arrival on #{trigger} opened nothing" unless
      @session.has_selector?("#{trigger}[aria-expanded='true']")

    @session.find(trigger, match: :first).click
  end

  # The triggers of the page's navigation menu that say their panel is
  # open, each as the selector that finds it by its panel's name.
  def expanded
    @session.evaluate_script(<<~JS)
      [...document.querySelectorAll("[data-slot='navigation-menu-trigger'][aria-expanded='true']")]
        .map((trigger) => `[aria-controls$="panel-${trigger.getAttribute("aria-controls").split("panel-").pop()}"]`)
    JS
  end

  # Whether the block comes true within two seconds.
  def wait_for
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 2
    loop do
      return true if yield
      return false if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

      sleep 0.05
    end
  end

  # Counts, from here on, the arrow keys something on the page took for
  # itself: the ones the browser no longer gets.
  def note_arrows_taken
    @session.execute_script(<<~JS)
      window.__arrows = 0
      document.addEventListener("keydown", (event) => {
        if (event.key.startsWith("Arrow") && event.defaultPrevented) window.__arrows += 1
      })
    JS
  end

  def arrows_taken = @session.evaluate_script("window.__arrows")

  # Opens the gate's page on a tree of these rows, and answers its tester.
  # A row is its value, its options and the rows under it; one with a
  # heading: in its options is a group.
  def kept_tree(rows, **options)
    visit("/tgate/reset")
    keep_tree(rows, options)
    visit("/tgate/kept")
    Poetry::Ui::Testing::Tree.new("#kept", session: @session)
  end

  # Has the server render that tree otherwise from now on, and refreshes
  # the page, which is a morph: what another person's change does.
  def refresh_kept_tree(rows, **options)
    keep_tree(rows, options)
    @session.execute_script(<<~JS)
      document.documentElement.removeAttribute("data-kept")
      document.addEventListener("turbo:morph", () => requestAnimationFrame(() => {
        document.documentElement.setAttribute("data-kept", "")
      }), { once: true })
      Turbo.session.refresh(location.href)
    JS
    raise "the refresh never landed" unless @session.has_css?("html[data-kept]", wait: 10)
  end

  def keep_tree(rows, options)
    @session.execute_script("document.cookie = 'kept_tree=' + encodeURIComponent(arguments[0]) + '; path=/'",
                            { options: options, rows: rows }.to_json)
  end

  # Each row of the gate's tree, top to bottom: its value, whether it
  # shows, what its aria-expanded says (nil with nothing under it),
  # whether it is drawn open, and its chevron's word.
  def kept_rows
    @session.evaluate_script(<<~JS)
      [...document.querySelectorAll("#kept [data-slot='tree-item']")].map((row) => ({
        value: row.dataset.value, showing: row.checkVisibility(), said: row.getAttribute("aria-expanded"),
        drawn: row.hasAttribute("data-expanded"),
        word: row.querySelector("[data-slot='tree-item-toggle']")?.getAttribute("aria-label") ?? null }))
    JS
  end

  # Holds the rows the gate's tree says are selected, the rows whose
  # boxes are drawn checked and the values a form would post to one list.
  def drawn_and_posted(what, files, wanted)
    drawn, posted = @session.evaluate_script(<<~JS)
      [[...document.querySelectorAll("#kept [data-slot='tree-item'][data-selected]")]
         .filter((row) => row.querySelector("[role='checkbox'][data-checked]")).map((row) => row.dataset.value),
       [...document.querySelectorAll("#kept input[type='checkbox']")]
         .filter((input) => input.checked && !input.disabled).map((input) => input.value)]
    JS
    found = { said: files.selected, drawn: drawn, posted: posted }
    raise "#{what}: #{found.inspect}, not #{wanted.inspect}" unless found.values.uniq == [wanted]
  end

  # Gives focus to the row of the page's first tree that has a value.
  def tree_focus(value)
    @session.execute_script(<<~JS, value)
      document.querySelector("[data-slot='tree'] [data-value='" + arguments[0] + "']").focus()
    JS
  end

  # The value of the row with focus, and the values of the rows that are open.
  def tree_focus_and_open
    @session.evaluate_script(<<~JS)
      [document.activeElement && document.activeElement.dataset.value,
       [...document.querySelectorAll("[data-slot='tree'] [aria-expanded='true']")].map((row) => row.dataset.value)]
    JS
  end

  # What each part keeps at the start and at the end of a line, itself
  # and in its ::after: padding, margins, borders, corners, its place and
  # how far it is moved.
  def part_sides(parts)
    @session.evaluate_script(<<~JS, parts)
      (() => { const rtl = document.documentElement.dir === "rtl"
               const round = (value) => Math.round((parseFloat(value) || 0) * 10) / 10 || 0
               const pair = (style, left, right) => (rtl ? [right, left] : [left, right]).map((side) => round(style[side]))
               const sides = (style) => [
                 ["paddingLeft", "paddingRight"], ["marginLeft", "marginRight"], ["borderLeftWidth", "borderRightWidth"],
                 ["borderTopLeftRadius", "borderTopRightRadius"], ["borderBottomLeftRadius", "borderBottomRightRadius"],
                 ...(style.position === "static" ? [] : [["left", "right"]])
               ].map(([left, right]) => pair(style, left, right).join("/"))
                 .concat(round(style.translate) * (rtl ? -1 : 1) || 0).join(" ")
               return [...document.querySelectorAll(arguments[0])].map((part) => {
                 const after = getComputedStyle(part, "::after")
                 return `${part.dataset.slot || part.tagName}: ${sides(getComputedStyle(part))}` +
                   (after.content === "none" ? "" : ` after ${sides(after)}`) }) })()
    JS
  end

  # The left and the right edge of the first part a selector finds, in px.
  def edges_of(selector)
    @session.evaluate_script(<<~JS, selector)
      (() => { const box = document.querySelector(arguments[0]).getBoundingClientRect()
               return [Math.round(box.left), Math.round(box.right)] })()
    JS
  end

  # Where the parts of the shell the sidebar gate draws lie, by direction.
  def sidebar_both_ways(shell)
    visit("/sidegate?#{shell}")
    ARROWS.keys.to_h do |direction|
      write_direction(direction)
      [direction, sidebar_places]
    end
  end

  # Holds a sidebar on the right to the mirror of the same one on the left,
  # its rail clear of its rows, and its column to its own room.
  def hold_mirrored(shell, left, right)
    width = left.delete("window")
    right.delete("window")
    rows = [left.delete("menu-button").last, right.delete("menu-button").first]
    raise "#{shell}: the rail is at #{left["rail"]} or #{right["rail"]}, over the end of the rows at #{rows}" unless
      left["rail"].first >= rows.first && right["rail"].last <= rows.last

    mirrored = right.transform_values { |from, to| [width - to, width - from] }
    raise "#{shell}: on the left #{left}, on the right mirrored #{mirrored}" unless left == mirrored
    return if left["container"].last - left["inset"].first <= 2

    raise "#{shell}: the column ends at #{left["container"].last} and the page starts at #{left["inset"].first}"
  end

  # Where a sidebar's column, the room kept for it, its rail, its first
  # row and the page lie: the left and the right edge of each in px, and
  # the window's width.
  def sidebar_places
    @session.evaluate_script(<<~JS)
      (() => { const edges = (part) => { const box = document.querySelector(`[data-slot='sidebar-${part}']`).getBoundingClientRect()
                                         return [Math.round(box.left), Math.round(box.right)] }
               return { container: edges("container"), gap: edges("gap"), inset: edges("inset"),
                        rail: edges("rail"), "menu-button": edges("menu-button"),
                        window: document.documentElement.clientWidth } })()
    JS
  end

  # The chevrons of a page that lie along the line, in the order they are
  # written: the side each one's tip is drawn on, and where it stands.
  def chevrons_drawn
    @session.evaluate_script(<<~JS)
      [...document.querySelectorAll("svg")].filter((svg) => svg.checkVisibility()).flatMap((svg) => {
        const path = svg.querySelector("path")
        if (svg.childElementCount !== 1 || !/^m(15 18-6-6 6-6|9 18 6-6-6-6)$/.test(path?.getAttribute("d"))) return []
        const at = (length) => path.getPointAtLength(length).matrixTransform(path.getScreenCTM()).x
        const tip = at(path.getTotalLength() / 2)
        return [[tip < at(0) ? "left" : "right", Math.round(svg.getBoundingClientRect().left)]] })
    JS
  end

  # Puts focus on a calendar's day when one is named, and answers the day
  # that has it: its date, and where it stands.
  def calendar_day_focused(date = nil)
    @session.evaluate_script(<<~JS, date)
      (() => { if (arguments[0]) document.querySelector(`[data-date='${arguments[0]}']:not([data-outside])`).focus()
               const day = document.activeElement
               return [day.dataset.date, Math.round(day.getBoundingClientRect().left)] })()
    JS
  end

  # Moves the handle by the block, and holds where it went and what it says.
  def resizable_moves(what, side)
    handle = @session.find("[data-slot='resizable-handle']")
    from, = resizable_drawn
    yield handle
    to, said, share = resizable_drawn
    raise "#{what}: the handle went from #{from}px to #{to}px" unless to.public_send(side, from)
    raise "#{what}: it says #{said} and its first panel is drawn at #{share}" unless (said - share).abs <= 1

    to - from
  end

  # Where the handle stands, what it says, and the percentage of the two
  # panels that the first is drawn at.
  def resizable_drawn
    @session.evaluate_script(<<~JS)
      (() => {
        const handle = document.querySelector("[data-slot=resizable-handle]")
        const [first, second] = [...document.querySelectorAll("[data-slot=resizable-panel]")]
        const [one, two] = [first, second].map((panel) => panel.getBoundingClientRect().width)
        return [handle.getBoundingClientRect().x, Number(handle.getAttribute("aria-valuenow")), one / (one + two) * 100]
      })()
    JS
  end

  def drag_across(handle, by)
    left, top = @session.evaluate_script(<<~JS, handle)
      (() => { const r = arguments[0].getBoundingClientRect(); return [r.x + r.width / 2, r.y + 20] })()
    JS
    mouse = @session.driver.browser.mouse
    mouse.move(x: left, y: top).down
    mouse.move(x: left + by, y: top).up
  end

  # A group whose panels stand one over the other, right to left: the two
  # side keys are not its own, and down is down.
  def resizable_stays_vertical
    visit("/previews/poetry/ui/resizable/nested")
    write_direction("rtl")
    handle = @session.all("[data-slot='resizable-handle']").last
    place = -> { @session.evaluate_script("arguments[0].getBoundingClientRect().y", handle) }
    from = place.call
    handle.send_keys(:left, :right)
    raise "a side key moved a vertical handle" unless place.call == from

    handle.send_keys(:down)
    raise "the down arrow left a vertical handle at #{place.call}, from #{from}" unless place.call > from
  end

  def chip_focused_by(key)
    @session.active_element.send_keys(key)
    @session.evaluate_script(<<~JS)
      [document.activeElement.dataset.value, document.activeElement.getBoundingClientRect().x]
    JS
  end

  # From the start of what is typed the key onward moves the caret, and the
  # key back goes to the last chip.
  def combobox_caret_goes_on(direction, onward, back)
    input = @session.find("[data-slot='combobox-chip-input']")
    input.send_keys("re")
    @session.execute_script("arguments[0].setSelectionRange(0, 0)", input)
    keyboard = @session.driver.browser.keyboard
    keyboard.type(onward)
    raise "#{direction}: the #{onward} arrow left the caret where it was" unless
      @session.evaluate_script("document.activeElement.selectionStart") == 1

    keyboard.type(back, back)
    raise "#{direction}: the #{back} arrow at the start went to no chip" unless
      @session.evaluate_script("document.activeElement.dataset.value") == "remix"
  end

  def questionnaire_title
    @session.find("[data-slot='questionnaire-item']:not([hidden]) [data-slot='questionnaire-title']").text
  end

  # Lays the context menu preview's surface out, over most of the window
  # unless told otherwise, and answers the window's width.
  def context_menu_surface(direction, style = "position: fixed; inset: 0; width: 100vw; height: 80vh")
    visit("/previews/poetry/ui/context_menu/focusable_surface")
    write_direction(direction)
    @session.evaluate_script(<<~JS, style)
      (() => { document.querySelector("[data-slot='context-menu-trigger']").style.cssText += `;${arguments[0]}`
               return document.documentElement.clientWidth })()
    JS
  end

  # What Shift+F10 on the surface gives the page: a contextmenu event with
  # no point. (A headless Chrome makes none of the key itself.)
  def open_context_menu_by_key
    @session.execute_script(<<~JS)
      const surface = document.querySelector("[data-slot='context-menu-trigger']")
      surface.focus()
      surface.dispatchEvent(new MouseEvent("contextmenu", { bubbles: true, cancelable: true, clientX: 0, clientY: 0 }))
    JS
  end

  def context_menu_edges
    edges_of("[data-slot='context-menu-content']")
  end

  # Whether the open context menu stands on one side of a place in the
  # window, two pixels from it, and says that side.
  def context_menu_beside?(left, side)
    return false unless now?("[data-slot='context-menu-content'][data-open][data-side='#{side}']")

    from, to = context_menu_edges
    ((side == :right ? from - left : left - to) - 2).abs <= 1
  end

  # The side a submenu's chevron points to, the side of the row it stands
  # on, and the side of the row its rows opened on.
  def submenu_sides(row)
    @session.evaluate_script(<<~JS, row)
      (() => { const middle = (box) => box.left + box.width / 2
               const side = (box) => middle(box) > middle(arguments[0].getBoundingClientRect()) ? "right" : "left"
               const chevron = arguments[0].querySelector("svg:last-of-type")
               const rows = document.getElementById(arguments[0].getAttribute("aria-controls"))
               return { points: getComputedStyle(chevron).rotate === "180deg" ? "left" : "right",
                        stands: side(chevron.getBoundingClientRect()), opened: side(rows.getBoundingClientRect()) } })()
    JS
  end

  # The left and the right edge of a navigation menu's shared viewport, and
  # of the open panel in it once it is leaving, the popup held wider.
  def leaving_panel
    @session.evaluate_script(<<~JS)
      (() => { const edges = (part) => { const box = part.getBoundingClientRect()
                                         return [Math.round(box.left), Math.round(box.right)] }
               const view = document.querySelector("[data-slot='navigation-menu-viewport']")
               const panel = view.querySelector("[data-slot='navigation-menu-content'][data-open]")
               panel.style.transition = "none"
               panel.setAttribute("data-ending-style", "")
               view.style.width = `${panel.offsetWidth + 100}px`
               return [edges(view), edges(panel)] })()
    JS
  end

  # How far a slide's picture lies from the edge of the view text starts from, in px.
  def carousel_rest(slide)
    @session.evaluate_script(<<~JS, slide)
      (() => { const view = document.querySelector("[data-slot='carousel-content']").getBoundingClientRect()
               const picture = document.querySelectorAll("[data-slot='carousel-item']")[arguments[0]].firstElementChild
               const box = picture.getBoundingClientRect()
               return document.documentElement.dir === "rtl" ? view.right - box.right : box.left - view.left })()
    JS
  end

  # Writes the page's direction, as an app's layout does on its html element.
  def write_direction(direction)
    @session.execute_script("document.documentElement.setAttribute('dir', arguments[0])", direction)
  end

  # Turns the page right to left, and says so if the page did not turn.
  def right_to_left
    write_direction("rtl")
    turned = @session.evaluate_script("getComputedStyle(document.querySelector(\"[data-slot='tree']\")).direction")
    raise "the tree reads #{turned.inspect}" unless turned == "rtl"
  end

  # Each showing row of the page's first tree: its value, its level,
  # whether it is open (nil with nothing under it), its chevron's turn,
  # and how far its label and its grip stand from the edge text starts
  # at, and its moves from the edge it ends at, in px.
  def tree_rows_from_the_start
    @session.evaluate_script(<<~JS)
      (() => { const tree = document.querySelector("[data-slot='tree']")
               const rtl = getComputedStyle(tree).direction === "rtl"
               const box = tree.getBoundingClientRect()
               const round = (px) => Math.round(px * 10) / 10
               const start = (part) => part && round(rtl ? box.right - part.getBoundingClientRect().right
                                                         : part.getBoundingClientRect().left - box.left)
               const end = (part) => part && round(rtl ? part.getBoundingClientRect().left - box.left
                                                       : box.right - part.getBoundingClientRect().right)
               return [...tree.querySelectorAll("[data-slot='tree-item']")].filter((row) => !row.hidden).map((row) => {
                 const toggle = row.querySelector("[data-slot='tree-item-toggle']")
                 return { value: row.dataset.value, level: Number(row.getAttribute("aria-level")),
                          open: toggle ? row.getAttribute("aria-expanded") === "true" : null,
                          turn: toggle ? getComputedStyle(toggle).rotate : null,
                          label: start(row.querySelector("[data-slot='tree-item-label']")),
                          grip: start(row.querySelector("[data-slot='tree-item-grip']")),
                          moves: end(row.querySelector("[data-slot='tree-item-moves']")) } }) })()
    JS
  end

  # One tree page in one direction: every row stands one indent further
  # from the start edge for each level, and every chevron is turned as
  # its row and the direction say. Answers the indent, in px.
  def tree_indent(page, direction)
    visit(page)
    write_direction(direction)
    rows = tree_rows_from_the_start
    first = rows.find { |row| row["level"] == 1 }.fetch("label")
    step = rows.find { |row| row["level"] == 2 }.fetch("label") - first
    raise "#{page}, #{direction}: level 2 stands #{step}px further in than level 1" unless step.positive?

    turns = { true => "90deg", false => direction == "rtl" ? "180deg" : "none" }
    rows.each do |row|
      wanted = [first + ((row["level"] - 1) * step), turns[row["open"]]]
      found = [row["label"], row["turn"]]
      raise "#{page}, #{direction}: #{row["value"]} starts and is turned #{found.inspect}, not #{wanted.inspect}" unless
        (found.first - wanted.first).abs < 0.6 && found.last == wanted.last
    end
    step
  end

  # The line a drag draws above a row at a level: how far it starts from
  # the row's start edge and ends from its end edge, in px.
  def tree_drop_line(value, level)
    @session.evaluate_script(<<~JS, value, level.to_s)
      (() => { const tree = document.querySelector("[data-slot='tree']")
               const row = tree.querySelector("[data-value='" + arguments[0] + "']")
               row.setAttribute("data-drop-position", "before")
               tree.style.setProperty("--poetry-tree-drop-level", arguments[1])
               const line = getComputedStyle(row, "::before")
               const rtl = getComputedStyle(row).direction === "rtl"
               return [parseFloat(rtl ? line.right : line.left), parseFloat(rtl ? line.left : line.right)] })()
    JS
  end

  # The width each head cell of the page's table is drawn at, in whole pixels.
  def head_widths
    @session.evaluate_script(
      "[...document.querySelectorAll('thead th')].map((cell) => Math.round(cell.getBoundingClientRect().width))"
    )
  end

  # The width Chrome's accessibility tree holds for the page's last handle.
  def width_told_a_screen_reader
    nodes = @session.driver.browser.page.command("Accessibility.getFullAXTree")["nodes"]
    nodes.reverse.find { |node| node.dig("role", "value") == "separator" }&.dig("value", "value")
  end

  # Each handle of the page's table: its column's heading, the width the
  # column is drawn at, and what the handle says of it in a number and in
  # words.
  def handle_widths
    @session.evaluate_script(<<~JS)
      [...document.querySelectorAll("[data-slot='table-resizer']")].map((handle) => {
        const cell = handle.closest("th");
        return [cell.textContent.trim(), Math.round(cell.getBoundingClientRect().width),
                handle.getAttribute("aria-valuenow"), handle.getAttribute("aria-valuetext")];
      })
    JS
  end

  # Waits for every handle to say the width its column is drawn at, and
  # names the ones that never do. Answers the head cells' widths.
  def handles_say_the_width_drawn(at)
    wrong = []
    said = wait_for do
      wrong = handle_widths.reject { |_, drawn, now, words| now == drawn.to_s && words == "#{drawn} pixels" }
      wrong.empty?
    end
    raise "#{at}: the page has no handle" if handle_widths.empty?
    unless said
      raise "#{at}: " + wrong.map { |name, drawn, now, _| "#{name} is drawn #{drawn} wide and says #{now}" }.join(", ")
    end

    head_widths
  end

  # Each column of the page's table that has words in its heading and in
  # the first row under it: the heading, and the side of the column the
  # heading's words and the cell's words sit on (left, right, or middle
  # when they sit within a pixel of the centre). Words a person cannot
  # see, such as a sort link's hidden label, are passed over.
  def column_sides
    @session.evaluate_script(<<~JS)
      (() => {
        const side = (cell) => {
          const walker = document.createTreeWalker(cell, NodeFilter.SHOW_TEXT);
          let left = Infinity, right = -Infinity;
          for (let node = walker.nextNode(); node; node = walker.nextNode()) {
            const range = document.createRange();
            range.selectNodeContents(node);
            for (const box of range.getClientRects()) {
              if (box.width <= 1 || box.height <= 1) continue;
              left = Math.min(left, box.left);
              right = Math.max(right, box.right);
            }
          }
          if (left === Infinity) return null;
          const own = cell.getBoundingClientRect();
          const before = left - own.left, after = own.right - right;
          return Math.abs(before - after) <= 1 ? "middle" : (before < after ? "left" : "right");
        };
        const table = document.querySelector("table");
        const cells = table.querySelector("tbody tr").cells;
        return [...table.querySelector("thead tr").cells]
          .map((head, index) => [head.textContent.trim(), side(head), side(cells[index])])
          .filter(([, head, cell]) => head && cell);
      })()
    JS
  end

  # How far the header's box and the first row's box of a select column
  # stand from the edge of their cells a row starts from, in whole pixels.
  def select_box_gaps
    @session.evaluate_script(<<~JS)
      (() => {
        const rtl = getComputedStyle(document.documentElement).direction === "rtl";
        const cells = document.querySelectorAll("thead th:first-child, tbody tr:first-child td:first-child");
        return [...cells].map((cell) => {
          const box = cell.querySelector("[role=checkbox]").getBoundingClientRect();
          const own = cell.getBoundingClientRect();
          return Math.round(rtl ? own.right - box.right : box.left - own.left);
        });
      })()
    JS
  end

  # What a checkbox says and what its indicator draws: aria-checked, and
  # each glyph of the indicator a person can see, a dash when it is far
  # wider than it is tall and a tick otherwise.
  def box_now(selector)
    @session.evaluate_script(<<~JS, selector)
      (() => {
        const box = document.querySelector(arguments[0]);
        const seen = [...box.querySelectorAll("[data-slot='checkbox-indicator'] > svg")]
          .filter((glyph) => glyph.checkVisibility({ checkVisibilityCSS: true }));
        return [box.getAttribute("aria-checked"), seen.map((glyph) => {
          const drawn = glyph.getBBox();
          return drawn.height * 4 < drawn.width ? "dash" : "tick";
        })];
      })()
    JS
  end

  # Waits for a checkbox to say a state and draw the glyphs named, and
  # says what it says and draws when it never does.
  def box_draws(selector, says, glyphs, at)
    now = nil
    return if wait_for { (now = box_now(selector)) == [says, glyphs] }

    words = ->(drawn) { drawn.empty? ? "nothing" : "a #{drawn.join(" and a ")}" }
    raise "#{at}, the box says #{now.first} and draws #{words.call(now.last)}: " \
          "it should say #{says} and draw #{words.call(glyphs)}"
  end

  # Counts, from here on, the visits Turbo makes on this page: a refresh is one.
  def count_visits
    @session.execute_script(<<~JS)
      window.__visits = 0
      document.addEventListener("turbo:visit", () => { window.__visits += 1 })
    JS
  end

  def visits_seen = @session.evaluate_script("window.__visits")

  # What the gate's notice says: the words a refusal's stream wrote.
  def gate_notice = @session.find("#gate-notice", visible: :all).text(:all)

  # A refusal that carried a stream, once the move has returned: the rows
  # stayed, the move was said to be refused, the line and the stream's
  # own words are on the page, still there a moment later, and nothing
  # asked for the page.
  def refused_with_a_stream(unmoved, announced)
    raise "a refused move moved" unless unmoved
    raise "said #{announced.inspect}" unless announced.start_with?("Pinned could not be moved.")
    raise "status #{yield.inspect}" unless yield.start_with?("Pinned could not be moved.")
    raise "the stream's own words: #{gate_notice.inspect}" unless gate_notice == "Pinned stays where it is."

    sleep 0.5
    raise "the line did not stay: #{yield.inspect}" unless yield.start_with?("Pinned could not be moved.")
    raise "the stream's own words did not stay: #{gate_notice.inspect}" if gate_notice != "Pinned stays where it is."
    raise "the page was asked for #{visits_seen} time(s) after a refusal that carried a stream" unless visits_seen.zero?
  end

  # Takes the block through the four states a person can be in, the motion
  # gate's own table: the preference the browser is told, and what <html>
  # says in data-motion. The block is given the state's facts: how a
  # failure in it is introduced (label), and whether the page has to be
  # still. The rig's own preference is put back whatever happens.
  def in_each_motion_state(url)
    PoetryMotion::STATES.each_value do |facts|
      prefer(facts[:media])
      visit(url)
      @session.execute_script(<<~JS, facts[:form])
        if (arguments[0]) document.documentElement.setAttribute("data-motion", arguments[0])
      JS
      reduced = @session.evaluate_script("matchMedia('(prefers-reduced-motion: reduce)').matches")
      raise "the page says reduced motion is #{reduced}, #{facts[:label]}" unless reduced == (facts[:media] == "reduce")

      yield facts
    end
  ensure
    prefer("reduce")
  end

  # Holds loading words to the state the page is in.
  def shimmers!(facts, words)
    drawn = @session.evaluate_script(<<~JS, words)
      (() => {
        const style = getComputedStyle(document.querySelector(arguments[0]))
        return [style.animationName, style.backgroundImage.includes("gradient") ? "gradient" : style.backgroundImage,
                style.webkitTextFillColor === style.color ? "filled" : style.webkitTextFillColor]
      })()
    JS
    wanted = facts[:still] ? %w[none none filled] : ["tw-shimmer", "gradient", "rgba(0, 0, 0, 0)"]
    raise "#{facts[:label]}, #{words} is drawn #{drawn.inspect}, not #{wanted.inspect}" unless drawn == wanted
  end

  # Holds a part's transition, and the keyframes it enters by where any are
  # named, to a length.
  def lasts!(page, part, transition, keyframes)
    read = @session.evaluate_script(<<~JS, part, !keyframes.nil?)
      (() => {
        const part = document.querySelector(`[data-slot="${arguments[0]}"]`)
        if (arguments[1]) part.toggleAttribute("data-open", true)
        const style = getComputedStyle(part)
        const read = [style.transitionDuration, arguments[1] ? style.animationDuration : null]
        if (arguments[1]) part.removeAttribute("data-open")
        return read
      })()
    JS
    raise "#{page}: #{part} lasts #{read.inspect}, not #{[transition, keyframes].inspect}" unless
      read == [transition, keyframes]
  end

  # Tells the browser what the person prefers; it holds across visits.
  def prefer(media)
    @session.driver.browser.page.command("Emulation.setEmulatedMedia",
                                         features: [{ "name" => "prefers-reduced-motion", "value" => media }])
  end

  # Notes, from here on, each call the page's scripts make of an element's
  # method: `note` is JavaScript over `given`, the call's arguments, and
  # `this`, the element.
  def note_asked(method, note)
    @session.execute_script(<<~JS)
      window.__asked = []
      const original = Element.prototype.#{method}
      Element.prototype.#{method} = function (...given) {
        window.__asked.push(#{note})
        return original.apply(this, given)
      }
    JS
  end

  def asked = @session.evaluate_script("window.__asked")

  # Holds what was asked since note_asked to what a state wants.
  def asked!(facts, what, wanted)
    return if asked == wanted

    raise "#{facts[:label]}, #{what} asked the browser for #{asked.inspect}, not #{wanted.inspect}"
  end

  # Holds a state to something that comes true within two seconds.
  def came!(facts, complaint, &)
    raise "#{facts[:label]}, #{complaint}" unless wait_for(&)
  end

  # Turns the wheel over an element, as a hand does: a negative distance scrolls up.
  def wheel(selector, distance)
    x, y = @session.evaluate_script(<<~JS, selector)
      (() => { const box = document.querySelector(arguments[0]).getBoundingClientRect()
               return [box.x + box.width / 2, box.y + box.height / 2] })()
    JS
    page = @session.driver.browser.page
    page.mouse.move(x: x, y: y)
    page.command("Input.dispatchMouseEvent", type: "mouseWheel", x: x, y: y, deltaX: 0, deltaY: distance)
  end

  # The middle of the first element a selector finds, on screen.
  def middle_of(selector)
    @session.evaluate_script(<<~JS, selector)
      (() => { const box = document.querySelector(arguments[0]).getBoundingClientRect()
               return [box.x + box.width / 2, box.y + box.height / 2] })()
    JS
  end

  # Whether the page's drawer is open, has shed its starting style and
  # is no longer on its way in.
  def drawer_at_rest?
    @session.evaluate_script(<<~JS)
      (() => { const drawer = document.querySelector("dialog[data-slot='drawer-content']")
               return drawer.open && drawer.hasAttribute("data-open") && !drawer.hasAttribute("data-starting-style") &&
                      drawer.getAnimations().length === 0 })()
    JS
  end

  # Where the top of the page's drawer stands on screen.
  def drawer_top
    @session.evaluate_script(<<~JS)
      document.querySelector("dialog[data-slot='drawer-content']").getBoundingClientRect().top
    JS
  end

  # Reads, on every frame from here on, whether a root wears its busy
  # mark and what its status line says.
  def watch_frames(root, line)
    @session.execute_script(<<~JS, root, line)
      const [root, line] = arguments
      window.__frames = []
      window.__watching = true
      const read = () => {
        const node = document.querySelector(root)
        window.__frames.push([!!node && node.hasAttribute("data-busy"), node?.querySelector(line)?.textContent ?? ""])
        if (window.__watching) requestAnimationFrame(read)
      }
      requestAnimationFrame(read)
    JS
  end

  # A refusal, with the status as it read straight after the move: it
  # says the words, and from the first busy frame to the frame the words
  # were on the page no frame read the root as no longer busy.
  def busy_until_written(status, words)
    raise "the status read straight after the move: #{status.inspect}" unless status.start_with?(words)

    sleep 0.1
    frames = @session.evaluate_script("(() => { window.__watching = false; return window.__frames })()")
    waiting = frames.drop_while { |busy, _line| !busy }.take_while { |_busy, line| line.empty? }
    raise "no frame read the root busy with its line empty: #{frames.size} frames" if waiting.empty?

    early = waiting.count { |busy, _line| !busy }
    raise "#{early} of #{waiting.size} frames read the root as no longer busy before its line was written" unless
      early.zero?
  end

  # A move answered with nothing to draw, once the move has returned: the
  # rows are in the server's order, the move was said to have been made,
  # the status line says nothing, and the page was asked for once.
  def moved_on_an_empty_answer(rows, order, announced, said)
    raise "the page shows #{rows.inspect}" unless rows == order
    raise "said #{announced.inspect}" unless announced.include?(said)
    raise "status #{yield.inspect}" unless yield.empty?
    raise "the page was asked for #{visits_seen} time(s) after an answer with nothing in it" unless visits_seen == 1
  end

  # A bare refusal, once the move has returned: the move was said to be
  # refused, the line is on the page, the page was asked for once, and
  # nothing is written in the notice.
  def refused_bare(announced)
    raise "said #{announced.inspect}" unless announced.start_with?("Pinned could not be moved.")
    raise "status #{yield.inspect}" unless yield.start_with?("Pinned could not be moved.")
    raise "the page was asked for #{visits_seen} time(s) after a bare refusal" unless visits_seen == 1
    raise "a bare refusal wrote #{gate_notice.inspect}" unless gate_notice.empty?
  end

  # Whether the page holds the selector at this instant: a move has settled when it returns, so nothing is waited for.
  def now?(selector)
    @session.has_selector?(selector, visible: :all, wait: 0)
  end

  # Notes the label of each item a menu says was chosen, from here on. The
  # menu says it twice, on the item and on its own root: the item's is kept.
  def record_menu_choices
    @session.execute_script(<<~JS)
      window.__chosen = []
      document.addEventListener("poetry:menu:select", (event) => {
        if (event.target === event.detail.item) window.__chosen.push(event.detail.item.firstChild.textContent.trim())
      }, true)
    JS
  end

  # The labels of the items a menu has said were chosen since record_menu_choices.
  def menu_choices
    @session.evaluate_script("window.__chosen")
  end

  # The options a combobox shows now.
  def combobox_shown
    @session.all("[data-slot='combobox-item']").map(&:text)
  end

  # A move answers its tester, so that moves chain.
  # Counts, from now, the arrow keys pressed with Alt and the pointer
  # presses on a move button: which of the two a move went by.
  def count_moves
    @session.execute_script(<<~JS)
      window.__moves = { keys: 0, presses: 0 }
      document.addEventListener("keydown", (event) => {
        if (event.altKey && event.key.startsWith("Arrow")) window.__moves.keys += 1
      }, true)
      document.addEventListener("pointerdown", (event) => {
        if (event.target.closest("[data-move]")) window.__moves.presses += 1
      }, true)
    JS
  end

  # The Alt arrows and the presses on a move button since count_moves.
  def moves_seen
    @session.evaluate_script("[window.__moves.keys, window.__moves.presses]")
  end

  # The root a tester gives is one of the page that is there now, not of
  # the one it was made on. The page may still be arriving.
  def stands_on_the_page(tester)
    Timeout.timeout(5) do
      sleep 0.05 until begin
        @session.evaluate_script("arguments[0].isConnected", tester.root)
      rescue Capybara::Cuprite::ObsoleteNode, Ferrum::NodeNotFoundError
        false
      end
    end
  rescue Timeout::Error
    raise "the tester's root belongs to a page that is gone"
  end

  def chained(tester, answer)
    raise "a move did not answer its tester: #{answer.inspect[0, 80]}" unless answer.equal?(tester)
  end

  # Gives an element another text, for a list whose labels must overlap.
  def relabel(selector, text)
    @session.execute_script("document.querySelector(arguments[0]).textContent = arguments[1]", selector, text)
  end

  # Takes focus off whatever has it.
  def unfocus
    @session.execute_script("document.activeElement && document.activeElement.blur()")
  end

  # Keys, to whatever has focus.
  def type(*keys)
    keys.each { |key| @session.driver.browser.keyboard.type(key) }
  end

  # The part that has focus, by its data-slot; nil on the page body.
  def focused_slot
    @session.evaluate_script("document.activeElement.getAttribute('data-slot')")
  end

  # Whether focus comes to rest on a part. Waited for: focus returns to a
  # trigger once its menu has gone, a moment after the key or the press.
  def focus_reaches?(slot)
    @session.has_selector?("[data-slot='#{slot}']:focus", visible: :all)
  end

  # What has focus, for a message: its part, its id, or the page body.
  def focused
    focused_slot || @session.evaluate_script("document.activeElement.id || 'the page body'")
  end

  # A real press of the mouse at a point of the window.
  def press_at(left, top)
    @session.driver.browser.mouse.click(x: left, y: top)
  end

  # The middle of the first element a selector finds.
  def centre_of(selector)
    @session.evaluate_script(<<~JS, selector)
      (() => { const box = document.querySelector(arguments[0]).getBoundingClientRect();
               return [box.x + box.width / 2, box.y + box.height / 2]; })()
    JS
  end

  # Puts a plain button in a corner of the page, away from every menu.
  def add_a_button_beside
    @session.execute_script(<<~JS)
      document.body.insertAdjacentHTML("beforeend",
        '<button id="beside" type="button" style="position: fixed; right: 40px; bottom: 40px">Beside</button>')
    JS
  end

  # What the page draws of each select's value: the styles that decide how
  # it is cut, whether it is cut, its trigger's size, and where the text
  # sits in the value span.
  def select_values_read
    @session.evaluate_script(<<~JS)
      [...document.querySelectorAll("[data-slot='select-trigger']")].map((trigger) => {
        const value = trigger.querySelector("[data-slot='select-value']")
        const style = getComputedStyle(value)
        const words = document.createRange()
        words.selectNodeContents(value)
        const text = words.getBoundingClientRect()
        const box = value.getBoundingClientRect()
        return {
          text: value.textContent.trim(), display: style.display, overflow: style.overflowX,
          textOverflow: style.textOverflow, whiteSpace: style.whiteSpace,
          cut: value.scrollWidth > value.clientWidth,
          width: trigger.getBoundingClientRect().width, height: trigger.getBoundingClientRect().height,
          gapAtRight: box.right - text.right, gapAtLeft: text.left - box.left
        }
      })
    JS
  end

  # Counts the clicks that reach the button beside, from here on.
  def count_presses_of_the_button_beside
    @session.execute_script(<<~JS)
      window.__beside = 0
      document.getElementById("beside").addEventListener("click", () => { window.__beside += 1 })
    JS
  end

  # The clicks the button beside has taken since they were counted.
  def presses_of_the_button_beside
    @session.evaluate_script("window.__beside")
  end

  # Every contrast failure axe finds in an open menu while each of its
  # enabled rows has focus in turn, in light and in dark, as lines to
  # read. A menu with no row to give focus to is a proof that read
  # nothing, and raises.
  def faint_rows(name, menu = "[role='menu'][data-open]")
    shown = "[...document.querySelectorAll(arguments[0])].filter((row) => row.getClientRects().length)"
    rows = "#{menu} [role^='menuitem']:not([data-disabled])"
    count = @session.evaluate_script("#{shown}.length", rows)
    raise "no row to put focus on in the #{name}" if count.zero?

    found = [false, true].flat_map do |dark|
      @session.execute_script("document.documentElement.classList.toggle('dark', arguments[0])", dark)
      count.times.flat_map do |index|
        @session.execute_script("#{shown}[arguments[1]].focus()", rows, index)
        contrast_failures(menu).map { |words| "#{name}, #{dark ? "dark" : "light"}, row #{index + 1}: #{words}" }
      end
    end
    @session.execute_script("document.documentElement.classList.remove('dark')")
    found
  end

  # What axe's contrast rule says of the elements under a selector.
  def contrast_failures(selector)
    Visual::Axe.give(@session)
    @session.evaluate_async_script(<<~JS, selector)
      const [selector, done] = arguments
      axe.run(selector, { runOnly: { type: "rule", values: ["color-contrast"] } }).then((results) => {
        done(results.violations.flatMap((violation) => violation.nodes.map((node) =>
          node.any.map((check) => check.message).join(" ").replace(/\s+/g, " ").slice(0, 150))))
      })
    JS
  end

  # Notes, from here on, the words of each menu row the browser says a
  # pointer entered.
  def note_rows_entered
    @session.execute_script(<<~JS)
      window.__entered = []
      document.addEventListener("pointerover", (event) => {
        const row = event.target.closest("[role^='menuitem']")
        if (row) window.__entered.push(row.innerText.trim())
      }, true)
    JS
  end

  def rows_entered = @session.evaluate_script("window.__entered")

  # The words of the row with focus.
  def focused_row = @session.evaluate_script("document.activeElement.innerText.trim()")

  # Opens the page's first menu of a kind as its keyboard does: Enter on
  # the trigger, or for a context menu the event its key sends, which
  # carries no point, on the surface.
  def open_menu_by_keyboard(menu)
    trigger = "[data-slot='#{menu}-trigger']"
    if menu == "context-menu"
      @session.execute_script(<<~JS, trigger)
        document.querySelector(arguments[0])
          .dispatchEvent(new MouseEvent("contextmenu", { bubbles: true, cancelable: true, clientX: 0, clientY: 0 }))
      JS
    else
      @session.execute_script("document.querySelector(arguments[0]).focus()", trigger)
      type(:Enter)
    end
    @session.assert_selector("[data-slot='#{menu}-content'][data-open][data-side] :focus")
  end

  # Marks rows disabled, as the server renders a row given disabled: true.
  def disable_rows(selector)
    @session.execute_script(<<~JS, selector)
      for (const row of document.querySelectorAll(arguments[0])) {
        row.setAttribute("data-disabled", "")
        row.setAttribute("aria-disabled", "true")
      }
    JS
  end

  # What a move that must be refused says; nil when it is not refused.
  def refusal(error)
    yield
    nil
  rescue error => e
    e.message
  end

  # The first rendered root of a component on the page.
  def root_for(component)
    @session.find("[data-component='#{component}']", match: :first)
  end

  # Visits a preview and waits for the network to go idle: data-poetry-ready
  # flips when Stimulus boots, but the compiled stylesheet can still be in
  # flight, and a click aimed at pre-CSS geometry lands outside the settled
  # layout (Cuprite hit-tests the real point). Ferrum 1.0 names the wait
  # wait_idle; before it, wait_for_idle (Cuprite 1.0 dropped its own).
  def visit(url)
    poetry_ui_visit_preview(@session, url)
    network = @session.driver.browser.network
    network.respond_to?(:wait_idle) ? network.wait_idle : network.wait_for_idle
  end
end
