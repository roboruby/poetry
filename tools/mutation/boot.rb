# frozen_string_literal: true

# The boot file of a mutation run, shared by every gem (bin/mutation passes
# it to mutineer). mutineer requires it once, in the parent, from the gem's
# directory, then forks a child for each mutant.
#
# It loads the gem's own test helper, which already boots exactly what that
# gem's tests need. Then it loads every source of this run that is neither
# loaded nor waiting on an autoloader. A file that a test or a command
# requires on demand would otherwise be loaded after the mutant: the original
# would replace it, and every mutant in that file would read as survived. Each
# is loaded after the files it belongs to (parents.rb): a tester does not
# load without the file that loads what it is built on.
ENV["RAILS_ENV"] = "test"
ENV["COVERAGE"] = "0"

require "minitest"

# mutineer runs the tests itself, in each child. Without this the parent
# would run them once more when it exits (the helpers require
# minitest/autorun).
def Minitest.autorun; end

# A mutated private method of a generator must not become one of its steps.
require_relative "thor_privates"
require_relative "parents"

$LOAD_PATH.unshift(File.join(Dir.pwd, "test"), File.join(Dir.pwd, "lib"))
require "test_helper"

awaited = []
Zeitwerk::Registry.loaders.each { |loader| awaited.concat(loader.all_expected_cpaths.keys) } if defined?(Zeitwerk)
late = ENV.fetch("POETRY_MUTATION_SOURCES", "").split(File::PATH_SEPARATOR).map { |file| File.realpath(file) }
          .reject { |file| $LOADED_FEATURES.include?(file) || awaited.include?(file) }
Mutation::Parents.before(late).each { |file| require file }
unless late.empty?
  names = late.map { |file| file.delete_prefix("#{Dir.pwd}/") }
  warn "[poetry] loaded before the fork, because nothing else would have: #{names.join(", ")}"
end
