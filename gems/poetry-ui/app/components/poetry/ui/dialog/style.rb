# frozen_string_literal: true

module Poetry
  module Ui
    module Dialog
      # The root is a non-visual wrapper; the visual surface is the native
      # <dialog> element (the :content element), centered by the top layer.
      # Re-expressed through the cn-* theme layer: the panel chrome,
      # backdrop tint, and enter animation ride themes/default.css; the
      # native-dialog mechanisms stay inline.
      class Style < Poetry::Core::Style
        # open:grid, NOT grid: a bare display class would defeat the UA's
        # dialog:not([open]) { display: none } and render the dialog inline
        # while closed (invisible to jsdom, which has no UA stylesheet).
        # No `relative`: a modal <dialog> lives in the top layer, where the
        # browser drops a `position: relative` back to the UA `absolute` and
        # pins the panel to the DOCUMENT origin (it then scrolls off-screen
        # when opened below the fold). Letting position fall through to the
        # UA `:modal` rule keeps it viewport-fixed and centered.
        # content-start: the panel is a fit-content grid under the UA's
        # modal max-height, and WebKit before its April 2026 fix (bug
        # 260461) stretched the auto rows into that max-height, opening
        # the dialog at full height with the body floating mid-panel. The
        # rows stay at content size; a no-op where there is no free space.
        # The backdrop fades in and out with the panel, on the keyframes the
        # theme gives the panel itself. It takes no time or curve of its own:
        # a ::backdrop inherits from its dialog, so it runs for as long as
        # whatever theme is installed makes the panel run, and the two end
        # together. It names the keyframes and not the animate-in
        # shorthand, which would set a time of its own and need the inherits
        # marked important, and then no rule an app or a port writes for its
        # own backdrop could set another. The panel's
        # slide and zoom do not reach the backdrop: those are properties
        # registered as not inherited.
        element :content, "cn-dialog-content m-auto open:grid content-start " \
                          "data-open:backdrop:[animation-name:enter] data-open:backdrop:fade-in-0 " \
                          "data-closed:backdrop:[animation-name:exit] data-closed:backdrop:fade-out-0 " \
                          "backdrop:[animation-duration:inherit] backdrop:[animation-timing-function:inherit]"

        element :header, "cn-dialog-header flex flex-col"
        element :title, "cn-dialog-title"
        element :description, "cn-dialog-description"
        element :footer, "cn-dialog-footer flex flex-col-reverse gap-2 sm:flex-row sm:justify-end"
        element :close, "cn-dialog-close"
      end
    end
  end
end
