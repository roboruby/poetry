# frozen_string_literal: true

# The motion gate: what Poetry does for a person who asked for reduced
# motion, proven in a real browser on a page that is as an app's page is.
# Every other browser task runs under a layout that switches every
# transition and animation off under that preference, for the pictures;
# there, a component that ignores the preference looks the same as one
# that honours it, and for a long time most of them ignored it unseen.
#
# The gate is a table (rakelib/support/motion_rows.rb says what a row is,
# and holds the judgement; rakelib/support/motion holds the rows, a file
# for each family). Each row is taken through its states by
# rakelib/support/motion_gate.rb: under the preference nothing it names
# moves, with motion on it moves as designed, and what says work is going
# on keeps running in both. POETRY_MOTION_ONLY=<words> runs the rows whose
# "family: name" holds one of the comma-separated words. Browser-gated
# like visual/axe (needs Chrome; not in the default gate).

namespace :test do
  desc "Motion gate: under reduced motion nothing a component does travels, grows or fades, a spinner still " \
       "turns, and with motion on each entry runs as designed (POETRY_MOTION_ONLY=<words> narrows it)"
  task motion: :"browser:assets" do
    require_relative "support/proof"
    require_relative "support/motion_gate"

    rows = PoetryMotion.only(ENV.fetch("POETRY_MOTION_ONLY", nil), from: PoetryMotion.load_families!)
    abort "motion: no row matches POETRY_MOTION_ONLY=#{ENV.fetch("POETRY_MOTION_ONLY", nil)}" if rows.empty?

    session = poetry_ui_browser_session
    proof = PoetryProof.new("motion")
    gate = PoetryMotionGate.new(session)
    rows.each { |row| proof.prove(row.title) { gate.hold(row) } }
    session.quit

    puts "  motion: the preview layout's own rule was deleted from #{gate.unrigged} of the pages visited"
    proof.report!("motion: all #{proof.proofs.size} rows hold")
  end
end
