# frozen_string_literal: true

require "optparse"
require_relative "content"
require_relative "family"
require_relative "git"
require_relative "key"
require_relative "plan"
require_relative "reach"
require_relative "run"
require_relative "session"
require_relative "slots"
require_relative "store"
require_relative "units"
require_relative "versions"

# The gate a change passes before it lands: every gem's `bundle exec rake`,
# the root's, and `npm test` in the packages, which each session used to
# script for itself. This is the one way to run it (bin/gate), and it does
# three things a script did not.
#
#   bin/gate --since 0.2.0            # the units a change since the ref can reach
#   bin/gate --since 0.2.0 --plan     # what that would run, and why; runs nothing
#   bin/gate --all                    # every unit
#   bin/gate poetry-tabler root       # the units named
#   bin/gate --all --fresh --jobs 3   # run again what passed earlier, three at a time
#
# It runs only what a change can reach (reach.rb): the gem a changed file
# is in, every gem whose bundle holds that gem (family.rb), their
# packages, and the root. A change confined to poetry-motion used to run
# all twenty chains, poetry-ui's ten minutes among them, though only
# poetry-docs' bundle has poetry-motion.
#
# It does not run again what passed on exactly this content (key.rb,
# store.rb): a pass is remembered for the unit's files, those of the gems
# in its bundle, its Ruby and its locked gems, in a store every checkout
# on the machine shares. `--fresh` runs a unit whatever is remembered, and
# still remembers what passes. The plan and the closing lines always say
# which units ran now and which passed earlier, when and on which commit.
#
# It takes the slots of a machine-wide pool for each unit it runs
# (slots.rb), which the other heavy jobs of the machine share, and runs two
# units at a time unless `--jobs` says otherwise.
#
# Each unit goes to a log of its own, under tmp/gate/ unless `--logs` names
# a folder, and its exit status and seconds are printed as it ends. The
# gate ends with 0 only when every unit the change reaches passed, now or
# earlier; with 1 when one failed; with 2 for a command line, a ref or a
# unit it does not know.
module Gate
  ROOT = File.expand_path("../..", __dir__)
  USAGE = "usage: bin/gate (--since REF | --all | UNIT...) [--plan] [--fresh] [--jobs N] [--logs DIR]"
  # Units run at once unless `--jobs` names a count. On a machine other
  # jobs share, the whole family took 2,298 seconds four at a time and
  # 1,253 two at a time.
  JOBS = 2
  # What a command line asks for.
  Options = Struct.new(:since, :all, :plan, :fresh, :jobs, :logs, :units)

  module_function

  # @param argv [Array<String>]
  # @param root [String] the checkout to gate
  # @param out [IO]
  # @return [Integer] the exit status
  def run(argv, root: ROOT, out: $stdout)
    Session.new(root, parse(argv), out).call
  rescue Failure, OptionParser::ParseError => e
    warn "gate: #{e.message}"
    2
  rescue Interrupt
    warn "gate: interrupted"
    130
  end

  # @param argv [Array<String>]
  # @return [Options]
  # @raise [Failure] when it asks for nothing, or for no unit at a time
  def parse(argv)
    options = Options.new(nil, false, false, false, JOBS, nil, [])
    options.units = parser(options).parse(argv)
    raise Failure, USAGE unless options.since || options.all || options.units.any?
    raise Failure, "--jobs takes 1 or more" unless options.jobs.positive?

    options
  end

  # @param options [Options] filled in as the flags are read
  # @return [OptionParser]
  def parser(options)
    OptionParser.new do |parser|
      parser.on("--since REF") { |ref| options.since = ref }
      parser.on("--all") { options.all = true }
      parser.on("--plan") { options.plan = true }
      parser.on("--fresh") { options.fresh = true }
      parser.on("--jobs N", Integer) { |count| options.jobs = count }
      parser.on("--logs DIR") { |dir| options.logs = dir }
    end
  end
end
