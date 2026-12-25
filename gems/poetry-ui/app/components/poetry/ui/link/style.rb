# frozen_string_literal: true

module Poetry
  module Ui
    module Link
      # Re-expressed through the cn-* theme layer. No upstream
      # counterpart - the split follows the category rule:
      # layout/behavior inline, color/decoration/focus ring themed.
      class Style < Poetry::Core::Style
        base "cn-link inline-flex items-center outline-none transition-colors"

        variant :underline, {
          hover: "cn-link-underline-hover",
          always: "cn-link-underline-always",
          none: "cn-link-underline-none"
        }

        # Joined on a disabled link only. Half strength, and no pointer
        # events, so the hover underline never draws on a link that goes
        # nowhere.
        element :disabled, "aria-disabled:pointer-events-none aria-disabled:opacity-50"
      end
    end
  end
end
