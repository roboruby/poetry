# frozen_string_literal: true

module Poetry
  module Ui
    # The HoverCard family - the pointer-hover link preview.
    module HoverCard
      # The placement vocabularies - shared with every popup surface.
      SIDES = Poetry::Ui::PopperConsumer::SIDES
      # The closed vocabulary for the align axis.
      ALIGNS = Poetry::Ui::PopperConsumer::ALIGNS

      # A rich preview that opens when a pointer hovers a LINK - for
      # sighted pointer users, BY DESIGN not an interaction path. Focus
      # never moves into the card, and it presents NO aria surface (no
      # haspopup/expanded/describedby, role-less content): advertising a
      # keyboard-unreachable surface to assistive technology is worse
      # than silence.
      #
      # THE REACHABLE-ELSEWHERE RULE (non-negotiable): everything in a
      # hover card must exist at the trigger link's destination - the
      # trigger stays an <a href> because it is simultaneously the no-JS
      # fallback, the touch path, and the keyboard path.
      #
      # @example A profile preview behind a real link
      #   render Poetry::Ui::HoverCard::Component.new do |card|
      #     card.with_trigger(href: "/users/nextjs") { "@nextjs" }
      #     "Joined December 2021."
      #   end
      class Component < Poetry::Core::Component
        include Poetry::Ui::ComposableTrigger
        include Poetry::Ui::PopperConsumer

        # Escape and an outside press close the open layer (activated by the JS on open).
        use_behavior :dismissable

        # Projected into the registry, llms.txt, and the agent surface.
        AGENT_RULES = [
          ComposableTrigger::AGENT_RULE,
          "Use poetry_hover_card - never hand-roll hover-div previews.",
          "THE REACHABLE-ELSEWHERE RULE (non-negotiable): every piece of information in a hover card " \
          "MUST exist at the trigger link's destination (or another keyboard/touch-reachable surface). " \
          "The card is pointer-only enrichment - keyboard and touch users never see inside it.",
          "The trigger must be a REAL link with a real href - it is the fallback, the touch path, and " \
          "the keyboard path all at once. For a button LOOK, pass variant:/size: (renders through " \
          "Button, still an <a> via href:) - never swap the tag to :button.",
          "NO interactive elements inside the card - they get tabindex=-1 stripped and become " \
          "pointer-only traps. Actions belong in a Popover or at the destination.",
          "Don't add aria-expanded/haspopup to the trigger - advertising an unreachable surface is " \
          "worse than silence.",
          "Never use HoverCard for hints (Tooltip) or for content users act on (Popover).",
          "Prefer defer: for expensive previews - a lazy turbo-frame that fetches on first open."
        ].freeze

        # The slots before_render enforces, stated statically for render-free checks.
        REQUIRED_SLOTS = { trigger: "the enriched link" }.freeze

        renders_one :trigger,
                    doc: "The enriched LINK: a real navigable <a> - THE no-JS fallback. tag: passthrough exists but " \
                         "change it knowingly (an <a> is the contract's fallback story). NO " \
                         "aria-haspopup/expanded/describedby - the card is invisible to the accessibility tree on " \
                         "purpose. Built as a lazy anatomy part (rendered at render time, not at with_trigger " \
                         "time). variant:/size: route through Button::Component - Button's href-implies-anchor " \
                         "keeps the trigger a REAL <a> wearing button styling, so the reachable-elsewhere contract " \
                         "holds.",
                    renders: lambda { |href: nil, tag: :a, **options, &block|
                      @trigger_href = href
                      attrs = {
                        "id" => trigger_id, "data-slot" => "hover-card-trigger"
                      }.merge(stimulus_attributes_for(:trigger))
                      # Trigger state: bare data-popup-open while open, NO attribute
                      # while closed (absence IS the state).
                      attrs["data-popup-open"] = "" if open
                      next composed_trigger(attrs, options, &block) if options[:compose]
                      if options.key?(:variant) || options.key?(:size)
                        next wired_trigger_button(attrs.merge(href: href), options, &block)
                      end

                      attrs["href"] = href if href.present?
                      Trigger.new(tag_name: tag, attributes: Poetry::Core::HTML::Attributes.merged(attrs, options))
                    }

        use_stimulus do
          on :root do
            controller :hover_card do
              register
              value :open
              value :open_delay
              value :close_delay
            end
            behavior :popper, side: :option, align: :option, side_offset: :option, align_offset: :option,
                              avoid_collisions: :option
          end
          # The trigger handlers: pointerenter/leave pair
          # timers (touch excluded), focus opens immediately / blur closes,
          # and the pointerdown latch (a tap or click never focus-opens; the
          # tap keeps its click, so it navigates).
          on :trigger do
            controller :hover_card do
              action :pointer_enter, on: :pointerenter
              action :pointer_leave, on: :pointerleave
              action :focus_open, on: :focus
              action :blur_close, on: :blur
              action :pointer_down, on: :pointerdown
            end
            controller(:popper) { target :anchor }
          end
          on :content do
            controller(:popper) { target :content }
          end
        end

        option :open, :boolean, default: false, doc: "Renders the card already open on page load."
        option :defer, :string,
               doc: "Defer the card body to a lazy turbo-frame. The panel is hidden until hover, so the fetch fires " \
                    "on first open for free; the component block (if any) becomes the frame's placeholder."
        option :open_delay, :integer, default: 600, doc: "Hover-intent delay in ms before the card opens."
        option :close_delay, :integer, default: 300,
                                       doc: "Close-grace window in ms over the trigger+content pair."
        # Placement defaults: bottom / center, 4px side offset.
        popper_placement_options(side: :bottom, side_offset: 4)
        option :content_class, :string,
               doc: "The panel's class merge seam - e.g. content_class: \"w-80\" widens the card."

        part "hover-card", "Root wrapper around the trigger link and the panel"
        part "hover-card-trigger", "The enriched link itself - simultaneously the no-JS " \
                                   "fallback, the touch path, and the keyboard path",
             states: {
               "data-popup-open" => "bare while the card is open; absent while closed " \
                                    "(absence IS the closed state)"
             }
        part "hover-card-content", "The role-less preview panel (invisible to AT on purpose) - " \
                                   "positioning, animation, and the open state ride here",
             states: {
               "data-open" => "card is open (the controller flips the pair at runtime)",
               "data-closed" => "card is closed (the server-rendered state; hidden rides along)",
               "data-side" => { condition: "always - the side (initial placement, re-resolved " \
                                           "live by popper after flip)",
                                values: SIDES.map(&:to_s) },
               "data-align" => { condition: "always - the alignment (re-resolved live by popper)",
                                 values: ALIGNS.map(&:to_s) }
             },
             vars: Poetry::Ui::PopperConsumer.content_vars

        # The problems a host can meet with it, on its docs page and in its full contract.
        troubleshoot "On a phone the card never opens, and a tap follows the link.",
                     "By design: the card is a preview for a pointer or keyboard focus, and touch goes straight " \
                     "to the link. Put everything the card shows on the page the link opens; for content a tap " \
                     "should open, use a Popover."

        # Enforces the required trigger; warns when it has no href.
        # @api private
        def before_render
          raise ArgumentError, "HoverCard requires with_trigger (the enriched link)" unless trigger?

          return if @trigger_href.present?

          # Lint-level warning, not an error (anchors-without-href exist in
          # legacy hosts): a trigger without a real destination defeats the
          # reachable-elsewhere contract.
          Rails.logger&.warn(
            "poetry HoverCard: trigger has no href - the link IS the keyboard/touch/no-JS path " \
            "(the reachable-elsewhere rule)"
          )
        end

        # The preview panel's attributes.
        # @api private
        def content_attributes
          attrs = {
            "id" => content_id,
            (open ? "data-open" : "data-closed") => "",
            # Initial placement, re-resolved live by popper on open.
            "data-side" => side, "data-align" => align,
            "class" => css(:content, class: content_class)
          }
          attrs = element_attributes(:content, attrs)
          attrs["hidden"] = true unless open
          attrs
        end

        private :content_attributes
      end

      # The trigger anatomy part - renders the chosen tag carrying
      # pre-built wiring. internal_component!: full machinery, no
      # registry entry (the trigger is anatomy, not a component).
      #
      # @api private
      class Trigger < Poetry::Core::Component
        internal_component!

        # Carries pre-built wiring only. (@attributes is Component's
        # ActiveModel storage - the wiring rides its own ivar.)
        def initialize(tag_name:, attributes:)
          super({})
          @tag_name = tag_name
          @trigger_attributes = attributes
        end

        # Renders the trigger element with its attributes.
        def call
          content_tag(@tag_name, content, @trigger_attributes)
        end
      end
    end
  end
end
