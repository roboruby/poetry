# frozen_string_literal: true

require_relative "tester_proofs"

# The Popover's own proof in Chrome, as a test: where its panel opens when
# the trigger was given an id. It proves the component's markup against
# the popper that reads it, not a tester's moves (the Popover has no
# tester), so it sits outside test/browser/testers, as the menus' proofs
# do. `rake test:testers` runs it with every other proof.
TesterProofs.tests(:popover)
