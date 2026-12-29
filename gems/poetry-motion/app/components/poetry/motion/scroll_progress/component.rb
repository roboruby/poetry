# frozen_string_literal: true

module Poetry
  module Motion
    module ScrollProgress
      # A thin bar that fills as the reader scrolls the page, one long
      # element (target:), or an element that scrolls inside the page
      # (container:). An id that is not on the page leaves it empty, with a
      # warning in the browser's console. It follows exactly, or trails on a spring:. It is
      # decorative feedback on the reader's own scrolling, so it keeps
      # following under reduced motion, without the spring; the server
      # renders it empty. Place it in the layout, or at the top of the
      # element it follows.
      #
      # @example A reading bar for an article
      #   <%= poetry_scroll_progress(target: "article") %>
      #   <article id="article">...</article>
      # @example A bar over a panel that scrolls
      #   <div class="relative">
      #     <%= poetry_scroll_progress(container: "log", position: :inline, class: "absolute top-0", spring: :gentle) %>
      #     <div id="log" class="h-64 overflow-y-auto">...</div>
      #   </div>
      class Component < Poetry::Core::Component
        include Poetry::Motion::Options

        # Where the bar sits.
        POSITIONS = %i[top bottom inline].freeze

        AGENT_RULES = [
          "Use one scroll progress bar per page, for long reading; it is decorative and never the only " \
          "sign of where the reader is.",
          "For an element that scrolls, pass its id as container: and place the bar beside it, not inside: " \
          "position: :inline, with a class that pins it to the element's edge."
        ].freeze

        use_behavior :scroll_value
        use_behavior :spring

        use_stimulus do
          on :root do
            controller :scroll_progress do
              register
              value :target_id, from: :target_id, if: -> { target.present? }
              value :container_id, from: :container_id, if: -> { container.present? }
              value :spring, from: :spring_value, if: -> { spring.present? }
            end
          end
        end

        motion_options spring: nil, animate: false
        option :container, :string, doc: "The id of an element with a scroll of its own; the page when blank."
        option :target, :string, doc: "The id of an element the page scrolls past, such as an article; the page " \
                                      "when blank. The bar is full once the element's end is in view."
        option :position, :symbol, default: :top,
                                   doc: "top or bottom pins the bar to the viewport edge; inline leaves it in place."

        validates :position, inclusion: { in: POSITIONS }

        part "scroll-progress", "The bar; it fills from the start edge",
             states: { "data-position" => { condition: "always - where the bar sits",
                                            values: POSITIONS.map(&:to_s) } },
             vars: { "--scroll-progress" => "how far the reader has scrolled, 0 to 1" }

        def call
          tag.div(**root_attributes)
        end

        def root_attributes
          super("aria-hidden" => "true", "data-position" => position)
        end

        private

        def target_id = target.to_s
        def container_id = container.to_s
      end
    end
  end
end
