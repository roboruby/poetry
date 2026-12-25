# frozen_string_literal: true

require_relative "tester_proofs"

# The menus' own proofs in Chrome, as tests: where focus is when a menu
# opens and after a press outside closes it, and what a row in focus is
# drawn in. They prove the menu controller and the themes, not a tester's
# moves, so they sit outside test/browser/testers: a mutation run of the
# testers reads that folder and would wait on them for every mutant.
# `rake test:testers` runs them with every other proof.
TesterProofs.tests(:menus)
