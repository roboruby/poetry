# frozen_string_literal: true

module Poetry
  module Ui
    # Drawer family: the swipeable edge sheet on the dialog spine.
    module Drawer
      # A drawer: an edge-anchored dialog you can SWIPE away, most at
      # home as the mobile bottom sheet. Everything hard is inherited
      # from Dialog (the native <dialog> focus trap, required title,
      # dismissible:); the drawer adds the swipe gesture, the
      # edge-rounded popup with transition-driven enter/exit, the
      # optional grab handle, and snap_points: preset resting heights
      # for bottom sheets. A sheet with snap points always has its
      # handle, and there it is a button: a press, Enter or Space moves
      # the sheet to its next height, so a drag is never the only way
      # to what the sheet holds below the window. open: is inherited
      # too: the drawer the server decides is open slides in when the
      # page arrives, at its first snap point when it has them.
      #
      # overscroll: true lets a drag against the open edge give a little
      # and spring back, with the drawer's surface continuing past that
      # edge so no gap shows. Nested drawer stacking visuals are not
      # supported.
      #
      # For a person who asked for reduced motion the drawer does not
      # travel: it is there at once, leaves at once, and steps between
      # its snap points at once.
      #
      # @example
      #   render Poetry::Ui::Drawer::Component.new(show_swipe_handle: true) do |drawer|
      #     drawer.with_trigger { "Open drawer" }
      #     drawer.with_title { "Move goal" }
      #     drawer.with_description { "Set your daily activity goal." }
      #     "Drawer body"
      #   end
      class Component < Dialog::Component
        # The closed vocabulary for the direction axis.
        DIRECTIONS = %i[down up left right].freeze

        # Accepted CSS length spellings for snap points (px or rem).
        SNAP_POINT_LENGTH = /\A\d+(\.\d+)?(px|rem)\z/

        # Projected into the registry, llms.txt, and the agent surface.
        AGENT_RULES = [
          "Open drawers with with_trigger(...) - never a hand-wired button.",
          "open: true is for a drawer the SERVER decides is open (the address means it, or it arrives in a " \
          "Turbo Frame or Stream) - never a way round the trigger for something a click opens.",
          "with_title is REQUIRED (the accessible name) - the inherited Dialog rule.",
          "direction: is the DISMISS direction: :down is the mobile bottom sheet (the default); " \
          "left/right make an edge panel - prefer Sheet on desktop.",
          "show_swipe_handle: true renders the grab pill on a bottom sheet (direction: :down) so the " \
          "gesture is discoverable; an edge panel has no handle and raises.",
          "Esc and the backdrop still dismiss (the platform trap) - the swipe is an addition, " \
          "never the only way out.",
          "modal: false keeps the page interactive (no scrim, no focus trap) - pair a wired " \
          "footer close; Esc while focus is inside still exits.",
          "snap_points: [\"31rem\", 1] snaps a bottom sheet between preset heights (ascending " \
          "fractions or px/rem lengths; opens at the first) - direction: :down only.",
          "A sheet with snap_points: renders its handle as a button whether or not show_swipe_handle: " \
          "is set: a press or a key moves the sheet between its heights. Never hide it or stand a " \
          "plain div in for it - what rests below the window is reached through it.",
          "overscroll: true lets a drag against the open edge give a little and spring back (the elastic " \
          "bottom sheet) - a feel, never a function: nothing happens at the end of it, and it is off " \
          "under reduced motion."
        ].freeze

        # Replace-on-redeclare: both elements re-controller to :drawer;
        # the inherited trigger lambda late-binds through stimulus_action.
        use_stimulus do
          on :root do
            controller :drawer do
              register
              value :dismissible
              value :server_open, from: :open, if: :open
              value :direction
              value :modal
              value :snap_points, from: :snap_points_json, if: -> { snap_points.present? }
              value :snap_announcement, from: :snap_announcement, if: -> { snap_points.present? }
              value :overscroll, if: :overscroll
            end
          end
          on :content do
            controller :drawer do
              target :dialog
              action :close, on: :cancel
              action :backdrop_close, on: :click
              # A non-modal dialog never fires cancel - Esc rides its own
              # keydown exit (guarded controller-side to modal: false).
              action :escape_close, on: :keydown, unless: :modal
              action :swipe_start, on: :pointerdown
              action :swipe_move, on: :pointermove
              action :swipe_end, on: :pointerup
              action :swipe_cancel, on: :pointercancel
              # A control that takes focus in the part of a snapped sheet
              # below the window raises the sheet.
              action :reveal_focused, on: :focusin, if: -> { snap_points.present? }
            end
          end
          # The handle of a sheet with snap points: a button that steps
          # the sheet between its heights.
          on :handle do
            controller :drawer do
              action :step_snap, on: :click
              action :snap_keydown, on: :keydown
            end
          end
          on :trigger do
            controller(:drawer) { action :open }
          end
          # The Drawer renders no corner close button - an empty
          # redeclaration ERASES Dialog's inherited :close element (and
          # with it the dialog identifier that would make unqualified
          # stimulus_action ambiguous).
          on :close
        end

        style :direction, default: :down, required: true, variants: DIRECTIONS,
                          doc: "The dismiss direction - :down is the mobile bottom sheet; the edge chrome and swipe " \
                               "axis derive from it."

        option :show_swipe_handle, :boolean, default: false,
                                             doc: "Renders the grab pill so the swipe gesture is discoverable - " \
                                                  "direction: :down only; an edge panel raises. A sheet with " \
                                                  "snap_points: has its handle either way."

        option :modal, :boolean, default: true,
                                 doc: "Non-modal (false) opens with show() - no top layer, no scrim, no focus trap, " \
                                      "no scroll lock; the page behind stays interactive. Esc (while focus is " \
                                      "inside), the swipe, and any wired close button still exit; there is no " \
                                      "backdrop to click, so pointer dismissal is off by nature."

        option :snap_points, ActiveModel::Type::Value.new,
               doc: "Preset resting heights for a bottom sheet, ascending: fractions of the full height (0..1] or " \
                    "CSS px/rem lengths ([\"31rem\", 1]). The popup runs full-height and opens at the first point; " \
                    "drags move between points, below the first dismisses, and the handle, a button here, " \
                    "steps between them on a press or a key. direction: :down only."

        option :overscroll, :boolean, default: false,
                                      doc: "A drag against the open edge gives a little (the square root of the " \
                                           "distance) and springs back on release, and the drawer's surface " \
                                           "continues past that edge by the theme's --drawer-bleed, so no gap " \
                                           "shows. Any direction, with or without snap_points:. While it is on " \
                                           "the popup no longer clips its content to its corners. The drawer " \
                                           "stays put for a person who asked for reduced motion."

        part "drawer", "Root wrapper around the trigger and the <dialog> element"
        part "drawer-content", "The <dialog> popup - the edge chrome, presence animation, and " \
                               "the swipe contract all ride here (::backdrop inherits the " \
                               "swipe vars, so the overlay fade rides along)",
             states: {
               "data-open" => "popup is open (the controller flips the pair at runtime)",
               "data-closed" => "popup is closed or animating out (the server-rendered state)",
               "data-swipe-direction" => { condition: "always - the dismiss direction",
                                           values: DIRECTIONS.map(&:to_s) },
               "data-swiping" => "a pointer drag is tracking (transitions go duration-0 - the " \
                                 "drawer follows the finger)",
               "data-snap-points" => "snap_points: present - the popup runs full-height and " \
                                     "--drawer-snap-point-offset rests it at the current point",
               "data-snap-index" => "the snap point an open sheet rests at, counted from 0 " \
                                    "(the controller writes it)",
               "data-overscroll" => "overscroll: true - a drag against the open edge gives, the " \
                                    "popup's overflow shows and its ::after continues the surface " \
                                    "past the anchored edge",
               "data-starting-style" => "the enter transition's first frame (the presence " \
                                        "helper's two-frame trick)",
               "data-ending-style" => "held through the exit transition before the native " \
                                      "close()"
             },
             vars: {
               "--drawer-swipe-movement-x" => "px dragged toward a left/right dismissal " \
                                              "(controller-written during swipes)",
               "--drawer-swipe-movement-y" => "px dragged toward an up/down dismissal " \
                                              "(controller-written during swipes)",
               "--drawer-swipe-progress" => "0..1 fraction of the dismiss travel (the backdrop " \
                                            "fade rides it)",
               "--drawer-swipe-strength" => "remaining-travel factor set on release - scales " \
                                            "the exit duration so a mostly-swiped drawer " \
                                            "closes fast",
               "--drawer-bleed" => "how far the surface continues past the anchored edge under " \
                                   "overscroll: true (the theme states it: 3rem where the drawer " \
                                   "sits flush, 0px where it floats)"
             }
        part "drawer-swipe-handle", "The grab pill - a drag may always start on it. With " \
                                    "show_swipe_handle: true it is decoration (aria-hidden); on a sheet " \
                                    "with snap_points: it is a named button that steps the sheet to its " \
                                    "next height on a press, Enter or Space, and by the arrows, Home and End"
        part "drawer-header", "Title block at the top of the popup"
        part "drawer-title", "The heading - the drawer's accessible name (required slot)"
        part "drawer-description", "Muted copy under the title, wired to aria-describedby"
        part "drawer-body", "The scrollable content region between header and footer"
        part "drawer-footer", "Action row pinned to the bottom of the popup"

        # Enforces the inherited title contract plus snap-point validity.
        # @api private
        # The operate surface, inherited from Dialog and reworded for the
        # drawer; the bare executes: re-resolves to this class's controller.
        tool :open, description: "Open the drawer.", executes: :open, mutating: true
        tool :close, description: "Close the drawer.", executes: :close, mutating: true

        # The inherited render checks, then the snap-point rules when
        # snap_points: is given.
        # @api private
        def before_render
          super
          validate_snap_points! if snap_points.present?
          validate_swipe_handle! if show_swipe_handle
        end

        # The parent's show_close_button does not apply: a Drawer has no
        # corner X (it closes by swipe, backdrop, or footer actions), so
        # the inherited option is hidden from introspection. A projected
        # option the template ignores would be a contract lie.
        # @api private
        def self.option_attributes
          super - %i[show_close_button]
        end

        # The <dialog> IS the drawer popup: the chrome + swipe wiring land
        # here. The swipe vars are written to this element by the controller
        # and ::backdrop inherits them (the overlay fade rides along).
        # @api private
        def dialog_attributes
          attrs = {
            # Non-modal show() skips the top layer, so the UA :modal
            # positioning (fixed + inset:0) must be re-stated explicitly -
            # the direction margins and over-constraint sizing then work
            # exactly as they do in the top layer.
            "class" => css(:content, class: [Style.direction(direction),
                                             (css(:nonmodal) unless modal),
                                             (overscroll_classes if overscroll)].compact.join(" ")),
            "data-swipe-direction" => direction,
            "data-closed" => "",
            "aria-labelledby" => title_id
          }
          attrs = element_attributes(:content, attrs)
          # The attribute drives the dictionary's full-height sizing; the
          # controller reads the value for the offset physics.
          attrs["data-snap-points"] = "" if snap_points.present?
          # The mark of a drawer that gives, for a host's own styles; the
          # give itself is the controller's.
          attrs["data-overscroll"] = "" if overscroll
          attrs["aria-describedby"] = description_id if description?
          attrs
        end

        private

        # Raises when the grab pill is asked for on an edge panel: the pill is
        # the bottom sheet's horizontal grip, and an edge panel drew it as a
        # bar across its top (verified bug); a direction other than :down has
        # no handle, as in the source.
        def validate_swipe_handle!
          return if direction == :down

          raise ArgumentError, "Drawer show_swipe_handle: true is the bottom sheet's grab pill - direction: :down " \
                               "only (an edge panel has no handle; drop the option or use direction: :down)"
        end

        # Raises unless the snap points are fractions or CSS lengths on a bottom drawer.
        def validate_snap_points!
          unless direction == :down
            raise ArgumentError, "Drawer snap_points: is a bottom-sheet recipe - direction: :down only"
          end

          valid = snap_points.is_a?(Array) && snap_points.all? do |point|
            (point.is_a?(Numeric) && point.positive? && point <= 1) ||
              (point.is_a?(String) && point.match?(SNAP_POINT_LENGTH))
          end
          return if valid

          raise ArgumentError, "Drawer snap_points: entries are fractions in (0, 1] or CSS " \
                               'px/rem lengths ("31rem", "400px"), ascending'
        end

        # The classes of a drawer that gives: its overflow shown, and its
        # surface continued past the edge the direction anchors.
        def overscroll_classes
          [css(:overscroll), css(:"overscroll_#{direction}")].join(" ")
        end

        # The snap points as JSON.
        def snap_points_json = snap_points.to_json

        # What a screen reader hears after the sheet moves to another snap
        # point; the controller fills in the two numbers.
        def snap_announcement = t("poetry.drawer.snap_announcement", point: "{point}", count: "{count}")

        # The handle of a sheet with snap points: a button, named, that
        # steps the sheet between its heights.
        # @api private
        def handle_attributes
          element_attributes(:handle, { "type" => "button", "data-slot" => "drawer-swipe-handle",
                                        "class" => css(:handle, class: css(:handle_step)),
                                        "aria-label" => t("poetry.drawer.snap_handle") })
        end

        private :dialog_attributes
      end
    end
  end
end
