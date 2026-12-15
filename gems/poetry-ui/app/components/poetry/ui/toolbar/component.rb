# frozen_string_literal: true

module Poetry
  module Ui
    # Single-Tab-stop control strips.
    module Toolbar
      # One Tab stop of grouped controls over a data surface - bulk
      # actions above a table, an editor's control strip. The root wears
      # role=toolbar; the typed slots render real Buttons, Inputs,
      # ToggleGroups and Separators, and arrow keys move between them
      # while Tab leaves the whole strip. A ToggleGroup's items are the
      # strip's own: the arrows walk through them like any other control
      # (moving, never pressing - Space and Enter press), they share the
      # strip's one Tab stop, and the group takes the strip's orientation.
      # An Input inside stays safe to edit: horizontal arrows stay with
      # the text caret until it reaches a boundary. Only the slots render:
      # markup written in the block raises in development and test.
      #
      # label: is required - screen readers announce it on entering the
      # toolbar. Styling is utility-only; restyle via data-slot=toolbar.
      #
      # @example
      #   render Poetry::Ui::Toolbar::Component.new(label: "Bulk actions") do |toolbar|
      #     toolbar.with_button(variant: :outline) { "Archive" }
      #     toolbar.with_separator
      #     toolbar.with_input(name: "q", placeholder: "Filter…")
      #   end
      #
      # @example A toggle group in the strip
      #   render Poetry::Ui::Toolbar::Component.new(label: "Formatting") do |toolbar|
      #     toolbar.with_toggle_group(type: :multiple, label: "Text style") do |group|
      #       group.with_item(value: "bold") { "Bold" }
      #       group.with_item(value: "italic") { "Italic" }
      #     end
      #     toolbar.with_separator
      #     toolbar.with_button(variant: :ghost) { "Link" }
      #   end
      class Component < Poetry::Core::Component
        # The roving-focus controller's identifier path.
        ROVING = %i[poetry core roving_focus].freeze

        # Projected into the registry, llms.txt, and the agent surface.
        AGENT_RULES = [
          "A Toolbar is ONE Tab stop: arrows move between its controls - use it for grouped " \
          "actions over a surface (table bulk actions, editor strips), never as page navigation.",
          "Compose through the typed slots: with_button (a real poetry Button - tag: :a makes it " \
          "a link), with_input (search/filter - the caret keeps its arrow keys), with_toggle_group " \
          "(a ToggleGroup), with_separator (announced as a separator between groups; orientation " \
          "flips automatically). Only the slots render: markup in the block raises in development.",
          "label: is the toolbar's accessible name and is required - screen readers announce it " \
          "on entry.",
          "A toggle group goes in with with_toggle_group: its items join the toolbar's one Tab stop " \
          "and arrow order (arrows move, Space/Enter press) and it takes the toolbar's orientation. " \
          "Give it label: and place it between separators so the seam reads as a group."
        ].freeze

        # The same fact the before_render raise enforces, stated
        # statically: poetry check flags the omission without rendering.
        REQUIRED_SLOTS = {
          button: "at least one control (with_button / with_input / with_toggle_group)"
        }.freeze

        renders_many :items,
                     doc: "The control slots: with_button (a real Button - tag: :a makes it a link), with_input " \
                          "(search/filter), with_toggle_group (a ToggleGroup whose items join the strip's Tab " \
                          "stop and arrows, in the strip's orientation), with_separator (role=separator, its " \
                          "orientation flips automatically; decorative: true keeps a purely visual line, hidden " \
                          "from assistive technology).",
                     types: {
                       button: {
                         renders: ->(**options) { Poetry::Ui::Button::Component.new(**item_options(options)) },
                         as: :button
                       },
                       input: {
                         renders: ->(**options) { Poetry::Ui::Input::Component.new(**item_options(options)) },
                         as: :input
                       },
                       # A toggle group joins the strip: no roving focus of
                       # its own, so the toolbar's arrows reach its items.
                       toggle_group: {
                         renders: lambda { |**options|
                           Poetry::Ui::ToggleGroup::Component.new(**toggle_group_options(options))
                         },
                         as: :toggle_group
                       },
                       # A toolbar's separator is a semantic boundary: it is
                       # announced as a separator, its orientation across the
                       # strip's, so the groups either side of it read as groups.
                       separator: {
                         renders: lambda { |**options|
                           Poetry::Ui::Separator::Component.new(
                             orientation: orientation == :horizontal ? :vertical : :horizontal,
                             decorative: false, class: "self-stretch", **options
                           )
                         },
                         as: :separator
                       }
                     }

        style :orientation, default: :horizontal, variants: %i[horizontal vertical],
                            doc: "The strip's axis; :vertical stacks the controls and flips the arrow keys."

        option :label, :string, required: true, doc: "The toolbar's accessible name. Required."
        option :loop, :boolean, default: true, doc: "Whether arrow navigation wraps at the ends."

        part "toolbar", "The role=toolbar root - one Tab stop; arrow keys rove across the " \
                        "slotted controls (roving-focus, with the caret guard protecting inputs)",
             states: {
               "data-orientation" => { condition: "always - which arrows rove",
                                       values: %w[horizontal vertical] }
             }

        # Raises without controls, and on markup written outside the
        # slots, which the toolbar does not render (a log line where
        # misuse does not raise).
        # @api private
        def before_render
          raise ArgumentError, "Toolbar requires at least one control slot" unless items?
          return if content.blank?

          message = "Toolbar renders its slots only - the markup written in its block is dropped; compose " \
                    "with with_button, with_input, with_toggle_group and with_separator"
          raise ArgumentError, message if strict_passthrough?

          log_misuse(message)
        end

        # Renders the toolbar with its controls.
        # @api private
        def call
          content_tag(:div, safe_join(items), **root_attributes)
        end

        # The root's attributes: this component's markup over the core default.
        def root_attributes
          super(
            {
              "role" => "toolbar", "aria-label" => label, "aria-orientation" => orientation,
              "data-orientation" => orientation
            }.merge(roving_attributes)
          )
        end

        private

        # Every slotted control is a roving collection item; a disabled one
        # is filtered from the collection (the tabs idiom - roving reads
        # data-disabled, the native attribute alone is invisible to it).
        def item_options(options)
          extra = { "data-poetry-collection-item" => "" }
          extra["data-disabled"] = "" if options[:disabled]
          options.merge(extra)
        end

        # A toggle group in the strip takes the strip's orientation and
        # leaves its arrow keys and Tab stop to the toolbar; a caller who
        # asks for either otherwise is refused, not ignored. One who asks
        # for the same under a string key passes it on: ToggleGroup reads
        # either kind of key alike.
        def toggle_group_options(options)
          owned = { orientation: orientation, roving: false }
          owned.each do |key, value|
            given = options.fetch(key) { options.fetch(key.to_s, value) }
            next if given.to_s == value.to_s

            raise ArgumentError, "a toggle group in a toolbar takes #{key}: #{value.inspect} from the toolbar, " \
                                 "not #{given.inspect}"
          end

          options.merge(owned)
        end

        # The roving-focus controller's wiring with its orientation and loop.
        def roving_attributes
          attrs = Poetry::Core::HTML::Attributes.new
          roving = Poetry::Core::Stimulus::Builder.new(ROVING, attrs)
          roving.register_controller
          roving.with_value(:orientation, orientation)
          roving.with_value(:loop, loop)
          roving.with_action(:keydown, on: :keydown)
          attrs.to_attributes
        end
      end
    end
  end
end
