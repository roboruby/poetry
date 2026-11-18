# frozen_string_literal: true

module Poetry
  module Ui
    module Sparkline
      # The Sparkline preview: a named trend, one with its area tinted,
      # the status colors, and a series that never moves.
      class Preview < Poetry::Core::Preview::Base
        def default
          render_component(values: [12, 14, 13, 18, 17, 21, 24], label: "Velocity over seven sprints",
                           class: "h-10 w-48")
        end

        def area
          render_component(values: [4, 6, 5, 9, 8, 12], label: "Sign-ups over six weeks", area: true,
                           class: "h-10 w-48")
        end

        def status
          render_component(values: [10, 9, 9, 7, 8, 5], label: "Overdue items over six weeks",
                           variant: :success, area: true, class: "h-10 w-48")
        end

        def level
          render_component(values: [3, 3, 3, 3], label: "Open incidents over four weeks", variant: :info,
                           class: "h-10 w-48")
        end
      end
    end
  end
end
