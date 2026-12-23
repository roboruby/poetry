# frozen_string_literal: true

module Poetry
  module Motion
    module ScrollProgress
      # Scroll progress previews: an inline bar, empty as the server renders
      # it, and one that trails a panel's own scroll on a spring.
      class Preview < Poetry::Core::Preview::Base
        def default
          render_component(position: :inline)
        end

        def container
          render_component(container: "scroll-progress-panel", spring: :gentle, position: :inline)
        end
      end
    end
  end
end
