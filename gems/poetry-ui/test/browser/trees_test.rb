# frozen_string_literal: true

require_relative "tester_proofs"

# The tree's own proofs in Chrome, as tests: where its rows, their
# chevrons, grips and moves stand in each direction of text. They prove
# the tree's styles and its controller, not a tester's moves, so they
# sit outside test/browser/testers: a mutation run of the testers reads
# that folder and would wait on them for every mutant. `rake
# test:testers` runs them with every other proof.
TesterProofs.tests(:trees)
