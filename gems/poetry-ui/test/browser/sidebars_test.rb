# frozen_string_literal: true

require_relative "tester_proofs"

# The sidebar's own proof in Chrome, as a test: with motion on, its
# dialog for a narrow window, styled through the starting-style hook,
# comes in from there. It proves the sidebar's controller, not a
# tester's moves, so it sits outside test/browser/testers, as the menus'
# do: a mutation run of the testers reads that folder and would wait on
# it for every mutant. `rake test:testers` runs it with every other proof.
TesterProofs.tests(:sidebars)
