# frozen_string_literal: true

module Poetry
  module Ui
    # Collapsible family: the plain show/hide disclosure.
    module Collapsible
      # A disclosure: a trigger button that shows and hides one content
      # panel. The server renders the initial open/closed state, the
      # trigger mirrors aria-expanded, and closed content stays in the
      # DOM (hidden) so it survives re-renders and stays findable -
      # exit animations are awaited before hiding.
      #
      # @example
      #   render Poetry::Ui::Collapsible::Component.new do |collapsible|
      #     collapsible.with_trigger { "Show details" }
      #     tag.div("Hidden until disclosed.")
      #   end
      class Component < Poetry::Core::Component
        include Poetry::Ui::ComposableTrigger

        # Projected into the registry, llms.txt, and the agent surface.
        AGENT_RULES = [
          ComposableTrigger::AGENT_RULE,
          "The trigger is with_trigger { \"label\" } - a poetry Button (keywords are Button props: variant:, " \
          "size:), wired for you (aria-expanded/controls).",
          "Server-render the initial state via open: - never toggle data-open/data-closed by hand.",
          "Content stays in the DOM when closed (hidden) - do not conditionally render it.",
          "For URL-controlled disclosure without JS, render open: from params - the same markup serves both.",
          "To animate the panel's height, pass content_class: \"h-(--collapsible-panel-height) overflow-hidden " \
          "transition-[height] data-starting-style:h-0 data-ending-style:h-0\" - the controller measures the panel " \
          "into --collapsible-panel-height while it opens or closes and sets it back to auto at rest.",
          "heading_level: wraps the trigger in a heading (:h2 to :h6) where the disclosure opens a section of " \
          "the page; the open panel is a group named by its trigger.",
          "disabled: true locks the disclosure (a natively disabled trigger) - never disable the trigger " \
          "alone or put disabled on the root by hand."
        ].freeze

        # The required slots, stated statically so static checks can flag
        # a missing trigger without rendering.
        REQUIRED_SLOTS = { trigger: "the disclosure control" }.freeze

        # The closed vocabulary for the heading_level axis (the accordion's).
        HEADINGS = %i[h2 h3 h4 h5 h6].freeze

        # The class the trigger slot renders - with_trigger composes a
        # Button, so callers get Button's full option contract.
        SLOT_RENDERS = { trigger: Button::Component }.freeze

        renders_one :trigger,
                    doc: "The disclosure control - a composed Button (keywords are Button props), wired for you " \
                         "(aria-expanded, aria-controls).",
                    renders: lambda { |**options, &block|
                      @trigger_id = (options.delete(:id) || options.delete("id")).presence
                      wiring = {
                        "id" => trigger_id, "data-slot" => "collapsible-trigger",
                        "aria-expanded" => open.to_s, "aria-controls" => content_id
                      }
                      wiring["data-disabled"] = "" if disabled
                      wiring.merge!(stimulus_attributes_for(:trigger))
                      # Locked: Button's own disabled: (native on a button) on the
                      # classic path; a composed control receives disabled in its wiring.
                      options[:disabled] = true if disabled && !options.key?(:compose)
                      composed_trigger(disabled ? wiring.merge("disabled" => true) : wiring, options, &block) ||
                        Button::Component.new(**wiring, **options, &block)
                    }

        use_stimulus do
          on :root do
            controller(:state) { register }
          end
          on :trigger do
            controller :state do
              target :trigger
              action :toggle, on: :click
            end
          end
          on :content do
            controller(:state) { target :content }
          end
        end

        option :open, :boolean, default: false,
                                doc: "The server-rendered initial state; the trigger toggles it client-side."
        option :content_class, :string,
               doc: "Class merge seam for the panel - e.g. the height animation over " \
                    "--collapsible-panel-height. Root-level class: styles the root, not the panel."
        option :disabled, :boolean, default: false,
                                    doc: "Locks the disclosure: the trigger is natively disabled, so the panel " \
                                         "neither opens nor closes; data-disabled on the root and the trigger " \
                                         "is the styling hook."
        option :heading_level, :symbol,
               doc: "Wraps the trigger in a heading of this level (:h2 to :h6) so the disclosure joins the " \
                    "page outline, as an accordion's triggers do; no heading by default."

        validates :heading_level, inclusion: { in: HEADINGS }, allow_nil: true

        part "collapsible", "The disclosure root - the state controller flips the pair here",
             states: {
               "data-open" => "expanded (server-rendered from open:; the controller flips the pair at runtime)",
               "data-closed" => "collapsed (the server-rendered default)",
               "data-disabled" => "disabled: true - the disclosure is locked (styling hook; the trigger " \
                                  "carries the native disabled attribute)"
             }
        part "collapsible-header", "The heading heading_level: wraps the trigger in (rendered only " \
                                   "with heading_level:)"
        part "collapsible-trigger", "The disclosure button - a composed Button - mirrors aria-expanded",
             states: {
               "data-panel-open" => "its content is open (controller-written; " \
                                    "absent while closed)",
               "data-variant" => "always - the composed Button's variant axis",
               "data-size" => "always - the composed Button's size axis",
               "data-disabled" => "disabled: true - stamped beside the native disabled attribute"
             }
        part "collapsible-content", "The disclosure panel - a role=group named by its trigger; stays " \
                                    "in the DOM when closed (hidden) and rides the presence helper on " \
                                    "entry and exit",
             states: {
               "data-open" => "content is open or entering",
               "data-closed" => "content is closed or animating out (hidden lands after the exit finishes)",
               "data-starting-style" => "the first painted frame of an entry (controller-written)",
               "data-ending-style" => "the whole exit, until hidden lands (controller-written)"
             },
             vars: {
               "--collapsible-panel-height" => "the measured panel height while it opens or closes, " \
                                               "auto at rest (controller-written)",
               "--collapsible-panel-width" => "the measured panel width while it opens or closes, " \
                                              "auto at rest (controller-written)"
             }

        # A missing body yields a trigger disclosing an empty panel.
        requires_content "the disclosed panel body"

        # Enforces the required trigger and panel body.
        # @api private
        def before_render
          raise ArgumentError, "Collapsible requires with_trigger (the disclosure control)" unless trigger?

          ensure_content!
        end

        # The state word behind the data-* stamps.
        # @api private
        def state
          open ? "open" : "closed"
        end

        # The trigger's id - the panel's aria-labelledby target: the
        # caller's id: on with_trigger, else one derived from the instance.
        # @api private
        def trigger_id
          @trigger_id ||= "#{instance_id}-trigger"
        end

        # The panel's id - the trigger's aria-controls target.
        # @api private
        def content_id
          @content_id ||= "#{instance_id}-content"
        end

        # Attributes for the disclosure root: its state, and data-disabled
        # while it is locked.
        def root_attributes
          attrs = { "data-#{state}" => "" }
          attrs["data-disabled"] = "" if disabled
          super(attrs)
        end

        # Attributes for the heading heading_level: wraps the trigger in.
        # @api private
        def header_attributes
          { "data-slot" => "collapsible-header" }
        end

        # Attributes for the content panel: a group named by its trigger,
        # so a screen reader entering it hears what it discloses. A group,
        # not a region: collapsibles stack and nest (a sidebar's sections,
        # a file tree's folders), and a region each would crowd the page's
        # landmarks.
        # @api private
        def content_attributes
          attrs = {
            "id" => content_id, "role" => "group", "aria-labelledby" => trigger_id,
            "data-slot" => "collapsible-content", "data-#{state}" => ""
          }
          attrs["class"] = content_class if content_class.present?
          attrs = element_attributes(attrs, stimulus: :content)
          attrs["hidden"] = true unless open
          attrs
        end

        private

        # The server-stable id the content id derives from.
        def instance_id
          @instance_id ||= poetry_instance_id("poetry-collapsible")
        end

        private :state, :trigger_id, :content_id, :header_attributes, :content_attributes
      end
    end
  end
end
