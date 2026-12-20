# frozen_string_literal: true

module Poetry
  module Ui
    # A thin divider line between content regions.
    module Separator
      # A thin divider. Decorative by default (aria-hidden;
      # it separates visually but adds nothing for AT). Set decorative: false
      # for a semantic boundary (role=separator with the orientation), e.g.
      # between toolbar groups.
      #
      # @example Horizontal divider between sections
      #   render Poetry::Ui::Separator::Component.new
      class Component < Poetry::Core::Component
        # Projected into the registry, llms.txt, and the agent surface.
        AGENT_RULES = [
          "A purely visual divider stays decorative (the default): aria-hidden, role absent.",
          "Set decorative: false only when the divide is semantically meaningful (role=separator)."
        ].freeze

        option :orientation, :symbol, default: :horizontal, doc: "The divider's axis."
        option :decorative, :boolean, default: true,
                                      doc: "Whether the divide is purely visual (aria-hidden) or a semantic boundary " \
                                           "(role=separator)."

        validates :orientation, inclusion: { in: %i[horizontal vertical] }

        part "separator", "The divider itself - decorative (aria-hidden) by default, " \
                          "role=separator when decorative: false",
             states: {
               "data-orientation" => { condition: "always - the resolved orientation",
                                       values: %w[horizontal vertical] }
             }

        # The problems a host can meet with it, on its docs page and in its full contract.
        troubleshoot "A vertical separator with a set height sits at the top of its row, not in the middle.",
                     "A vertical separator stretches to its row (`data-vertical:self-stretch`), and a plain " \
                     "`self-center` loses to that. Override it under the same variant: `class: \"h-4 " \
                     "data-vertical:self-center\"`."

        # Renders the separator.
        # @api private
        def call
          content_tag(:div, nil, **root_attributes)
        end

        # The root's attributes: this component's markup over the core default.
        def root_attributes
          attrs = { "data-orientation" => orientation }
          if decorative
            attrs["aria-hidden"] = "true"
          else
            attrs["role"] = "separator"
            # ARIA default orientation is horizontal; only mark the exception.
            attrs["aria-orientation"] = "vertical" if orientation == :vertical
          end
          super(attrs)
        end
      end
    end
  end
end
