# frozen_string_literal: true

module Poetry
  module Ui
    module Slider
      # Style dictionary for the Slider family. The geometry spine stays
      # ENTIRELY inline: the --slider-start/--slider-end custom properties
      # (server-rendered, controller-rewritten via CSSOM) and every calc()
      # consumer on :range and the :anchor trio - a swapped theme can
      # restyle the surfaces but can never break the math. The thumb keeps
      # the ring-4 swelling focus ring, and bg-white is literal (the thumb
      # stays white in dark mode).
      class Style < Poetry::Core::Style
        base "cn-slider relative flex w-full touch-none items-center select-none " \
             "data-[disabled]:opacity-50 data-[orientation=vertical]:h-full " \
             "data-[orientation=vertical]:w-auto data-[orientation=vertical]:flex-col"

        element :track, "cn-slider-track relative grow overflow-hidden select-none"

        # The geometry rules: horizontal spans [--slider-start,
        # --slider-end] along the inline axis; vertical grows BOTTOM-up
        # (APG). Logical properties (start-*) flip RTL for free.
        element :range, "cn-slider-range absolute data-[orientation=horizontal]:h-full " \
                        "data-[orientation=vertical]:w-full " \
                        "data-[orientation=horizontal]:start-(--slider-start) " \
                        "data-[orientation=horizontal]:end-[calc(100%-var(--slider-end))] " \
                        "data-[orientation=vertical]:bottom-(--slider-start) " \
                        "data-[orientation=vertical]:top-[calc(100%-var(--slider-end))] select-none"

        element :thumb, "cn-slider-thumb block shrink-0 disabled:pointer-events-none disabled:opacity-50 " \
                        "select-none"

        # The per-thumb positioning anchor - an absolutely positioned span
        # riding the geometry vars; calc(P% - 0.5rem) centers the 1rem
        # thumb at P%.
        element :anchor, "absolute data-[orientation=horizontal]:top-1/2 " \
                         "data-[orientation=horizontal]:-translate-y-1/2 " \
                         "data-[orientation=vertical]:left-1/2 data-[orientation=vertical]:-translate-x-1/2"

        # The low thumb (range mode) anchors at --slider-start...
        element :anchor_start, "data-[orientation=horizontal]:start-[calc(var(--slider-start)-0.5rem)] " \
                               "data-[orientation=vertical]:bottom-[calc(var(--slider-start)-0.5rem)]"

        # ...the high (or single) thumb at --slider-end.
        element :anchor_end, "data-[orientation=horizontal]:start-[calc(var(--slider-end)-0.5rem)] " \
                             "data-[orientation=vertical]:bottom-[calc(var(--slider-end)-0.5rem)]"

        # Middle thumbs (N-thumb sliders) carry their own inline
        # --slider-mid var - two shared vars cannot place N positions.
        element :anchor_mid, "data-[orientation=horizontal]:start-[calc(var(--slider-mid)-0.5rem)] " \
                             "data-[orientation=vertical]:bottom-[calc(var(--slider-mid)-0.5rem)]"

        # thumb_alignment: :edge keeps the thumb inside the track: the
        # anchor starts at P% and is pulled back by P% of its own size (a
        # translate percentage is the element's own), so the thumb's centre
        # travels from half a thumb in at one end to half a thumb in at the
        # other, whatever size the theme draws the thumb. Horizontal RTL
        # pulls the other way, since start- is logical and translate is not.
        element :anchor_start_edge, "data-[orientation=horizontal]:start-(--slider-start) " \
                                    "data-[orientation=horizontal]:-translate-x-(--slider-start) " \
                                    "rtl:data-[orientation=horizontal]:translate-x-(--slider-start) " \
                                    "data-[orientation=vertical]:bottom-(--slider-start) " \
                                    "data-[orientation=vertical]:translate-y-(--slider-start)"

        element :anchor_end_edge, "data-[orientation=horizontal]:start-(--slider-end) " \
                                  "data-[orientation=horizontal]:-translate-x-(--slider-end) " \
                                  "rtl:data-[orientation=horizontal]:translate-x-(--slider-end) " \
                                  "data-[orientation=vertical]:bottom-(--slider-end) " \
                                  "data-[orientation=vertical]:translate-y-(--slider-end)"

        element :anchor_mid_edge, "data-[orientation=horizontal]:start-(--slider-mid) " \
                                  "data-[orientation=horizontal]:-translate-x-(--slider-mid) " \
                                  "rtl:data-[orientation=horizontal]:translate-x-(--slider-mid) " \
                                  "data-[orientation=vertical]:bottom-(--slider-mid) " \
                                  "data-[orientation=vertical]:translate-y-(--slider-mid)"

        # The readout (show_value:) leaves the flow - the anchors are seated
        # against the root's box, which must stay the track's - and sits
        # above the track's end (beside a vertical track's top). It never
        # takes the pointer, or a press on it would move a thumb. Its type
        # and its distance from the track are the theme's.
        element :value, "cn-slider-value pointer-events-none absolute whitespace-nowrap " \
                        "data-[orientation=horizontal]:end-0 data-[orientation=horizontal]:bottom-full " \
                        "data-[orientation=vertical]:start-full data-[orientation=vertical]:top-0"
      end
    end
  end
end
