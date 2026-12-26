# frozen_string_literal: true

require_relative "tester_proofs"

# The proofs of rows a person moves that are the controllers' own, in
# Chrome, as tests: a list and a tree stay busy until what the server
# answered is on the page. They prove the saving half the two
# controllers share, not a tester's moves, so they sit outside
# test/browser/testers: a mutation run of the testers reads that folder
# and would wait on them for every mutant. `rake test:testers` runs
# them with every other proof.
TesterProofs.tests(:moves)
