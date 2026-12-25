# frozen_string_literal: true

module Poetry
  module Ui
    module Menubar
      # Re-expressed through the cn-* theme layer, the source quirks
      # preserved in the theme rules verbatim (content omits
      # data-closed:animate-out, checkbox/radio round with rounded-xs, the
      # sub-trigger has no [&_svg] block). :menu keeps display:contents
      # inline - the one poetry addition (controller host erased from
      # layout + the a11y tree).
      class Style < Poetry::Core::Style
        base "cn-menubar flex items-center"

        # POETRY ADDITION: the logical Menu grouping needs a host element
        # for its behavior wiring; display:contents erases it from layout
        # and the a11y tree (the source anatomy renders no element here).
        element :menu, "contents"

        element :trigger, "cn-menubar-trigger flex items-center outline-hidden select-none"

        element :content, "cn-menubar-content cn-menu-translucent z-50 " \
                          "origin-(--transform-origin) overflow-hidden"

        # group/menubar-item: bare marker, no CSS - the vega theme's
        # shortcut re-color (group-focus/menubar-item) keys on it.
        element :item, "cn-menubar-item group/menubar-item relative flex cursor-default items-center " \
                       "outline-hidden select-none [&_svg]:pointer-events-none [&_svg]:shrink-0 " \
                       "data-disabled:opacity-50 data-disabled:pointer-events-none"

        element :checkbox_item, "cn-menubar-checkbox-item relative flex cursor-default items-center outline-hidden " \
                                "select-none [&_svg]:pointer-events-none [&_svg]:shrink-0 data-disabled:opacity-50 " \
                                "data-disabled:pointer-events-none"

        element :radio_item, "cn-menubar-radio-item relative flex cursor-default items-center outline-hidden " \
                             "select-none [&_svg]:pointer-events-none [&_svg]:shrink-0 data-disabled:opacity-50 " \
                             "data-disabled:pointer-events-none"

        element :label, "cn-menubar-label"

        element :separator, "cn-menubar-separator -mx-1 h-px my-1"

        element :shortcut, "cn-menubar-shortcut"

        # DELTA vs the family: outline-none (not -hidden), no [&_svg] block
        # (source-exact).
        element :sub_trigger, "cn-menubar-sub-trigger flex cursor-default items-center " \
                              "outline-none select-none"

        element :sub_content, "cn-menubar-sub-content z-50 " \
                              "origin-(--transform-origin) overflow-hidden"

        # Source-exact wrapper span (anonymous in the ported source; poetry names
        # it menubar-item-indicator - the self-identification rule).
        element :item_indicator, "pointer-events-none absolute " \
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
        # the menubar sub chevron is ml-auto h-4 w-4 (source-exact).
        element :indicator_check, "size-4"
        element :indicator_circle, "size-2 fill-current"
        element :sub_indicator, "ml-auto h-4 w-4"
      end
    end
  end
end
