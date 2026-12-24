# frozen_string_literal: true

module Poetry
  module Ui
    module Drawer
      # The Drawer preview: the bottom sheet with its grab handle (the
      # gesture's discoverability affordance), and a right-edge panel.
      # Previews render CLOSED (the trigger page, the Dialog convention);
      # the dommy tier drives the open/swipe behavior.
      class Preview < Poetry::Core::Preview::Base
        def default
          render_component(show_swipe_handle: true) do |drawer|
            drawer.with_trigger { "Open drawer" }
            drawer.with_title { "Move goal" }
            drawer.with_description { "Set your daily activity goal." }
            drawer.with_footer do
              embed(Poetry::Ui::Button::Component.new.with_content("Submit"))
            end
            "Drag the handle down to dismiss."
          end
        end

        def right_edge
          render_component(direction: :right) do |drawer|
            drawer.with_trigger { "Open panel" }
            drawer.with_title { "Filters" }
            "Swipe right to dismiss."
          end
        end

        def top_sheet
          render_component(direction: :up) do |drawer|
            drawer.with_trigger { "Open notice" }
            drawer.with_title { "Service notice" }
            "Swipe up to dismiss."
          end
        end

        def left_edge
          render_component(direction: :left) do |drawer|
            drawer.with_trigger { "Open navigation" }
            drawer.with_title { "Navigate" }
            "Swipe left to dismiss."
          end
        end

        # modal: false keeps the page interactive behind the drawer -
        # Esc rides its own keydown exit (a non-modal dialog never fires
        # cancel).
        def non_modal
          render_component(modal: false) do |drawer|
            drawer.with_trigger { "Open player" }
            drawer.with_title { "Now playing" }
            "The page stays interactive behind this drawer."
          end
        end

        # snap_points: the swipe physics settle at fractional heights, and
        # the handle is a button, so a press or the arrow keys move the
        # sheet between them too.
        def with_snap_points
          render_component(snap_points: [0.4, 1]) do |drawer|
            drawer.with_trigger { "Open details" }
            drawer.with_title { "Details" }
            "Drag the handle or press it - the sheet settles at 40% or full height."
          end
        end

        # overscroll: true - a drag up against the open edge gives a little
        # and springs back, and the sheet's surface continues below the
        # window's edge, so no gap opens under it.
        def overscroll
          render_component(overscroll: true, show_swipe_handle: true) do |drawer|
            drawer.with_trigger { "Open sheet" }
            drawer.with_title { "Now playing" }
            drawer.with_description { "A sheet that gives when it is pulled up." }
            "Drag the handle up: the sheet gives a little and springs back."
          end
        end

        # open: true - the server decides the drawer is open, so it slides
        # up when the page arrives. It needs no trigger.
        def opened_by_the_server
          render_component(open: true, show_swipe_handle: true) do |drawer|
            drawer.with_title { "Cookie settings" }
            drawer.with_description { "This page arrived with its drawer open." }
            drawer.with_footer do
              embed(Poetry::Ui::Button::Component.new.with_content("Save"))
            end
            "Drag the handle down to dismiss."
          end
        end
      end
    end
  end
end
