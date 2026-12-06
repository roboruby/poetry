# frozen_string_literal: true

module Poetry
  module Ui
    # Gives a field component InputGroup's chrome: the control-id
    # ladder, the bordered group shell, the addon cells, and the ghost
    # tool-button recipe (steppers, clear, reveal, copy). Used by the
    # affix-field controls (NumberField, SearchField, SensitiveInput);
    # each includer keeps its own visible-input skeleton, since those
    # attribute sets genuinely differ.
    module InputGroupField
      include FamilyIdentity

      # The control-id ladder: a caller id wins, else the family
      # instance seed.
      # @api private
      def control_id
        @control_id ||= id.presence || instance_id
      end

      # The bordered role=group shell wearing InputGroup's chrome. A
      # disabled field's group says so: aria-disabled is a state the group
      # role takes, so a reader entering the group hears it is unavailable
      # before it reaches the disabled input inside.
      # @api private
      def group_attributes
        attrs = {
          "role" => "group",
          "class" => InputGroup::Style.css
        }
        attrs["aria-disabled"] = "true" if disabled
        element_attributes(:group, attrs)
      end

      # One addon cell aligned inline-start or inline-end on the group row.
      # @api private
      def addon_attributes(align)
        attrs = {
          "data-slot" => "input-group-addon",
          "data-align" => "inline-#{align}",
          "class" => InputGroup::Style.css(:addon, class: InputGroup::Style.css(:"addon_inline_#{align}"))
        }
        element_attributes(attrs)
      end

      private

      # The ghost icon-xs tool button riding the group chrome (steppers,
      # clear, reveal, copy). tabindex -1 by default (keyboard users act
      # on the control); nil drops it (SensitiveInput's copy is a real
      # tab stop).
      def group_tool_button(slot:, label:, wiring:, tabindex: "-1", extra: {})
        Button::Component.new({
          variant: :ghost, size: :"icon-xs", disabled: disabled, label: label,
          class: InputGroup::Style.css(:button, class: InputGroup::Style.css(:button_icon_xs)),
          "data-slot" => slot,
          "tabindex" => tabindex,
          **extra,
          "aria-controls" => control_id
        }.merge(wiring))
      end

      private :control_id, :group_attributes, :addon_attributes
    end
  end
end
