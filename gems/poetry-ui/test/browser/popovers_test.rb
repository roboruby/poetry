# frozen_string_literal: true

require_relative "tester_proofs"

# The popover's own proofs in Chrome, as tests: where focus is after a
# press outside closes it. The popover has no tester, and these prove its
# controller, so they sit outside test/browser/testers, as the menus' do:
# a mutation run of the testers reads that folder and would wait on them
# for every mutant. `rake test:testers` runs them with every other proof.
TesterProofs.tests(:popovers)
