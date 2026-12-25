# frozen_string_literal: true

module Poetry
  module Ui
    module ContextMenu
      # Re-expressed through the cn-* theme layer. The family deltas
      # vs DropdownMenu now read off the theme rules (context-menu label
      # adds text-foreground, the sub-trigger omits gap-2, the sub chevron
      # is a bare ml-auto); the trigger SURFACE still ships no classes.
      class Style < Poetry::Core::Style
        element :content, "cn-context-menu-content cn-menu-translucent z-50 max-h-(--available-height) " \
                          "origin-(--transform-origin) overflow-x-hidden overflow-y-auto outline-none"

        # group/context-menu-item: bare marker, no CSS - the vega theme's
        # shortcut re-color (group-focus/context-menu-item) keys on it.
        element :item, "cn-context-menu-item group/context-menu-item relative flex cursor-default " \
                       "items-center outline-hidden select-none [&_svg]:pointer-events-none [&_svg]:shrink-0 " \
                       "data-disabled:opacity-50 data-disabled:pointer-events-none"

        element :checkbox_item, "cn-context-menu-checkbox-item relative flex cursor-default items-center " \
                                "outline-hidden select-none [&_svg]:pointer-events-none [&_svg]:shrink-0 " \
                                "data-disabled:opacity-50 data-disabled:pointer-events-none"

        element :radio_item, "cn-context-menu-radio-item relative flex cursor-default items-center outline-hidden " \
                             "select-none [&_svg]:pointer-events-none [&_svg]:shrink-0 data-disabled:opacity-50 " \
                             "data-disabled:pointer-events-none"

        element :label, "cn-context-menu-label"

        element :separator, "cn-context-menu-separator"

        element :shortcut, "cn-context-menu-shortcut"

        element :sub_trigger, "cn-context-menu-sub-trigger flex cursor-default items-center " \
                              "outline-hidden select-none [&_svg]:pointer-events-none [&_svg]:shrink-0"

        element :sub_content, "cn-context-menu-sub-content z-50 " \
                              "origin-(--transform-origin) overflow-hidden"

        # Source-exact wrapper span (anonymous in the ported source; poetry names
        # it context-menu-item-indicator - the self-identification rule).
        element :item_indicator, "cn-context-menu-item-indicator pointer-events-none absolute " \
                                 "flex items-center justify-center"

        # POETRY ADDITION (family convention): the indicator stays in the
        # DOM; the parent item's data-checked/data-unchecked pair drives
        # visibility.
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

        # The source's inline lucide icon classes, named per part. DELTA:
        # the context sub chevron is a bare ml-auto (the item's [&_svg]
        # rules provide size-4).
        element :indicator_check, "size-4"
        element :indicator_circle, "size-2 fill-current"
        element :sub_indicator, "ml-auto"
      end
    end
  end
end
