# frozen_string_literal: true

module Poetry
  module Ui
    module ReorderableList
      # Style dictionary for the ReorderableList - structural utilities on
      # semantic tokens, written once for every theme. The list is the
      # measuring box for its rows (relative), a held row is drawn above
      # the others, and the grip takes touches as a drag, not a scroll.
      class Style < Poetry::Core::Style
        base "group/reorderable-list flex flex-col gap-2 data-[dragging]:select-none"

        element :items, "relative flex flex-col gap-2"
        element :item, "flex items-center gap-2 rounded-md border bg-background py-1.5 pr-1.5 pl-2 text-sm " \
                       "data-[dragging]:relative data-[dragging]:z-10 data-[dragging]:shadow-lg"
        element :grip, "-ml-1 flex size-7 shrink-0 cursor-grab touch-none items-center justify-center " \
                       "rounded-sm text-muted-foreground group-data-[dragging]/reorderable-list:cursor-grabbing " \
                       "group-data-[busy]/reorderable-list:cursor-progress [@media(scripting:none)]:hidden"
        element :content, "min-w-0 flex-1"
        element :form, "flex shrink-0 items-center gap-0.5"
        element :status, "text-sm text-destructive empty:hidden"
      end
    end
  end
end
