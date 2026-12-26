# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module Drawer
      class ComponentTest < ViewComponent::TestCase
        def render_drawer(**, &block)
          block ||= lambda { |drawer|
            drawer.with_trigger { "Open" }
            drawer.with_title { "Move goal" }
            "body"
          }
          render_inline(Component.new(**), &block)
        end

        def test_the_drawer_is_a_native_dialog_on_the_drawer_controller
          html = render_drawer

          root = html.css('[data-slot="drawer"]').first

          assert_includes root["data-controller"], "poetry--core--drawer"
          assert_equal "down", root["data-poetry--core--drawer-direction-value"]
          dialog = html.css("dialog").first

          assert_equal "drawer-content", dialog["data-slot"]
          assert dialog["data-closed"], "server-rendered closed"
          assert_equal dialog["aria-labelledby"], html.css("h2").first["id"]
        end

        def test_the_swipe_wiring_and_vocabulary_land_on_the_dialog
          html = render_drawer

          dialog = html.css("dialog").first

          assert_equal "down", dialog["data-swipe-direction"]
          %w[pointerdown->poetry--core--drawer#swipeStart pointermove->poetry--core--drawer#swipeMove
             pointerup->poetry--core--drawer#swipeEnd pointercancel->poetry--core--drawer#swipeCancel
             cancel->poetry--core--drawer#close].each do |action|
            assert_includes dialog["data-action"], action
          end
          assert_includes dialog["class"], "data-swiping:duration-0"
          assert_includes dialog["class"], "data-ending-style:transform-(--closed-transform)"
        end

        def test_the_trigger_opens_the_drawer_controller_not_the_dialog_one
          html = render_drawer

          trigger = html.css("button").first

          assert_includes trigger["data-action"], "poetry--core--drawer#open",
                          "the inherited trigger slot must wire the SUBCLASS controller"
          assert_not_includes trigger["data-action"].to_s, "poetry--core--dialog#open"
        end

        def test_direction_maps_the_edge_chrome_and_movement_axis
          html = render_drawer(direction: :right)

          dialog = html.css("dialog").first

          assert_equal "right", dialog["data-swipe-direction"]
          # The corner/edge chrome rides the per-direction theme rule; the
          # movement-axis var mapping stays inline (mechanism).
          assert_includes dialog["class"], "cn-drawer-direction-right"
          assert_includes dialog["class"], "[--translate-x:var(--drawer-swipe-movement-x,0px)]"
        end

        def test_the_swipe_handle_is_opt_in_and_decorative
          plain = render_drawer

          assert_empty plain.css('[data-slot="drawer-swipe-handle"]')

          with_handle = render_drawer(show_swipe_handle: true)
          handle = with_handle.css('[data-slot="drawer-swipe-handle"]').first

          assert_equal "true", handle["aria-hidden"]
          assert_includes handle["class"], "touch-none", "the browser must not steal the drag for scroll"
        end

        # The pill is the bottom sheet's horizontal grip; an edge panel drew
        # it as a bar across its top. Now it raises, as the snap points do.
        def test_the_swipe_handle_is_the_bottom_sheets_alone
          %i[left right up].each do |direction|
            error = assert_raises(ArgumentError) { render_drawer(show_swipe_handle: true, direction: direction) }

            assert_match(/direction: :down only/, error.message)
          end

          bottom = render_drawer(show_swipe_handle: true, direction: :down)

          assert_equal 1, bottom.css('[data-slot="drawer-swipe-handle"]').size
        end

        def test_a_drawer_requires_its_title
          assert_raises(ArgumentError) do
            render_inline(Component.new) { |drawer| drawer.with_trigger { "Open" } }
          end
        end

        def test_the_root_wrapper_never_wears_the_direction_chrome
          html = render_drawer(class: "my-drawer")

          root = html.css('[data-slot="drawer"]').first
          root_classes = (root["class"] || "").split

          # The resolver renders the direction variant at the dictionary
          # root; it belongs to the <dialog> only. On the in-flow wrapper
          # the themed border drew a line across the docs mounts and
          # w-full broke their centering (2026-08-01 browser pass).
          assert_empty root_classes.grep(/drawer-direction|w-full|mt-auto/),
                       "direction chrome leaked onto the non-visual root"
          assert_includes root_classes, "my-drawer", "caller classes still land on the root"
          dialog_classes = html.css("dialog").first["class"].split

          assert_includes dialog_classes, "cn-drawer-direction-down"
          assert_includes dialog_classes, "mt-auto"
        end

        # A drawer opened from inside another is a descendant of that one's
        # <dialog>, and a custom property is inherited: whatever its own
        # classes leave unset, it reads from the outer drawer. So each
        # direction states the axis it does not move on, and a bottom
        # drawer, the one direction that reads a snap offset, states its
        # own while it has no snap points. Where the drawers then stand is
        # held in a browser.
        def test_each_direction_states_both_axes_and_a_bottom_drawer_its_own_snap_offset
          still = { down: "[--translate-x:0px]", up: "[--translate-x:0px]",
                    left: "[--translate-y:0px]", right: "[--translate-y:0px]" }

          Component::DIRECTIONS.each do |direction|
            names = render_drawer(direction: direction).at_css("dialog")["class"].split
            axes = names.grep(/\A\[--translate-[xy]:/).map { |name| name[/--translate-[xy]/] }

            assert_equal %w[--translate-x --translate-y], axes.sort, "#{direction} sets each axis once"
            assert_includes names, still.fetch(direction), "#{direction} does not move on the other axis"
            assert_equal direction == :down, names.include?("not-data-snap-points:[--drawer-snap-point-offset:0px]"),
                         "only a bottom drawer reads a snap offset, so only it states one"
            assert_empty names.grep(/\A\[--drawer-snap-point-offset:/), "and never for a sheet with snap points"
          end
        end

        # The class is the same on a sheet with snap points: it speaks only
        # for a dialog without the data-snap-points attribute. The offset a
        # sheet with snap points rests by is written on its dialog's style
        # by the controller, and nothing of it is rendered.
        def test_a_sheet_with_snap_points_wears_the_same_classes_as_a_plain_one
          plain, snapped = [{}, { snap_points: [0.5, 1] }].map do |options|
            render_drawer(**options).at_css("dialog")["class"]
          end

          assert_equal plain, snapped
          assert_nil render_drawer(snap_points: [0.5, 1]).at_css("dialog")["style"], "no offset is rendered"
        end

        # A drawer has no class of its own for a person who asked for reduced
        # motion: the rule that stills every named part stills it, and steps
        # aside where an app says data-motion="full", which a class written
        # for the system's setting could not.
        def test_no_drawer_wears_a_class_of_its_own_for_reduced_motion
          kinds = [{}, { direction: :right }, { snap_points: [0.5, 1] }, { modal: false }, { overscroll: true }]

          kinds.each do |options|
            names = render_drawer(**options).at_css("dialog")["class"].split

            assert_empty names.grep(/motion-reduce:|motion-safe:/), options.inspect
            assert_includes names, "duration-450", "and it keeps the time its entry takes"
          end
        end

        # The backdrop fades with the drawer: clear under the starting and
        # the ending style, as the drawer is out of the window under both,
        # over the drawer's own time and curve, and out over the exit's own
        # length. At rest it is still one less the swipe's progress, with no
        # transition while a swipe moves it.
        def test_the_backdrop_fades_with_the_drawer_and_still_follows_a_swipe
          fade = %w[data-starting-style:backdrop:opacity-0 data-ending-style:backdrop:opacity-0
                    data-ending-style:backdrop:duration-[calc(var(--drawer-swipe-strength,1)*400ms)]
                    backdrop:transition-opacity backdrop:duration-450 backdrop:ease-[cubic-bezier(0.22,1,0.36,1)]]
          swipe = %w[backdrop:opacity-[calc(1-var(--drawer-swipe-progress,0))] data-swiping:backdrop:transition-none]

          [{}, { direction: :right }, { snap_points: [0.5, 1] }, { overscroll: true }].each do |options|
            names = render_drawer(**options).at_css("dialog")["class"].split

            assert_empty (fade + swipe) - names, options.inspect
            assert_includes names, "ease-[cubic-bezier(0.22,1,0.36,1)]", "the curve is the drawer's own"
            assert_includes names, "data-ending-style:duration-[calc(var(--drawer-swipe-strength,1)*400ms)]",
                            "and the exit's length is"
          end
        end

        def test_the_direction_geometry_reads_the_theme_inset
          dialog = render_drawer(direction: :right).css("dialog").first["class"]

          # Upstream's --drawer-inset contract (default 0px = flush): a
          # theme floats the drawer off the viewport edges by setting the
          # var (rhea/mira/luma/maia ship --spacing(2), like their source
          # styles); the closed transform travels the extra inset so the
          # exit still clears the viewport.
          assert_includes dialog, "mr-(--drawer-inset,0px)"
          assert_includes dialog, "my-(--drawer-inset,0px)"
          assert_includes dialog,
                          "[--closed-transform:translate3d(calc(100%+var(--drawer-inset,0px)+2px),0,0)]"
        end

        def test_bottom_sheets_size_to_content_not_the_max_height_cap
          down = render_drawer.css("dialog").first["class"].split

          # h-fit, never h-auto: the UA :modal sets top:0 AND bottom:0, and
          # an abspos box with both insets and height:auto SOLVES height to
          # fill (CSS2 10.6.4) - h-auto blew every bottom sheet up to its
          # max-h cap (2026-08-01 browser pass, one-line body 557px tall).
          assert_includes down, "h-fit"
          refute_includes down, "h-auto"
          right = render_drawer(direction: :right).css("dialog").first["class"].split

          assert_includes right, "h-auto", "edge panels DO fill the viewport axis"
        end

        def test_non_modal_restates_the_top_layer_positioning_and_wires_esc
          html = render_drawer(modal: false, direction: :right)

          root = html.css('[data-slot="drawer"]').first

          assert_equal "false", root["data-poetry--core--drawer-modal-value"]
          dialog = html.css("dialog").first
          classes = dialog["class"].split

          # show() skips the top layer, so the UA :modal fixed/inset:0
          # must be explicit for the direction margins to keep working.
          assert_includes classes, "fixed"
          assert_includes classes, "inset-0"
          assert_includes classes, "z-50"
          # No cancel event outside the top layer - Esc rides keydown.
          assert_includes dialog["data-action"], "keydown->poetry--core--drawer#escapeClose"
        end

        def test_modal_drawers_keep_the_top_layer_contract_unchanged
          html = render_drawer
          dialog = html.css("dialog").first

          refute_includes dialog["class"].split, "fixed"
          refute_includes dialog["data-action"], "escapeClose"
          assert_equal "true", html.css('[data-slot="drawer"]').first["data-poetry--core--drawer-modal-value"]
        end

        def test_snap_points_stamp_the_sizing_attribute_and_the_value
          html = render_drawer(snap_points: ["31rem", 1])

          dialog = html.css("dialog").first

          assert dialog.key?("data-snap-points"), "the dictionary's full-height sizing hook"
          root = html.css('[data-slot="drawer"]').first

          assert_equal '["31rem",1]', root["data-poetry--core--drawer-snap-points-value"]
        end

        def test_snap_points_teach_their_bounds
          error = assert_raises(ArgumentError) do
            render_drawer(snap_points: [0.4], direction: :right)
          end

          assert_match(/:down only/, error.message)
          error = assert_raises(ArgumentError) { render_drawer(snap_points: [0, "31vh"]) }

          assert_match(/fractions in \(0, 1\]/, error.message)
        end

        # A drag is never the only way between snap points: the handle is a
        # button there, whether or not the grab pill was asked for.
        def test_a_sheet_with_snap_points_has_a_button_for_its_handle
          html = render_drawer(snap_points: ["31rem", 1])
          handle = html.css('[data-slot="drawer-swipe-handle"]').first

          assert_equal %w[button button], [handle.name, handle["type"]]
          assert_equal "Change the drawer's height", handle["aria-label"]
          assert_nil handle["aria-hidden"], "a control is never hidden from assistive technology"
          assert_includes handle["data-action"], "click->poetry--core--drawer#stepSnap"
          assert_includes handle["data-action"], "keydown->poetry--core--drawer#snapKeydown"
          assert_includes handle["class"], "cn-drawer-swipe-handle"
          assert_includes handle["class"], "focus-visible:ring-1"
        end

        def test_a_sheet_with_snap_points_says_its_moves_and_follows_focus
          html = render_drawer(snap_points: ["31rem", 1])

          assert_equal "Height {point} of {count}",
                       html.css('[data-slot="drawer"]').first["data-poetry--core--drawer-snap-announcement-value"]
          assert_includes html.css("dialog").first["data-action"], "focusin->poetry--core--drawer#revealFocused"
        end

        def test_asking_for_the_grab_pill_on_a_snapped_sheet_renders_one_handle
          html = render_drawer(snap_points: [0.5, 1], show_swipe_handle: true)

          assert_equal ["button"], html.css('[data-slot="drawer-swipe-handle"]').map(&:name)
        end

        def test_plain_drawers_carry_no_snap_surface
          html = render_drawer
          dialog = html.css("dialog").first
          root = html.css('[data-slot="drawer"]').first

          refute dialog.key?("data-snap-points")
          assert_nil root["data-poetry--core--drawer-snap-points-value"]
          assert_nil root["data-poetry--core--drawer-snap-announcement-value"]
          refute_includes dialog["data-action"], "revealFocused"
          assert_equal ["div"],
                       render_drawer(show_swipe_handle: true).css('[data-slot="drawer-swipe-handle"]').map(&:name)
        end

        # The inherited option reaches the drawer's OWN controller, modal
        # or not, and the popup is still rendered closed.
        def test_open_hands_the_drawer_controller_its_value
          html = render_drawer(open: true)
          root = html.css('[data-slot="drawer"]').first

          assert_equal "true", root["data-poetry--core--drawer-server-open-value"]
          assert_nil root["data-poetry--core--dialog-server-open-value"]
          refute html.css("dialog").first.key?("open")
          assert_nil render_drawer.css('[data-slot="drawer"]').first["data-poetry--core--drawer-server-open-value"]
          assert_equal "true", render_drawer(open: true, modal: false)
            .css('[data-slot="drawer"]').first["data-poetry--core--drawer-server-open-value"]
        end

        def test_the_parents_show_close_button_is_hidden_from_the_contract
          # A Drawer renders no corner X (source parity), so the inherited
          # Dialog option must not project - a listed option the template
          # ignores would be a contract lie.
          refute_includes Component.option_attributes, :show_close_button
          assert_includes Poetry::Ui::Sheet::Component.option_attributes, :show_close_button
        end

        # -- overscroll ------------------------------------------------------------------

        OVERSCROLL_SURFACE = %w[overflow-visible after:pointer-events-none after:absolute after:bg-inherit].freeze
        OVERSCROLL_EDGES = {
          down: %w[after:inset-x-0 after:top-full after:h-(--drawer-bleed,0px)],
          up: %w[after:inset-x-0 after:bottom-full after:h-(--drawer-bleed,0px)],
          left: %w[after:inset-y-0 after:right-full after:w-(--drawer-bleed,0px)],
          right: %w[after:inset-y-0 after:left-full after:w-(--drawer-bleed,0px)]
        }.freeze

        # A caller who says nothing of overscroll gets the markup a drawer
        # always rendered: the same bytes as one told it does not give, with
        # no value, no stamp and no class of the give anywhere.
        def test_a_drawer_told_nothing_of_overscroll_renders_as_one_that_does_not_give
          untold, told = [{}, { overscroll: false }].map do |options|
            render_inline(Component.new(id: "d", show_swipe_handle: true, **options)) do |drawer|
              drawer.with_trigger { "Open" }
              drawer.with_title { "Move goal" }
              "body"
            end.to_html
          end

          assert_equal untold, told
          html = Nokogiri::HTML5.fragment(untold)

          assert_empty html.css("[data-overscroll], [data-poetry--core--drawer-overscroll-value]")
          assert_empty html.at_css("dialog")["class"].split.grep(/overflow-visible|after:|drawer-bleed/)
        end

        def test_a_drawer_that_does_not_give_keeps_the_attributes_and_classes_it_had
          Component::DIRECTIONS.each do |direction|
            html = render_drawer(direction: direction)
            dialog = html.at_css("dialog")

            assert_equal %w[data-slot class data-swipe-direction data-closed aria-labelledby
                            data-action data-poetry--core--drawer-target], dialog.keys
            assert_equal "#{Style.css(:content)} #{Style.direction(direction)}", dialog["class"]
            assert_equal %w[data-slot data-component data-controller data-poetry--core--drawer-dismissible-value
                            data-poetry--core--drawer-direction-value data-poetry--core--drawer-modal-value],
                         html.at_css('[data-slot="drawer"]').keys
          end
        end

        def test_overscroll_hands_the_controller_its_value_and_marks_the_popup
          html = render_drawer(overscroll: true)
          dialog = html.at_css("dialog")

          assert_equal "true", html.at_css('[data-slot="drawer"]')["data-poetry--core--drawer-overscroll-value"]
          assert_equal "", dialog["data-overscroll"]
          assert_equal %w[data-slot class data-swipe-direction data-closed aria-labelledby
                          data-action data-poetry--core--drawer-target data-overscroll], dialog.keys
        end

        def test_a_drawer_asked_not_to_give_carries_no_value_and_no_mark
          html = render_drawer(overscroll: false)

          refute html.at_css('[data-slot="drawer"]').key?("data-poetry--core--drawer-overscroll-value"),
                 "absent, never \"false\""
          refute html.at_css("dialog").key?("data-overscroll")
        end

        # The popup's overflow shows and its ::after continues the surface
        # past the edge the direction anchors, by the theme's --drawer-bleed.
        def test_overscroll_continues_the_surface_past_the_anchored_edge_of_each_direction
          OVERSCROLL_EDGES.each do |direction, edge|
            classes = render_drawer(overscroll: true, direction: direction).at_css("dialog")["class"].split
            gives = OVERSCROLL_SURFACE + edge

            assert_equal gives, classes.last(gives.size), direction.to_s
            assert_equal "#{Style.css(:content)} #{Style.direction(direction)}".split, classes - gives, direction.to_s
            assert_empty classes & (OVERSCROLL_EDGES.values.flatten - edge), "another direction's edge on #{direction}"
          end
        end

        def test_overscroll_keeps_the_popups_class_to_single_spaces_modal_or_not
          [true, false].each do |modal|
            names = render_drawer(overscroll: true, modal: modal).at_css("dialog")["class"]

            assert_equal names.split.join(" "), names
            assert_equal !modal, names.split.include?("fixed")
            assert_includes names.split, "overflow-visible"
          end
        end

        def test_overscroll_goes_with_snap_points_and_with_a_drawer_the_server_opens
          html = render_drawer(overscroll: true, snap_points: [0.5, 1], open: true)
          root = html.at_css('[data-slot="drawer"]')
          dialog = html.at_css("dialog")

          assert_equal %w[true true [0.5,1]],
                       root.to_h.values_at("data-poetry--core--drawer-overscroll-value",
                                           "data-poetry--core--drawer-server-open-value",
                                           "data-poetry--core--drawer-snap-points-value")
          assert_equal ["", ""], dialog.to_h.values_at("data-snap-points", "data-overscroll")
        end

        # The give is a feel and never the way out: the cancel event (Escape),
        # the backdrop's click and a wired close button are wired as before.
        def test_a_drawer_that_gives_keeps_its_other_ways_to_close
          close = %(<button data-action="click->poetry--core--drawer#close">Close</button>).html_safe
          plain, gives = [false, true].map do |overscroll|
            render_inline(Component.new(overscroll: overscroll)) do |drawer|
              drawer.with_title { "Move goal" }
              drawer.with_footer { close }
              "body"
            end
          end

          assert_equal plain.at_css("dialog")["data-action"], gives.at_css("dialog")["data-action"]
          assert_includes gives.at_css("dialog")["data-action"], "cancel->poetry--core--drawer#close"
          assert_includes gives.at_css("dialog")["data-action"], "click->poetry--core--drawer#backdropClose"
          assert_equal "true", gives.at_css('[data-slot="drawer"]')["data-poetry--core--drawer-dismissible-value"]
          assert_equal 1, gives.css('[data-slot="drawer-footer"] button[data-action$="drawer#close"]').size
        end

        # -- the edges -------------------------------------------------------------------

        def test_the_panel_names_its_description_only_when_it_has_one
          described = render_drawer do |drawer|
            drawer.with_title { "Move goal" }
            drawer.with_description { "Set your daily activity goal." }
            "body"
          end

          assert_equal described.at_css('[data-slot="drawer-description"]')["id"],
                       described.at_css("dialog")["aria-describedby"]
          refute render_drawer.at_css("dialog").key?("aria-describedby")
        end

        def test_a_modal_panels_class_is_the_content_and_its_direction_with_nothing_between
          names = render_drawer.at_css("dialog")["class"]

          assert_equal names.split.join(" "), names
          assert_includes names.split, "cn-drawer-direction-down"
        end

        def test_snap_points_are_a_list_of_fractions_up_to_one_and_lengths_in_px_or_rem
          accepted = [[0.4, 1], ["31rem", "400px"], [0.5, "12.5rem"]]
          refused = ["31rem", [0], [-0.5], [1.5], ["31vh"], [0.4, "31vh"], [nil]]

          accepted.each { |points| assert render_drawer(snap_points: points).at_css("dialog[data-snap-points]") }
          refused.each do |points|
            error = assert_raises(ArgumentError, points.inspect) { render_drawer(snap_points: points) }

            assert_match(/fractions in \(0, 1\]/, error.message)
          end
        end

        # -- the previews ----------------------------------------------------------------

        # The previews are the docs' examples and the pictures' pages: the
        # words each one shows, and the option it is there to show.
        def test_the_default_preview_is_a_bottom_sheet_with_its_grab_pill_a_description_and_a_footer_button
          html = render_preview(:default, from: Preview)

          assert_equal ["Open drawer", "Move goal", "Set your daily activity goal.",
                        "Drag the handle down to dismiss.", "Submit"], said(html)
          assert_equal ["down", %w[div]], [html.at_css("dialog")["data-swipe-direction"], handles(html)]
          assert_equal 1, html.css('[data-slot="drawer-footer"] button').size
        end

        def test_each_edge_preview_opens_from_its_trigger_onto_a_titled_panel_that_leaves_by_its_edge
          shown = %i[right_edge top_sheet left_edge].map do |example|
            html = render_preview(example, from: Preview)
            [html.at_css("dialog")["data-swipe-direction"], handles(html), *said(html)]
          end

          assert_equal [["right", [], "Open panel", "Filters", nil, "Swipe right to dismiss.", nil],
                        ["up", [], "Open notice", "Service notice", nil, "Swipe up to dismiss.", nil],
                        ["left", [], "Open navigation", "Navigate", nil, "Swipe left to dismiss.", nil]], shown
        end

        def test_the_non_modal_preview_opens_a_drawer_that_leaves_the_page_in_reach
          html = render_preview(:non_modal, from: Preview)

          assert_equal ["Open player", "Now playing", nil, "The page stays interactive behind this drawer.", nil],
                       said(html)
          assert_equal "false", html.at_css('[data-slot="drawer"]')["data-poetry--core--drawer-modal-value"]
          assert_includes html.at_css("dialog")["data-action"], "keydown->poetry--core--drawer#escapeClose"
        end

        def test_the_snap_points_preview_rests_at_two_heights_and_has_a_button_for_its_handle
          html = render_preview(:with_snap_points, from: Preview)

          assert_equal ["Open details", "Details", nil,
                        "Drag the handle or press it - the sheet settles at 40% or full height.", nil], said(html)
          assert_equal "[0.4,1]", html.at_css('[data-slot="drawer"]')["data-poetry--core--drawer-snap-points-value"]
          assert_equal %w[button], handles(html)
        end

        def test_the_overscroll_preview_is_a_sheet_that_gives_with_its_grab_pill_a_trigger_and_a_description
          html = render_preview(:overscroll, from: Preview)
          dialog = html.at_css("dialog")

          assert_equal ["Open sheet", "Now playing", "A sheet that gives when it is pulled up.",
                        "Drag the handle up: the sheet gives a little and springs back.", nil], said(html)
          assert_equal ["true", "", "down"],
                       [html.at_css('[data-slot="drawer"]')["data-poetry--core--drawer-overscroll-value"],
                        *dialog.to_h.values_at("data-overscroll", "data-swipe-direction")]
          assert_equal %w[div], handles(html)
          assert_equal dialog.at_css('[data-slot="drawer-description"]')["id"], dialog["aria-describedby"]
        end

        def test_the_server_opened_preview_arrives_open_with_no_trigger_and_keeps_its_pill_and_its_footer_button
          html = render_preview(:opened_by_the_server, from: Preview)

          assert_equal [nil, "Cookie settings", "This page arrived with its drawer open.",
                        "Drag the handle down to dismiss.", "Save"], said(html)
          assert_equal "true", html.at_css('[data-slot="drawer"]')["data-poetry--core--drawer-server-open-value"]
          assert_equal %w[div], handles(html)
          assert_equal 1, html.css('[data-slot="drawer"] button').size
        end

        private

        # What a rendered drawer says: the words of its trigger, its title,
        # its description, its body and its footer, nil for a part it has
        # none of.
        def said(html)
          ['[data-slot="drawer"] > button', '[data-slot="drawer-title"]', '[data-slot="drawer-description"]',
           '[data-slot="drawer-body"]', '[data-slot="drawer-footer"]'].map { |part| html.at_css(part)&.text&.strip }
        end

        # The element of each handle the popup holds: a div for the grab
        # pill, a button on a sheet with snap points.
        def handles(html)
          html.css('dialog [data-slot="drawer-swipe-handle"]').map(&:name)
        end
      end
    end
  end
end
