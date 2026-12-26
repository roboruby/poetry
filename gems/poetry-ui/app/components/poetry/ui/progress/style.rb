# frozen_string_literal: true

module Poetry
  module Ui
    module Progress
      # Re-expressed through the cn-* theme layer. The root keeps no
      # cn name (its whole poetry surface is structural; upstream's
      # cn-progress-root returns with content in a future theme). The
      # status colors are written once here, over every theme's fill: a
      # state's color is the token's, whatever the theme draws the bar as.
      class Style < Poetry::Core::Style
        base "group/progress flex flex-wrap gap-3"

        element :track, "cn-progress-track relative flex w-full items-center overflow-x-hidden"
        element :indicator, "cn-progress-indicator h-full transition-all " \
                            "group-data-[variant=success]/progress:bg-success " \
                            "group-data-[variant=warning]/progress:bg-warning " \
                            "group-data-[variant=info]/progress:bg-info " \
                            "group-data-[variant=destructive]/progress:bg-destructive"
        # The indeterminate bar's motion, merged into the indicator only
        # when indeterminate: true, so a determinate bar (and Meter, which
        # wears :indicator) keeps its classes. A 40% segment rests past the
        # track's end and slides in from 350% of its own width before the
        # start (fully out of sight), on the vendored enter keyframe; the
        # start and the travel follow the writing direction. It takes the
        # track's own rounding, whatever the theme draws. Under reduced
        # motion it stands in the middle and pulses instead: under the
        # system's preference, and inside a page that says
        # data-motion="reduce", an app's own setting for the same.
        element :indicator_indeterminate, "absolute top-0 start-full w-2/5 rounded-[inherit] " \
                                          "animate-in slide-in-from-left-[350%] " \
                                          "rtl:slide-in-from-right-[350%] animation-duration-1000 " \
                                          "ease-out repeat-infinite " \
                                          "motion-reduce:start-[30%] motion-reduce:animate-pulse " \
                                          "in-data-[motion=reduce]:start-[30%] " \
                                          "in-data-[motion=reduce]:animate-pulse"
        element :label, "cn-progress-label"
        element :value, "cn-progress-value"
      end
    end
  end
end
