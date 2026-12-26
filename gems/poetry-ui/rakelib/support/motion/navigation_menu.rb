# frozen_string_literal: true

# The Navigation Menu, under the preference. Its panel fades and slides by
# a transition from a starting style, alone or in the viewport that sizes
# itself to the panel it shows. The rows with motion on are not here yet
# (motion: false): a second panel in the viewport does not enter as
# designed, and they come with its repair.
PoetryMotion.family "navigation menu" do
  escape = %i[key escape]

  opens "panel under its trigger", page: "navigation_menu/default", part: '[data-slot="navigation-menu-content"]',
                                   open: [:press, '[data-slot="navigation-menu-trigger"]'], close: escape,
                                   motion: false, forms: %i[forced]
  opens "panel in the viewport", page: "navigation_menu/viewport", part: '[id$="panel-products"]',
                                 open: [:press, '[aria-controls$="panel-products"]'], close: escape, motion: false
end
