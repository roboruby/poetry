# frozen_string_literal: true

module Poetry
  module Ui
    module Table
      # Re-expressed through the cn-* theme layer. Zero JS - the row's
      # selected state travels as data-selected, its tint in the theme
      # with every other row tint. The scroll container carries its own
      # themed hook (cn-table-container).
      class Style < Poetry::Core::Style
        base "cn-table"

        element :container, "cn-table-container"
        element :container_sticky,
                "overflow-y-auto [&_thead]:sticky [&_thead]:top-0 [&_thead]:z-10 [&_thead]:bg-background"
        element :header, "cn-table-header"
        element :body, "cn-table-body"
        element :footer, "cn-table-footer"
        element :row, "cn-table-row transition-colors has-aria-expanded:bg-muted/50"
        element :head, "cn-table-head"
        element :cell, "cn-table-cell"
        element :caption, "cn-table-caption"

        # Added to the root of a table whose columns a person sizes
        # (resizable: true), and to no other table's. The table is never
        # narrower than its container, so while its columns add up to less
        # the last one takes the slack. A header cell holds its handle
        # (the handle is placed against the cell's end edge), and once the
        # columns are fixed a cell cuts what no longer fits and marks the
        # cut.
        element :resizable, "min-w-full [&_th]:relative [&_th]:overflow-hidden [&_th]:text-ellipsis " \
                            "[&_td]:overflow-hidden [&_td]:text-ellipsis"
        # A column's handle: a strip 8px wide over the end edge of its
        # header cell, inside the cell's own padding, that takes a drag
        # without scrolling the page and without selecting text. It draws
        # a hairline at the edge, which takes the ring colour under the
        # pointer, while held and on keyboard focus; keyboard focus also
        # rings the strip, inside its box (the cell clips what leaves it).
        element :resizer, "absolute inset-y-0 end-0 w-2 cursor-col-resize touch-none select-none outline-none " \
                          "after:absolute after:inset-y-2 after:end-0 after:w-px after:bg-border " \
                          "hover:after:bg-ring data-[resizing]:after:bg-ring focus-visible:after:bg-ring " \
                          "focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring"
      end
    end
  end
end
