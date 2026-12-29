# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    # The vocabulary-drift gate: every data-*
    # attribute a Style dictionary STYLES must be an attribute something
    # actually EMITS - the JS state layer (config/state_vocabulary.json,
    # introspected from helpers/state.js), or a documented non-state
    # attribute below. The accordion chevron bug was exactly this drift:
    # a [&[data-state=open]>svg] selector whose attribute lost its writer
    # when the state layer migrated - it styled nothing, silently.
    class StateVocabularyTest < ActiveSupport::TestCase
      STATE_MANIFEST = Poetry::Core.root.join("config/state_vocabulary.json")

      # Non-state attributes dictionaries legitimately style. Each entry
      # names its emitter - if you add one, say where it comes from.
      NON_STATE_ATTRIBUTES = {
        "slot" => "data-slot self-identification (every part, server-rendered)",
        "side" => "popper placement reflection (popper controller)",
        "align" => "popper placement reflection (popper controller)",
        "orientation" => "server-rendered layout axis (roving/slider/toggle-group/separator)",
        # The bridge orientation VARIANTS (data-horizontal:/data-vertical:) -
        # not attributes; they match [data-orientation=horizontal|vertical].
        "horizontal" => "bridge variant for data-orientation=horizontal (shadcn/tailwind.css)",
        "vertical" => "bridge variant for data-orientation=vertical (shadcn/tailwind.css)",
        "highlighted" => "menu/command/select active-option marker (JS)",
        "copied" => "clipboard-text post-copy beat (poetry--core--clipboard-text via " \
                    "toggleAttribute; drives the copy/check glyph swap)",
        "disabled" => "server-rendered + JS-reflected disabled marker",
        "empty" => "composer field emptiness on the root (server-rendered + poetry--core--composer " \
                   "via toggleAttribute; dims the Send button)",
        "placeholder" => "select trigger empty-value marker (server + JS)",
        "active" => "OTP caret cell / tab markers (JS)",
        "variant" => "server-rendered style variant marker",
        "wrap" => "CodeBlock wrap: marker on the scroll container (server-rendered)",
        "numbered" => "CodeBlock line_numbers: marker on the scroll container (server-rendered)",
        "status" => "Trace step status: on the line - running/error/pending (server-rendered)",
        "inset" => "menu item inset marker (server-rendered)",
        "enhanced" => "date/time field progressive-enhancement marker " \
                      "(poetry--core--date-field via setAttribute)",
        "selected" => "table row selection marker (poetry--core--table-selection via " \
                      "toggleAttribute; aria-selected is the canonical twin)",
        "selected-above" => "tree row run marker: a selected row whose showing neighbour above is " \
                            "selected too (server-rendered + poetry--core--tree via toggleAttribute)",
        "selected-below" => "tree row run marker: a selected row whose showing neighbour below is " \
                            "selected too (server-rendered + poetry--core--tree via toggleAttribute)",
        "expanded" => "tree row open marker (server-rendered + poetry--core--tree via " \
                      "toggleAttribute; aria-expanded is the canonical twin)",
        "invalid" => "server-rendered invalid marker on segment-field groups",
        "today" => "calendar today-cell marker (server + poetry--core--calendar via setAttribute)",
        "outside" => "calendar outside-month day marker (server + poetry--core--calendar)",
        "range-start" => "calendar range-start day (v2 range mode; server/controller)",
        "range-middle" => "calendar range-middle day (v2 range mode)",
        "range-end" => "calendar range-end day (v2 range mode)",
        "state" => "sidebar expanded/collapsed marker (poetry--core--sidebar reflects it via " \
                   "setAttribute; the CSS collapse hook)",
        "collapsible" => "sidebar collapse-mode marker (server + poetry--core--sidebar; " \
                         "the mode while collapsed)",
        "viewport" => "navigation-menu mode marker (server-rendered; false = per-item popups)",
        "chips" => "combobox popup chips-mode marker (server-rendered; the popup's minimum width " \
                   "follows the chips field)",
        "sidebar" => "sidebar part marker (server-rendered; menu-action reserves menu-button room " \
                     "via group-has)",
        "activation-direction" => "navigation-menu travel direction (poetry--core--navigation-menu " \
                                  "stamps it on both panels during viewport switches)",
        "icon" => "trigger icon-position marker (consumer-stamped on tab icons; static markup)",
        "size" => "server-rendered size marker",
        "spacing" => "server-rendered spacing marker",
        "position" => "toaster stack position (server-rendered)",
        "direction" => "message/scroller direction marker (server-rendered)",
        "autoscrolling" => "message-scroller follow state (JS)",
        "pending-scroll" => "message-scroller opening-position hold (server-rendered for :end / " \
                            ":\"last-anchor\"; poetry--core--message-scroller clears it via " \
                            "removeAttribute once the position lands)",
        "new" => "message-scroller count of the messages below the reader, on its jump button " \
                 "(poetry--core--message-scroller via dataset)",
        "upload-state" => "attachment lifecycle (server-owned)",
        "mode" => "message-scroller scroll mode (JS)",
        "instant" => "tooltip instant-open reason (JS)",
        "queued" => "toast overflow queue marker (JS)",
        "dragging" => "slider, reorderable-list and reorderable tree drag marker (JS)",
        "resizing" => "table column handle held by a pointer (poetry--core--table-resize via " \
                      "setAttribute, from the press to the release)",
        "busy" => "a move waiting for the server's answer, on a reorderable list or tree (the moves " \
                  "behavior writes it with aria-busy; the server never renders it, so the render that " \
                  "brings the order back clears it)",
        "drop-position" => "reorderable tree row drop mark: where a held row would land, before or " \
                           "after this row (poetry--core--tree via setAttribute while a row is held)",
        "drag-reject" => "file-input drag verdict while files the zone cannot take are over it " \
                         "(behaviors/file_drop.js via toggleAttribute, best effort mid-drag)",
        "drag-global" => "file-input files-over-the-window marker in overlay mode " \
                         "(behaviors/file_drop.js via setAttribute; the overlay surface shows on it)",
        "complete" => "OTP complete marker (JS)",
        "completed" => "timeline progress marker (server-rendered)",
        "swiping" => "drawer swipe drag marker (poetry--core--drawer writes it; toast swipe reserved)",
        "snap-points" => "drawer snap-points marker (server-rendered when snap_points: is present; " \
                         "drives the dictionary's full-height sizing, 2026-08-01)",
        "starting-style" => "presence enter hook (presence.js enterPresence - one painted frame, " \
                            "the Base UI transition idiom; Drawer is the first consumer)",
        "ending-style" => "presence exit hook (presence.js exitPresence - rides the whole exit)",
        "swipe-direction" => "toast swipe (reserved)",
        "type" => "questionnaire choice input kind (server-rendered: radio | checkbox)",
        "shortcut" => "questionnaire choice key label (server-rendered; the controller matches " \
                      "keystrokes against it)",
        "motion" => "an app's own motion setting on <html> (consumer-stamped: reduce stills Poetry with " \
                    "the system's motion on, full keeps it under the system's preference; the rule in " \
                    "poetry-core's tokens/aliases.css reads it, and the indeterminate progress bar)"
      }.freeze

      EXTRACTORS = [
        /(?:group-|peer-)?data-\[([a-z-]+)[\]=^~]/, # data-[x], data-[x=v], group-data-[x^=v]
        /(?:group-|peer-)?data-([a-z-]+):/,         # bridge/native variants data-x:
        /\[data-([a-z-]+)[\]=]/                     # arbitrary selectors [&[data-x=v]>svg]
      ].freeze

      def test_every_styled_data_attribute_has_an_emitter
        emitted = JSON.parse(STATE_MANIFEST.read).fetch("attributes")
                      .map { |attribute| attribute.delete_prefix("data-") }
        allowed = (emitted + NON_STATE_ATTRIBUTES.keys).to_set

        offenses = []
        Dir[Poetry::Ui::Engine.root.join("app/components/**/style.rb")].each do |file|
          source = File.read(file)
          EXTRACTORS.each do |extractor|
            source.scan(extractor) do |(name)|
              offenses << "#{file}: data-#{name}" unless allowed.include?(name)
            end
          end
        end

        assert_empty offenses,
                     "dictionaries style data-* attributes nothing emits (the dead-hook bug class) - " \
                     "either wire an emitter, or document the attribute in NON_STATE_ATTRIBUTES:\n" \
                     "#{offenses.uniq.join("\n")}"
      end

      def test_the_state_manifest_is_present_and_sane
        vocabulary = JSON.parse(STATE_MANIFEST.read)

        assert_includes vocabulary.fetch("attributes"), "data-open"
        assert_includes vocabulary.fetch("keys"), "popup-open"
        refute_includes vocabulary.fetch("attributes"), "data-state",
                        "the legacy attribute must never re-enter the vocabulary"
      end
    end
  end
end
