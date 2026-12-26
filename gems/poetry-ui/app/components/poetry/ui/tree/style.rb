# frozen_string_literal: true

module Poetry
  module Ui
    module Tree
      # Utility-only (the Separator/Spinner rule): rows indent off the
      # server-stamped --poetry-tree-level custom property, the chevron
      # rotates on the row's data-expanded (group-scoped), and focus rides
      # a ring on the row itself. data-slot selectors are the restyle seam.
      # Every utility that names a side names the start or the end, never
      # left or right: where text runs right to left a row indents from
      # the right, its grip and its chevron lead it there, and its moves
      # close it on the left.
      class Style < Poetry::Core::Style
        base "flex w-full flex-col gap-px outline-none"

        # A group stacks its rows as the tree stacks its own, and stands
        # apart from what is written above it and from a row outside any
        # group written directly below it.
        element :group, "flex flex-col gap-px not-first:mt-3 has-[+[role=row]]:mb-3"
        # A group of a reorderable tree, in the group's place: what it
        # stands apart from below is a row of the tree's, by its slot. The
        # status row that closes such a tree is a row of the grid too, and
        # the tree's last group would stand apart from it, with a gap
        # under the tree while the row is hidden. The line a refused move
        # is written on stands as close under a group's last row as under
        # a row outside any group.
        element :movable_group, "flex flex-col gap-px not-first:mt-3 has-[+[data-slot=tree-item]]:mb-3"
        # A group's heading row: small, medium and muted, its text in line
        # with the start of the rows under it.
        element :group_heading, "px-2 py-1.5 text-xs font-medium text-muted-foreground"
        element :item, "group/tree-item flex cursor-default items-center gap-1.5 rounded-md " \
                       "py-1.5 pe-2 text-sm outline-none " \
                       "ps-[calc(0.5rem+(var(--poetry-tree-level)-1)*1.25rem)] " \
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
        # The chevron of a closed row points the way the text runs, so it
        # is turned round where text runs right to left; an open row's
        # points down in both, and its rule outweighs the other.
        element :toggle, "inline-flex size-4 shrink-0 items-center justify-center rounded-sm " \
                         "text-muted-foreground outline-none transition-transform rtl:rotate-180 " \
                         "group-data-[expanded]/tree-item:rotate-90 [&_svg]:size-3.5"
        # Leaves keep the chevron's footprint so labels align across levels.
        element :toggle_spacer, "inline-flex size-4 shrink-0"
        element :label, "truncate text-foreground no-underline"
        # Added to the label's classes when the chevron is written after
        # it (toggle_position: :end): the label takes the row's free
        # width, so the chevron sits at the row's end.
        element :label_before_toggle, "min-w-0 flex-1"
        # Added to every row of a reorderable tree: the measuring box of
        # the line a drag draws, and dimmed while it is the row held. The
        # line is the row's own, above it or under it as
        # data-drop-position says, and starts where a row of the depth in
        # --poetry-tree-drop-level starts; a row the held row would go
        # under is ringed and tinted instead.
        element :movable, "relative data-[dragging]:opacity-60 " \
                          "before:pointer-events-none before:absolute before:end-2 before:hidden " \
                          "before:start-[calc(0.5rem+(var(--poetry-tree-drop-level,1)-1)*1.25rem)] " \
                          "before:h-0.5 before:rounded-full before:bg-primary " \
                          "data-[drop-position=before]:before:-top-px data-[drop-position=before]:before:block " \
                          "data-[drop-position=after]:before:-bottom-px data-[drop-position=after]:before:block " \
                          "data-[drop-position=on]:bg-accent data-[drop-position=on]:ring-2 " \
                          "data-[drop-position=on]:ring-ring data-[drop-position=on]:ring-inset"
        # What a pointer drags a row by: it takes a touch as a drag, not a
        # scroll, says what the tree is doing (a row is held, a move is
        # waiting) through the root's own state, and is hidden where no
        # script can answer it.
        element :grip, "-ms-1 inline-flex size-5 shrink-0 cursor-grab touch-none items-center justify-center " \
                       "rounded-sm text-muted-foreground [&_svg]:size-3.5 " \
                       "[[data-slot=tree][data-dragging]_&]:cursor-grabbing " \
                       "[[data-slot=tree][data-busy]_&]:cursor-progress " \
                       "[@media(scripting:none)]:hidden"
        # A row's moves: its four buttons in a line, at the row's end.
        element :moves, "ms-auto flex shrink-0 items-center gap-0.5 ps-1"
        # A form of a row is no box of its own: its buttons stand in the
        # moves' line.
        element :form, "contents"
        # Added to each move button: quiet beside the row's label, and its
        # picture mirrored where text runs right to left, where a level
        # in is a step to the left (Up and Down read the same mirrored).
        element :move, "text-muted-foreground rtl:[&_svg]:-scale-x-100"
        # The status row shows only while its cell says something.
        element :status, "px-2 py-1.5 text-sm text-destructive has-[:empty]:hidden"
        element :status_text, "contents"
      end
    end
  end
end
