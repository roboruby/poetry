# frozen_string_literal: true

module Poetry
  module Charts
    # Room at the plot's two ends for the x axis's end labels. The line and
    # area charts place their first and last categories on the plot's
    # edges, and each label is centred on its category, so half of an end
    # label hangs past the plot. Within the chart's default margin that
    # half is cut off at the chart's edge. A side the caller left out of
    # margin: grows until half the label fits; a side the caller set is
    # theirs. A value axis on the left already leaves its strip there.
    #
    # The widths are estimated from the label's length, as the horizontal
    # bar chart sizes its category strip. A live chart can bring any
    # category to an end (a window, a zoom), so it reckons with its
    # longest label on both sides.
    #
    # Include it after Poetry::Charts::Live: it widens Live's axis_margin,
    # so the server geometry and the client recompute read one margin.
    module EdgeTickRoom
      # User units a tick label character is reckoned at: three quarters
      # of the 12-unit tick size, generous, so a wide label (W8, Mar)
      # still fits; guessing high only narrows the plot by a few units.
      EDGE_LABEL_CHAR_WIDTH = 9.0

      private

      # The caller's margin, each end the caller left out widened to hold
      # half its end label.
      # @api private
      def axis_margin
        base = super
        return base unless x_axis? && data.any?

        given = (margin || {}).to_h.symbolize_keys
        first, last = edge_label_halves
        room = base.dup
        room[:left] = edge_room(first - (y_axis? ? Cartesian::Y_AXIS_WIDTH : 0), :left) unless given.key?(:left)
        room[:right] = edge_room(last, :right) unless given.key?(:right)
        room.compact
      end

      # Half the estimated width of the label at each end, [first, last];
      # a live chart's longest label on both.
      # @api private
      def edge_label_halves
        key = x_axis_config.data_key
        labels = data.map { |row| x_tick_label(row.to_h.transform_keys(&:to_s)[key]) }
        halves = labels.map { |label| label.length * EDGE_LABEL_CHAR_WIDTH / 2.0 }
        live? ? [halves.max] * 2 : [halves.first, halves.last]
      end

      # The margin a side needs to hold `overhang` user units, never less
      # than the default; nil leaves the side at the default.
      # @api private
      def edge_room(overhang, side)
        default = Cartesian::DEFAULT_MARGIN[side]
        overhang > default ? overhang.ceil : nil
      end
    end
  end
end
