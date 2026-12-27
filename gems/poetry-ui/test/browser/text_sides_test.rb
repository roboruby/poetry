# frozen_string_literal: true

require_relative "tester_proofs"

# Which side a part's words start from, in Chrome, as a test: the rules
# of a theme that place text, left to right and right to left. It proves
# the themes, not a tester's moves, so it sits outside
# test/browser/testers: a mutation run of the testers reads that folder
# and would wait on it for every mutant. `rake test:testers` runs it
# with every other proof.
TesterProofs.tests(:text_sides)
