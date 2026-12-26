# frozen_string_literal: true

require_relative "tester_proofs"

# The tables' own proofs in Chrome, as tests: what a resizable table's
# handles say of their columns while the window changes under them, what a
# selectable Data Table's header box draws as rows are chosen, and which
# side of a column its heading sits on, left to right and right to left.
# They prove the table's controllers, the Checkbox and the themes, not a
# tester's moves, so they sit outside test/browser/testers: a mutation run
# of the testers reads that folder and would wait on them for every
# mutant. `rake test:testers` runs them with every other proof.
TesterProofs.tests(:tables)
