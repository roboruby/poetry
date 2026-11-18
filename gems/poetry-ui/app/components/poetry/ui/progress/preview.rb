# frozen_string_literal: true

module Poetry
  module Ui
    module Progress
      # The Progress preview: mid-flight, complete, a custom max, the status
      # colors, and a bar named by the text beside it.
      class Preview < Poetry::Core::Preview::Base
        def default
          render_component(value: 60, label: "Uploading photos")
        end

        def complete
          render_component(value: 100, label: "Backup")
        end

        def custom_max_without_value
          render_component(value: 3, max: 8, label: "Steps completed", show_value: false)
        end

        def status
          render_component(value: 48, label: "Behind schedule", variant: :warning)
        end

        def without_label
          render_component(value: 86, label: "Aurora Design System progress", show_label: false, variant: :success)
        end
      end
    end
  end
end
