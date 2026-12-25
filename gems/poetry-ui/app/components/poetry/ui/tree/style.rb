# frozen_string_literal: true

module Poetry
  module Ui
    module Tree
      # Utility-only (the Separator/Spinner rule): rows indent off the
      # server-stamped --poetry-tree-level custom property, the chevron
      # rotates on the row's data-expanded (group-scoped), and focus rides
      # a ring on the row itself. data-slot selectors are the restyle seam.
      class Style < Poetry::Core::Style
        base "flex w-full flex-col gap-px outline-none"

        # A group stacks its rows as the tree stacks its own, and stands
        # apart from what is written above it and from a row outside any
        # group written directly below it.
        element :group, "flex flex-col gap-px not-first:mt-3 has-[+[role=row]]:mb-3"
        # A group's heading row: small, medium and muted, its text in line
        # with the start of the rows under it.
        element :group_heading, "px-2 py-1.5 text-xs font-medium text-muted-foreground"
        element :item, "group/tree-item flex cursor-default items-center gap-1.5 rounded-md " \
                       "py-1.5 pr-2 text-sm outline-none " \
                       "pl-[calc(0.5rem+(var(--poetry-tree-level)-1)*1.25rem)] " \
                       "hover:bg-accent/50 " \
                       "focus-visible:ring-[3px] focus-visible:ring-ring/50 " \
                       "data-disabled:pointer-events-none data-disabled:opacity-50"
        # Added to the current row's item classes: the accent and a heavier
        # weight.
        element :current, "bg-accent font-medium"
        # Added to each row above the current one: the heavier weight while
        # it is collapsed, so the way to a hidden current page reads.
        element :current_ancestor, "not-data-expanded:font-medium"
        # Added to every row of a selecting tree, and to no other tree's:
        # a selected row takes the accent, under the pointer too (the hover
        # tint weighs the same and would win by its place in the build),
        # and two selected rows that show one above the other square the
        # corners between them (the two marks are written in brackets: as
        # bare variants they would be read as data-selected with a value,
        # and compile to nothing). Text is not selected by a Shift press.
        element :selectable, "select-none data-selected:bg-accent data-selected:hover:bg-accent " \
                             "data-[selected-above]:rounded-t-none data-[selected-below]:rounded-b-none"
        # A row's selection box (Poetry's Checkbox): its enlarged press
        # area is pulled in to the box, or it would lie over the chevron
        # beside it. A press anywhere on the row selects as the box does.
        element :checkbox, "after:inset-0"
        element :cell, "contents"
        element :toggle, "inline-flex size-4 shrink-0 items-center justify-center rounded-sm " \
                         "text-muted-foreground outline-none transition-transform " \
                         "group-data-[expanded]/tree-item:rotate-90 [&_svg]:size-3.5"
        # Leaves keep the chevron's footprint so labels align across levels.
        element :toggle_spacer, "inline-flex size-4 shrink-0"
        element :label, "truncate text-foreground no-underline"
        # Added to the label's classes when the chevron is written after
        # it (toggle_position: :end): the label takes the row's free
        # width, so the chevron sits at the row's end.
        element :label_before_toggle, "min-w-0 flex-1"
      end
    end
  end
end
