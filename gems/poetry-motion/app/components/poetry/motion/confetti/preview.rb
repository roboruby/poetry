# frozen_string_literal: true

module Poetry
  module Motion
    module Confetti
      # Confetti previews: a button that bursts on click, and one that throws
      # its own colors and shapes from its middle.
      class Preview < Poetry::Core::Preview::Base
        def default
          render_component { button }
        end

        def pieces
          render_component(colors: %w[#f97316 #facc15 #fde68a], shapes: %w[star circle], scalar: 1.4,
                           angle: 60, origin: :center, z_index: 60) { button }
        end

        private

        def button
          classes = "rounded-md bg-primary px-4 py-2 text-sm font-medium text-primary-foreground"
          tag.button("Ship it", type: "button", class: classes)
        end
      end
    end
  end
end
