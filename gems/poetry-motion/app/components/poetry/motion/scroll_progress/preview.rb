# frozen_string_literal: true

module Poetry
  module Motion
    module ScrollProgress
      # Scroll progress previews: an inline bar, empty as the server renders
      # it, and one that trails the scroll of the panel below it on a spring.
      class Preview < Poetry::Core::Preview::Base
        def default
          render_component(position: :inline)
        end

        def container
          render_with_template(template: "poetry/motion/scroll_progress/container_preview")
        end
      end
    end
  end
end
