# frozen_string_literal: true

module Poetry
  module Ui
    # Vertically stacked expand/collapse sections.
    module Accordion
      # An expand/collapse list of sections keyed by value. type: :single
      # (the default) keeps one section open at a time; type: :multiple
      # allows several. Pass open: to server-render the expanded sections.
      #
      # Triggers are real buttons inside headings, so every section stays
      # reachable by Tab; arrow keys also move focus between triggers.
      # Panels are labelled regions. A single non-collapsible accordion
      # marks the locked-open trigger disabled to assistive tech.
      #
      # @example Single-open accordion with the first item expanded
      #   render Poetry::Ui::Accordion::Component.new(open: %w[a]) do |accordion|
      #     accordion.with_item(value: "a", title: "First") { "First panel" }
      #     accordion.with_item(value: "b", title: "Second") { "Second panel" }
      #   end
      class Component < Poetry::Core::Component
        # The closed vocabulary for the type axis.
        TYPES = %i[single multiple].freeze
        # The closed vocabulary for the heading_level axis.
        HEADINGS = %i[h2 h3 h4 h5 h6].freeze

        # Projected into the registry, llms.txt, and the agent surface.
        AGENT_RULES = [
          "Items via with_item(value:, title:) { panel content } - value is the open-state key.",
          "type: :single (default) opens one at a time; pass collapsible: true to allow closing it.",
          "Server-render the open item(s) via open: %w[value] - never toggle data-open/data-closed by hand.",
          "heading_level: fits the page outline (h3 default) - the trigger button lives inside it.",
          "The chevron is built in - never add another indicator icon to the trigger.",
          "disabled: true on with_item locks that item (native disabled on the trigger; roving focus skips it)."
        ].freeze

        # Slots the component cannot render without; static checks read this without rendering.
        REQUIRED_SLOTS = { item: "at least one item" }.freeze

        renders_many :items,
                     doc: "The accordion sections. Each takes value: (its open-state key), title:, and a block of " \
                          "panel content; disabled: true locks the section closed.",
                     renders: lambda { |value:, title:, disabled: false, **options, &block|
                       open_item = open.include?(value.to_s)
                       item_id = "#{instance_id}-#{value}"
                       item_attrs = { class: css(:item, class: options.delete(:class)),
                                      "data-slot" => "accordion-item", "data-value" => value,
                                      (open_item ? "data-open" : "data-closed") => "", **options }
                       item_attrs["data-disabled"] = "" if disabled
                       content_tag(:div, **item_attrs) do
                         safe_join([accordion_header(item_id, title, open_item, disabled: disabled),
                                    accordion_panel(item_id, open_item, &block)])
                       end
                     }

        use_stimulus do
          on :root do
            controller :accordion do
              register
              value :type
              value :collapsible
            end
            behavior :roving_focus, orientation: "vertical", manage_tabindex: false
          end
          on :trigger do
            controller(:accordion) { action :toggle, on: :click }
          end
        end

        option :type, :symbol, default: :single,
                               doc: "Whether one section (:single) or several (:multiple) may be open at once."
        option :collapsible, :boolean, default: false,
                                       doc: "With type: :single, allows the open section to be closed again."
        option :open, :list, default: -> { [] }, doc: "Value keys of the sections rendered expanded on load."
        option :heading_level, :symbol, default: :h3,
                                        doc: "The heading element wrapping each trigger; pick it to fit the page " \
                                             "outline."

        validates :type, inclusion: { in: TYPES }
        validates :heading_level, inclusion: { in: HEADINGS }

        part "accordion", "The list root - both controllers (the open-set machine and roving " \
                          "focus) ride here",
             states: {
               "data-orientation" => { condition: "always vertical - the only axis the accordion ships",
                                       values: %w[vertical] }
             }
        part "accordion-item", "One value-keyed section wrapping its header and panel",
             states: {
               "data-open" => "the item is expanded (server-rendered from open:; the controller " \
                              "flips the pair at runtime)",
               "data-closed" => "the item is collapsed",
               "data-value" => "the item's open-state key (always present)",
               "data-disabled" => "with_item(disabled: true) - the item is locked (styling hook; " \
                                  "the trigger carries the native disabled attribute)"
             }
        part "accordion-header", "The heading element (heading_level:, h3 default) hosting the trigger button"
        part "accordion-trigger", "The toggle button inside the header - the chevron rotation rides " \
                                  "aria-expanded, not a data attribute",
             states: {
               "data-panel-open" => "its panel is open (controller-written; " \
                                    "absent while closed)",
               "data-disabled" => "with_item(disabled: true) - stamped beside the native disabled " \
                                  "attribute; roving focus filters it out at query time"
             }
        part "accordion-trigger-icon", "The chevron svg inside the trigger (aria-hidden) - rotates with the item"
        part "accordion-content", "The role=region panel - the presence animation and the measured " \
                                  "height var ride here",
             states: {
               "data-open" => "panel is open or entering",
               "data-closed" => "panel is closed or animating out (hidden lands after the exit finishes)"
             },
             vars: {
               "--accordion-panel-height" => "the measured content height (controller-written) that " \
                                             "feeds the accordion-down/up keyframes"
             }

        # The problems a host can meet with it, on its docs page and in its full contract.
        troubleshoot "The open section will not close when its trigger is clicked.",
                     "With `type: :single`, the default, one section always stays open. Pass `collapsible: true` " \
                     "to let the open one close."

        # Enforces the required item slot.
        # @api private
        def before_render
          raise ArgumentError, "Accordion requires at least one with_item" unless items?
        end

        # The root's attributes: this component's markup over the core default.
        def root_attributes
          super({ "data-orientation" => "vertical" })
        end

        private

        # The server-stable id every item id derives from.
        def instance_id
          @instance_id ||= poetry_instance_id("poetry-accordion")
        end

        # One item's header: the trigger button with its chevron, wired to the controller.
        def accordion_header(item_id, title, open_item, disabled: false)
          trigger_attrs = {
            type: "button", id: "#{item_id}-trigger", class: css(:trigger),
            # No state attribute on the trigger: the controller reflects only
            # aria-expanded here (the open/closed pair lives on the item and
            # panel) - aria-expanded IS the trigger's styling hook.
            "data-slot" => "accordion-trigger",
            "data-poetry-collection-item" => "",
            "aria-expanded" => open_item.to_s, "aria-controls" => "#{item_id}-panel"
          }.merge(stimulus_attributes_for(:trigger))
          trigger_attrs["aria-disabled"] = "true" if open_item && type == :single && !collapsible
          # Native disabled owns interaction and focus; data-disabled is the
          # roving-focus query filter (a natively disabled button already
          # drops from the tab order on its own).
          if disabled
            trigger_attrs[:disabled] = true
            trigger_attrs["data-disabled"] = ""
          end

          content_tag(heading_level, class: css(:header), "data-slot" => "accordion-header") do
            content_tag(:button, trigger_attrs) do
              safe_join([title, chevron])
            end
          end
        end

        # One item's panel region, hidden when closed, labelled by its trigger.
        def accordion_panel(item_id, open_item, &)
          attrs = {
            id: "#{item_id}-panel", role: "region", class: css(:content),
            "data-slot" => "accordion-content", (open_item ? "data-open" : "data-closed") => "",
            "aria-labelledby" => "#{item_id}-trigger"
          }
          attrs[:hidden] = true unless open_item
          content_tag(:div, attrs) do
            content_tag(:div, capture(&), class: css(:inner))
          end
        end

        # The trigger's chevron icon.
        def chevron
          render(Icon::Component.new(name: :"chevron-down", class: css(:indicator),
                                     data: { slot: "accordion-trigger-icon" }))
        end
      end
    end
  end
end
