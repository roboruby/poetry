# frozen_string_literal: true

require_relative "tester_proofs"

# What a script moves, in Chrome, as tests: a carousel's paging, a
# message scroller's jump, the rows of a reorderable list making way and
# a drawer's give, each in the four states of the motion gate. No
# stylesheet can still these, and the gate's table reads parts that
# open, declare or keep running, not what a script asks the browser for
# under a pointer, so they are proofs of their own. They prove the
# controllers, not a tester's moves, so they sit outside
# test/browser/testers: a mutation run of the testers reads that folder
# and would wait on them for every mutant. `rake test:testers` runs
# them with every other proof.
TesterProofs.tests(:motion)
