# frozen_string_literal: true

module Poetry
  module Ui
    module Sheet
      # Style dictionary for the Sheet family, on the native-dialog spine.
      # m-0 and the per-side auto margins live in the theme TOGETHER (the
      # side margins must beat m-0, which they only can from the same
      # layer); the UA display guard stays inline.
      class Style < Poetry::Core::Style
        # open:flex, NOT flex: a bare display class would defeat the UA's
        # dialog:not([open]) { display: none }.
        # w-full rides the theme so the sides' w-3/4 beats it in-layer.
        # No `relative`: the top layer discards it and the UA reasserts
        # `absolute`, which pins the sheet to the DOCUMENT edge (it scrolls
        # off-screen when opened below the fold). The UA `:modal` rule keeps
        # it viewport-fixed, so the side auto-margins pin it to the viewport
        # edge as intended.
        # The backdrop fades in and out with the sheet, on the keyframes the
        # theme gives the sheet itself. It takes no time or curve of its own:
        # a ::backdrop inherits from its dialog, so it runs for as long as
        # whatever theme is installed makes the sheet run, and the two end
        # together. It names the keyframes and not the animate-in
        # shorthand, which would set a time of its own and need the inherits
        # marked important, and then no rule an app or a port writes for its
        # own backdrop could set another. The sheet's
        # slide and zoom do not reach the backdrop: those are properties
        # registered as not inherited.
        element :content, "cn-sheet-content open:flex flex-col " \
                          "data-open:backdrop:[animation-name:enter] data-open:backdrop:fade-in-0 " \
                          "data-closed:backdrop:[animation-name:exit] data-closed:backdrop:fade-out-0 " \
                          "backdrop:[animation-duration:inherit] backdrop:[animation-timing-function:inherit]"

        # The side branches ride cn-sheet-side-* theme rules (margins,
        # edge borders, sizes, slide animations). Applied to :content by
        # the component via Style.side - the resolver renders variants only
        # at the dictionary root, and the Sheet's root wrapper is
        # non-visual.
        variant :side, {
          top: "cn-sheet-side-top",
          right: "cn-sheet-side-right",
          bottom: "cn-sheet-side-bottom",
          left: "cn-sheet-side-left"
        }

        element :header, "cn-sheet-header flex flex-col"
        element :title, "cn-sheet-title"
        element :description, "cn-sheet-description"
        # mt-auto pins the footer to the bottom edge.
        element :footer, "cn-sheet-footer mt-auto flex flex-col"
        element :close, "cn-sheet-close"

        # The side's edge classes for the <dialog> element.
        def self.side(value)
          resolver.variants.fetch(:side).fetch(value.to_sym)
        end
      end
    end
  end
end
