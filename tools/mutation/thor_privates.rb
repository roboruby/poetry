# frozen_string_literal: true

# A mutation run's rule for Thor classes, the generators among them.
#
# mutineer's redefine strategy loads a mutated method into a reopened class
# from a hidden .mutineer_mutant file, where the def is public, then makes it
# private again. Thor turns every public method of a generator into a step
# the moment it is defined, so a private helper became a step that Thor then
# refused to run ("Could not find command"). The generator stopped, its tests
# failed, and every mutant of a private helper read as killed whatever it
# changed. A redefinition adds no step a class did not already have, so a
# method defined from such a file leaves the class's steps as they were.
require "thor"

module PoetryMutation
  # Prepended to Thor's class methods.
  module ThorPrivates
    MUTANT_FILE = /\A\.mutineer_mutant/

    def method_added(meth)
      file = caller_locations(1, 1).first&.path
      return super unless file && File.basename(file).match?(MUTANT_FILE)

      no_commands { super }
    end
  end
end

Thor::Base::ClassMethods.prepend(PoetryMutation::ThorPrivates)
