# frozen_string_literal: true

require_relative "tester_proofs"

# The select's own proofs in Chrome, as tests: where focus is after a
# press outside closes it. They prove the select's controller, not the
# tester's moves, so they sit outside test/browser/testers, as the menus'
# do: a mutation run of the testers reads that folder and would wait on
# them for every mutant. `rake test:testers` runs them with every other
# proof.
TesterProofs.tests(:selects)
