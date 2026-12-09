# frozen_string_literal: true

module Poetry
  module Ui
    module Progress
      # The Progress preview: mid-flight, complete, a custom max, the status
      # colors, a bar named by the text beside it, an amount not known yet,
      # and a readout in words.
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

        # The amount is not known yet: the segment slides (it stands in the
        # middle under reduced motion, as the screenshots are taken).
        def indeterminate
          render_component(indeterminate: true, label: "Connecting to the server")
        end

        # The readout in words, which the bar also announces.
        def value_text
          render_component(value: 3, max: 8, label: "Uploading files", value_text: "3 of 8 files")
        end
      end
    end
  end
end
