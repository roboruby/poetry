# frozen_string_literal: true

require_relative "tester_proofs"

# The date and time fields' own proof in Chrome, as a test: what a press
# on a field's label gives focus to, which no other tier can see. `rake
# test:testers` runs it with every other proof.
TesterProofs.tests(:dates)
