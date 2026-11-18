# frozen_string_literal: true

module Poetry
  module Eval
    # The capture rig's one click, by task: the candidate trigger texts,
    # tried in order. Overlay-family arms are authored closed behind
    # their triggers, so the rig clicks the trigger on both arms before
    # the screenshot. A task that is not here is captured as it loads,
    # and the judge is told which it was (Judge.capture_note): no
    # whole-page brief is clicked.
    #
    # Candidates carry every arm's actual spelling, tried in order -
    # frozen arms match their original entries first (committed captures
    # untouched); the tail entries are the generated arms' spellings.
    REVEAL = {
      "dialog" => ["Settings"],
      "overlay" => ["Delete API key", "Delete"],
      "mobile_sheet" => ["Set goal", "Set daily goal"],
      "menu" => %w[Options File],
      "searchable_select" => ["Select framework", "Select a framework", "Filter frameworks", "Next.js"],
      "site_nav" => ["Products"],
      "date_field" => ["June 12, 2026", "Pick a date", "Pick a due date", "Jul 15, 2026", "July 14, 2026"],
      "floating" => ["Open popover"]
    }.freeze
  end
end
