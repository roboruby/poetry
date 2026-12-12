# frozen_string_literal: true

require "json"
require_relative "runner"

module Mutation
  # What the mutation workflow (.github/workflows/mutation.yml) asks of a
  # fresh runner before it runs bin/mutation: which gems hold a guard (the
  # weekly run's matrix), which gems a change owes a run in, their bundles and
  # the npm packages their tests read, and the mutineer release every run
  # uses. A pull request's gem names never reach a shell line: the workflow
  # hands over the base commit, and this works the names out.
  #
  #   ruby tools/mutation/ci.rb guarded       # the gems that hold a guard, as JSON
  #   ruby tools/mutation/ci.rb owed REF      # the gems the change since REF owes a run in, one a line
  #   ruby tools/mutation/ci.rb setup REF     # their bundles, and the packages their tests read
  #   ruby tools/mutation/ci.rb install GEM   # one gem's bundle and package
  #   ruby tools/mutation/ci.rb mutineer      # the release to install
  module CI
    # The package each gem's tests read, where it has one: its own, or for
    # poetry-ui core's, which its goldens and Stimulus checks read beside it
    # (the same as the CI workflow's ruby job).
    NPM = { "poetry-charts" => "gems/poetry-charts", "poetry-motion" => "gems/poetry-motion",
            "poetry-island" => "gems/poetry-island", "poetry-ui" => "gems/poetry-core" }.freeze
    USAGE = "usage: ruby tools/mutation/ci.rb guarded | owed REF | setup REF | install GEM | mutineer"
    # Each command, by its name and how many words follow it: what it does,
    # answering whether it succeeded.
    COMMANDS = {
      ["guarded", 0] => -> { puts JSON.generate(Settings.guarded.keys.sort) or true },
      ["owed", 1] => ->(ref) { puts CI.owed(ref) or true },
      ["setup", 1] => ->(ref) { CI.install(CI.owed(ref)) },
      ["install", 1] => ->(name) { CI.install([name]) },
      ["mutineer", 0] => -> { puts VERSION or true }
    }.freeze

    module_function

    # @param argv [Array<String>]
    # @return [Integer] the exit status: 0, 1 when an install failed, 2 for a command line it does not know
    def main(argv)
      command = COMMANDS[[argv.first, argv.size - 1]] or return Mutation.fail_with(USAGE)
      command.call(*argv.drop(1)) ? 0 : 1
    end

    # @param ref [String] the commit the change is measured from
    # @return [Array<String>] each gem the change owes a run in, once
    def owed(ref)
      Owed.existing(Owed.runs(Owed.paths(ref), Settings.guarded)).map(&:first).uniq
    end

    # Installs each gem's bundle, and each package its tests read, once.
    #
    # @param names [Array<String>]
    # @return [Boolean] whether every install succeeded
    def install(names)
      commands(names).all? do |dir, command|
        puts "#{dir}: #{command.join(" ")}"
        system(UNBUNDLED, *command, chdir: File.join(ROOT, dir))
      end
    end

    # @param names [Array<String>]
    # @return [Array<Array(String, Array<String>)>] the folder and command of each install
    def commands(names)
      bundles = names.map { |name| ["gems/#{name}", %w[bundle install]] }
      packages = names.filter_map { |name| NPM[name] }.uniq.map { |dir| [dir, %w[npm ci]] }
      bundles + packages
    end
  end
end

exit Mutation::CI.main(ARGV) if $PROGRAM_NAME == __FILE__
