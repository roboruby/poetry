# frozen_string_literal: true

module Poetry
  module Ui
    # A mutually exclusive option set: radio dots or selectable choice cards.
    module RadioGroup
      # A set of mutually exclusive options, exactly one checkable -
      # radio dots with labels, or selectable choice cards (item
      # variant: :card). Reach for it when a handful of options should all
      # be visible at once; larger lists belong in a Select. An item's
      # description: is a line under its label that describes the radio.
      #
      # Keyboard: the group is one Tab stop; arrow keys move between items
      # and selection follows that navigation - Tab into the group never
      # changes the value. Form participation: one hidden native
      # <input type=radio> per item under the shared name:, so the checked
      # value serializes exactly like collection_radio_buttons and NOTHING
      # submits while none is checked (presence validation stays honest).
      # The server renders the roving tab stop (checked item tabindex=0,
      # rest -1) so the one-Tab-stop contract holds before JS connects.
      #
      # @example
      #   render Poetry::Ui::RadioGroup::Component.new(
      #     name: "plan", value: "monthly", label: "Billing plan"
      #   ) do |group|
      #     group.with_item(value: "monthly", label: "Monthly")
      #     group.with_item(value: "yearly", label: "Yearly")
      #   end
      class Component < Poetry::Core::Component
        # The closed vocabulary for the keyboard-axis option.
        ORIENTATIONS = %i[both vertical horizontal].freeze

        # The closed vocabulary for the per-item variant axis.
        ITEM_VARIANTS = %i[default card].freeze

        # Projected into the registry, llms.txt, and the agent surface.
        AGENT_RULES = [
          "Use poetry_radio_group / form.radio_group - never hand-roll role=radio buttons.",
          "Every item MUST have a unique value: (ArgumentError on duplicates).",
          "The GROUP must be labelled - label: (or aria-labelledby) - an unlabelled radiogroup is an " \
          "APG violation (ArgumentError).",
          "Pair every item with a visible label (item label: renders the Label for= pairing) - a bare " \
          "dot is not an option.",
          "An option that needs a second line takes description: - it renders under the label, " \
          "describes the radio (aria-describedby) and stays out of its name; never stack a second " \
          "line inside label: by hand.",
          "variant: :card renders the choice-card row (title + description: inside a selectable " \
          "bordered label) - the pick-a-plan pattern; the whole card toggles the radio.",
          "NEVER write the checked attributes (data-checked/data-unchecked) without aria-checked (the " \
          "controller writes both; agents patching DOM must too).",
          "Do not use RadioGroup for navigation or immediate actions; checking must not submit or " \
          "navigate by itself.",
          "7+ options: use Select instead.",
          "Wire errors through Field/FormBuilder (invalid: + describedby on the root) - never a bare " \
          "red ring."
        ].freeze

        # The same facts the before_render raise enforces, stated statically
        # so static checks can flag a missing item without rendering.
        REQUIRED_SLOTS = { item: "at least one radio item" }.freeze

        renders_many :items,
                     doc: "One item per option: a real button[role=radio] carrying its own hidden native radio; " \
                          "label: renders the dot beside a paired Label, and description: a line under that label " \
                          "which describes the radio (aria-describedby) without joining its name. variant: :card " \
                          "renders the choice-card row instead - title (+ optional description:) inside a " \
                          "selectable bordered label, the radio pinned to the right.",
                     renders: lambda { |value:, label: nil, id: nil, disabled: false,
                                       description: nil, variant: :default, **options|
                       unless ITEM_VARIANTS.include?(variant)
                         raise ArgumentError,
                               "unknown RadioGroup item variant #{variant.inspect} - known: #{ITEM_VARIANTS.join(", ")}"
                       end

                       item_value = register_item_value!(value)
                       item_id = id.presence || "#{control_id}-#{slug(item_value)}"
                       item_disabled = disabled || self.disabled
                       # A card holds its description inside its label; a plain
                       # item's description is a line of its own the radio names.
                       described_by = description_id(item_id) if variant == :default && description.present?
                       item = radio_item(item_value, item_id, item_disabled, options, described_by)

                       next card_row(item, item_id, label, description) if variant == :card
                       next described_row(item, item_id, label, description) if described_by
                       next item if label.blank?

                       # The item + Label pairing row. The for= targets the BUTTON id -
                       # label clicks check via the controller (native label->button
                       # activation).
                       content_tag(:div, class: css(:row)) do
                         safe_join([item, render(Label::Component.new(for_id: item_id).with_content(label))])
                       end
                     }

        use_stimulus do
          on :root do
            controller :radio_group do
              register
              value :value, from: :value_string, if: :value?
              # Selection follows focus: entry fires ONLY on arrow/Home/End
              # navigation (never Tab), so checking on entry IS the APG
              # radio contract.
              action :entry_check, on: event(:roving_focus, :entry)
            end
            # DEFAULT tabindex-managing mode: the group is ONE Tab stop.
            behavior :roving_focus, orientation: :option, loop: :option
          end
          on :item do
            controller(:radio_group) { action :check, on: :click }
          end
          # THE form participant: the hidden native radio the controller
          # syncs.
          on :input do
            controller(:radio_group) { target :input }
          end
        end

        option :name, :string, required: true,
                               doc: "The shared form name for every hidden radio (FormBuilder derives object[method])."
        option :value, :string, doc: "The checked item's value; nil = nothing checked (pre-selection)."
        option :required, :boolean, default: false,
                                    doc: "aria-required on the ROOT only - never native required on the hidden " \
                                         "inputs (constraint-validation focus would land on an aria-hidden input)."
        option :disabled, :boolean, default: false,
                                    doc: "Disables every item and marks the group itself aria-disabled."
        option :loop, :boolean, default: true, doc: "Arrow-key navigation wraps at the ends."
        option :orientation, :symbol, default: :both,
                                      doc: "Keyboard axis: :both allows all four arrows (the standard radio " \
                                           "pattern); :vertical/:horizontal restrict the axis. No visual effect."
        option :invalid, :boolean, default: false,
                                   doc: "aria-invalid on the group and on every item (the destructive ring) - set by " \
                                        "Field/FormBuilder from model errors."
        option :label, :string,
               doc: "The group accessible name -> aria-label (or wire aria-labelledby yourself) - REQUIRED: an " \
                    "unlabelled radiogroup fails the audit."

        validates :orientation, inclusion: { in: ORIENTATIONS }

        part "radio-group", "The role=radiogroup root - one Tab stop; items (and their " \
                            "label-pairing rows) render as direct children",
             states: {
               "data-disabled" => "disabled: is set on the root - every item disables with it"
             }
        part "radio-group-item", "A button[role=radio] per item - carries its own hidden " \
                                 "native radio as a sibling",
             states: {
               "data-checked" => "the checked item (the controller writes the pair and " \
                                 "aria-checked together on every item)",
               "data-unchecked" => "every other item",
               "data-disabled" => "the item (or the whole group) is disabled - also the " \
                                  "roving-focus collection filter",
               "data-value" => "always - the item's value (keys the checked-value machine)"
             }
        part "radio-group-indicator", "The theme-sized centering box holding the checked dot " \
                                      "(the dot itself is the themed " \
                                      ".cn-radio-group-indicator-icon span) - hidden (the " \
                                      "native attribute, toggled by the controller) while " \
                                      "unchecked"
        part "radio-group-item-description", "Muted copy under a plain item's label (description: " \
                                             "outside variant: :card) - a sibling of the label " \
                                             "that the radio names in aria-describedby, so it " \
                                             "describes the radio without joining its name, and " \
                                             "a press on it chooses nothing"
        part "radio-group-card", "The choice-card row (variant: :card) - a <label> for= the " \
                                 "radio button, so the whole card toggles; the checked " \
                                 "treatments key on data-checked inside it"
        part "radio-group-card-content", "Text column of a choice-card item (variant: :card) - " \
                                         "title and description stack inside the card label"
        part "radio-group-card-title", "The choice card's title line (the item label:)"
        part "radio-group-card-description", "Muted copy under the choice card's title " \
                                             "(description:)"

        # Raises without items or an accessible name.
        # @api private
        def before_render
          raise ArgumentError, "RadioGroup requires at least one with_item" unless items?

          return if named?

          raise ArgumentError,
                "unlabelled RadioGroup - give it label: (or aria-labelledby); a radiogroup without an " \
                "accessible name is an APG violation"
        end

        # Whether an item value is the checked one.
        # @api private
        def checked?(item_value)
          value.present? && value.to_s == item_value
        end

        # The label-for/aria target root id - server-stable (Field-issued
        # or auto) so item ids derive deterministically.
        # @api private
        def control_id
          @control_id ||= poetry_instance_id("poetry-radio-group")
        end

        # The root's attributes: this component's markup over the core default.
        def root_attributes
          attrs = {
            "role" => "radiogroup", "id" => control_id
          }
          attrs["aria-required"] = true if required
          attrs["aria-label"] = label if label.present?
          # The group states its own invalid and disabled states as well as
          # each item's, so a screen reader entering it hears them once.
          attrs["aria-invalid"] = "true" if invalid
          if disabled
            attrs["aria-disabled"] = "true"
            attrs["data-disabled"] = ""
          end
          super(attrs)
        end

        private

        # Records an item value, raising on a duplicate.
        def register_item_value!(value)
          @item_values ||= Set.new
          item_value = value.to_s
          unless @item_values.add?(item_value)
            raise ArgumentError, "duplicate RadioGroup item value #{item_value.inspect} - values key " \
                                 "the checked-value machine"
          end

          item_value
        end

        # No raw user string becomes an id/selector fragment.
        def slug(value)
          value.gsub(/[^a-zA-Z0-9_-]+/, "-")
        end

        # The choice-card row: the whole card IS a label (for= the radio
        # button, native label->button activation), title + description
        # stacked left, the radio right. A plain <label> with its own
        # radio-group-card slot, NOT the Label component - a nested
        # data-component boundary would hand this subtree's part
        # ownership to Label (the part-contract walker attributes DOM to
        # the nearest component). The checked/bordered treatments ride
        # the theme's cn-field-label rules off the item's data-checked
        # inside.
        def card_row(item, item_id, label, description)
          raise ArgumentError, "RadioGroup card items need label: (the card title)" if label.blank?

          text = content_tag(:div, "data-slot" => "radio-group-card-content", class: css(:card_content)) do
            parts = [content_tag(:div, label, "data-slot" => "radio-group-card-title",
                                              class: css(:card_title))]
            if description.present?
              parts << content_tag(:p, description, "data-slot" => "radio-group-card-description",
                                                    class: css(:card_description))
            end
            safe_join(parts)
          end
          content_tag(:label, safe_join([text, item]),
                      "data-slot" => "radio-group-card", "for" => item_id, class: css(:card))
        end

        # The row of a plain item with a description: the dot and its
        # Label on the first line, the description under the label. The
        # description is the label's sibling, never its child: the radio
        # names it in aria-describedby, so a screen reader reads it after
        # the name, and a press on it chooses nothing.
        def described_row(item, item_id, label, description)
          raise ArgumentError, "RadioGroup description: needs label: (the line it sits under)" if label.blank?

          content_tag(:div, class: css(:row_described)) do
            safe_join([item, render(Label::Component.new(for_id: item_id).with_content(label)),
                       content_tag(:p, description, id: description_id(item_id),
                                                    "data-slot" => "radio-group-item-description",
                                                    class: css(:item_description))])
          end
        end

        # The id of an item's description, derived from the item's own.
        def description_id(item_id)
          "#{item_id}-description"
        end

        # Whether the group has an accessible name: a label or an aria label.
        def named?
          aria = html_attributes["aria"] || {}
          label.present? ||
            html_attributes["aria-label"].present? || html_attributes["aria-labelledby"].present? ||
            aria["label"].present? || aria["labelledby"].present?
        end

        # One radio button with its checked state, indicator and wiring.
        # described_by is the id of the item's own description, nil when
        # it has none.
        def radio_item(item_value, item_id, item_disabled, options, described_by)
          checked = checked?(item_value)

          attrs = {
            type: "button", role: "radio", id: item_id, class: item_classes(options.delete(:class)),
            "data-slot" => "radio-group-item", "data-poetry-collection-item" => "",
            "data-value" => item_value,
            "aria-checked" => checked.to_s, (checked ? "data-checked" : "data-unchecked") => "",
            "tabindex" => tab_stop?(item_value, item_disabled) ? "0" : "-1"
          }
          attrs["aria-invalid"] = "true" if invalid
          if item_disabled
            attrs[:disabled] = true
            attrs["data-disabled"] = "" # the roving-focus collection filter
          end
          attrs.merge!(stimulus_attributes_for(:item))
          button = Poetry::Core::HTML::Attributes.merged(attrs, options)
          # The item's own description is read first; ids the caller named
          # on the item stay after it.
          button["aria-describedby"] = [described_by, button["aria-describedby"]].compact.join(" ") if described_by

          # The native input is the button's SIBLING - a focusable native
          # control inside a role=radio button is an axe nested-interactive
          # violation.
          safe_join([
                      content_tag(:button, button) do
                        indicator(checked)
                      end,
                      hidden_radio(item_value, item_id, checked, item_disabled)
                    ])
        end

        # The checked indicator, hidden when unchecked.
        def indicator(checked)
          attrs = { class: css(:indicator), "data-slot" => "radio-group-indicator" }
          # A hidden attr toggle, not element presence - no check animation
          # is rendered (morph-safe).
          attrs[:hidden] = true unless checked
          content_tag(:span, content_tag(:span, "", class: css(:dot)), attrs)
        end

        # THE form participant: native radio serialization (same form+name
        # group), aria-hidden + tabindex=-1 (the role=radio button is the
        # focusable/AT surface - render tests pin the no-double-Tab-stop
        # invariant).
        def hidden_radio(item_value, item_id, checked, item_disabled)
          tag.input(type: "radio", name: name, value: item_value, id: "#{item_id}-input",
                    checked: checked, disabled: item_disabled, "aria-hidden": true,
                    tabindex: "-1", class: css(:input),
                    **stimulus_attributes_for(:input).transform_keys(&:to_sym))
        end

        # The server renders the roving contract: exactly one tabindex=0 -
        # the checked item, else the FIRST enabled item (Tab lands there
        # when nothing is checked). Sequential across item registration.
        def tab_stop?(item_value, item_disabled)
          return false if @tab_stop_assigned || item_disabled

          stop = value.present? ? checked?(item_value) : true
          @tab_stop_assigned = true if stop
          stop
        end

        # The item classes with the caller's extra.
        def item_classes(extra)
          classnames(css(:item), extra)
        end

        # The value as text.
        def value_string = value.to_s
        # Whether a value is set.
        def value? = value.present?

        private :checked?, :control_id
      end
    end
  end
end
