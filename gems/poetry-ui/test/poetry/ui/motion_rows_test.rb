# frozen_string_literal: true

require "test_helper"
require "yaml"
require_relative "../../../rakelib/support/motion_rows"

module Poetry
  module Ui
    # The motion gate (rake test:motion) needs Chrome and stays out of the
    # default chain. Its table and its judgement are plain Ruby, held here:
    # a row that names a preview nobody renders any more, or a judgement
    # that stopped complaining, would otherwise be found only by a gate
    # that had quietly stopped proving anything.
    class MotionRowsTest < Minitest::Test
      Verdict = PoetryMotion::Verdict
      STEPS = %i[press hover context focus key away arrival].freeze

      def rows = PoetryMotion.load_families!

      # A preview answers to its name once the app's classes are all loaded.
      def examples_of(key)
        Rails.application.eager_load!
        ViewComponent::Preview.find("poetry/ui/#{key}")&.examples.to_a
      end

      # -- the table ------------------------------------------------------

      def test_every_family_file_says_rows
        files = Dir[Poetry::Ui.root.join("rakelib/support/motion/*.rb").to_s]

        assert_operator files.size, :>=, 10
        assert_equal files.size, rows.map(&:family).uniq.size
      end

      def test_a_row_names_a_page_that_is_rendered
        blocks = YAML.safe_load_file(Poetry::Ui.root.join("config/component_registry.yml")).fetch("blocks").keys
        missing = rows.reject do |row|
          if row.page.start_with?("/blocks/")
            blocks.include?(row.page.delete_prefix("/blocks/").tr("_", "-"))
          else
            key, _, example = row.page.rpartition("/")
            examples_of(key).include?(example)
          end
        end

        assert_empty(missing.map { |row| "#{row.title} (#{row.page})" })
      end

      # A part that runs one thing with motion and another without takes two
      # rows, and one of them holds it under the preference.
      def test_a_row_is_held_in_states_the_gate_knows_and_its_part_under_the_preference
        held = rows.select { |row| row.states.include?(:preference) }.map { |row| [row.page, row.part] }

        rows.each do |row|
          assert_empty row.states - PoetryMotion::STATES.keys, row.title
          assert_includes held, [row.page, row.part], row.title
        end
      end

      def test_a_part_that_comes_and_goes_takes_steps_the_gate_knows
        opening = rows.select { |row| row.kind == :opens }

        assert_operator opening.size, :>=, 30
        opening.each do |row|
          steps = [*row.before, row.open, row.close]

          assert_empty steps.map(&:first) - STEPS, row.title
          refute_equal :arrival, row.close.first, row.title
        end
      end

      def test_what_a_row_runs_with_motion_is_an_animation_a_transition_or_nothing
        designed = rows.select { |row| row.kind == :opens }.flat_map { |row| [row.entry, row.exit] }.uniq

        assert_empty designed.map(&:class) - [NilClass, String, Hash]
        assert_equal [[:transition]], designed.grep(Hash).map(&:keys).uniq
      end

      def test_the_address_of_a_preview_and_of_a_path
        assert_equal "/previews/poetry/ui/dialog/default", row_at("dialog/default").url
        assert_equal "/blocks/app_shell", row_at("/blocks/app_shell").url
      end

      def test_a_row_left_without_motion_is_held_in_no_state_that_moves
        list = []
        PoetryMotion::Family.new("family", list).opens("later", page: "a/b", part: "p", open: [:arrival],
                                                                close: [:away], motion: false, forms: %i[forced kept])

        assert_equal %i[preference forced], list.first.states
      end

      def test_a_row_with_motion_is_held_in_both_and_in_the_forms_it_names
        list = []
        family = PoetryMotion::Family.new("family", list)
        family.opens("plain", page: "a/b", part: "p", open: [:arrival], close: [:away])
        family.opens("forms", page: "a/b", part: "p", open: [:arrival], close: [:away], forms: %i[forced kept])
        family.declares("thumb", page: "a/b", part: "p", moves: "transform")
        family.declares("shimmer", page: "a/b", part: "p", moves: "shimmer", states: %i[preference motion])
        family.keeps("spinner", page: "a/b", part: "p", runs: "spin")
        family.keeps("pulse", page: "a/b", part: "p", runs: "pulse", states: %i[preference kept])

        assert_equal [%i[preference motion], %i[preference motion forced kept], PoetryMotion::STATES.keys,
                      %i[preference motion], PoetryMotion::STATES.keys, %i[preference kept]], list.map(&:states)
        assert_equal %i[opens opens declares declares keeps keeps], list.map(&:kind)
        assert_equal "family: thumb", list[2].title
      end

      def test_two_rows_of_a_family_cannot_share_a_name
        family = PoetryMotion::Family.new("family", [])
        family.keeps("spinner", page: "a/b", part: "p", runs: "spin")

        error = assert_raises(ArgumentError) { family.keeps("spinner", page: "a/c", part: "q", runs: "spin") }
        assert_equal "two rows are named family: spinner", error.message
      end

      def test_a_filter_keeps_the_rows_whose_title_holds_one_of_its_words
        list = [row_at("a/b", family: "dialogs", name: "Sheet"), row_at("a/b", family: "menus", name: "Select"),
                row_at("a/b", family: "kept", name: "Spinner")]

        assert_equal list, PoetryMotion.only(nil, from: list)
        assert_equal list, PoetryMotion.only(" , ", from: list)
        assert_equal ["dialogs: Sheet", "kept: Spinner"], PoetryMotion.only("dialogs, Spin", from: list).map(&:title)
        assert_empty PoetryMotion.only("nothing", from: list)
      end

      def test_the_states_say_what_the_browser_is_told_and_whether_the_page_is_still
        assert_equal(%i[preference forced], PoetryMotion::STATES.select { |_, facts| facts[:still] }.keys)
        facts = PoetryMotion::STATES.values

        assert_equal(%w[reduce no-preference no-preference reduce], facts.map { |state| state[:media] })
        assert_equal([nil, nil, "reduce", "full"], facts.map { |state| state[:form] })
      end

      # -- a visit that has to be still -----------------------------------

      def test_a_part_drawn_at_rest_and_gone_at_once_holds
        watch = { "events" => [], "frames" => [frame("starting" => true, "top" => 700), frame, frame] }

        assert_empty Verdict.still(watch)
      end

      def test_an_event_on_a_named_part_is_a_complaint_and_names_what_ran
        events = [event("animationstart", "enter", "slot" => "dialog-content"),
                  event("animationend", "enter", "slot" => "dialog-content"),
                  event("transitionrun", "opacity", "slot" => "dialog-content", "pseudo" => "::backdrop")]

        assert_equal ["3 transition or animation events on named parts (animationstart of enter on dialog-content, " \
                      "animationend of enter on dialog-content, transitionrun of opacity on dialog-content::backdrop)"],
                     Verdict.still("events" => events, "frames" => [frame])
      end

      def test_what_a_kept_kind_runs_and_what_an_element_with_no_name_runs_is_not_counted
        events = [event("animationstart", "spin", "slot" => "spinner", "kept" => true),
                  event("transitionrun", "color", "slot" => nil)]

        assert_empty Verdict.still("events" => events, "frames" => [frame])
      end

      def test_a_long_list_of_events_is_said_by_its_first_kinds
        events = %w[a b c d e f].map { |name| event("transitionrun", name, "slot" => "button") }
        events << event("transitionrun", "a", "slot" => "button")

        assert_equal ["7 transition or animation events on named parts (transitionrun of a on button, " \
                      "transitionrun of b on button, transitionrun of c on button, transitionrun of d on button, " \
                      "and 2 more kinds)"], Verdict.still("events" => events, "frames" => [frame])
      end

      def test_a_frame_away_from_rest_after_the_starting_frames_is_a_complaint
        frames = [frame("starting" => true, "top" => 700), frame("top" => 112.4), frame("top" => 100.4), frame]

        assert_equal ["it was drawn 12.4px from rest after its starting frames"],
                     Verdict.still("events" => [], "frames" => frames)
        assert_empty Verdict.still("events" => [], "frames" => [frame("top" => 100.5), frame])
      end

      def test_a_part_that_grows_is_away_from_rest_too
        frames = [frame("height" => 120), frame("width" => 296), frame]

        assert_equal ["it was drawn 80px from rest after its starting frames"],
                     Verdict.still("events" => [], "frames" => frames)
      end

      def test_a_frame_fainter_than_rest_is_a_complaint
        frames = [frame("opacity" => 0.254), frame("opacity" => 0.9), frame]

        assert_equal ["it was drawn at 0.25 of its opacity at rest"], Verdict.still("events" => [], "frames" => frames)
        assert_empty Verdict.still("events" => [], "frames" => [frame("opacity" => 0.995), frame])
      end

      def test_a_part_never_drawn_open_without_its_starting_style_proves_nothing
        complaint = ["no frame drew it open without its starting style"]

        assert_equal complaint, Verdict.still("events" => [], "frames" => [])
        assert_equal complaint, Verdict.still("events" => [], "frames" => [frame("starting" => true)])
        assert_equal complaint, Verdict.still("events" => [], "frames" => [frame("open" => false)])
      end

      def test_a_frame_drawn_after_it_was_told_to_close_is_a_complaint
        closing = frame("open" => false, "closed" => true, "opacity" => 0.5)

        assert_equal ["it was drawn on 2 frames after it was told to close"],
                     Verdict.still("events" => [], "frames" => [frame, closing, closing])
      end

      def test_every_complaint_of_a_still_visit_is_given
        watch = { "events" => [event("animationstart", "exit", "slot" => "sheet-content")],
                  "frames" => [frame("left" => 300), frame, frame("open" => false, "closed" => true)] }

        assert_equal 3, Verdict.still(watch).size
      end

      # -- a visit with motion --------------------------------------------

      def test_an_entry_and_an_exit_that_ran_whole_hold
        events = [*whole("animation", "enter", "open", 0.15), *whole("animation", "exit", "close", 0.3)]

        assert_empty Verdict.moved({ "events" => events }, entry: "enter", exit: "exit")
      end

      def test_a_transition_is_named_by_its_property
        height = { transition: "height" }
        events = [*whole("transition", "height", "open", 0.2), own("transitionrun", "height", "close", declared: 0.2)]

        assert_equal ["its exit, the transition of height, never ended"],
                     Verdict.moved({ "events" => events }, entry: height, exit: height)
      end

      def test_an_entry_that_never_started_was_cut_short_never_ended_or_ran_short
        whole = whole("animation", "enter", "open", 0.15)
        cut = [whole.first, own("animationcancel", "enter", "open", elapsed: 0.04), whole.last]
        short = [whole.first, own("animationend", "enter", "open", elapsed: 0.1004)]
        near = [whole.first, own("animationend", "enter", "open", elapsed: 0.1515)]

        assert_equal ["its entry, the animation enter, never started"], moved([], entry: "enter")
        assert_equal ["its entry, the animation enter, never started"], moved([whole.last], entry: "enter")
        assert_equal ["its entry, the animation enter, was cut short"], moved(cut, entry: "enter")
        assert_equal ["its entry, the animation enter, never ended"], moved([whole.first], entry: "enter")
        assert_equal ["its entry, the animation enter, ran 0.1s of the 0.15s it declares"], moved(short, entry: "enter")
        assert_empty moved(near, entry: "enter")
      end

      def test_only_the_parts_own_events_of_the_phase_and_the_name_are_read
        events = [*whole("animation", "enter", "open", 0.15),
                  own("animationstart", "exit", "open", declared: 9),
                  own("transitionrun", "enter", "open", declared: 9),
                  event("animationcancel", "enter", "phase" => "open", "own" => false),
                  event("animationcancel", "enter", "phase" => "open", "own" => true, "pseudo" => "::backdrop"),
                  own("animationcancel", "enter", "close"), own("animationcancel", "enter", "before")]

        assert_empty moved(events, entry: "enter")
      end

      def test_an_entry_where_none_is_designed_is_a_complaint
        events = [own("animationstart", "enter", "open", declared: 0.15),
                  own("transitionrun", "opacity", "open", declared: 0.1),
                  own("transitionend", "opacity", "close", elapsed: 0.1)]

        assert_equal ["an entry ran where none is designed (enter, opacity)"], moved(events, entry: nil)
        assert_empty moved([event("animationstart", "enter", "phase" => "open", "own" => false)], entry: nil)
        assert_empty moved([own("transitionend", "opacity", "open", elapsed: 0.1)], entry: nil)
        assert_equal ["an exit ran where none is designed (exit)"],
                     Verdict.moved({ "events" => [own("animationstart", "exit", "close", declared: 0.1)] },
                                   entry: nil, exit: nil)
      end

      # -- a part that is always there ------------------------------------

      def test_a_part_that_declares_nothing_that_lasts_is_still
        assert_empty Verdict.declares_none(reading("none", 0, "none"))
        assert_empty Verdict.declares_none(reading("all", 0, "none"))
        assert_empty Verdict.declares_none(reading("none", 0.15, "none"))
        assert_equal ["it declares a transition of transform, translate over 0.15s"],
                     Verdict.declares_none(reading("transform, translate", 0.15, "none"))
        assert_equal ["it declares the animation enter"], Verdict.declares_none(reading("none", 0, "enter"))
        assert_equal 2, Verdict.declares_none(reading("all", 0.2, "pulse")).size
        assert_equal ["the part is not in the page"], Verdict.declares_none("found" => false)
      end

      def test_a_part_is_seen_to_declare_what_its_row_names_where_motion_is_allowed
        assert_empty Verdict.declares_motion(reading("transform, translate", 0.15, "none"), "translate")
        assert_empty Verdict.declares_motion(reading("all", 0.15, "none"), "width")
        assert_empty Verdict.declares_motion(reading("none", 0, "fade, enter"), "enter")
        assert_equal ["the part is not in the page"], Verdict.declares_motion({ "found" => false }, "all")
        assert_equal ["it declares no transform (transition of color, box-shadow over 0.15s, animation none): " \
                      "the row would hold whatever the styles said"],
                     Verdict.declares_motion(reading("color, box-shadow", 0.15, "none"), "transform")
        assert_equal 1, Verdict.declares_motion(reading("transform", 0, "none"), "transform").size
        assert_equal 1, Verdict.declares_motion(reading("none", 0, "entering"), "enter").size
      end

      def test_a_kept_part_runs_the_animation_its_row_names
        spinning = [{ "name" => "enter", "state" => "finished" }, { "name" => "spin", "state" => "running" }]

        assert_empty Verdict.keeps(spinning, "spin")
        assert_equal ["its pulse animation is not running (enter finished, spin running)"],
                     Verdict.keeps(spinning, "pulse")
        assert_equal ["its enter animation is not running (enter finished, spin running)"],
                     Verdict.keeps(spinning, "enter")
        assert_equal ["its spin animation is not running (nothing is)"], Verdict.keeps([], "spin")
      end

      def test_an_animation_that_follows_a_scroll_is_kept_in_any_state
        fade = [{ "name" => "scroll-fade-reveal-b", "state" => "finished", "scroll" => true },
                { "name" => "enter", "state" => "finished", "scroll" => false }]

        assert_empty Verdict.keeps(fade, "scroll-fade-reveal-b")
        assert_equal ["its enter animation is not running (scroll-fade-reveal-b finished, enter finished)"],
                     Verdict.keeps(fade, "enter")
      end

      private

      def row_at(page, family: "family", name: "row")
        PoetryMotion::Row.new(family: family, name: name, page: page)
      end

      def frame(changes = {})
        { "top" => 100, "left" => 200, "width" => 300, "height" => 200, "opacity" => 1, "starting" => false,
          "open" => true, "closed" => false }.merge(changes)
      end

      def event(type, what, fields = {})
        { "type" => type, "what" => what, "slot" => "part", "pseudo" => "", "kept" => false, "own" => false,
          "phase" => "open", "elapsed" => 0, "declared" => nil }.merge(fields)
      end

      def own(type, what, phase, declared: nil, elapsed: 0)
        event(type, what, "own" => true, "phase" => phase, "declared" => declared, "elapsed" => elapsed)
      end

      # The event that starts an animation or a transition, and the one that
      # ends it after the whole of what it declares.
      def whole(kind, what, phase, seconds)
        [own(kind == "animation" ? "animationstart" : "transitionrun", what, phase, declared: seconds),
         own("#{kind}end", what, phase, elapsed: seconds)]
      end

      def moved(events, entry:)
        Verdict.moved({ "events" => events }, entry: entry, exit: nil)
      end

      def reading(property, seconds, animation)
        { "found" => true, "property" => property, "seconds" => seconds, "animation" => animation }
      end
    end
  end
end
