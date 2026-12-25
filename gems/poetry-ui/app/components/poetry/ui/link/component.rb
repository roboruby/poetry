# frozen_string_literal: true

module Poetry
  module Ui
    # A navigation link.
    module Link
      # A themed navigation link - a real <a>. Links navigate; buttons
      # act - reach for Button when the click performs an action.
      # current: true marks the active nav item via aria-current, and
      # external: true opens a new tab with the safe rel pairing.
      # disabled: true keeps the words and withholds the destination:
      # the anchor renders with no href, so a click does nothing and
      # Tab passes it, and it still says it is a link, a disabled one.
      #
      # @example
      #   render Poetry::Ui::Link::Component.new(href: "/docs") { "Documentation" }
      # @example A link switched off for now, with its destination kept in the call
      #   render Poetry::Ui::Link::Component.new(href: "/billing", disabled: true) { "Billing" }
      class Component < Poetry::Core::Component
        # Projected into the registry, llms.txt, and the agent surface.
        AGENT_RULES = [
          "Use poetry_link for navigation - poetry_button for actions (never an <a> styled by hand).",
          "Mark the active nav item with current: true (aria-current), never with a bespoke class.",
          "external: true handles target/rel safely - never hand-write target=_blank.",
          "Switch a link off with disabled: true and keep its href: in the call - never aria-disabled or a " \
          "class over a live href (Tab still reaches that link and Enter still follows it)."
        ].freeze

        style :underline, default: :hover, variants: %i[hover always none],
                          doc: "When the underline appears; :none suits links styled by their container."

        option :href, :string, required: true, doc: "The destination URL."
        option :external, :boolean, default: false,
                                    doc: "Opens in a new tab with rel=\"noopener noreferrer\" - never hand-write " \
                                         "target=_blank."
        option :current, :boolean, default: false, doc: "Marks this link as the current page via aria-current=page."
        option :disabled, :boolean, default: false,
                                    doc: "Switches the link off: no href is written (nor target and rel), so a " \
                                         "click does nothing and Tab passes it, and role=link with " \
                                         "aria-disabled=true says so. href: stays in the call."

        part "link", "The rendered <a> - the whole component; current: marks it aria-current=page, and " \
                     "disabled: renders it with no href, role=link and aria-disabled=true"

        # An empty link would be a focusable, invisible <a> - the visible
        # text is required.
        requires_content "the visible link text"

        # Raises without content.
        # @api private
        def before_render
          ensure_content!
        end

        # Renders the anchor around its content.
        # @api private
        def call
          content_tag(:a, content, **root_attributes)
        end

        # The root's attributes: this component's markup over the core default.
        def root_attributes
          return super(disabled_attributes) if disabled

          attrs = { "href" => href }
          attrs["aria-current"] = "page" if current
          if external
            attrs["target"] = "_blank"
            attrs["rel"] = "noopener noreferrer"
          end
          super(attrs)
        end

        # The disabled look rides the root class list, on a disabled link
        # only: every other link keeps the class string it had.
        # @api private
        def css(element = nil, **options)
          return super unless element.nil?

          classnames(super, (css(:disabled) if disabled))
        end

        private :css

        private

        # A link that goes nowhere: no href, so nothing to follow and
        # nothing for Tab to stop at. An anchor with no href has no role of
        # its own and would be read as plain text, so the role is written.
        def disabled_attributes
          attrs = { "role" => "link", "aria-disabled" => "true" }
          attrs["aria-current"] = "page" if current
          attrs
        end
      end
    end
  end
end
