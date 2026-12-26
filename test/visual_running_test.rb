# frozen_string_literal: true

require "test_helper"
require_relative "../tools/visual/running"
require_relative "../gems/poetry-ui/rakelib/support/motion_rule"

# What a browser walk makes of the motion it finds on a page under the
# reduced-motion preference: which of the things that moved it fails on,
# and how it says them.
class VisualRunningTest < Minitest::Test
  Running = Visual::Running

  # -- the kinds that stay ------------------------------------------------------

  def test_the_kinds_that_stay_are_the_ones_poetrys_rule_spares
    assert_equal PoetryMotion::KEPT, Running::KEPT
  end

  def test_an_element_is_kept_by_a_kind_it_wears_however_the_class_is_spelled
    kept = ["animate-spin", "size-4 animate-spin", "motion-reduce:animate-pulse", "animate-caret-blink",
            "scroll-fade-reveal-b overflow-auto", "data-loading:animate-spin"]
    not_kept = ["", nil, "animate-bounce", "animate-in fade-in", "transition-opacity", "spin", "fade"]

    assert_equal([true] * kept.size, kept.map { |classes| Running.kept?(classes) })
    assert_equal([false] * not_kept.size, not_kept.map { |classes| Running.kept?(classes) })
  end

  # -- what a walk fails on -----------------------------------------------------

  def test_a_walk_fails_on_what_moved_and_is_of_no_kept_kind
    found = [moved("kind" => "animation", "what" => "enter", "slot" => "dialog-content", "tag" => "dialog",
                   "classes" => "cn-dialog-content fixed", "lasts" => 0.15),
             moved("kind" => "transition", "what" => "opacity", "classes" => "probe-fade", "lasts" => 2),
             moved("kind" => "script", "what" => "", "classes" => "", "lasts" => 0.15, "state" => "running")]

    assert_equal ['animation enter on [data-slot="dialog-content"] <dialog class="cn-dialog-content fixed">',
                  'transition opacity on an element with no part name <div class="probe-fade">',
                  "script on an element with no part name <div>"], Running.unexpected(found)
  end

  def test_a_spinner_a_pulse_a_caret_and_a_scroll_fade_are_passed_running_or_started
    found = [moved("what" => "spin", "slot" => "spinner", "classes" => "size-4 animate-spin", "lasts" => -1,
                   "state" => "running"),
             moved("what" => "pulse", "slot" => "skeleton", "classes" => "animate-pulse rounded-md", "lasts" => 2),
             moved("what" => "caret-blink", "classes" => "animate-caret-blink", "lasts" => -1),
             moved("what" => "scroll-fade-reveal-b", "slot" => "message-scroller-viewport",
                   "classes" => "scroll-fade-b", "lasts" => -1)]

    assert_empty Running.unexpected(found)
  end

  # An animation of no length is drawn at its end at once: how a
  # stylesheet honours the preference by zeroing a duration.
  def test_an_animation_of_no_length_moves_nothing_and_one_that_never_ends_does
    assert_empty Running.unexpected([moved("what" => "enter", "lasts" => 0), moved("what" => "enter", "lasts" => 0.0)])
    assert_equal ["animation marquee on an element with no part name <div>"],
                 Running.unexpected([moved("what" => "marquee", "lasts" => -1)])
    assert_equal ["animation enter on an element with no part name <div>"],
                 Running.unexpected([moved("what" => "enter", "lasts" => 0.001)])
  end

  def test_one_thing_seen_starting_and_seen_running_is_said_once
    twice = [moved("what" => "bounce", "state" => "started", "lasts" => 1),
             moved("what" => "bounce", "state" => "running", "lasts" => -1)]

    assert_equal ["animation bounce on an element with no part name <div>"], Running.unexpected(twice)
  end

  def test_a_page_where_nothing_moved_fails_nothing
    assert_empty Running.unexpected([])
    assert_empty Running.unexpected(nil)
  end

  # -- how a thing that moved is said -------------------------------------------------

  def test_a_line_names_the_part_its_pseudo_element_and_the_first_classes
    entry = moved("kind" => "transition", "what" => "opacity", "slot" => "dialog-content", "tag" => "dialog",
                  "pseudo" => "::backdrop", "classes" => "a b c d e f")

    assert_equal 'transition opacity on [data-slot="dialog-content"]::backdrop <dialog class="a b c d">',
                 Running.line(entry)
    assert_equal "animation on an element with no part name <span>",
                 Running.line("kind" => "animation", "tag" => "span")
  end

  private

  # One thing a page moved, as the walk's script answers it.
  def moved(facts)
    { "kind" => "animation", "what" => "", "tag" => "div", "slot" => nil, "classes" => "", "pseudo" => "",
      "state" => "started", "lasts" => 1 }.merge(facts)
  end
end
