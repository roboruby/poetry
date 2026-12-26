# frozen_string_literal: true

module Poetry
  module Ui
    module Drawer
      # Re-expressed through the cn-* theme layer, still the
      # native-dialog swipe spine. The ENTIRE swipe mechanism stays inline
      # (transform vars, swipe-progress backdrop math, starting/ending
      # transforms, the direction margin geometry + closed-transform vars)
      # - a swapped theme can restyle surfaces but never break the gesture.
      # Margins stay dictionary-side ON BOTH content and directions so the
      # merger keeps collapsing m-0 against the side margins exactly as
      # before (the split-side conflict rule, applied by keeping the
      # conflict on the inline side this time). Corners/edges/surface ride
      # the theme. Snap points landed 2026-08-01; nested-stack visuals
      # stay deferred.
      class Style < Poetry::Core::Style
        # open:flex, not flex: never defeat the UA's dialog:not([open])
        # display:none (the Dialog browser-pass lesson).
        # Scrim color + blur are theme-owned: each
        # themes/<name>.css carries backdrop:bg-* / backdrop-blur-* on
        # .cn-drawer-content. Only the swipe machinery (transition +
        # opacity calc) stays structural here.
        # No `relative`: the top layer discards it and the UA reasserts
        # `absolute`, pinning the drawer to the DOCUMENT edge (it scrolls
        # off-screen below the fold). The UA `:modal` rule keeps it
        # viewport-fixed so the direction auto-margins pin it to the viewport
        # edge; the swipe transform rides on top.
        # The backdrop fades with the sheet. It wears the starting style
        # and the ending style as the sheet does, clear under both, and
        # crosses to and from its resting opacity over the sheet's own
        # time and curve: 450ms in, and out over the exit's length, which
        # a swipe that dismisses shortens. At rest it is still one less
        # the swipe's progress, so a sheet let go half way down fades out
        # from where the swipe left it.
        # Nothing here speaks for a person who asked for reduced motion:
        # the rule in poetry-core's tokens/aliases.css stills the dialog
        # and its backdrop with every other part, and steps aside where
        # an app says data-motion="full", which a class of the drawer's
        # own written for the system's setting could not.
        element :content,
                "cn-drawer-content m-0 open:flex min-h-0 flex-col " \
                "outline-none select-none will-change-transform " \
                "transition-[transform,opacity] duration-450 ease-[cubic-bezier(0.22,1,0.36,1)] " \
                "transform-[translate3d(var(--translate-x,0px),var(--translate-y,0px),0)] " \
                "data-swiping:duration-0 " \
                "data-starting-style:transform-(--closed-transform) " \
                "data-ending-style:transform-(--closed-transform) " \
                "data-ending-style:duration-[calc(var(--drawer-swipe-strength,1)*400ms)] " \
                "backdrop:transition-opacity backdrop:duration-450 " \
                "backdrop:ease-[cubic-bezier(0.22,1,0.36,1)] " \
                "backdrop:opacity-[calc(1-var(--drawer-swipe-progress,0))] " \
                "data-starting-style:backdrop:opacity-0 data-ending-style:backdrop:opacity-0 " \
                "data-ending-style:backdrop:duration-[calc(var(--drawer-swipe-strength,1)*400ms)] " \
                "data-swiping:backdrop:transition-none"

        # The dismiss-direction geometry: top-layer edge margins + the
        # direction's closed transform, with the controller's positive
        # movement mapped onto the axis (negative directions invert it).
        # The corner/edge treatment rides cn-drawer-direction-*.
        # --drawer-inset (theme-owned; upstream's "floats the drawer from
        # the viewport edges", default 0px = flush) gaps every non-anchored
        # edge: the anchored side swaps its 0-margin for the inset, the
        # cross axis swaps its explicit size (w-full/h-full) for auto so
        # the UA's inset:0 over-constraint fills viewport-minus-margins
        # (identical to the full size at 0px), and the closed transform
        # travels the extra inset so the exit still clears the viewport.
        # rhea/mira/luma/maia ship --spacing(2), like their source styles.
        #
        # A custom property is inherited, and a drawer opened from inside
        # another is a descendant of that one's <dialog>: it would read the
        # outer sheet's snap offset from its inline style, and the axis its
        # own direction leaves unset from the outer one's --translate-*. So
        # every direction states both axes, and a bottom drawer that has no
        # snap points states an offset of its own, none. One that has them
        # reads what its controller writes on its own dialog, as it always
        # did. A drawer in a sheet that rests at a snap point stands where
        # it would stand alone.
        variant :direction, {
          # down/up wear h-fit, never h-auto: the UA :modal sets top:0 AND
          # bottom:0, and an abspos box with both insets and height:auto
          # SOLVES height to fill (CSS2 10.6.4) - h-auto blew every bottom
          # sheet up to its max-h cap. fit-content restores the UA's own
          # content sizing; the auto margin still bottom-anchors. The
          # x-axis directions keep h-auto: there fill IS the intent, the
          # edge panel runs the full viewport.
          down: "cn-drawer-direction-down mt-auto mb-(--drawer-inset,0px) mx-(--drawer-inset,0px) " \
                "h-fit w-auto max-w-none max-h-[calc(100dvh-6rem)] " \
                "data-snap-points:h-dvh data-snap-points:max-h-none " \
                "[--closed-transform:translate3d(0,calc(100%+var(--drawer-inset,0px)+2px),0)] " \
                "not-data-snap-points:[--drawer-snap-point-offset:0px] [--translate-x:0px] " \
                "[--translate-y:calc(var(--drawer-snap-point-offset,0px)+var(--drawer-swipe-movement-y,0px))]",
          up: "cn-drawer-direction-up mb-auto mt-(--drawer-inset,0px) mx-(--drawer-inset,0px) " \
              "h-fit w-auto max-w-none max-h-[calc(100dvh-6rem)] " \
              "[--closed-transform:translate3d(0,calc(-100%-var(--drawer-inset,0px)-2px),0)] " \
              "[--translate-x:0px] [--translate-y:calc(-1*var(--drawer-swipe-movement-y,0px))]",
          left: "cn-drawer-direction-left mr-auto ml-(--drawer-inset,0px) my-(--drawer-inset,0px) " \
                "h-auto max-h-none w-3/4 sm:max-w-sm " \
                "[--closed-transform:translate3d(calc(-100%-var(--drawer-inset,0px)-2px),0,0)] " \
                "[--translate-x:calc(-1*var(--drawer-swipe-movement-x,0px))] [--translate-y:0px]",
          right: "cn-drawer-direction-right ml-auto mr-(--drawer-inset,0px) my-(--drawer-inset,0px) " \
                 "h-auto max-h-none w-3/4 sm:max-w-sm " \
                 "[--closed-transform:translate3d(calc(100%+var(--drawer-inset,0px)+2px),0,0)] " \
                 "[--translate-x:var(--drawer-swipe-movement-x,0px)] [--translate-y:0px]"
        }

        # A drawer that gives against its open edge (overscroll: true): its
        # ::after continues the surface past the anchored edge, by the
        # length the theme states in --drawer-bleed, so a drawer pulled
        # off that edge uncovers more drawer and never the page. The
        # surface is drawn outside the popup's box, which is why the
        # overflow shows: the UA scrolls a modal dialog's overflow, and a
        # box grown to hold it would move every size the controller
        # measures. Elements of their own, worn only by a drawer that
        # gives, so every other drawer keeps the classes it had.
        element :overscroll, "overflow-visible after:pointer-events-none after:absolute after:bg-inherit"
        element :overscroll_down, "after:inset-x-0 after:top-full after:h-(--drawer-bleed,0px)"
        element :overscroll_up, "after:inset-x-0 after:bottom-full after:h-(--drawer-bleed,0px)"
        element :overscroll_left, "after:inset-y-0 after:right-full after:w-(--drawer-bleed,0px)"
        element :overscroll_right, "after:inset-y-0 after:left-full after:w-(--drawer-bleed,0px)"

        # The grab pill (touch-none keeps the browser from stealing the
        # drag for scroll); the pill's look rides the theme rule.
        element :handle, "cn-drawer-swipe-handle relative z-10 mx-auto flex h-3 w-full shrink-0 " \
                         "cursor-grab touch-none items-center justify-center active:cursor-grabbing " \
                         "after:block after:shrink-0"

        # The handle as a button, on a sheet with snap points: a focus ring,
        # and a pressable area 24px tall around the 12px pill that takes no
        # room of its own.
        element :handle_step, "outline-hidden before:absolute before:inset-x-0 before:-inset-y-1.5 " \
                              "focus-visible:ring-1 focus-visible:ring-ring"

        element :header, "cn-drawer-header flex shrink-0 flex-col"
        # Non-modal show() skips the top layer; the UA :modal positioning
        # must be restated (dictionary-resident so safelists ship it).
        element :nonmodal, "fixed inset-0 z-50"
        element :footer, "cn-drawer-footer mt-auto flex shrink-0 flex-col"
        element :title, "cn-drawer-title"
        element :description, "cn-drawer-description text-balance"
        element :body, "cn-drawer-body flex min-h-0 flex-1 flex-col overflow-y-auto overscroll-contain"

        # The direction's edge classes for the <dialog> element (the Sheet
        # resolver pattern: variants render at the dictionary root, and the
        # Drawer's visual root is the :content element).
        def self.direction(value)
          resolver.variants.fetch(:direction).fetch(value.to_sym)
        end
      end
    end
  end
end
