# frozen_string_literal: true

require_relative "tester_proofs"

# The combobox's own proof in Chrome, as a test: where focus is after a
# press outside closes it. It proves the combobox's controller, not the
# tester's moves, so it sits outside test/browser/testers, as the
# select's do. `rake test:testers` runs it with every other proof.
TesterProofs.tests(:comboboxes)
