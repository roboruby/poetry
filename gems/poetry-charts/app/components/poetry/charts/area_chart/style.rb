# frozen_string_literal: true

module Poetry
  module Charts
    module AreaChart
      # The cartesian chart chrome, riding the SHARED cn-chart-* theme
      # rules - what would otherwise be container-level descendant
      # overrides lands as direct classes on parts poetry owns. Series
      # fill/stroke are var(--color-<key>) ATTRIBUTES, never classes.
      class Style < Poetry::Core::Style
        base ""

        element :frame, "contents"
        # fit: true - the frame's height floor (a host's class overrides it).
        # max-w-full: a 16:9 box carries a minimum height across its ratio
        # into a minimum width (200px tall is 356 wide), which would push
        # the frame past a narrower card.
        element :fit_frame, "min-h-[200px] max-w-full"
        element :svg, "w-full min-h-0 flex-1"
        element :grid_line, "cn-chart-grid-line"
        element :tick, "cn-chart-tick"
        element :cursor_line, "cn-chart-cursor-line"
        element :cursor_band, "cn-chart-cursor-band"
        element :reference_line, "cn-chart-reference-line"
        element :reference_area, "cn-chart-reference-area"
        element :reference_dot, "cn-chart-reference-dot"
        element :error_bar, "cn-chart-error-bar"
        element :brush_track, "cn-chart-brush-track"
        # The window and its two handles are sliders: a ring says which
        # one a keyboard is on.
        element :brush_window, "cn-chart-brush-window focus-visible:outline-2 " \
                               "focus-visible:outline-ring"
        element :brush_handle, "cn-chart-brush-handle focus-visible:outline-2 " \
                               "focus-visible:outline-ring"
        # The zoom buttons, drawn in the SVG. The button itself is only
        # structure; its square and its drawing take their colours from
        # the theme.
        element :zoom_button, "cursor-pointer focus-visible:outline-2 focus-visible:outline-ring " \
                              "data-disabled:cursor-default data-disabled:opacity-40"
        element :zoom_button_box, "cn-chart-zoom-button-box"
        element :zoom_button_icon, "cn-chart-zoom-button-icon fill-none"
        # What a screen reader is told of the range: never drawn.
        element :window_status, "sr-only"
      end
    end
  end
end
