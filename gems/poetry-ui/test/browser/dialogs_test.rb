# frozen_string_literal: true

require_relative "tester_proofs"

# The dialogs' own proof in Chrome, as a test: how one the server opened
# leaves on the first Escape of a page, which no other tier can see. `rake
# test:testers` runs it with every other proof.
TesterProofs.tests(:dialogs)
