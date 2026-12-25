# frozen_string_literal: true

module Poetry
  module Ui
    module DropdownMenu
      # Re-expressed through the cn-* theme layer: panel/item chrome,
      # focus treatments, and the animate chains ride themes/default.css;
      # popper vars, overflow, and the poetry indicator-visibility switch
      # stay inline. Icon glyph classes stay inline per upstream (TSX
      # inlines them on the lucide elements).
      class Style < Poetry::Core::Style
        element :content, "cn-dropdown-menu-content cn-menu-translucent z-50 max-h-(--available-height) " \
                          "origin-(--transform-origin) overflow-x-hidden overflow-y-auto " \
                          "data-closed:overflow-hidden outline-none w-(--anchor-width)"

        # group/dropdown-menu-item: bare marker, no CSS - the vega
        # shortcut re-color (group-focus/dropdown-menu-item) keys on it.
        element :item, "cn-dropdown-menu-item group/dropdown-menu-item relative flex cursor-default " \
                       "items-center outline-hidden select-none [&_svg]:pointer-events-none [&_svg]:shrink-0 " \
                       "data-disabled:opacity-50 data-disabled:pointer-events-none"

        element :checkbox_item, "cn-dropdown-menu-checkbox-item relative flex cursor-default items-center " \
                                "outline-hidden select-none [&_svg]:pointer-events-none [&_svg]:shrink-0 " \
                                "data-disabled:opacity-50 data-disabled:pointer-events-none"

        element :radio_item, "cn-dropdown-menu-radio-item relative flex cursor-default items-center outline-hidden " \
                             "select-none [&_svg]:pointer-events-none [&_svg]:shrink-0 data-disabled:opacity-50 " \
                             "data-disabled:pointer-events-none"

        element :label, "cn-dropdown-menu-label"

        element :separator, "cn-dropdown-menu-separator"

        element :shortcut, "cn-dropdown-menu-shortcut"

        element :sub_trigger, "cn-dropdown-menu-sub-trigger flex cursor-default items-center outline-hidden " \
                              "select-none [&_svg]:pointer-events-none [&_svg]:shrink-0 data-popup-open:bg-accent " \
                              "data-popup-open:text-accent-foreground"

        element :sub_content, "cn-dropdown-menu-sub-content z-50 origin-(--transform-origin) overflow-hidden w-auto"

        # The indicator wrapper span, named dropdown-menu-item-indicator
        # (the self-identification rule).
        element :item_indicator, "cn-dropdown-menu-item-indicator pointer-events-none absolute " \
                                 "flex items-center justify-center"

        # The indicator stays in the DOM (never unmounted while
        # unchecked); the parent item's data-checked/data-unchecked pair
        # drives visibility, so the controller's aria-checked/data-checked
        # flip is the whole toggle.
        element :item_indicator_state, "[[data-unchecked]>&]:hidden"

        # POETRY ADDITION (family convention): a submit item is a <button>, which
        # sizes to its label even as a flex box where the link and plain items
        # fill the row; it takes the full width and starts its text like them.
        element :item_submit, "w-full text-start"

        # POETRY ADDITION (family convention): a row given description: is a
        # grid, its label on one line and the description on the next. The
        # first column is a leading icon's and the second the text's, so
        # the description starts where the label's text does; the shortcut
        # takes a column of its own at the end, centred on both lines.
        element :item_described, "grid grid-cols-[auto_minmax(0,1fr)] gap-y-0.5 " \
                                 "[&>[data-slot$=-shortcut]]:col-start-3 [&>[data-slot$=-shortcut]]:row-start-1 " \
                                 "[&>[data-slot$=-shortcut]]:row-end-3"

        # POETRY ADDITION (family convention): the described row's label. It
        # lays its content out on the row's own two columns, so an icon and
        # the words after it sit as they do in a row with no description.
        # Every theme colours a destructive row's icon where it is the
        # row's own child; here it is the label's, so the label says it.
        element :item_text, "col-start-1 col-end-3 row-start-1 grid grid-cols-subgrid items-center " \
                            "[[data-variant=destructive]>&>svg]:text-destructive"

        # POETRY ADDITION (family convention): the described row's second
        # line, under the label's words: from the row's start, or from the
        # text column when the label begins with an icon. While its row
        # has focus it takes the row's colour: the muted one is too faint
        # on the fill a row in focus wears. A destructive row keeps it
        # muted, which reads better on that row's fill than its red.
        element :item_description, "cn-field-description col-start-1 col-end-3 row-start-2 text-start " \
                                   "[[data-slot$=-item-text]:has(>svg:first-child)+&]:col-start-2 " \
                                   "[:focus:not([data-variant=destructive])>&]:text-inherit"

        # The source's inline lucide icon classes, named per part.
        element :indicator_check, "size-4"
        element :indicator_circle, "size-2 fill-current"
        element :sub_indicator, "ml-auto size-4"
      end
    end
  end
end
