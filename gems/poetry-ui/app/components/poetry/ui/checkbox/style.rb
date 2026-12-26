# frozen_string_literal: true

module Poetry
  module Ui
    module Checkbox
      # Re-expressed through the cn-* theme layer: the well treatment
      # rides .cn-checkbox in themes/default.css. Poetry mechanisms stay
      # inline: data-unchecked:invisible keeps the indicator in the DOM
      # CSS-hidden (nothing unmounts; there is no exit animation to
      # await), the glyph keeps its designed size-3.5, and :input is the
      # sr-only form store.
      class Style < Poetry::Core::Style
        base "cn-checkbox peer relative shrink-0 outline-none after:absolute " \
             "after:-inset-x-3 after:-inset-y-2 " \
             "disabled:cursor-not-allowed disabled:opacity-50"

        element :indicator, "cn-checkbox-indicator grid place-content-center text-current transition-none " \
                            "data-unchecked:invisible"

        element :icon, ""

        # The indicator holds both glyphs, the check and the minus, and
        # its own state shows one of them: the minus while the box is
        # mixed, the check otherwise. The state changes in the browser,
        # where nothing renders again (a press resolves a mixed box to
        # checked, a select-all parent turns mixed when some of its rows
        # are chosen), so the glyph is not chosen at render.
        element :icon_check, "[[data-indeterminate]>&]:hidden"
        element :icon_minus, "[:not([data-indeterminate])>&]:hidden"

        # The form participant + the store: visually hidden, out of the
        # accessibility tree (the button is the accessible control).
        element :input, "sr-only"
      end
    end
  end
end
