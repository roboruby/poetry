# frozen_string_literal: true

module Poetry
  module Charts
    # Fit mode: a chart that opts in with `fit: true` is drawn by the
    # server exactly as without it - the finished SVG in the first paint,
    # scaled to its frame, which is what a page without JavaScript keeps -
    # and laid out again in the browser at the size its SVG measures, when
    # the fit controller connects and whenever the frame resizes. The
    # viewBox becomes the measured size, so one SVG unit is one CSS pixel
    # and the 12-unit tick text draws at 12 pixels in a phone-width card.
    # The layout runs through live mode's renderer and its {spec, frame}
    # payload: fit is the second declared use of client-side geometry,
    # beside live mode.
    #
    # What the measured size changes, the browser works out again: the
    # plot, the scales and every mark, the value labels, the hover cursor,
    # the area's entrance reveal, the tooltip's coordinates, and the
    # horizontal bar chart's category strip (which may take 40% of the
    # width, so its margin and its labels' ellipsis follow the width).
    # What the size does not change rides the payload as the server made
    # it: a tick's value comes from the data's domain and the tick count
    # and a category from its row, so the text a tick_formatter: writes
    # travels as text, which is why fit allows formatters where live mode
    # cannot. The room the line and area charts keep for their end labels
    # is counted in SVG units, which fit makes pixels, so it holds at any
    # size; the engine thins no ticks at any size.
    #
    # Scope (declared): error bars, reference marks, the brush and zoom
    # are not laid out again in the browser, and a fit: chart with any of
    # them raises a teaching error at render. Live and fit together lay
    # every live update out at the measured size.
    #
    # The frame (the chart container) keeps its 16:9 ratio with a 200
    # pixel floor on its height, no wider than its container (the floor
    # would otherwise carry across the ratio into a 356 pixel minimum
    # width), and a fit: chart hands its class: to the frame, so a host's
    # class sizes it and overrides all three.
    #
    # Include it after Poetry::Charts::Live: it reads Live's payload and
    # adds its own knobs to the frame envelope.
    module Fit
      # The fit controller's full-string identifier.
      CONTROLLER = "poetry--charts--fit"

      # Declares the fit wiring on the including chart: registration, the
      # payload target, the tooltip re-read and the entrance's wait for
      # the first layout.
      def self.included(base)
        base.extend(ClassMethods)

        base.use_stimulus do
          on :frame do
            controller CONTROLLER, if: :fit? do
              register
            end
            controller TooltipWiring::CONTROLLER, if: -> { fit? && tooltip? } do
              action :refresh, on: event(CONTROLLER, :fitted)
            end
            controller Motion::CONTROLLER, if: -> { fit? && animate? } do
              action :fitted, on: event(CONTROLLER, :fitted)
            end
          end
          on :live_payload do
            controller(CONTROLLER, if: :fit?) { target :payload }
          end
        end
      end

      # The class-level macro families call to opt into fit mode.
      module ClassMethods
        # Declares the fit: option.
        def fit_option
          option :fit, :boolean, default: false,
                                 doc: "Lays the chart out again in the browser at the size its frame measures, when " \
                                      "it connects and on every resize, so tick text stays 12px at any width; the " \
                                      "server's chart is the first paint and what a page without JavaScript shows. " \
                                      "The frame keeps 16:9 with a 200px floor, and the chart's class: lands on the " \
                                      "frame to size it. Tick formatters and value labels work; error bars, " \
                                      "reference marks, the brush and zoom raise."
        end
      end

      # The fit: option cast to a strict boolean.
      # @api private
      def fit?
        !!fit
      end

      # Whether the {spec, frame} payload rides the page: live: true or
      # fit: true.
      # @api private
      def live_payload?
        live? || fit?
      end

      # Merged into the SVG tag by TooltipWiring#svg_interaction_attributes:
      # data-fit is pending until the browser has laid the chart out. The
      # scope check runs here, at the top of the SVG, so a chart that cannot
      # fit fails before any of it renders.
      # @api private
      def fit_svg_attributes
        return {} unless fit?

        ensure_fit_compatible!
        { "data-fit" => "pending" }
      end

      # The options the chart hands its frame (the container): the 200px
      # floor, then the caller's class, which wins a conflict (tailwind
      # merge), so a host's frame class overrides the floor and the ratio.
      # @api private
      def fit_frame_options
        return {} unless fit?

        { class: classnames(css(:fit_frame), html_attributes[:class]) }
      end

      # Live's frame envelope, plus what the browser needs to lay the chart
      # out at another size.
      # @api private
      def live_frame
        frame = super
        return frame unless fit?

        fit = { "tickLabels" => fit_tick_labels.presence, "categoryStrip" => fit_category_strip }.compact
        fit.empty? ? frame : frame.merge("fit" => fit)
      end

      # The tick text a tick_formatter: wrote, by index - one per category
      # and one per value tick, each only where its axis has a formatter.
      # @api private
      def fit_tick_labels
        labels = {}
        if fit_category_axis&.tick_formatter
          labels["category"] = cartesian.categories.map { |category| fit_category_label(category) }
        end
        labels["value"] = cartesian.y_ticks.map { |tick| y_tick_label(tick) } if fit_value_axis&.tick_formatter
        labels
      end

      # Hook: the axis config that labels the categories (the x axis; the
      # bar chart's horizontal layout overrides).
      # @api private
      def fit_category_axis
        x_axis_config
      end

      # Hook: the axis config that labels the value ticks (the y axis).
      # @api private
      def fit_value_axis
        y_axis_config
      end

      # Hook: one category's tick text as the template writes it.
      # @api private
      def fit_category_label(category)
        x_tick_label(category)
      end

      # Hook: what the browser needs to size a category strip from the
      # width - only the horizontal bar chart has one.
      # @api private
      def fit_category_strip
        nil
      end

      # The features the browser cannot lay out again raise at render,
      # each with the way out. Every family that takes fit: declares
      # reference marks and the brush slot (ReferenceMarks, Live).
      # @api private
      def ensure_fit_compatible!
        if series_entries.any? { |entry| entry.respond_to?(:error_key) && entry.error_key }
          raise ArgumentError, "fit: charts do not lay out error bars - drop error_key: or render without fit:"
        end
        if reference_marks.any?
          raise ArgumentError, "fit: charts do not lay out reference marks - drop them or render without fit:"
        end
        return unless brush? || zoom

        raise ArgumentError, "fit: charts do not lay out the brush or zoom - drop with_brush and zoom: " \
                             "or render without fit:"
      end

      private :fit?, :live_payload?, :fit_frame_options, :live_frame, :fit_tick_labels, :fit_category_axis
      private :fit_value_axis, :fit_category_label, :fit_category_strip, :ensure_fit_compatible!
    end
  end
end
