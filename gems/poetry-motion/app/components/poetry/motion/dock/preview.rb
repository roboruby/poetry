# frozen_string_literal: true

module Poetry
  module Motion
    module Dock
      # Dock previews: five launcher items, and a dock whose items push each other aside.
      class Preview < Poetry::Core::Preview::Base
        def default
          render_component(label: "Apps") { apps(%w[Mail Notes Music Photos Maps]) }
        end

        def reflow
          render_component(label: "Apps", reflow: true, magnification: 2.0, distance: 150,
                           spring: { stiffness: 150, damping: 12, mass: 0.1 }) do
            apps(%w[Mail Notes Music Photos Maps])
          end
        end

        private

        def apps(names)
          safe_join(names.map do |app|
            tag.a(app[0], href: "#", "aria-label" => app,
                          class: "flex size-10 items-center justify-center rounded-xl bg-muted font-semibold")
          end)
        end
      end
    end
  end
end
