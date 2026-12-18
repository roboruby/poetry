# frozen_string_literal: true

module Poetry
  module Charts
    # The bar chart family.
    module BarChart
      # Renders a bar chart, vertical columns by default
      # (orientation: :horizontal flips them): band-scale positioning - a
      # 10% category gap trims each side of the band, a 4px gap separates
      # side-by-side groups, stacked bars share a slot. Rounded corners
      # are per-corner (radius: 8 or [tl, tr, br, bl] - stacked segments
      # round only their outer edge), negatives drop below the zero
      # baseline, and per-cell fills come from a data key or a guarded
      # proc (sign-based coloring).
      #
      # @example Columns with rounded corners
      #   <%= poetry_chart :bar, data:, config: do |c| %>
      #     <% c.with_grid %>
      #     <% c.with_x_axis data_key: :month, tick_formatter: ->(v) { v[0, 3] } %>
      #     <% c.with_bar data_key: :desktop, radius: 8 %>
      #   <% end %>
      class Component < Poetry::Core::Component
        include Poetry::Charts::ChartFamily
        include Poetry::Charts::TooltipWiring
        include Poetry::Charts::Motion
        include Poetry::Charts::Live
        include Poetry::Charts::Fit
        include Poetry::Charts::BarMath
        include Poetry::Charts::ReferenceMarks
        include Poetry::Charts::ErrorBars

        # Projected into the registry and agent surface.
        AGENT_RULES = [
          "Compose from slots: with_grid / with_x_axis(data_key:) / with_bar(data_key:) / with_legend.",
          "radius: 8 rounds all corners; stacked bars use arrays - [0,0,4,4] bottom bar, [4,4,0,0] top bar.",
          "Stack bars with the same stack: id; negatives automatically drop below the zero line.",
          "cell_fill: ->(row, value) { ... } colors bars per datum (validated CSS-safe); color_key: reads a row key.",
          "active_index: highlights one bar (fill-opacity 0.8 + dashed stroke - the active block look).",
          "Entrance animation is on by default (source parity); animate: false for a static chart. " \
          "Reduced-motion users always get the finished chart.",
          "fit: true lays the chart out at its frame's measured size in the browser, so tick text stays " \
          "12px on a phone; class: then sizes the frame. Not with error bars, reference marks, " \
          "with_brush or zoom:."
        ].freeze

        # One with_bar call's captured series config.
        Series = Data.define(:key, :stack, :radius, :labels, :label_key, :color_key,
                             :cell_fill, :active_index, :stroke_width, :error_key, :error_width) do
          # The band-slot group id: the stack, else the series' own key.
          def stack_or_self = stack || key
        end

        option :data, ActiveModel::Type::Value.new, required: true,
                                                    doc: "The rows to plot: an array of hashes, one per category."
        option :config, ActiveModel::Type::Value.new, required: true,
                                                      doc: "The series config - key => { label:, color: } - naming " \
                                                           "and coloring every series."
        option :id, :string,
               doc: "Explicit DOM id token, stable across renders; otherwise the chart gets a unique per-render id."
        option :width, :integer, default: 640,
                                 doc: "ViewBox width in pixels; the rendered chart scales to its container."
        option :height, :integer, default: 360, doc: "ViewBox height in pixels."
        option :margin, ActiveModel::Type::Value.new,
               doc: "Plot margin overrides ({ top:, right:, bottom:, left: }), merged over the defaults."
        option :offset, :symbol, default: :none,
                                 doc: "Stack baseline mode - :expand normalizes each stack to percentages."
        option :label, :string,
               doc: "Accessible name for the chart SVG; defaults to one built from the configured series."

        motion_options(duration: 400)
        live_option
        fit_option
        option :bar_gap, :integer, default: 4, doc: "Pixels between side-by-side bars inside one category band."
        option :bar_category_gap, :string, default: "10%",
                                           doc: "Band trim on each side: a percent string of the band width, or a " \
                                                "bare pixel number."
        option :orientation, :symbol, default: :vertical,
                                      doc: ":vertical = columns (the default); :horizontal = bars growing rightward " \
                                           "- the category axis moves to the Y side (with_y_axis data_key:) and the " \
                                           "numeric axis hides. The category strip widens to fit the longest label " \
                                           "(up to 40% of the width; longer labels end in an ellipsis) unless " \
                                           "margin: sets left: yourself."

        validates :offset, inclusion: { in: Cartesian::OFFSETS }
        validates :orientation, inclusion: { in: Cartesian::LAYOUTS }

        part "chart-svg", "The chart canvas (<svg>) - server-computed geometry in a fixed viewBox " \
                          "(fit: true lays it out again at its measured size); role=img, or the " \
                          "focusable role=application accessibilityLayer when the tooltip attaches",
             states: {
               "data-animate" => "present when animate (the default) - the motion stylesheet and " \
                                 "controller key the entrance off it",
               "data-fit" => { condition: "fit: true - pending as the server draws it; the fit controller " \
                                          "stamps fitted at runtime once it has laid the chart out at the " \
                                          "size it measures (the entrance waits for it)",
                               values: %w[pending fitted] },
               "data-motion" => { condition: "runtime - the motion rig stamps the animation " \
                                             "lifecycle (entrance/morph, then settled)",
                                  values: %w[entrance morph settled] }
             },
             vars: {
               "--poetry-motion-duration" => "the entrance/morph duration (animation_duration, ms)",
               "--poetry-motion-easing" => "the animation easing keyword (animation_easing)",
               "--poetry-motion-delay" => "the pre-animation hold (animation_begin, ms)"
             }
        part "chart-grid", "The gridline group (with_grid) - horizontal and/or vertical rules " \
                           "across the plot"
        part "chart-cursor", "The hover cursor, hidden until the tooltip controller positions " \
                             "and reveals it at the active index - a vertical rule or a " \
                             "translucent band rect (bar charts)"
        part "chart-bars", "The bar-mark group wrapping every series"
        part "chart-bar-series", "One series' bar group",
             states: { "data-key" => "the series key" }
        part "chart-bar", "One bar cell (a per-corner rounded-rect path)",
             states: {
               "data-key" => "the series key",
               "data-index" => "the datum index",
               "data-active" => "the highlighted cell - server-rendered from active_index:, " \
                                "and the tooltip controller marks the hovered index at runtime",
               "data-motion-origin" => { condition: "when animate - the zero edge the entrance " \
                                                    "grows from",
                                         values: %w[bottom top left right] }
             }
        part "chart-labels", "One series' value-label group (labels: true)",
             states: { "data-key" => "the series key" }
        part "chart-x-axis", "The x-axis tick-label group (with_x_axis)"
        part "chart-y-axis", "The y-axis tick-label group (with_y_axis)"
        part "chart-coordinates", "The embedded per-index geometry payload " \
                                  "(<script type=application/json>) the tooltip controller " \
                                  "reads - zero chart math in the browser"

        renders_many :bars,
                     doc: "A bar series bound to data_key:. Bars sharing a stack: id pile up; radius: rounds " \
                          "corners; labels:/label_key: stamp values; color_key:/cell_fill: color per cell; " \
                          "active_index: highlights one bar; error_key: adds whiskers.",
                     renders: lambda { |data_key:, stack: nil, radius: 0, labels: false, label_key: nil,
                                      color_key: nil, cell_fill: nil, active_index: nil, stroke_width: 2,
                                      error_key: nil, error_width: 5|
                       (@series_entries ||= []) << Series.new(key: data_key.to_s, stack:, radius:, labels:,
                                                              label_key: label_key&.to_s, color_key: color_key&.to_s,
                                                              cell_fill:, active_index:, stroke_width:,
                                                              error_key: error_key&.to_s, error_width:)
                       nil
                     }

        # In the horizontal orientation the Y axis IS the category axis -
        # give it the data_key. The CartesianFamily value-axis hook, so
        # the include below declares this shape between x_axis and grid.
        def self.value_axis_slot
          renders_one :y_axis,
                      doc: "The y axis: data_key: makes it the category axis (horizontal orientation); " \
                           "tick_count:/tick_formatter:/tick_margin: as on the x axis.",
                      renders: lambda { |data_key: nil, tick_count: 3, tick_formatter: nil, tick_margin: 8|
                        @y_axis_config = AxisConfig.new(data_key: data_key&.to_s, tick_formatter:,
                                                        tick_margin:, tick_count:)
                        nil
                      }
        end

        include Poetry::Charts::CartesianFamily

        # The captured Series configs, forcing lazy slot evaluation.
        # @api private
        def series_entries
          bars? # force slot evaluation (slots evaluate lazily)
          @series_entries ||= []
        end

        # Whether bars grow rightward from a Y-side category axis.
        # @api private
        def horizontal?
          orientation == :horizontal
        end

        # The chart's cartesian geometry, built once per render.
        # @api private
        def cartesian
          @cartesian ||= Cartesian.new(
            data: data,
            series: series_entries,
            width: width,
            height: height,
            x_key: horizontal? ? y_axis_config&.data_key : x_axis_config&.data_key,
            margin: live_margin,
            category_axis: horizontal? ? y_axis? : x_axis?,
            value_axis: !horizontal? && y_axis?,
            # Horizontal charts hide the numeric axis (implicit tickCount 5);
            # vertical ones take the visible Y axis's count when present.
            y_tick_count: horizontal? ? 5 : (y_axis_config&.tick_count || 5),
            offset: offset,
            x_scale_type: :band,
            layout: orientation
          )
        end

        # The per-group band slots: stacked bars share a slot; groups sit
        # side by side inside the band (no explicit bar size).
        # @api private
        def bar_slots
          @bar_slots ||= bar_slots_for(series_entries)
        end

        # One series' bar rects, positioned in its band slot.
        # @api private
        def cells(entry)
          bar_cells(entry, bar_slots.fetch(entry.stack_or_self))
        end

        # One bar cell's rounded-rect path.
        # @api private
        def bar_path(entry, cell)
          bar_path_for(entry.radius, cell)
        end

        # Fill resolution: cell_fill proc, else color_key row value, else
        # the series color - everything reaching the attribute is guarded.
        # @api private
        def cell_fill(entry, cell)
          color = if entry.cell_fill
                    entry.cell_fill.call(cell[:row], cell[:value]).to_s
                  elsif entry.color_key
                    cell[:row].to_h.transform_keys(&:to_s)[entry.color_key].to_s
                  else
                    return "var(--color-#{entry.key})"
                  end
          raise ArgumentError, "bar fill #{color.inspect} is not CSS-safe" unless color.match?(Config::COLOR)

          color
        end

        # Whether this cell is the series' highlighted active_index.
        # @api private
        def active?(entry, cell)
          entry.active_index == cell[:index]
        end

        # A cell's value label: the label_key row value, else the value
        # with integers shown bare.
        # @api private
        def cell_label(entry, cell)
          if entry.label_key
            cell[:row].to_h.transform_keys(&:to_s)[entry.label_key].to_s
          else
            value = cell[:value]
            value == value.to_i ? value.to_i.to_s : value.to_s
          end
        end

        # One x tick's label, through the slot's formatter when given (the
        # template writes ticks only under x_axis?).
        # @api private
        def x_tick_label(category)
          formatter = x_axis_config.tick_formatter
          formatter ? formatter.call(category).to_s : category.to_s
        end

        # The vertical layout's category labels (the X side), cut with an
        # ellipsis to what fits under the label's own bar, so a long name
        # does not run into its neighbours. The full name stays in the
        # tooltip.
        # @api private
        def band_tick_label(category)
          label = x_tick_label(category)
          limit = band_label_max_chars
          label.length > limit ? "#{label[0, limit - 1]}…" : label
        end

        # Characters a vertical layout's category label keeps: its band's
        # width at CATEGORY_LABEL_CHAR_WIDTH a character, less one for the
        # space between neighbours, and never fewer than two.
        # @api private
        def band_label_max_chars
          [(cartesian.band_width / CATEGORY_LABEL_CHAR_WIDTH).floor - 1, 2].max
        end

        # The horizontal layout's category labels (the Y side), cut to the
        # strip with an ellipsis when the strip is auto-sized and capped.
        # @api private
        def category_tick_label(category)
          label = formatted_category_label(category)
          limit = category_label_max_chars
          limit && label.length > limit ? "#{label[0, limit - 1]}…" : label
        end

        # The reserved left strip (Cartesian::Y_AXIS_WIDTH) fits about
        # eight characters at the 12px tick size. In the horizontal layout
        # the strip grows through the left margin to fit the longest
        # formatted label - estimated by character count, capped at
        # CATEGORY_STRIP_SHARE of the width - so merchant names and titles
        # are not clipped at the SVG edge. An explicit margin left: is the
        # caller's layout and switches the estimate (and the ellipsis) off.
        CATEGORY_LABEL_CHAR_WIDTH = 6.4
        # The widest the auto-sized strip may grow, as a share of the width.
        CATEGORY_STRIP_SHARE = 0.4

        # The axis margin, widened on the left by the category strip allowance when the strip auto-sizes.
        # @api private
        def axis_margin
          base = super
          allowance = category_strip_allowance
          allowance.positive? ? base.merge(left: Cartesian::DEFAULT_MARGIN[:left] + allowance) : base
        end

        # Whether the category strip sizes itself: a horizontal chart with a y axis and no explicit left margin.
        # @api private
        def auto_category_strip?
          horizontal? && y_axis? && !(margin || {}).to_h.symbolize_keys.key?(:left)
        end

        # Pixels the left margin grows by so the strip fits the labels.
        # @api private
        def category_strip_allowance
          return 0 unless auto_category_strip?

          needed = (longest_category_label * CATEGORY_LABEL_CHAR_WIDTH) + y_axis_config.tick_margin.to_f
          [[needed, category_strip_cap].min - Cartesian::Y_AXIS_WIDTH, 0].max.ceil
        end

        # The most pixels the category strip may take, a share of the chart width.
        # @api private
        def category_strip_cap
          (width * CATEGORY_STRIP_SHARE).floor
        end

        # Characters a label may keep before the ellipsis, nil when the
        # strip is not auto-sized.
        # @api private
        def category_label_max_chars
          return nil unless auto_category_strip?

          [((category_strip_cap - y_axis_config.tick_margin.to_f) / CATEGORY_LABEL_CHAR_WIDTH).floor, 2].max
        end

        # The longest formatted category label, in characters (a chart
        # always has rows).
        # @api private
        def longest_category_label
          key = y_axis_config.data_key
          data.map { |row| formatted_category_label(row.to_h[key] || row.to_h[key.to_sym]).length }.max
        end

        # A category through the y axis's tick formatter when one is given,
        # else as text (asked only where the y axis holds the categories).
        # @api private
        def formatted_category_label(category)
          formatter = y_axis_config.tick_formatter
          formatter ? formatter.call(category).to_s : category.to_s
        end

        # One y tick's label, through the slot's formatter when given (the
        # template writes ticks only under y_axis?).
        # @api private
        def y_tick_label(tick)
          formatter = y_axis_config.tick_formatter
          formatter ? formatter.call(tick).to_s : Geometry.js_number(tick.to_f)
        end

        # ChartFamily#svg_label's chart-type lead-in.
        # @api private
        def svg_label_prefix = "Bar chart"

        # The embedded per-index geometry payload the tooltip controller
        # reads.
        # @api private
        def coordinates_json
          cartesian.coordinates.to_json
        end

        # -- live mode ---------------------------------------------------

        # The chart type in the live spec.
        # @api private
        def live_type = :bar

        # The series list serialized into the live spec.
        # @api private
        def live_series
          series_entries.map { |e| { data_key: e.key, stack: e.stack }.compact }
        end

        # The axis config serialized into the live spec.
        # @api private
        def live_axes
          axes = {}
          if horizontal?
            axes[:y] = { data_key: y_axis_config.data_key } if y_axis_config&.data_key
          else
            axes[:x] = { data_key: x_axis_config.data_key } if x_axis_config&.data_key
            axes[:y] = { tick_count: y_axis_config.tick_count } if y_axis_config
          end
          axes
        end

        # The x scale kind the live renderer rebuilds.
        # @api private
        def live_x_scale_type = :band
        # Whether the live frame renders a category axis.
        # @api private
        def live_category_axis? = horizontal? ? y_axis? : x_axis?

        # Bar-specific geometry knobs merged into the frame envelope.
        # @api private
        def live_frame_extras
          {
            "barGap" => bar_gap,
            "barCategoryGap" => bar_category_gap,
            "categoryLabelMaxChars" => category_label_max_chars,
            "categoryLabelBand" => !horizontal?,
            "series" => series_entries.to_h { |e| [e.key, { "radius" => e.radius }] }
          }
        end

        # -- fit mode ----------------------------------------------------

        # The axis that labels the categories: the y axis in the
        # horizontal layout.
        # @api private
        def fit_category_axis
          horizontal? ? y_axis_config : x_axis_config
        end

        # The axis that labels the value ticks: none in the horizontal
        # layout, which hides the numeric axis.
        # @api private
        def fit_value_axis
          horizontal? ? nil : y_axis_config
        end

        # One category's tick text, before the strip's ellipsis (the
        # browser cuts it to the strip it sizes).
        # @api private
        def fit_category_label(category)
          horizontal? ? formatted_category_label(category) : x_tick_label(category)
        end

        # The category strip sizes itself from the width: the browser
        # works it out again from the longest label and the tick margin.
        # @api private
        def fit_category_strip
          return unless auto_category_strip?

          { "chars" => longest_category_label, "tickMargin" => y_axis_config.tick_margin }
        end

        private :cartesian, :bar_slots, :cells, :bar_path, :cell_fill, :active?
        private :fit_category_axis, :fit_value_axis, :fit_category_label, :fit_category_strip
        private :cell_label, :x_tick_label, :category_tick_label, :y_tick_label, :svg_label_prefix, :coordinates_json
        private :band_tick_label, :band_label_max_chars
        private :axis_margin, :auto_category_strip?, :category_strip_allowance, :category_strip_cap
        private :category_label_max_chars, :longest_category_label, :formatted_category_label
        private :live_type, :live_series, :live_axes, :live_x_scale_type, :live_category_axis?, :live_frame_extras
      end
    end
  end
end
