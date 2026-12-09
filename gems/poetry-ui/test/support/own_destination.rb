# frozen_string_literal: true

require "rails/generators/test_case"

# A generator test writes into the destination its class names, and each
# process writes beneath a folder of its own there, removed after each
# test. Processes that run the same tests at once, as a mutation run's
# workers do, would otherwise clobber one shared folder, and a test would
# fail for another's files rather than for its own code.
module OwnDestination
  def before_setup
    self.destination_root = File.join(self.class.destination_root, "process-#{Process.pid}")
    super
  end

  def after_teardown
    super
  ensure
    FileUtils.rm_rf(destination_root)
  end
end

Rails::Generators::TestCase.prepend(OwnDestination)
