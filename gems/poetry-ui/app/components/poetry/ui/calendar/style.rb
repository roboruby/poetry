# frozen_string_literal: true

module Poetry
  module Ui
    module Calendar
      # poetry's OWN calendar engine, re-expressed through the cn-*
      # theme layer. The cell-size var + grid geometry stay inline
      # (mechanism); the day-button's whole state chain (selected / today /
      # outside / range tints) rides .cn-calendar-day-button TOGETHER
      # (split-side rule - the tints override each other in-layer). The
      # in-popover bg override stays inline per upstream's own root split.
      class Style < Poetry::Core::Style
        # group/calendar stays dropped (no consumer; the compiled-CSS gate
        # flags markers nothing consumes). It returns with a consumer.
        base "cn-calendar bg-background [--cell-size:--spacing(8)] w-fit " \
             "in-data-[slot=popover-content]:bg-transparent group/calendar " \
             "in-data-[slot=card-content]:bg-transparent"

        # Several months (number_of_months:): stacked below md, in a row
        # from it; each month is the single calendar's header over its grid.
        element :months, "flex flex-col gap-4 md:flex-row"
        element :month, "flex w-full flex-col"

        element :nav, "flex items-center justify-between gap-1 pb-2"
        # A header that lacks an arrow (the previous one sits in the first
        # month only, the next in the last only) keeps the room of the
        # arrow and of the gap beside it, so the caption stays centred over
        # its grid, and the height of an arrow, so a header with neither
        # is as tall as the others.
        element :nav_without_previous, "min-h-[calc(var(--cell-size)+--spacing(2))] " \
                                       "ps-[calc(var(--cell-size)+--spacing(1))]"
        element :nav_without_next, "min-h-[calc(var(--cell-size)+--spacing(2))] " \
                                   "pe-[calc(var(--cell-size)+--spacing(1))]"
        # The row of a month's header runs the way text does, so right to
        # left the previous arrow stands on the right: each chevron is
        # turned round, to point outward.
        element :nav_button, "size-(--cell-size) p-0 select-none aria-disabled:opacity-50 rtl:[&_svg]:-scale-x-100"
        element :caption, "cn-calendar-caption flex-1 text-center select-none"
        # The dropdown caption (caption_layout: :dropdown), upstream's
        # overlay pattern: the visible part is TEXT + a small chevron; the
        # real <select> stretches invisibly over it. Most themes leave the
        # root chromeless (maia/lyra add a border via
        # .cn-calendar-dropdown-root); the focus ring here is poetry's
        # structural a11y floor - an invisible select still needs a
        # visible focus.
        element :caption_dropdowns, "flex flex-1 items-center justify-center gap-1.5 text-sm font-medium"
        # (No cn-calendar-dropdown-root/caption-label names: only maia/lyra
        # theme this surface upstream - the breadcrumb doctrine, a cn name
        # the other themes cannot compile does not ship; maia/lyra restyle
        # via the data-slot hooks instead.)
        element :dropdown_root, "relative rounded-md " \
                                "has-[select:focus-visible]:ring-[3px] has-[select:focus-visible]:ring-ring/50"
        element :dropdown_select, "absolute inset-0 opacity-0"
        element :dropdown_label, "flex select-none items-center gap-1 text-sm " \
                                 "font-medium [&>svg]:size-3.5 [&>svg]:text-muted-foreground"

        element :grid, "w-full border-collapse"
        element :weekdays, "flex"
        element :weekday, "cn-calendar-weekday flex-1 select-none flex items-center justify-center " \
                          "h-(--cell-size)"
        element :week, "mt-2 flex w-full"
        element :day_cell, "relative aspect-square h-full w-full flex-1 p-0 text-center select-none"

        # The day button: ghost, with the selected/today/outside/range
        # states - the whole treatment in the theme rule. An unavailable
        # day's is there too, down to the pointer it does not take: a class
        # for it here would sit on every day of every calendar.
        element :day, "cn-calendar-day-button relative isolate z-10 flex aspect-square size-auto " \
                      "w-full min-w-(--cell-size) items-center justify-center border-0 outline-none " \
                      "disabled:pointer-events-none"
      end
    end
  end
end
