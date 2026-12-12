# frozen_string_literal: true

require "fileutils"
require "json"
require "optparse"
require "rbconfig"
require "tmpdir"
require_relative "table"

# What a change does to the speed of rendering: poetry-ui's blocks rendered
# in two trees of the family, in turn, with YJIT off and on, and each
# block's time and objects set side by side (table.rb).
#
#   bin/benchmark                     # the last commit against the working tree
#   bin/benchmark 0.2.0               # a ref against the working tree
#   bin/benchmark 0.2.0 HEAD          # two refs
#   bin/benchmark ../before ../after  # two checkouts
#   bin/benchmark --rounds 9 --renders 50 --only dashboard --no-yjit
#
# A ref is checked out as a worktree in a temporary folder outside this
# checkout, and removed after. Each tree runs the same runner (blocks.rb,
# from this checkout) in its own poetry-ui test app and bundle, so the two
# differ only in the code they render with. The time is CPU time, the
# process's own (blocks.rb). The rounds alternate the trees, each round
# starting with the other one, and each side keeps its best time per block:
# a busy machine only slows a run, so the best is the nearest to the code's
# own cost. Objects are counted, and barely move between runs.
#
# How far to trust a time: the same code set against itself on a shared
# machine (load 10 on eight cores, half of them efficiency cores, where a
# run that lands is slower in CPU time too) read -8.4% and +1.8% in all at
# seven rounds, and up to 20% on one block; at three rounds, 25%. A change
# in time smaller than that is noise there, and wants a quiet machine. The
# objects held to a few in ten thousand.
#
# It is never a gate. It prints and exits 0 whatever the numbers say, and 1
# only when a tree cannot be run.
module Bench
  ROOT = File.expand_path("../..", __dir__)
  RUNNER = File.expand_path("blocks.rb", __dir__)
  # Each tree runs under its own bundle, with the caller's bundle settings dropped.
  UNBUNDLED = { "BUNDLE_GEMFILE" => nil, "BUNDLE_LOCKFILE" => nil, "RUBYOPT" => nil, "RUBYLIB" => nil,
                "RAILS_ENV" => "test", "COVERAGE" => "0" }.freeze
  # What a command line asks for.
  Options = Struct.new(:base, :head, :rounds, :renders, :only, :modes)

  # A tree that cannot be checked out or run.
  class Failure < StandardError; end

  module_function

  # @param argv [Array<String>]
  # @return [Integer] the exit status: 0, or 1 when a tree cannot be run
  def run(argv)
    options = parse(argv)
    with_trees(options.base, options.head) do |base, head|
      options.modes.each { |yjit| puts Table.report(compare(base, head, yjit, options), title(yjit, options)) }
    end
    0
  rescue Failure, OptionParser::ParseError => e
    warn "benchmark: #{e.message}"
    1
  end

  # @param argv [Array<String>]
  # @return [Options] BASE is the last commit and HEAD the working tree unless named
  def parse(argv)
    options = Options.new(nil, nil, 7, 20, nil, [false, true])
    trees = parser(options).parse(argv)
    raise Failure, "two trees at most, BASE and HEAD, not #{trees.size}" if trees.size > 2

    options.base = trees[0] || "HEAD"
    options.head = trees[1] || ROOT
    options
  end

  # @param options [Options] filled in as the flags are read
  # @return [OptionParser]
  def parser(options)
    OptionParser.new do |parser|
      parser.on("--rounds N", Integer) { |value| options.rounds = value }
      parser.on("--renders N", Integer) { |value| options.renders = value }
      parser.on("--only REGEXP") { |value| options.only = value }
      parser.on("--no-yjit") { options.modes = [false] }
      parser.on("--yjit-only") { options.modes = [true] }
    end
  end

  # @return [String] the line above one mode's table
  def title(yjit, options)
    "YJIT #{yjit ? "on" : "off"}, Ruby #{RUBY_VERSION} (the best of #{options.rounds} rounds of " \
      "#{options.renders} renders, CPU milliseconds)"
  end

  # Yields each name as a checkout: a folder of the family as it is, a ref as
  # a worktree made for the run and removed after it.
  #
  # @param names [Array<String>]
  # @return [Object] what the block returns
  def with_trees(*names)
    made = []
    yield(*names.map { |name| checkout(name, made) })
  ensure
    made.each do |dir|
      system("git", "-C", ROOT, "worktree", "remove", "--force", dir, out: File::NULL, err: File::NULL)
      FileUtils.rm_rf(File.dirname(dir))
    end
  end

  # @param name [String] a folder of the family, or a ref of this checkout
  # @param made [Array<String>] the worktrees made so far, to remove
  # @return [String] the checkout's folder
  def checkout(name, made)
    return File.expand_path(name) if File.directory?(File.join(name, "gems/poetry-ui"))

    dir = File.join(Dir.mktmpdir("poetry-benchmark-"), "tree")
    made << dir
    added = system("git", "-C", ROOT, "worktree", "add", "--detach", dir, name, out: File::NULL, err: File::NULL)
    raise Failure, "#{name} is neither a checkout of the family nor a ref of this one" unless added

    take_locks(dir)
    dir
  end

  # The gems' lockfiles are not committed, so a worktree takes this
  # checkout's: both trees render with the same gems, and none is resolved
  # anew.
  #
  # @param dir [String] the worktree
  # @return [void]
  def take_locks(dir)
    Dir.glob("gems/*/Gemfile.lock", base: ROOT).each do |lock|
      target = File.join(dir, lock)
      FileUtils.cp(File.join(ROOT, lock), target) if File.directory?(File.dirname(target))
    end
  end

  # Each side's best of the rounds, the trees taken in turn, each round
  # starting with the other.
  #
  # @return [Array(Hash, Hash)] the base's and the head's best, by block
  def compare(base, head, yjit, options)
    trees = [base, head]
    rounds = [[], []]
    options.rounds.times do |round|
      (round.even? ? [0, 1] : [1, 0]).each { |side| rounds[side] << measure(trees[side], yjit, options) }
    end
    rounds.map { |side| Table.best(side) }
  end

  # One run of the runner in a tree.
  #
  # @return [Hash{String => Hash}] each block's ms, objects and bytes
  def measure(tree, yjit, options)
    Dir.mktmpdir("poetry-benchmark-run") do |dir|
      out = File.join(dir, "blocks.json")
      log = File.join(dir, "run.log")
      ui = File.join(tree, "gems/poetry-ui")
      ran = system(UNBUNDLED, *command(out, yjit, options), chdir: ui, out: log, err: %i[child out])
      raise Failure, "the run in #{tree} failed:\n#{File.read(log).lines.last(15).join}" unless ran

      JSON.parse(File.read(out)).fetch("blocks")
    end
  end

  # @return [Array<String>] the runner's command line, under the tree's bundle
  def command(out, yjit, options)
    ["bundle", "exec", RbConfig.ruby, *("--yjit" if yjit), RUNNER, "--json", out,
     "--renders", options.renders.to_s, *(["--only", options.only] if options.only)]
  end
end
