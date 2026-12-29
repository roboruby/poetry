# frozen_string_literal: true

module Poetry
  module Ui
    # A streaming-aware chat transcript scroller.
    module MessageScroller
      # A scrollable chat transcript that follows the newest message
      # while streaming, releases when the reader scrolls up, and offers
      # a jump-to-latest button, which says how many messages came below
      # the reader since. Without JavaScript it is a plain
      # scrollable region, fully readable.
      #
      # Opening position: a scroll container always opens at the top, so a
      # transcript opening at the newest message would paint the oldest
      # rows first and jump once the controller runs. For :end and
      # :"last-anchor" the root and the viewport render
      # data-pending-scroll; the viewport's dictionary hides it while the
      # attribute is present (visibility, so layout exists for the scroll)
      # and the controller clears it once the position lands, or at once
      # for an empty transcript. Without JavaScript the hold is lifted
      # (a scripting: none media rule), so the region stays readable.
      #
      # The content element is the Turbo Stream append target (stable
      # dom id "<id>-messages", or content_id:); rows are
      # poetry_message_scroller_item wrappers keyed by message id (dom_id:
      # gives a row its own DOM id for Streams). History prepends keep
      # the reading position; a row rendered with anchor: true becomes the
      # held reading line.
      #
      # @example A chat transcript
      #   render Poetry::Ui::MessageScroller::Component.new(id: "chat") do
      #     # poetry_message_scroller_item rows
      #   end
      class Component < Poetry::Core::Component
        # The closed vocabulary for the default_scroll_position axis.
        SCROLL_POSITIONS = %i[start end last-anchor].freeze

        # Projected into the registry, llms.txt, and the agent surface.
        AGENT_RULES = [
          "Stream by drawing the reply's ROW again with more of its text (a replace or a morph of the row), " \
          "never by appending a node per token.",
          "While a reply is being written, render its row with streaming: true " \
          "(poetry_message_scroller_item(id:, streaming: true)), and render it once more without it when the " \
          "reply ends or is stopped. A row drawn many times without it is read to a screen reader on every " \
          "drawing; with it the transcript says once that a reply is being written and says the reply once, " \
          "whole, when it is finished.",
          "Rows are poetry_message_scroller_item(id: message.id) - the id is how anchoring and Streams find " \
          "them; dom_id: gives the row a DOM id (dom_id(message)) for replace/morph streams.",
          "Append new turns with a Turbo Stream targeting the content element's dom id - content_id:, " \
          "\"<id>-messages\" by default.",
          "History loads PREPEND into the content element - the controller preserves the reading position.",
          "Never nest a second scroll container inside the viewport."
        ].freeze

        use_stimulus do
          on :root do
            controller :message_scroller do
              register
              value :auto_scroll
              value :default_scroll_position
              value :preserve_scroll_on_prepend
              value :track_visibility
            end
          end
          on :viewport do
            controller(:message_scroller) { target :viewport }
          end
          # The log speaks for a reply being written through a
          # controller of its own (see the row's streaming: mark).
          on :content do
            controller(:message_scroller) { target :content }
            controller :reply_announcer do
              register
              value :replying, from: :replying_label
            end
          end
          on :spacer do
            controller(:message_scroller) { target :spacer }
          end
          # The jump affordance: a bare descriptor (element-default click)
          # plus the button target, forwarded into Button kwargs. jump is
          # smooth unless motion is reduced; scroll_to_end is at once.
          on :jump_button do
            controller :message_scroller do
              target :button
              action :jump
            end
          end
        end

        option :id, :string, required: true,
                             doc: "The transcript's stable identifier - the content element renders dom id " \
                                  "\"<id>-messages\" for Turbo Streams to target (content_id: overrides it)."
        option :content_id, :string, default: -> { "#{id}-messages" },
                                     doc: "The content element's dom id - the Turbo Stream append target; " \
                                          "defaults to \"<id>-messages\"."
        option :auto_scroll, :boolean, default: true,
                                       doc: "Follows the newest message while the reader sits at the bottom; " \
                                            "scrolling up releases the follow. Composes with anchor: true " \
                                            "turns - a new anchored turn holds at the reading line while its " \
                                            "reply streams, and following takes over once the reply fills " \
                                            "the viewport."
        option :default_scroll_position, :symbol, default: :end,
                                                  doc: "Where the viewport lands on connect: the newest message " \
                                                       "(:end), the oldest (:start), or the last anchor: true row " \
                                                       "(:\"last-anchor\")."
        option :preserve_scroll_on_prepend, :boolean, default: true,
                                                      doc: "Keeps the reading position stable when history prepends " \
                                                           "into the content element."
        option :track_visibility, :boolean, default: false,
                                            doc: "Opt-in observation of which rows are on screen - emits a " \
                                                 "visibility event as the visible set changes."
        option :jump_button, :boolean, default: true,
                                       doc: "Renders the floating jump-to-latest button (shown once the reader " \
                                            "leaves the bottom). It says how many messages came below the reader " \
                                            "and have not been in sight (\"3 new messages\")."

        validates :default_scroll_position, inclusion: { in: SCROLL_POSITIONS }

        part "message-scroller", "The transcript root the controller drives - runtime " \
                                 "scroll state is mirrored here",
             states: {
               "data-mode" => { condition: "always once connected - the 4-state machine",
                                values: %w[following-bottom free-scrolling
                                           anchored-to-message settling-jump] },
               "data-scrollable" => "overflow exists - carries which edges have room " \
                                    "(start, end, or both as a space-separated pair); end " \
                                    "stays off while following the bottom, which is already " \
                                    "closing the gap",
               "data-new-messages" => "messages came below the reader and have not been in " \
                                      "sight - carries how many",
               "data-autoscrolling" => "a programmatic scroll is settling - the " \
                                       "follow-bottom release is suppressed while set",
               "data-pending-scroll" => "the opening-position hold - rendered for " \
                                        "default_scroll_position :end / :\"last-anchor\", " \
                                        "cleared once the position lands (at once for an " \
                                        "empty transcript)"
             }
        part "message-scroller-viewport", "The native scroll region (role=region, " \
                                          "focusable) - the controller mirrors the same " \
                                          "runtime attributes here",
             states: {
               "data-scrollable" => "overflow exists - the same edge tokens as the root",
               "data-autoscrolling" => "a programmatic scroll is settling - the dictionary hides " \
                                       "the scrollbar by colour while it is set, never by width " \
                                       "(the rows would reflow at every scroll)",
               "data-pending-scroll" => "the opening-position hold (the root's) - the " \
                                        "dictionary hides the viewport while it is set"
             }
        part "message-scroller-content", "The row container and Turbo Stream append target " \
                                         "(stable dom id <id>-messages); role=log announces " \
                                         "additions"
        part "message-scroller-item", "One transcript row (poetry_message_scroller_item) - " \
                                      "the id is how anchoring and Streams find it",
             states: {
               "data-message-id" => "always - the row's message id",
               "data-streaming" => "streaming: true - the row is a reply still being written; it is " \
                                   "rendered aria-live=off, so no drawing of it is read out",
               "data-scroll-anchor" => "anchor: true - the turn the controller holds at " \
                                       "the reading line"
             }
        part "message-scroller-spacer", "Tail spacer faking scroll room below a short " \
                                        "anchored turn - hidden at height 0"

        # The root's attributes: this component's markup over the core default.
        def root_attributes
          super(pending_scroll_attributes)
        end

        # The viewport's attributes: the region, its label, wiring and pending scroll.
        # @api private
        def viewport_attributes
          {
            "class" => css(:viewport), "data-slot" => "message-scroller-viewport",
            "role" => "region", "tabindex" => "0",
            "aria-label" => t("poetry.message_scroller.region")
          }.merge(stimulus_attributes_for(:viewport)).merge(pending_scroll_attributes)
        end

        # The opening-position hold (the class doc) - the server renders it so
        # the first paint never shows the top of the thread.
        def pending_scroll_attributes
          %i[end last-anchor].include?(default_scroll_position) ? { "data-pending-scroll" => "" } : {}
        end

        # What the transcript says when a reply starts being written.
        # @api private
        def replying_label
          t("poetry.message_scroller.replying")
        end

        # The log's attributes with its wiring.
        # @api private
        def content_attributes
          {
            "id" => content_id, "class" => css(:content),
            "data-slot" => "message-scroller-content",
            "role" => "log", "aria-relevant" => "additions"
          }.merge(stimulus_attributes_for(:content))
        end

        # The spacer's attributes, hidden until the controller needs it.
        # @api private
        def spacer_attributes
          { "data-slot" => "message-scroller-spacer", "aria-hidden" => "true", "hidden" => true }
            .merge(stimulus_attributes_for(:spacer))
        end

        # The words the controller writes on the jump button.
        # @api private
        def new_messages_attributes
          { "data-slot" => "message-scroller-new", "class" => css(:new_messages),
            "data-one" => t("poetry.message_scroller.new_messages", count: 1),
            "data-other" => t("poetry.message_scroller.new_messages.other", count: "%{count}") } # rubocop:disable Style/FormatStringToken
        end

        # The jump button's attributes with its wiring.
        # @api private
        def button_attributes
          {
            class: css(:button),
            data: { slot: "message-scroller-button", direction: "end", active: "false" },
            tabindex: "-1"
          }.merge(stimulus_attributes_for(:jump_button))
        end

        private :viewport_attributes, :content_attributes, :spacer_attributes, :button_attributes,
                :new_messages_attributes,
                :pending_scroll_attributes
      end
    end
  end
end
