# frozen_string_literal: true

require_relative "tester_proofs"

# The navigation menu's own proofs in Chrome, as tests: with motion on,
# what the popup of its viewport draws on the way in, through a change of
# panel and on the way out. They prove the menu's controller and its dictionary,
# not a tester's moves, so they sit outside test/browser/testers, as the
# menus' do: a mutation run of the testers reads that folder and would
# wait on them for every mutant. `rake test:testers` runs them with
# every other proof.
TesterProofs.tests(:navigation_menus)
