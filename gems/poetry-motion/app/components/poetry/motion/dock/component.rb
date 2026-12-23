# frozen_string_literal: true

module Poetry
  module Motion
    module Dock
      # A row of items, links or buttons, that swell toward a fine pointer,
      # the nearest most - the magnifying launcher. Each direct child is
      # one item. The items keep their size in the layout and scale from
      # the edge the dock sits on, so nothing reflows; with reflow: true
      # they take the room they grow into, so the row widens and the
      # neighbours slide aside while the bar keeps its thickness. The
      # server renders them at rest, and touch and reduced motion leave
      # them there.
      #
      # @example
      #   <%= poetry_dock(label: "Apps") do %>
      #     <% apps.each do |app| %><%= link_to app.icon, app, aria: { label: app.name } %><% end %>
      #   <% end %>
      # @example Items that push their neighbours aside, one of them larger
      #   <%= poetry_dock(label: "Apps", reflow: true, spring: { stiffness: 150, damping: 12, mass: 0.1 }) do %>
      #     <%= link_to icon, root_path, aria: { label: "Home" }, data: { dock_magnification: 2 } %>
      #     <%= poetry_separator(orientation: :vertical) %>
      #     <%= link_to icon, notes_path, aria: { label: "Notes" } %>
      #   <% end %>
      class Component < Poetry::Core::Component
        include Poetry::Motion::Options

        requires_content "the items, each a direct child"

        # The ways a dock can run.
        ORIENTATIONS = %i[horizontal vertical].freeze

        AGENT_RULES = [
          "Each item is a real link or button with an accessible name; the swell is decoration and " \
          "the dock works the same without it.",
          "Leave room around the dock for the swell: items grow past the bar, and with reflow: true the row " \
          "widens too, so center it or give it space at its end.",
          "An item's own size is its class; data-dock-magnification on it sets its own scale (1 holds it " \
          "still). A poetry_separator between groups stays still. Give a poetry_button item " \
          "transition-colors, since its transition-all makes the swell lag."
        ].freeze

        use_behavior :pointer
        use_behavior :spring

        use_stimulus do
          on :root do
            controller :dock, if: :animate do
              register
              value :magnification
              value :distance
              value :spring, from: :spring_value
            end
          end
        end

        motion_options spring: :snappy
        option :label, :string, doc: "The navigation's accessible name."
        option :orientation, :symbol, default: :horizontal, doc: "Which way the dock runs."
        option :magnification, :float, default: 1.5, doc: "The scale of the item right under the pointer."
        option :distance, :integer, default: 120, doc: "How far, in pixels, the swell reaches from the pointer."
        option :reflow, :boolean, default: false,
                                  doc: "Gives each item the room it grows into: the row widens and the neighbours " \
                                       "slide aside. Off, an item scales in place and nothing else moves."

        validates :orientation, inclusion: { in: ORIENTATIONS }

        part "dock", "The row of items; the swell reaches across it",
             states: { "data-orientation" => { condition: "always - which way the dock runs",
                                               values: ORIENTATIONS.map(&:to_s) },
                       "data-reflow" => "reflow: true - the items take the room they grow into",
                       "data-swelling" => "reflow: true, on it and each item while they are held to size" },
             vars: { "--dock-scale" => "on each item: its swell, 1 at rest; what is inside can grow by it" }

        def before_render
          ensure_content!
          ensure_within!(:magnification, 1.0..3.0)
          ensure_within!(:distance, 20..600)
        end

        def call
          tag.nav(content, **root_attributes)
        end

        def root_attributes
          super({ "aria-label" => label.presence, "data-orientation" => orientation,
                  "data-reflow" => ("" if reflow) }.compact)
        end
      end
    end
  end
end
