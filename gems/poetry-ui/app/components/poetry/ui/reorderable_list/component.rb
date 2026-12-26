# frozen_string_literal: true

module Poetry
  module Ui
    # A list a person puts in order, saved by the server one move at a time.
    module ReorderableList
      # A list whose rows a person moves: four buttons on each row (to the
      # top, up, down, to the bottom), each a form that sends a PATCH and
      # works with no JavaScript, and a grip to drag the row by. A move
      # names records, never an index: the field carries `first`, `last`,
      # or JSON `{"before":id}` / `{"after":id}`, the values the
      # positioning gem reads, so the server's whole move is
      # `@record.update!(position: params.expect(:position))`.
      #
      # The server has the last word. While a move waits for its answer the
      # list is busy and takes no other; then the order on the page is the
      # server's (a refresh, a Turbo Stream or a redirect), a refused move
      # puts the row back and says so, and the move is announced from the
      # rows the server rendered.
      #
      # @example
      #   <%= poetry_reorderable_list(label: "Slides") do |list| %>
      #     <% @slides.each do |slide| %>
      #       <% list.with_item(key: slide, url: slide_path(slide), label: slide.title) do %>
      #         <%= slide.title %>
      #       <% end %>
      #     <% end %>
      #   <% end %>
      class Component < Poetry::Core::Component
        # The four moves on every row, in the order the buttons render.
        MOVES = %i[top up down bottom].freeze
        # The announcements the controller fills in ({label}, {other}).
        MESSAGES = %i[before after first last unmoved failed].freeze

        # Projected into the registry, llms.txt, and the agent surface.
        AGENT_RULES = [
          "Give every row key: (the record), url: (where its PATCH goes, the record's own update route) and " \
          "label: (its name in the buttons and in what is announced).",
          "A move names records, never an index: the field (param:, default position) is first, last, or JSON " \
          "{\"before\":id} / {\"after\":id}, the positioning gem's own values, so the controller is " \
          "@record.update!(position: params.expect(:position)).",
          "Answer a move sent by Turbo with a Turbo Stream, which is the answer, or with nothing to draw, " \
          "after which the list asks for a refresh: 204 or a bare 200 for a move made, a bare 422 for one " \
          "refused. A refusal may carry a Turbo Stream too, to say why in an element of your own, and no " \
          "refresh follows it; never answer one with a page. The list's status line is its own " \
          "(poetry.reorderable_list.messages.failed), the same for every refusal. Answer a form sent with no " \
          "JavaScript with a 303 redirect back, and put turbo_refreshes_with method: :morph, scroll: :preserve " \
          "in the layout so a refresh keeps the page.",
          "The four move buttons are the way for a keyboard, a switch and a row that belongs on another page: " \
          "never hide them. On one page of a longer list pass paged: true, so Top and Bottom stay on every row.",
          "reorderable: false renders the same list with no grip and no buttons; the server still refuses a " \
          "move the person may not make."
        ].freeze

        # The with_item content-block requirement, stated statically for
        # static checks.
        SLOT_REQUIRED_CONTENT = { item: "the row's content" }.freeze

        renders_many :items,
                     doc: "One row per call: key: (the record or id a move names, required), url: (where the " \
                          "row's PATCH goes, required unless reorderable: false), label: (the row's name, " \
                          "required), classes:; the content block is the row.",
                     renders: lambda { |key:, label:, url: nil, classes: nil, &block|
                       raise ArgumentError, "ReorderableList with_item requires a content block (the row)" unless block

                       row_defs << Row.new(key: key, label: label, url: url, classes: classes, block: block)
                       nil
                     }

        use_stimulus do
          on :root, if: :reorderable do
            controller :reorderable_list do
              register
              value :messages, from: :messages_json
              action :submit, on: :submit
              action :submit_end, on: "turbo:submit-end"
            end
          end
          on :items, if: :reorderable do
            controller(:reorderable_list) { target :list }
          end
          on :status, if: :reorderable do
            controller(:reorderable_list) { target :status }
          end
          on :grip do
            controller :reorderable_list do
              action :grab, on: :pointerdown
              action :drag, on: :pointermove
              action :drop, on: :pointerup
              action :cancel, on: :pointercancel
            end
          end
        end

        option :label, :string, required: true,
                                doc: "The list's accessible name. Two lists of the same name on one page also take id:."
        option :param, :string, default: "position", doc: "The name of the field a move is sent in."
        option :paged, :boolean, default: false,
                                 doc: "The list is one page of a longer one: Top and Bottom stay on every row, " \
                                      "since they move a row across pages."
        option :reorderable, :boolean, default: true,
                                       doc: "false renders the rows with no grip and no move buttons."

        part "reorderable-list", "The root - the controller rides here; the status line sits beside the list",
             states: {
               "data-busy" => "a move is waiting for the server's answer (aria-busy is its twin); written by " \
                              "the controller, and gone when the server's order is rendered",
               "data-dragging" => "a row is held"
             }
        part "reorderable-list-items", "The ordered list, named by label:, with only the rows in it"
        part "reorderable-list-item", "One row: the grip, the content and the move buttons",
             states: {
               "data-key" => { condition: "always - the id a move names (the key's id for a record)" },
               "data-label" => { condition: "always - the row's name in what is announced" },
               "data-dragging" => "the row is held"
             }
        part "reorderable-list-grip", "What a pointer drags the row by: hidden from assistive technology, " \
                                      "which moves rows with the buttons, and hidden when scripting is off"
        part "reorderable-list-content", "The row's own content"
        part "reorderable-list-form", "The row's form: a PATCH to its url: whose buttons each send one move"
        part "reorderable-list-field", "The hidden field a drag sends its move in, switched off otherwise"
        part "reorderable-list-status", "The line that says a move was refused, empty and hidden otherwise " \
                                        "(the announcement reaches assistive technology)"

        # Consumes the builder block, then checks the list's name and each
        # row's key, name and address.
        # @api private
        def before_render
          content
          raise ArgumentError, "ReorderableList requires label: (the list's accessible name)" if label.blank?

          row_defs.each do |row|
            raise ArgumentError, "ReorderableList with_item requires key: (the record a move names)" if row.token.nil?
            raise ArgumentError, "ReorderableList with_item requires label: (the row's name)" if row.label.blank?
            next unless reorderable && row.url.blank?

            raise ArgumentError, "ReorderableList with_item requires url: (where the row's move is sent)"
          end
        end

        # The rows, in order.
        # @api private
        def row_defs
          @row_defs ||= []
        end

        # The moves a row's buttons send, each with whether it is off: the
        # first row has no Up and the last no Down, and on a whole list the
        # first has no Top and the last no Bottom.
        #
        # @param index [Integer] the row's place
        # @return [Array<Move>]
        # @api private
        def moves_for(index)
          last = row_defs.size - 1
          [
            Move.new(name: :top, value: "first", disabled: index.zero? && !paged),
            Move.new(name: :up, value: (relative(:before, row_defs[index - 1]) unless index.zero?),
                     disabled: index.zero?),
            Move.new(name: :down, value: (relative(:after, row_defs[index + 1]) unless index == last),
                     disabled: index == last),
            Move.new(name: :bottom, value: "last", disabled: index == last && !paged)
          ]
        end

        # A move button's options for the Button it renders.
        #
        # @param row [Row]
        # @param move [Move]
        # @return [Hash]
        # @api private
        def move_options(row, move)
          { type: :submit, variant: :ghost, size: :"icon-sm", disabled: move.disabled,
            label: t("poetry.reorderable_list.#{move.name}", label: row.label),
            name: param, value: move.value, "data-move" => move.name }
        end

        # The icon each move shows.
        #
        # @param move [Move]
        # @return [Symbol]
        # @api private
        def icon_for(move)
          { top: :"chevrons-up", up: :"chevron-up", down: :"chevron-down", bottom: :"chevrons-down" }.fetch(move.name)
        end

        # The root's attributes: its id, the given one or one made from the label.
        # @api private
        def root_attributes
          super({ "id" => list_id })
        end

        # The ordered list's attributes, named by the label.
        # @api private
        def list_attributes
          element_attributes(:items, { "aria-label" => label })
        end

        # A row's attributes: its id from the key, the id a move names, its name, its classes.
        # @api private
        def item_attributes(row)
          element_attributes(:item, {
                               "id" => "reorderable-list-item-#{row.token}", "data-key" => row.move_id,
                               "data-label" => row.label, "class" => [css(:item), row.classes].compact.join(" ")
                             })
        end

        # The grip's attributes, hidden from assistive technology.
        # @api private
        def grip_attributes
          element_attributes(:grip, { "aria-hidden" => "true" })
        end

        # The row's form's attributes, for form_with's html:.
        # @api private
        def form_attributes
          { "data-slot" => "reorderable-list-form", "class" => css(:form) }
        end

        # The hidden field a drag sends its move in, switched off.
        # @api private
        def field_attributes
          element_attributes(:field, { "type" => "hidden", "name" => param, "disabled" => true, "class" => nil })
        end

        # The status line's attributes.
        # @api private
        def status_attributes
          element_attributes(:status, {})
        end

        # The announcements, as the controller reads them.
        # @api private
        def messages_json
          MESSAGES.to_h { |name| [name, t("poetry.reorderable_list.messages.#{name}")] }.to_json
        end

        # One row as declared.
        Row = Data.define(:key, :label, :url, :classes, :block) do
          # The token a row's id is made from (a record's dom_id).
          def token = Poetry::Core::StableId.key_token(key)

          # The id a move names: a record's id, else the key itself.
          def move_id = (key.respond_to?(:id) ? key.id : key).to_s
        end

        # One move button: its name, the value it sends and whether it is off.
        Move = Data.define(:name, :value, :disabled)

        private

        # A move before or after another row, as JSON.
        def relative(side, other) = { side => other.move_id }.to_json

        # The root's id: the one given, else one made from the label, so the
        # list a refresh or a stream renders again is known as the same.
        def list_id = "reorderable-list-#{Digest::SHA256.hexdigest(label.to_s)[0, 12]}"
      end
    end
  end
end
