# frozen_string_literal: true

module Poetry
  module Ui
    # Checkbox family: the form-participating tri-state toggle.
    module Checkbox
      # A checkbox. A hidden native <input type=checkbox> is the form
      # participant and the source of truth (server-rendered
      # name/value/checked, Rails "1"/"0" plus the unchecked-hidden
      # pair), while the visual button[role=checkbox] only reflects it
      # via aria-checked and the data-checked / data-unchecked /
      # data-indeterminate triple. Toggling flips the input and lets the
      # real change event bubble; a native form reset re-syncs the
      # visual state from the input. checked: is tri-valued - true,
      # false, or :indeterminate (for select-all parents).
      #
      # The button and inputs render as siblings with no wrapper
      # element, so peer-* label styling keyed on the `peer` class works.
      #
      # @example A form checkbox
      #   render Poetry::Ui::Checkbox::Component.new(name: "terms", label: "Accept terms")
      class Component < Poetry::Core::Component
        # The closed vocabulary for the checked: axis.
        STATES = [true, false, :indeterminate].freeze

        # Projected into the registry, llms.txt, and the agent surface.
        AGENT_RULES = [
          "A select-all run rides poetry_checkbox_group (wrapper) + poetry_checkbox_group_all " \
          "(the mixed-state parent) + poetry_checkbox_group_item per member - toggles fan out " \
          "and re-derive automatically.",
          "Use poetry_checkbox (or f.check_box) - never a raw input[type=checkbox] with hand-written " \
          "Tailwind, and never a hand-rolled button[role=checkbox].",
          "Always give it a name: in forms - a checkbox without one submits nothing (visual-only mode " \
          "is for controlled UI like DataTable row selection ONLY).",
          "Every checkbox needs an accessible name: a Label/Field for= association (preferred) or label:.",
          "Indeterminate is set programmatically/server-side only - no user gesture produces it; use it " \
          "for select-all parents.",
          "Select-all recipe: wrap parent + rows in data-controller=\"poetry--core--checkbox-group\" with " \
          "data-action=\"poetry:checkbox:change->poetry--core--checkbox-group#changed\"; mark the parent " \
          "box data: {\"poetry--core--checkbox-group-target\": \"all\"} and each row box target \"item\" - " \
          "the parent fans out, rows re-derive checked/unchecked/indeterminate (DataTable's selectable: " \
          "already does this for its own rows).",
          "Instant-effect settings use Switch; pressed UI tools use Toggle; one-of-N uses RadioGroup.",
          "NEVER write the checked attributes (data-checked/data-unchecked/data-indeterminate) without " \
          "aria-checked and the input's checked property (the controller writes all three; agents " \
          "patching DOM must too).",
          "Don't suppress unchecked_value unless using the array idiom - an unchecked box that submits " \
          "nothing silently keeps the old server value."
        ].freeze

        use_stimulus do
          on :root do
            # No input-id value -> pure visual mode: state lives on the
            # button's checked attributes alone (discouraged; see AGENT_RULES).
            behavior :checked
          end
        end

        # The tri-valued checked: type - casts to exactly
        # true | false | :indeterminate, so one option carries the whole
        # state with no separate indeterminate: flag.
        #
        # @api private
        class CheckedState < ActiveModel::Type::Value
          # The type's name.
          def type
            :checked_state
          end

          # The value as a checked state: indeterminate by name, else a boolean.
          def cast(value)
            return :indeterminate if value.to_s == "indeterminate"

            ActiveModel::Type::Boolean.new.cast(value) || false
          end
        end

        option :checked, CheckedState.new, default: false,
                                           doc: "The state as ONE tri-valued option (true, false, or :indeterminate) " \
                                                "- there is no separate indeterminate: flag."
        option :name, :string,
               doc: "Form participation: present renders the hidden native input pair; absent leaves the checkbox " \
                    "visual-only (controlled UI)."
        option :value, :string, default: "1", doc: "The value submitted when checked (the Rails check_box \"1\")."
        option :unchecked_value, :string, default: "0",
                                          doc: "The paired hidden input's value submitted when unchecked; nil " \
                                               "suppresses the pair (the checkbox-array idiom)."
        option :disabled, :boolean, default: false, doc: "Disables the visual button and the hidden input together."
        option :required, :boolean, default: false,
                                    doc: "aria-required ONLY, never native required - native required on the hidden " \
                                         "input would make an unfocusable control invalid."
        option :label, :string, doc: "aria-label fallback when no <label for>/Field association exists."

        part "checkbox", "The visual button[role=checkbox] - reflects the hidden input via " \
                         "aria-checked plus the checked triple",
             states: {
               "data-checked" => "checked (the controller reflects every toggle here, " \
                                 "aria-checked in step)",
               "data-unchecked" => "unchecked - the indicator goes invisible",
               "data-indeterminate" => "checked: :indeterminate (server/programmatic only; " \
                                       "the first toggle resolves it to checked)"
             }
        part "checkbox-indicator", "Centering span around the two glyphs, the check and the minus, of which " \
                                   "it shows one (the minus while indeterminate) - CSS-hidden while " \
                                   "unchecked, never unmounted",
             states: {
               "data-checked" => "mirrors the control (the controller reflects state on " \
                                 "every part wearing the triple)",
               "data-unchecked" => "mirrors the control - the indicator is invisible",
               "data-indeterminate" => "mirrors the control - the minus shows and the check hides, " \
                                       "whether the state was rendered or set in the browser"
             }

        # Whether checked: is :indeterminate.
        # @api private
        def indeterminate?
          checked == :indeterminate
        end

        # Whether the box holds the minus beside the check: where the
        # active icon set has one, or the box is rendered mixed and has to
        # draw it. A set with a check and no minus renders every other box
        # with its check alone, which then stays when the box turns mixed
        # in the browser.
        # @api private
        def minus?
          indeterminate? || Poetry::Core::Icons.set.include?(:minus)
        end

        # Whether checked: is exactly true.
        # @api private
        def checked?
          checked == true
        end

        # The state word behind the data-* stamp.
        # @api private
        def state
          return "indeterminate" if indeterminate?

          checked? ? "checked" : "unchecked"
        end

        # The aria-checked value ("mixed" for indeterminate).
        # @api private
        def aria_checked
          indeterminate? ? "mixed" : checked?.to_s
        end

        # The label-for target (Field-issued or auto) - server-stable so the
        # sibling input resolves structurally by id, wrapper-free.
        # @api private
        def control_id
          @control_id ||= poetry_instance_id("poetry-checkbox")
        end

        # The hidden input's id, derived from the control's.
        # @api private
        def input_id
          "#{control_id}-input"
        end

        # Whether the hidden input pair renders (name: present).
        # @api private
        def form_participant?
          name.present?
        end

        # Attributes for the visual button[role=checkbox].
        def root_attributes
          attrs = {
            "type" => "button", "role" => "checkbox", "id" => control_id,
            "aria-checked" => aria_checked, "data-#{state}" => "",
            "disabled" => disabled
          }
          attrs["aria-required"] = true if required
          attrs["aria-label"] = label if label.present?
          super(attrs)
        end

        private :indeterminate?, :minus?, :checked?, :state, :aria_checked, :control_id, :input_id, :form_participant?
      end
    end
  end
end
