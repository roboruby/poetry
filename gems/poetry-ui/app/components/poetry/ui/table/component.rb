# frozen_string_literal: true

module Poetry
  module Ui
    # Semantic data tables composed from part helpers.
    module Table
      # A semantic <table> wrapped in a horizontally scrolling container.
      # Compose the sections with the part helpers (poetry_table_header /
      # _body / _row / _head / _cell / _footer / _caption), which render
      # real thead/tbody/tr/th/td elements carrying the family's styling.
      # Static and JS-free by itself - DataTable adds sorting, filtering,
      # and selection on top.
      #
      # sticky_header: true pins the <thead> while the container scrolls.
      # It only takes effect once container_class: caps the height (e.g.
      # "max-h-96"), and it requires scroll_label: - the container becomes
      # a focusable scroll region, which needs an accessible name.
      #
      # resizable: true lets a person size the columns. A header cell that
      # holds poetry_table_resizer gets a handle at its end edge: dragging
      # it, or the arrow keys on it, widens or narrows that column, and the
      # table grows or shrinks with it and scrolls sideways in its
      # container; the next column keeps its width. Home and End go to the
      # column's narrowest and widest (min_size: and max_size:, in pixels),
      # and Enter or a double click puts back the width the page gave it.
      # Widths live in the browser: each change sends poetry:table:resize
      # with the widths, for a host that keeps them. Once a column is sized
      # the table is laid out with fixed columns, and a cell cuts text
      # that no longer fits.
      #
      # @example
      #   render Poetry::Ui::Table::Component.new do
      #     safe_join([
      #       poetry_table_header { poetry_table_row { poetry_table_head { "Invoice" } } },
      #       poetry_table_body { poetry_table_row { poetry_table_cell { "INV001" } } }
      #     ])
      #   end
      #
      # @example Columns a person sizes
      #   <%= poetry_table(resizable: true) do %>
      #     <%= poetry_table_header do %>
      #       <%= poetry_table_row do %>
      #         <%= poetry_table_head { safe_join(["Invoice", poetry_table_resizer(label: "Invoice")]) } %>
      #         <%= poetry_table_head { safe_join(["Total", poetry_table_resizer(label: "Total", min_size: 96)]) } %>
      #       <% end %>
      #     <% end %>
      #   <% end %>
      class Component < Poetry::Core::Component
        # Projected into the registry, llms.txt, and the agent surface.
        AGENT_RULES = [
          "Compose the table with the part helpers (poetry_table_header/_body/_row/_head/_cell) - " \
          "they carry the data-slot + classes onto real thead/tbody/tr/th/td.",
          "A column header is poetry_table_head (a <th>); a data cell is poetry_table_cell (a <td>).",
          "Mark a selected row with data-selected on poetry_table_row - never a bespoke highlight class.",
          "sticky_header: true pins the thead while the container scrolls - it only scrolls once " \
          "container_class: caps the height (\"max-h-96\"); without a cap nothing sticks.",
          "sticky_header requires scroll_label: - the container becomes a focusable scroll region " \
          "(tabindex=0 + role=region) and a keyboard-reachable region needs a name (the ScrollArea rule).",
          "Columns a person sizes take resizable: true on the table and poetry_table_resizer(label:) inside " \
          "each head of the FIRST header row that can be sized - never a drag handle of your own: the helper " \
          "writes a focusable separator with the keys, and the bounds from min_size: and max_size: (pixels).",
          "Widths are the page's alone. To keep them, give each resizer a column: name and listen for " \
          "poetry:table:resize ({ column, width, widths }); widths holds every named column's width."
        ].freeze

        # The narrowest and the widest a column goes, in pixels, when its
        # resizer names no bound of its own. The controller holds the same
        # two numbers.
        DEFAULT_MIN_SIZE = 48
        # (see DEFAULT_MIN_SIZE)
        DEFAULT_MAX_SIZE = 800

        option :sticky_header, :boolean, default: false,
                                         doc: "Pins the <thead> while the container scrolls; needs a height cap " \
                                              "(container_class:) to take effect, and requires scroll_label:."
        option :container_class, :string,
               doc: "Extra classes for the scroll container - e.g. \"max-h-96\" to cap its height."
        option :scroll_label, :string,
               doc: "The scroll region's accessible name, required with sticky_header: a scrollable region a " \
                    "keyboard can't reach fails WCAG (axe scrollable-region-focusable), and a focusable region needs " \
                    "a name."
        option :resizable, :boolean, default: false,
                                     doc: "Lets a person size the columns whose heads hold poetry_table_resizer: a " \
                                          "drag of the handle or the arrow keys on it. The column takes the width " \
                                          "and the table scrolls sideways; once a column is sized the columns are " \
                                          "fixed and a cell cuts text that no longer fits. Widths are not stored: " \
                                          "poetry:table:resize carries them."

        # The column handles are resizable-gated: a table that is not sized
        # wires nothing.
        use_stimulus do
          on :root, if: :resizable do
            controller :table_resize do
              register
              value :text, from: :resizer_value_text
              # A morph would take the widths away with the style attributes
              # the server never rendered: the root keeps them, and has each
              # handle say its width again afterwards.
              action :keep, on: :"turbo:before-morph-attribute"
              action :refresh, on: :"turbo:morph-element"
            end
          end
          on :resizer do
            controller :table_resize do
              action :drag_start, on: :pointerdown
              action :drag_move, on: :pointermove
              action :drag_end, on: %i[pointerup pointercancel]
              action :keydown, on: :keydown
              action :reset, on: :dblclick
            end
          end
        end

        part "table", "The semantic <table> element itself - the root the part helpers compose into"
        part "table-caption", "The <caption> (poetry_table_caption) - the table's accessible purpose"
        part "table-header", "The <thead> (poetry_table_header) holding the column-header row"
        part "table-body", "The <tbody> (poetry_table_body) holding the data rows"
        part "table-footer", "The <tfoot> (poetry_table_footer) - totals/summary rows"
        part "table-row", "A <tr> (poetry_table_row) in any section",
             states: {
               "data-selected" => "the row is marked selected (presence attribute, no value) - " \
                                  "the theme tints it"
             }
        part "table-head", "A column header <th> (poetry_table_head)"
        part "table-cell", "A data <td> (poetry_table_cell)"
        part "table-resizer", "A column's handle (poetry_table_resizer, in a table with resizable: true): a " \
                              "focusable role=separator at the end edge of its header cell, named \"Resize\" " \
                              "and its column. aria-valuenow is the column's width in pixels and " \
                              "aria-valuetext the same in words, both written by the controller (the server " \
                              "renders the floor until it has read the column); aria-valuemin and " \
                              "aria-valuemax are the bounds, or the width itself while the column is " \
                              "drawn outside them",
             states: {
               "data-resizing" => "the handle is held by a pointer (from the press to the release)",
               "data-column" => { condition: "the handle names its column (column:) - the name the resize " \
                                             "event calls it by" },
               "data-min-size" => { condition: "min_size: is given - the narrowest the column goes, in " \
                                               "pixels (48 without it)" },
               "data-max-size" => { condition: "max_size: is given - the widest the column goes, in " \
                                               "pixels (800 without it)" }
             }

        # No content = an empty <table> in a scroll container.
        requires_content "the table sections (poetry_table_* helpers)"

        # The problems a host can meet with it, on its docs page and in its full contract.
        troubleshoot "A table in a narrow column scrolls sideways instead of wrapping its text.",
                     "Cells keep their text on one line (`whitespace-nowrap`), which suits prices, dates and " \
                     "buttons. Give the cells that hold prose `class: \"whitespace-normal\"`, and fold a " \
                     "secondary fact into a note under the main one rather than adding a column."
        troubleshoot "A column's handle is drawn and takes focus, but dragging it or pressing an arrow key " \
                     "does nothing.",
                     "The handles are run by the table: pass `resizable: true` to `poetry_table` (or to " \
                     "`poetry_data_table`, or to the column). Without it the table carries no controller."

        # A column handle's attributes: a focusable separator named after its
        # column, with the bounds it holds the column to and the wiring that
        # drags and steps it. The helper (poetry_table_resizer) and the Data
        # Table both render through this.
        #
        # @param label [String] the column's name, which the handle is named after ("Resize Name")
        # @param column [String, Symbol, nil] the name the resize event calls the column by
        # @param min_size [Numeric, nil] the narrowest the column goes, in pixels
        # @param max_size [Numeric, nil] the widest the column goes, in pixels
        # @return [Hash] the handle's attributes, flat
        # @raise [ArgumentError] without a label, for a bound that is no positive number, or a floor above its ceiling
        # @api private
        def self.resizer_attributes(label:, column: nil, min_size: nil, max_size: nil)
          raise ArgumentError, "Table resizer requires label: (the column it sizes names the handle)" if label.blank?

          floor = resizer_bound(:min_size, min_size) || DEFAULT_MIN_SIZE
          ceiling = resizer_bound(:max_size, max_size) || DEFAULT_MAX_SIZE
          if floor > ceiling
            raise ArgumentError, "Table resizer #{label.inspect}: min_size: #{floor} is above max_size: #{ceiling}"
          end

          attrs = {
            "role" => "separator", "tabindex" => "0", "aria-orientation" => "vertical",
            "aria-label" => I18n.t("poetry.table.resize", column: label),
            # The floor stands in for the width until the controller has read the column.
            "aria-valuenow" => floor, "aria-valuemin" => floor, "aria-valuemax" => ceiling,
            "data-slot" => "table-resizer", "class" => Style.css(:resizer),
            "data-action" => resizer_actions
          }
          attrs["data-column"] = column.to_s if column.present?
          attrs["data-min-size"] = floor if min_size
          attrs["data-max-size"] = ceiling if max_size
          attrs
        end

        # A bound as given: nil when none is, else a positive number of
        # pixels.
        #
        # @param name [Symbol] the option, for the message
        # @param value [Numeric, nil]
        # @return [Numeric, nil]
        # @raise [ArgumentError] for anything but a positive number
        # @api private
        def self.resizer_bound(name, value)
          return value if value.nil? || (value.is_a?(Numeric) && value.positive?)

          raise ArgumentError, "Table resizer #{name}: takes a positive number of pixels, got #{value.inspect}"
        end

        # The handle's wiring, as one data-action string: the declared
        # resizer actions, in the order declared.
        #
        # @return [String]
        # @api private
        def self.resizer_actions
          [
            stimulus_action(:drag_start, on: :pointerdown), stimulus_action(:drag_move, on: :pointermove),
            stimulus_action(:drag_end, on: %i[pointerup pointercancel]),
            stimulus_action(:keydown, on: :keydown), stimulus_action(:reset, on: :dblclick)
          ].join(" ")
        end

        private_class_method :resizer_bound, :resizer_actions

        # Raises without content, or with a sticky header and no scroll label.
        # @api private
        def before_render
          ensure_content!
          return unless sticky_header && scroll_label.blank?

          raise ArgumentError,
                "Table sticky_header: requires scroll_label: (the scroll region's accessible name)"
        end

        # The sized look rides the root class list, on a table that is sized
        # only: every other table keeps the class string it had.
        # @api private
        def css(element = nil, **options)
          return super unless element.nil?

          classnames(super, (css(:resizable) if resizable))
        end

        # What a handle says of its column's width, with %{width} left for
        # the controller to fill.
        # @api private
        def resizer_value_text = t("poetry.table.resizer_value")

        # The scroll container's attributes, a labelled region when the header is sticky.
        # @api private
        def container_attributes
          extra = [(css(:container_sticky) if sticky_header), container_class].compact.join(" ")
          attrs = { "data-slot" => "table-container", "class" => css(:container, class: extra.presence) }
          attrs.merge!("tabindex" => "0", "role" => "region", "aria-label" => scroll_label) if sticky_header
          attrs
        end

        private :css, :resizer_value_text, :container_attributes
      end
    end
  end
end
