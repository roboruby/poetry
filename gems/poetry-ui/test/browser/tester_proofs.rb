# frozen_string_literal: true

require "test_helper"
require "rake"
require "poetry/ui/testing"
load File.expand_path("../../rakelib/browser.rake", __dir__)
require_relative "../../rakelib/support/tester_proofs"

# The testers' browser proofs (rakelib/support/tester_proofs.rb) as tests,
# so that a mutation run can judge a tester's moves on live pages. There is
# a file for each tester under test/browser/testers, holding that tester's
# proofs: a mutant in one tester runs the proofs that reach it and no
# other.
#
#   bin/mutation poetry-ui lib/poetry/ui/testing.rb lib/poetry/ui/testing/select.rb -- --jobs 1 \
#     --test test/browser/testers
#
# The testers' entry file is named first (a tester's file does not load
# without it), and one job is given: a proof that times out on a loaded
# machine reads as a kill.
#
# They are outside the default gate, as the tier is: they need Chrome and
# the previews' assets (`bundle exec rake browser:assets`, once, in the
# tree that runs them). `rake test:testers` stays the tier's own door.
module TesterProofs
  # One Chrome for the process, stopped when the process is gone.
  #
  # @return [Capybara::Session]
  def self.session
    @session ||= poetry_ui_browser_session.tap do |session|
      Minitest.after_run { session.quit }
      stop_with_this_process(session.driver.browser.process.pid)
    end
  end

  # A mutation run ends each of its children without their exit hooks, and
  # a Chrome whose Ruby is gone stays: a run of 560 mutants left 218 of
  # them and took the machine's memory. A watcher outlives this process
  # and stops the Chrome once the process is gone; it ends by itself when
  # the Chrome has gone first.
  #
  # @param chrome [Integer] the Chrome's process id
  # @return [void]
  def self.stop_with_this_process(chrome)
    watch = "while kill -0 #{Process.pid} 2>/dev/null; do kill -0 #{chrome} 2>/dev/null || exit 0; sleep 1; done; " \
            "kill #{chrome} 2>/dev/null"
    Process.detach(Process.spawn("/bin/sh", "-c", watch, pgroup: true, in: File::NULL, out: File::NULL, err: File::NULL))
  end

  # Defines the test class of one tester: a test for each proof whose name
  # begins with the tester's.
  #
  # @param tester [Symbol] the tester's name, as the proofs' names begin
  # @return [Class]
  def self.tests(tester)
    proofs = PoetryTesterProofs::PROOFS.keys.select { |proof| proof.start_with?("#{tester}_") }
    raise ArgumentError, "no proof is named for #{tester}" if proofs.empty?

    tests = Class.new(Minitest::Test) do
      proofs.each do |proof|
        define_method(:"test_#{proof}") { PoetryTesterProofs.new(TesterProofs.session).public_send(proof) }
      end
    end
    const_set("#{tester.to_s.camelize}Test", tests)
  end
end
