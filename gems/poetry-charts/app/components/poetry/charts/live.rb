# frozen_string_literal: true

module Poetry
  module Charts
    # Live mode: a chart that opts in with `live: true` embeds a
    # {spec, frame} payload the client renderer recomputes geometry from
    # when data changes too often to round-trip to the server. `spec` is
    # the FROZEN spec v1 built by the same Poetry::Charts::Spec the
    # adapter seam uses (the spec stays closed); `frame` is a PRIVATE engine
    # envelope carrying the geometry-affecting knobs the spec deliberately
    # omits. Everything else about the chart stays server-rendered.
    #
    # Live charts cannot carry Ruby lambdas to the browser: tick
    # formatters and label slots raise a teaching error - format data
    # host-side (pre-formatted category strings) instead.
    #
    # The payload also serves fit mode (Poetry::Charts::Fit), the
    # renderer's second declared use: the same chart laid out again at
    # its measured size. Its checks are its own; the ones below are live's.
    module Live
      # The live controller's full-string identifier.
      CONTROLLER = "poetry--charts--live"

      # Declares the live update wiring on the including chart: registration, the tooltip re-read and the zoom drag.
      def self.included(base)
        base.extend(ClassMethods)

        # Declared after TooltipWiring's and Motion's frame wirings
        # (include order IS emission order): live registration + the host
        # update hook, the tooltip re-read on live's updated dispatch, and
        # the window controller's server-computed rects. The SVG gains the
        # zoom drag actions; the payload <script> is live's data target.
        base.use_stimulus do
          on :frame do
            controller CONTROLLER, if: :live? do
              register
              action :receive, on: "poetry-chart:update"
            end
            controller TooltipWiring::CONTROLLER, if: -> { live? && tooltip? } do
              action :refresh, on: event(CONTROLLER, :updated)
            end
            controller WINDOW_CONTROLLER, if: :window_features? do
              register
              value :zoom, from: :zoom?
              value :plot, from: :window_plot_json
              value :brush, from: :window_brush_json, if: -> { brush_config }
              value :range_text, from: :window_range_text
              value :showing_text, from: :window_showing_text
            end
          end
          on :svg do
            controller WINDOW_CONTROLLER, if: :zoom? do
              action :startZoom, on: :pointerdown
              action :reset, on: :dblclick
            end
          end
          on :live_payload do
            controller(CONTROLLER, if: :live?) { target :payload }
          end
          # Rendered by brush_svg via the stimulus_action descriptor -
          # declared so the contract owns the token (and flags drift).
          on :brush do
            controller(WINDOW_CONTROLLER, if: -> { brush_config }) do
              action :startBrush, on: :pointerdown
              action :brushKey, on: :keydown
            end
          end
          # Rendered by zoom_controls_svg the same way: one button's
          # click and its keys.
          on :zoom_button do
            controller(WINDOW_CONTROLLER, if: :zoom?) do
              action :zoom, on: :click
              action :zoomKey, on: :keydown
            end
          end
        end

        # The live-window anatomy (all server-rendered; the window
        # controller only drags and repaints) - declared here so every
        # live-capable family publishes the same styling surface.
        base.part "chart-brush", "The brush strip group (with_brush), named for a screen reader: track + " \
                                 "window + two handles below the x axis"
        base.part "chart-brush-track", "The full-width brush rail; a press on it outside the window " \
                                       "brings the window there"
        base.part "chart-brush-window", "The selected-range rect the drag moves - a slider: the arrows, " \
                                        "Page Up, Page Down, Home and End shift the whole window"
        base.part "chart-brush-handle", "One window edge, dragged or moved by the same keys - a slider",
                  states: { "data-edge" => { condition: "always - which edge",
                                             values: %w[start end] } }
        base.part "chart-zoom-selection", "The zoom drag-selection overlay (zoom: true), " \
                                          "hidden until a drag starts"
        base.part "chart-zoom-controls", "The zoom buttons (zoom: true), in the plot's top right corner: " \
                                         "what a drag on the plot does, by a click or a key"
        base.part "chart-zoom-button", "One zoom button, drawn in the SVG and pressed by a click, Enter or Space",
                  states: { "data-zoom" => { condition: "always - what it does",
                                             values: %w[in out reset] },
                            "data-disabled" => "it has nothing left to do: everything shows, or two points do " \
                                               "(aria-disabled says so to a screen reader)" }
        base.part "chart-zoom-button-box", "A zoom button's square"
        base.part "chart-zoom-button-icon", "A zoom button's drawing"
        base.part "chart-window-status", "The live region that says the range after a move made without a " \
                                         "drag (a brush or zoom: true), read by a screen reader only"
        base.part "chart-live-payload", "The embedded {spec, frame} JSON the live renderer " \
                                        "recomputes geometry from (live: true or fit: true)"
      end

      # The class-level macro families call to opt into live mode.
      module ClassMethods
        # Declares the live-mode surface: the live: and zoom: options plus
        # the with_brush slot.
        def live_option
          option :live, :boolean, default: false,
                                  doc: "Embeds the {spec, frame} payload so the client renderer can recompute " \
                                       "geometry when data changes without a server round-trip."
          option :zoom, :boolean, default: false,
                                  doc: "Drag-to-zoom on the plot, with zoom in, zoom out and show-everything " \
                                       "buttons in its corner for a click or a key; slices the data client-side, " \
                                       "so it needs live: true."
          renders_one :brush,
                      doc: "The brush strip below the x axis - drag its window to slice the visible range, " \
                           "press the track to bring the window there, or move it and its two handles with " \
                           "the arrow keys; needs live: true.",
                      renders: lambda { |height: 30|
                        @brush_config = { height: height.to_f }
                        nil
                      }
        end
      end

      # The live: option cast to a strict boolean.
      # @api private
      def live?
        !!live
      end

      # The window controller's full-string identifier.
      WINDOW_CONTROLLER = "poetry--charts--window"
      # Pixels between the plot's bottom margin and the brush strip.
      BRUSH_GAP = 8

      # The brush slot's captured config, guarded: the window recomputes
      # client-side, so a brush without live: true raises.
      # @api private
      def brush_config
        brush?
        if @brush_config && !live?
          raise ArgumentError, "with_brush needs live: true - the window recomputes client-side"
        end

        @brush_config
      end

      # The zoom: option, guarded the same way as the brush.
      # @api private
      def zoom?
        raise ArgumentError, "zoom: true needs live: true - the window recomputes client-side" if zoom && !live?

        !!zoom
      end

      # Whether any windowing feature (brush or zoom) is active.
      # @api private
      def window_features?
        !!brush_config || zoom?
      end

      # The brush strip reserves space below the x axis by growing the
      # bottom margin the cartesian sees.
      # @api private
      def live_margin
        base = axis_margin
        return base unless brush_config

        bottom = (base[:bottom] || Cartesian::DEFAULT_MARGIN[:bottom]).to_f
        base.merge(bottom: bottom + brush_config[:height] + BRUSH_GAP)
      end

      # Hook: the caller's margin, before the brush reserve - a family
      # that sizes an axis strip from its labels (the bar chart's
      # horizontal category strip) grows a side here, so the server
      # geometry and the client recompute read the same margin.
      # @api private
      def axis_margin
        (margin || {}).to_h.symbolize_keys
      end

      # The brush strip's y position - below the plot, above the reserved
      # margin.
      # @api private
      def brush_top
        original_bottom = (margin || {}).to_h.symbolize_keys.fetch(:bottom, Cartesian::DEFAULT_MARGIN[:bottom]).to_f
        height - original_bottom - brush_config[:height]
      end

      # The strip: track + window + two handles, all server-rendered; the
      # window controller drags them and repaints on window changes.
      # @api private
      def brush_svg
        config = brush_config
        return unless config

        left = cartesian.plot_left
        width = cartesian.plot_right - left
        top = brush_top
        handle = 6.0

        last = [data.size - 1, 0].max
        actions = [stimulus_action(:startBrush, on: :pointerdown), stimulus_action(:brushKey, on: :keydown)].join(" ")

        tag.g("data-slot": "chart-brush", role: "group", "aria-label": t("poetry.charts.window.brush"),
              "data-action": actions) do
          safe_join([
                      tag.rect(class: css(:brush_track), "data-slot": "chart-brush-track",
                               x: fnum(left), y: fnum(top), width: fnum(width),
                               height: fnum(config[:height]), rx: 4),
                      tag.rect(class: css(:brush_window), "data-slot": "chart-brush-window",
                               x: fnum(left), y: fnum(top), width: fnum(width),
                               height: fnum(config[:height]), rx: 4,
                               **brush_slider(:position, now: 0, min: 0, max: 0)),
                      tag.rect(class: css(:brush_handle), "data-slot": "chart-brush-handle", "data-edge": "start",
                               x: fnum(left - (handle / 2)), y: fnum(top), width: fnum(handle),
                               height: fnum(config[:height]), rx: 2,
                               **brush_slider(:start, now: 0, min: 0, max: last)),
                      tag.rect(class: css(:brush_handle), "data-slot": "chart-brush-handle", "data-edge": "end",
                               x: fnum(left + width - (handle / 2)), y: fnum(top), width: fnum(handle),
                               height: fnum(config[:height]), rx: 2,
                               **brush_slider(:end, now: last, min: 0, max: last))
                    ])
        end
      end

      # What makes a brush rect a slider a keyboard can move: a place in
      # the tab order, its role and name, and where it stands. The
      # controller keeps the three numbers and adds the words for them.
      # @api private
      def brush_slider(name, now:, min:, max:)
        { tabindex: 0, role: "slider", "aria-orientation": "horizontal",
          "aria-label": t("poetry.charts.window.#{name}"),
          "aria-valuemin": min, "aria-valuemax": max, "aria-valuenow": now }
      end

      # The zoom drag-selection overlay (hidden until a drag starts).
      # @api private
      def zoom_selection_svg
        return unless zoom?

        tag.rect(class: css(:reference_area), "data-slot": "chart-zoom-selection", "aria-hidden": true,
                 x: 0, y: fnum(cartesian.plot_top), width: 0,
                 height: fnum(cartesian.plot_bottom - cartesian.plot_top),
                 "fill-opacity": 0.15, display: "none")
      end

      # A zoom button's side, in viewBox units.
      ZOOM_BUTTON = 24.0
      # The gap between two zoom buttons, and between the row and the
      # plot's top edge, in viewBox units.
      ZOOM_BUTTON_GAP = 6.0
      # The buttons in the order drawn, each with its drawing inside a
      # 24-unit square: a plus, a minus, and an arrow to both ends.
      ZOOM_BUTTONS = {
        "in" => "M7 12h10M12 7v10",
        "out" => "M7 12h10",
        "reset" => "M6 12h12M9 9l-3 3 3 3M15 9l3 3-3 3"
      }.freeze

      # The zoom buttons, in the plot's top right corner: zoom in, zoom
      # out and show everything, so a drag on the plot is never the only
      # way to change the range. They are drawn in the SVG, where they
      # keep their place at any size, so each is a role=button the
      # controller presses on Enter and Space. Out and reset start
      # disabled: a chart renders showing everything.
      # @api private
      def zoom_controls_svg
        return unless zoom?

        step = ZOOM_BUTTON + ZOOM_BUTTON_GAP
        left = cartesian.plot_right - (ZOOM_BUTTONS.size * step)
        top = cartesian.plot_top + ZOOM_BUTTON_GAP
        actions = [stimulus_action(:zoom, on: :click), stimulus_action(:zoomKey, on: :keydown)].join(" ")

        tag.g("data-slot": "chart-zoom-controls", role: "group", "aria-label": t("poetry.charts.window.zoom")) do
          safe_join(ZOOM_BUTTONS.each_with_index.map do |(name, drawing), index|
            zoom_button_svg(name, drawing, left + (index * step), top, actions)
          end)
        end
      end

      # One zoom button: its square and its drawing, moved into place.
      # @api private
      def zoom_button_svg(name, drawing, left, top, actions)
        tag.g("data-slot": "chart-zoom-button", "data-zoom": name, role: "button", tabindex: 0,
              "aria-label": t("poetry.charts.window.zoom_#{name}"), "aria-disabled": (true unless name == "in"),
              "data-disabled": ("" unless name == "in"),
              class: css(:zoom_button), transform: "translate(#{fnum(left)} #{fnum(top)})",
              "data-action": actions) do
          safe_join([
                      tag.rect(class: css(:zoom_button_box), "data-slot": "chart-zoom-button-box",
                               width: fnum(ZOOM_BUTTON), height: fnum(ZOOM_BUTTON), rx: 4),
                      tag.path(class: css(:zoom_button_icon), "data-slot": "chart-zoom-button-icon",
                               d: drawing, "stroke-width": 1.5, "stroke-linecap": "round",
                               "stroke-linejoin": "round")
                    ])
        end
      end

      # The region that says the range after a move made without a drag.
      # It renders empty: a live region born with its words is not read.
      # @api private
      def window_status_tag
        return unless window_features?

        tag.span("data-slot": "chart-window-status", role: "status", "aria-live": "polite",
                 class: css(:window_status))
      end

      # How the controller words a range for a slider; it fills the two in.
      # @api private
      def window_range_text
        t("poetry.charts.window.range", from: "{from}", to: "{to}")
      end

      # What a screen reader hears after a move made without a drag.
      # @api private
      def window_showing_text
        t("poetry.charts.window.showing", from: "{from}", to: "{to}")
      end

      # Value readers for the window controller's declared frame wiring:
      # the plot rect and the brush strip rect, server-computed (the
      # controller's only layout math is fractions of these).
      # @api private
      def window_plot_json
        [cartesian.plot_left, cartesian.plot_right, cartesian.plot_top, cartesian.plot_bottom].to_json
      end

      # The brush strip rect for the window controller, server-computed.
      # @api private
      def window_brush_json
        [cartesian.plot_left, brush_top, cartesian.plot_right - cartesian.plot_left,
         brush_config[:height]].to_json
      end

      # The embedded {spec, frame} payload the live renderer recomputes
      # geometry from, validated for serializability first.
      # @api private
      def live_payload
        ensure_live_compatible! if live?
        {
          "version" => 1,
          "spec" => live_spec.to_h,
          "frame" => live_frame
        }
      end

      # The payload serialized for the embedded <script> tag.
      # @api private
      def live_payload_json
        live_payload.to_json
      end

      # The chart reduced to the closed spec (type, data, series, axes).
      # @api private
      def live_spec
        Spec.new(type: live_type, data: data, series: live_series, axes: live_axes)
      end

      # The geometry-affecting knobs shared by the cartesian trio; families
      # merge their extras (bar gaps/radii) via live_frame_extras.
      # @api private
      def live_frame
        {
          "width" => width,
          "height" => height,
          # live_margin, NOT the raw margin: the brush reserve must survive
          # into client recomputes, or every window change drops the plot
          # into the brush strip (the y-baseline sliding ~35px down).
          "margin" => Cartesian::DEFAULT_MARGIN.merge(live_margin)
                                               .transform_keys(&:to_s),
          "layout" => cartesian.layout.to_s,
          "xScaleType" => live_x_scale_type.to_s,
          "categoryAxis" => live_category_axis?,
          "valueAxis" => !cartesian.horizontal? && !y_axis_config.nil?,
          "yTickCount" => cartesian.y_tick_count,
          "offset" => cartesian.offset.to_s,
          "xTickMargin" => x_axis_config&.tick_margin,
          "yTickMargin" => y_axis_config&.tick_margin
        }.merge(live_frame_extras).compact
      end

      # Hook: families merge extra geometry-affecting knobs into the frame
      # envelope.
      # @api private
      def live_frame_extras
        {}
      end

      # Lambdas cannot ride a JSON payload - fail at render, with the fix.
      # @api private
      def ensure_live_compatible!
        if x_axis_config&.tick_formatter || y_axis_config&.tick_formatter
          raise ArgumentError, "live: charts cannot serialize tick_formatter lambdas - " \
                               "pre-format the category strings in your data instead"
        end
        if series_entries.any? { |entry| entry.respond_to?(:error_key) && entry.error_key }
          raise ArgumentError, "live: charts do not support error bars yet - " \
                               "drop error_key: or render without live:"
        end
        if respond_to?(:reference_marks) && reference_marks.any?
          raise ArgumentError, "live: charts do not support reference marks yet"
        end
        return unless live_labels_configured?

        raise ArgumentError, "live: charts do not support labels yet - " \
                             "drop labels: or render without live:"
      end

      # Whether any series slot asked for value labels.
      # @api private
      def live_labels_configured?
        series_entries.any? { |entry| entry.respond_to?(:labels) && entry.labels }
      end

      private :brush_config, :zoom?, :window_features?, :live_margin, :axis_margin, :brush_top, :brush_svg
      private :brush_slider, :zoom_controls_svg, :zoom_button_svg, :window_status_tag, :window_range_text
      private :window_showing_text
      private :zoom_selection_svg, :window_plot_json, :window_brush_json, :live_payload, :live_payload_json, :live_spec
      private :live_frame, :live_frame_extras, :ensure_live_compatible!, :live_labels_configured?
    end
  end
end
