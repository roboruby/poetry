# frozen_string_literal: true

module Poetry
  module Ui
    module Toolbar
      # The Toolbar preview: a formatting strip, the table bulk-action
      # row with a filter input, the vertical orientation, and toggle
      # groups in the strip in both orientations.
      class Preview < Poetry::Core::Preview::Base
        def default
          render_component(label: "Text formatting") do |toolbar|
            toolbar.with_button(variant: :ghost, size: :sm) { "Bold" }
            toolbar.with_button(variant: :ghost, size: :sm) { "Italic" }
            toolbar.with_separator
            toolbar.with_button(variant: :ghost, size: :sm) { "Link" }
          end
        end

        # The table bulk-action strip: actions, a seam, then the filter
        # input - the roving caret guard keeps the input's arrow keys.
        def bulk_actions_with_filter
          render_component(label: "Invoice actions") do |toolbar|
            toolbar.with_button(variant: :outline, size: :sm) { "Export" }
            toolbar.with_button(variant: :outline, size: :sm, disabled: true) { "Archive" }
            toolbar.with_separator
            toolbar.with_input(type: "search", placeholder: "Filter invoices…",
                               "aria-label": "Filter invoices")
          end
        end

        def vertical
          render_component(label: "Canvas tools", orientation: :vertical) do |toolbar|
            toolbar.with_button(variant: :ghost, size: :sm) { "Select" }
            toolbar.with_button(variant: :ghost, size: :sm) { "Draw" }
            toolbar.with_separator
            toolbar.with_button(variant: :ghost, size: :sm) { "Erase" }
          end
        end

        # Toggle groups in the strip: their items are the toolbar's own
        # stops along its arrows, a multiple group for the marks and a
        # single one for the alignment.
        def with_toggle_groups
          render_component(label: "Text formatting") do |toolbar|
            toolbar.with_button(variant: :ghost, size: :sm) { "Undo" }
            toolbar.with_separator
            toolbar.with_toggle_group(type: :multiple, values: %w[bold], label: "Text style", size: :sm) do |group|
              group.with_item(value: "bold") { "Bold" }
              group.with_item(value: "italic") { "Italic" }
              group.with_item(value: "underline") { "Underline" }
            end
            toolbar.with_separator
            toolbar.with_toggle_group(value: "left", label: "Alignment", size: :sm) do |group|
              group.with_item(value: "left") { "Left" }
              group.with_item(value: "center") { "Center" }
              group.with_item(value: "right") { "Right" }
            end
          end
        end

        # A vertical strip stacks its toggle group too: the group takes
        # the toolbar's orientation.
        def vertical_with_toggle_group
          render_component(label: "Canvas tools", orientation: :vertical) do |toolbar|
            toolbar.with_toggle_group(value: "select", label: "Tool", size: :sm) do |group|
              group.with_item(value: "select") { "Select" }
              group.with_item(value: "draw") { "Draw" }
            end
            toolbar.with_separator
            toolbar.with_button(variant: :ghost, size: :sm) { "Erase" }
          end
        end
      end
    end
  end
end
