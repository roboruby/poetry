# frozen_string_literal: true

module Poetry
  module Ui
    module DataTable
      # Re-expressed through the cn-* theme layer: the chrome rides
      # poetry-named rules (own component - no upstream cn vocabulary).
      class Style < Poetry::Core::Style
        base "w-full"

        element :toolbar, "cn-data-table-toolbar flex items-center"
        element :container, "cn-data-table-container overflow-hidden " \
                            "[&_tr[data-selected]]:bg-muted/50"
        element :footer, "cn-data-table-footer"
        element :empty, "cn-data-table-empty"

        # POETRY ADDITION: the caption lives INSIDE the bordered container
        # (a <caption> cannot leave its <table>), so Table's mt-4 needs a
        # matching bottom margin or the text hugs the frame's border.
        # Upstream never composes this - its bordered data-table demo has
        # no caption; its captioned table demo has no border.
        element :caption, "mb-4"

        # POETRY ADDITION: the ghost sort button's px-3 shifts the header
        # LABEL 12px off the column's data text (upstream's demo carries
        # the same quirk and users patch it with a negative margin - here
        # the component owns the link, so the component compensates).
        # Negative on BOTH sides: only the binding side of the cell's
        # text-align has any layout effect, so one class serves left- and
        # right-aligned columns alike.
        element :sort_link, "-mx-3"
        # Selection: the boxes are Poetry Checkboxes (their look is the
        # theme's cn-checkbox); the selected-row wash rides the container
        # (rows are controller-marked data-selected).
        element :select_cell, "w-10"

        # Rows that open (children: only). The wrapper inside the first
        # column's cell lays the chevron beside the content and indents
        # both by the row's depth, read from the --poetry-table-level its
        # row carries: the cell keeps the theme's own padding, and the
        # class is written only where the variable is.
        element :tree_cell, "flex items-center gap-1.5 ps-[calc((var(--poetry-table-level)-1)*1.25rem)]"
        # A parent's chevron: a button a Tab reaches, so it rings on
        # keyboard focus, and its press area reaches past its 16px to the
        # content beside it. The glyph turns down while the row is open,
        # and points the other way where text runs right to left.
        element :toggle, "relative inline-flex size-4 shrink-0 items-center justify-center rounded-sm " \
                         "text-muted-foreground outline-none after:absolute after:-inset-x-1.5 after:-inset-y-2 " \
                         "focus-visible:ring-[3px] focus-visible:ring-ring/50 " \
                         "[&_svg]:size-3.5 [&_svg]:transition-transform " \
                         "rtl:[&_svg]:rotate-180 aria-expanded:[&_svg]:rotate-90"
        # A leaf keeps the chevron's footprint, so content lines up
        # across the rows of one depth.
        element :toggle_spacer, "inline-flex size-4 shrink-0"
        # The cell's content: it may shrink, so a long name cannot push
        # the chevron out of its cell.
        element :tree_label, "min-w-0"
      end
    end
  end
end
