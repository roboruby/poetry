# frozen_string_literal: true

require_relative "tester_proofs"

# The File Input's own proofs in Chrome, as tests: where focus is after a
# chip is removed and after the selection is cleared. The File Input has
# no tester, so they prove its controller and sit outside
# test/browser/testers, as the menus' proofs do. `rake test:testers` runs
# them with every other proof.
TesterProofs.tests(:file_input)
