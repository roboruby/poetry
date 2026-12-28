# frozen_string_literal: true

# The Navigation Menu. A panel under its own trigger comes and goes by the
# theme's keyframes. In the viewport, which sizes itself to the panel it
# shows, a panel fades in from a starting style, and one that follows
# another slides in from the side the pointer travelled from as well: the
# starting style has to be on it before it is unhidden and measured, or it
# is drawn at rest, dips toward that style and is back, its transition cut
# short. A panel in the viewport fades out when another takes its place.
# Escape closes the viewport with its panel in it: at once in the default
# theme, and in the ending style of a theme that gives the popup one. So
# the row closed by Escape is held under the preference alone (motion:
# false), the rows with motion close a panel by opening the other, and the
# popup's own way in and out is a proof in rake test:testers
# (support/viewport_popup.rb).
#
# A second panel is opened as a pointer opens it, by arriving. A press on
# its trigger arrives too, and leaves open what its own arrival opened.
PoetryMotion.family "navigation menu" do
  escape = %i[key escape]
  products = '[aria-controls$="panel-products"]'
  company = '[aria-controls$="panel-company"]'
  fade = { transition: "opacity" }
  slide = { transition: "translate" }

  opens "panel under its trigger", page: "navigation_menu/default", part: '[data-slot="navigation-menu-content"]',
                                   open: [:press, '[data-slot="navigation-menu-trigger"]'], close: escape,
                                   entry: "enter", exit: "exit", forms: %i[forced kept]
  opens "panel in the viewport", page: "navigation_menu/viewport", part: '[id$="panel-products"]',
                                 open: [:press, products], close: escape, motion: false
  opens "panel in the viewport gives way to another", page: "navigation_menu/viewport", part: '[id$="panel-products"]',
                                                      open: [:press, products], close: [:hover, company],
                                                      entry: fade, exit: fade, forms: %i[forced kept]
  opens "second panel in the viewport", page: "navigation_menu/viewport", part: '[id$="panel-company"]',
                                        before: [[:press, products]], open: [:hover, company],
                                        close: [:hover, products], entry: fade, exit: fade
  opens "second panel in the viewport, its slide", page: "navigation_menu/viewport", part: '[id$="panel-company"]',
                                                   before: [[:press, products]], open: [:hover, company],
                                                   close: [:hover, products], entry: slide, exit: slide
  declares "viewport's positioner", page: "navigation_menu/viewport",
                                    part: '[data-slot="navigation-menu-positioner"]', moves: "left"
end
