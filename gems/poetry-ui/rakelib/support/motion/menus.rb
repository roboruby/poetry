# frozen_string_literal: true

# The menus. A menu's own list, a Select's and a Combobox's are drawn at
# once whatever the person prefers (the theme gives them no animation),
# and the rows say so: entry and exit are left nil, and the gate holds
# that none runs with motion on either. A submenu enters and leaves by the
# theme's keyframes.
PoetryMotion.family "menus" do
  escape = %i[key escape]
  dropdown = [:press, '[data-slot="dropdown-menu-trigger"]']
  context = [:context, '[data-slot="context-menu-trigger"]']
  menubar = [:press, '[data-slot="menubar-trigger"]']

  opens "Dropdown Menu", page: "dropdown_menu/default", part: '[data-slot="dropdown-menu-content"]',
                         open: dropdown, close: escape
  opens "Dropdown Menu's submenu", page: "dropdown_menu/default", part: '[data-slot="dropdown-menu-sub-content"]',
                                   before: [dropdown], open: [:press, '[data-slot="dropdown-menu-sub-trigger"]'],
                                   close: escape, entry: "enter", exit: "exit"
  opens "Context Menu", page: "context_menu/default", part: '[data-slot="context-menu-content"]',
                        open: context, close: escape
  opens "Context Menu's submenu", page: "context_menu/default", part: '[data-slot="context-menu-sub-content"]',
                                  before: [context], open: [:press, '[data-slot="context-menu-sub-trigger"]'],
                                  close: escape, entry: "enter", exit: "exit"
  opens "Menubar", page: "menubar/default", part: '[data-slot="menubar-content"]', open: menubar, close: escape
  opens "Menubar's submenu", page: "menubar/default", part: '[data-slot="menubar-sub-content"]',
                             before: [menubar], open: [:press, '[data-slot="menubar-sub-trigger"]'],
                             close: escape, entry: "enter", exit: "exit"
  opens "Select", page: "select/default", part: '[data-slot="select-content"]',
                  open: [:press, '[data-slot="select-trigger"]'], close: escape
  opens "Combobox", page: "combobox/default", part: '[data-slot="combobox-content"]',
                    open: [:press, '[data-slot="combobox-trigger"]'], close: escape
end
