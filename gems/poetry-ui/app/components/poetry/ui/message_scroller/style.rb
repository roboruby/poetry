# frozen_string_literal: true

module Poetry
  module Ui
    module MessageScroller
      # Re-expressed through the cn-* theme layer - minimally: the
      # 4-state scroll machine's whole surface is machinery (viewport
      # containment/scrollbar choreography, row content-visibility, the
      # jump button's show/hide translate dance - upstream keeps every one
      # of those inline too). Only the row rhythm is design: gap-8 rides
      # .cn-message-scroller-content.
      class Style < Poetry::Core::Style
        # Source also stamps a group/message-scroller named-group marker;
        # dropped until a dictionary consumer references it - an unconsumed
        # named group never reaches the compiled CSS, and the verify gate
        # (rightly) rejects classes no build can produce.
        base "relative flex size-full min-h-0 flex-col overflow-hidden group/message-scroller"

        # data-pending-scroll:invisible = the opening-position hold: the
        # viewport hides (layout intact) until the controller lands the
        # opening position. The noscript pair lifts it when scripts are off -
        # the plain scrollable region stays readable, this component's no-JS
        # contract.
        #
        # data-autoscrolling hides the scrollbar by colour, never by width.
        # scrollbar-gutter-stable reserves room only for a scrollbar that
        # has a width, so where scrollbars take room (Linux, Windows) a
        # scrollbar set to no width took its gutter with it: the rows
        # reflowed at every programmatic scroll, and a transcript whose
        # wrapped height differs between the two widths was pinned to the
        # end again for ever (a pin hid the scrollbar, the reflow was a
        # resize, the resize pinned). A move up that came with no wheel,
        # key or touch, a script's, then never released it. A state the
        # controller writes during a scroll changes no layout.
        element :viewport, "size-full min-h-0 min-w-0 scroll-fade-b scrollbar-thin scrollbar-gutter-stable " \
                           "overflow-y-auto overscroll-contain contain-content " \
                           "data-autoscrolling:scrollbar-thumb-transparent " \
                           "data-autoscrolling:scrollbar-track-transparent " \
                           "data-pending-scroll:invisible noscript:data-pending-scroll:visible"

        element :content, "cn-message-scroller-content flex h-max min-h-full flex-col"

        element :item, "min-w-0 shrink-0 [contain-intrinsic-size:auto_10rem] [content-visibility:auto]"

        element :button, "absolute inset-s-1/2 -translate-x-1/2 border-border bg-background text-foreground " \
                         "transition-[translate,scale,opacity] duration-200 hover:bg-muted hover:text-foreground " \
                         "data-[active=false]:pointer-events-none data-[active=false]:scale-95 " \
                         "data-[active=false]:opacity-0 data-[active=false]:duration-400 " \
                         "data-[active=false]:ease-[cubic-bezier(0.7,0,0.84,0)] " \
                         "data-[active=true]:translate-y-0 data-[active=true]:scale-100 " \
                         "data-[active=true]:opacity-100 data-[active=true]:ease-[cubic-bezier(0.23,1,0.32,1)] " \
                         "data-[direction=end]:bottom-4 data-[direction=end]:data-[active=false]:translate-y-full " \
                         "data-[direction=start]:top-4 data-[direction=start]:data-[active=false]:-translate-y-full " \
                         "rtl:translate-x-1/2 data-[direction=start]:[&_svg]:rotate-180 " \
                         "data-new:w-auto data-new:gap-1.5 data-new:px-3"

        element :new_messages, "text-xs font-medium whitespace-nowrap empty:hidden"
      end
    end
  end
end
