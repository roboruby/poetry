# frozen_string_literal: true

module Poetry
  module Ui
    # Content surface cards.
    module Card
      # A content surface composed from slots: a header (media above
      # the title, the title, description, and a trailing corner
      # action), the body content block, and a footer row. The header
      # grid gains its trailing column automatically when an action is
      # present, and the title renders as a real heading (h3 by default -
      # set title_tag: to fit the page outline).
      #
      # @example
      #   render Poetry::Ui::Card::Component.new do |card|
      #     card.with_title { "Team" }
      #     card.with_description { "Invite and manage members." }
      #     "Body content"
      #   end
      class Component < Poetry::Core::Component
        # Projected into the registry, llms.txt, and the agent surface.
        AGENT_RULES = [
          "Compose with the slots (media/title/description/action/footer) - never rebuild the header grid by hand.",
          "A visual that heads the card above its title (an avatar, a logo, a row of initials) goes in " \
          "with_media, inside the header - not in the body under the title.",
          "The card body is the content block; use CardAction for the header-corner control.",
          "The title renders as a real heading (h3 default) - set title_tag: to fit the page outline."
        ].freeze

        renders_one :media,
                    doc: "A visual above the title, inside the header (an avatar, an icon, a logo, a row of " \
                         "them): the header's first row, across its full width. With an action, the action " \
                         "moves down to sit beside the title."
        renders_one :title, doc: "The heading line, rendered as a real heading element (title_tag:)."
        renders_one :description, doc: "Muted one-liner under the title."
        renders_one :action, doc: "The header's trailing corner control (a button, menu, or link)."
        renders_one :footer,
                    doc: "The bottom row (actions/meta). class: merges into the footer div (a border-t divider is " \
                         "the canonical use); every other option (id:, data:, ...) rides onto the footer div " \
                         "verbatim.",
                    renders: lambda { |**options, &block|
                      @footer_options = options
                      @footer_block = block
                      nil
                    }

        option :title_tag, :symbol, default: :h3,
                                    doc: "The heading element for the title - pick it to fit the page outline."

        option :content_class, :string,
               doc: "Extra classes merged into the body cell (caller classes win). A chat-in-a-card layout passes " \
                    "min-h-0 flex-1 p-0 so the transcript can flex and scroll."

        option :header_class, :string,
               doc: "Extra classes merged into the header row - border-b rules the title off from the body."

        validates :title_tag, inclusion: { in: %i[h1 h2 h3 h4 h5 h6] }

        part "card", "Root container - the vertical flex stack"
        part "card-header", "The title row grid - gains a trailing auto column when " \
                            "card-action is present; card-media, when given, is its first row"
        part "card-media", "The visual above the title (with_media) - the header's first row, " \
                           "spanning its columns"
        part "card-title", "The heading (title_tag, h3 by default)"
        part "card-description", "Muted one-liner under the title"
        part "card-action", "The header's trailing corner control"
        part "card-content", "The body - renders when the content block gives content (a header-and-footer " \
                             "card has no empty body cell)"
        part "card-footer", "The bottom row (actions/meta)"

        # The caller's footer block, captured by with_footer.
        attr_reader :footer_block

        # The footer's attributes, the caller's class merged into the footer classes.
        # @api private
        def footer_attributes
          options = @footer_options.dup
          { "data-slot" => "card-footer",
            class: css(:footer, class: options.delete(:class)) }.merge(options)
        end

        # Whether any header slot is set.
        # @api private
        def header?
          media? || title? || description? || action?
        end

        # The action's classes: below the media row when there is one,
        # beside the title as without it.
        # @api private
        def action_classes
          media? ? css(:action, class: css(:action_below_media)) : css(:action)
        end

        private :footer_attributes, :header?, :action_classes
        private :footer_block
      end
    end
  end
end
