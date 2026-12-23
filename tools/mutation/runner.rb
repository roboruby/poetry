# frozen_string_literal: true

require "fileutils"
require "json"
require "tmpdir"
require_relative "alone"
require_relative "floor"
require_relative "merge"
require_relative "narrow"
require_relative "owed"
require_relative "reading"
require_relative "request"
require_relative "settings"
require_relative "tree"
require_relative "workers"

# Mutation testing for any gem of the family, through mutineer: it makes one
# small change inside one method (a mutant) and runs the tests that reach
# it. A mutant every test passes on has survived, which marks a gap in the
# tests. This is the one way to run it here (bin/mutation), so the version,
# the strategy, the tests, the boot file, the time limit and the operators
# are fixed in one place and no Gemfile names the tool.
#
#   bin/mutation poetry-core                      # the whole gem, a report
#   bin/mutation poetry-core lib/poetry/core/cli.rb
#   bin/mutation poetry-core --since HEAD~1       # changed lines; a survivor fails
#   bin/mutation poetry-core --guarded            # the files held at no survivors
#   bin/mutation poetry-ui --guarded --narrow HEAD~1  # those a change since the ref reaches (narrow.rb)
#   bin/mutation --since HEAD~1                   # what a change owes, in every gem (owed.rb)
#
# A gem's own settings are in tools/mutation/gems/<gem>.yml (settings.rb).
#
# A run happens in a tree of its own, a clone of this repository at HEAD:
# mutineer writes a hidden file beside each source while a mutant runs, and
# the linters of another session at work in this tree would read it. Each
# checkout has its own tree, $TMPDIR/poetry-mutation-<8 hex of a digest of
# the checkout's path>, so runs from two worktrees never share one;
# POETRY_MUTATION_TREE names another. A run holds its tree for as long as it
# uses it, by a lock on the file beside it (<tree>.lock), and a second run
# into a tree that is held stops at once, naming the process that holds it
# (tree.rb). `--here` runs in place, for CI or a tree nobody else is working
# in, and takes no lock.
#
# A held run (`--since` or `--guarded`) that ends with mutants not killed
# judges just those mutants again, alone, before it fails: a loaded machine
# can let a mutant stand that its tests kill. Only a mutant the second run
# does not kill either fails the run, and the verdict says how many went
# each way (alone.rb).
#
# A run given no `--jobs` takes its workers from the machine's pool of
# slots, which the gates and the other heavy jobs share (workers.rb).
module Mutation
  # The mutineer release every run uses. Exact: a mutant's id, which an
  # ignore entry names, can shift between releases.
  VERSION = "1.10.0"
  # The operators that carried signal on Poetry's code. The others mostly
  # change the wording of messages.
  OPERATORS = %w[arithmetic comparison boolean_connector boolean_literal statement_removal operand_removal
                 condition_true condition_false collection_method chain_link return_nil negation_removal
                 safe_navigation].freeze
  # Seconds one mutant may take. A survivor runs every test that reaches
  # it, and a mutant cut short has no verdict.
  TIMEOUT = 120
  # mutineer runs inside the gem's own bundle, with the caller's bundle settings dropped.
  UNBUNDLED = { "BUNDLE_GEMFILE" => nil, "BUNDLE_LOCKFILE" => nil, "RUBYOPT" => nil, "RUBYLIB" => nil }.freeze
  # Seconds one test file may take when mutineer runs it alone to map what it
  # reaches. One that takes longer is dropped from the run, and then kills
  # nothing; the run is stopped when that happens (Reading).
  CAPTURE = 600
  ROOT = File.expand_path("../..", __dir__)
  BOOT = File.expand_path("boot.rb", __dir__)
  USAGE = "usage: bin/mutation <gem> [source...] [--since REF] [--guarded [--narrow REF]] [--here] " \
          "[-- flags for mutineer]\n       " \
          "bin/mutation --since REF [--here] [-- flags for mutineer]"

  module_function

  # Runs one request from the command line: one gem, or with a ref and no
  # gem what the change owes (owed.rb), in the tree of the run, which it
  # holds meanwhile (Tree.occupy).
  #
  # @param argv [Array<String>]
  # @return [Integer] the exit status, 2 when another process holds the tree
  def run(argv)
    request = parse(argv)
    return fail_with(USAGE) if request.gem.nil? && request.since.nil?
    return fail_with(USAGE) if request.narrow && !request.guarded

    Tree.occupy(request, "bin/mutation #{argv.join(" ")}") { request.gem ? measure(request) : Owed.settle(request) }
  end

  # Runs one gem: a guard narrowed to what a change reaches decides first
  # what it runs (narrow.rb).
  #
  # @param request [Request] with a gem
  # @return [Integer] the exit status
  def measure(request)
    dir = directory(request)
    return fail_with("no such gem: #{request.gem}") unless File.directory?(dir)

    settings = Settings.install(request.gem, dir)
    return Narrow.settle(request, dir, settings) if request.narrow

    judge(request, dir, settings)
  end

  # Runs one request in the gem's directory and says what it means. A
  # whole guard leaves its map for the narrowed ones (Narrow.record), and
  # is read against the gem's floor (Floor.held).
  #
  # @param request [Request]
  # @param dir [String] the gem's directory
  # @param settings [Settings::Gem]
  # @param judges [Array<String>, nil] flags naming the tests, in the place of the gem's own
  # @return [Integer] the exit status
  def judge(request, dir, settings, judges: nil)
    report = nil
    lost = Tree.lock_lost(dir) { report = mutate(dir, request, settings, judges: judges) }
    return fail_with("#{request.gem}: mutineer wrote no report (it says why above)") unless report

    whole = request.guarded && request.narrow.nil?
    Narrow.record(request.gem, dir) if whole
    status = conclude(request, dir, report, lost)
    whole ? [status, Floor.held(request.gem, settings.floor, report)].max : status
  end

  # @param request [Request]
  # @return [String] the gem's directory, in this tree or in the tree of the run
  def directory(request)
    File.join(request.here ? ROOT : Tree.prepare(request.gem), "gems", request.gem)
  end

  # Reads the run's report and says what it means. A held run that measured
  # what it says and left mutants not killed judges them again first
  # (alone.rb), and is read from the two merged.
  #
  # @param request [Request]
  # @param dir [String] the gem's directory
  # @param report [String] the report's path
  # @param unlocked [Array<String>] the gems the run took out of the gem's lock
  # @return [Integer] the exit status
  def conclude(request, dir, report, unlocked)
    dropped = Reading.dropped(dir, request.cache)
    judged = Alone.judge(request, dir, report, dropped: dropped, unlocked: unlocked)
    verdict = Reading.judge(judged, held: request.held?, dropped: dropped, unlocked: unlocked)
    puts "#{request.gem}: #{verdict.lines.join("\n")}", "report: #{report}"
    verdict.status
  end

  # @param argv [Array<String>]
  # @return [Request]
  def parse(argv) = Request.parse(argv)

  # The test files mutineer may run: the ones the gem's own Rake task runs.
  # Some gems narrow them there, to leave out the apps their generator
  # tests write and the tiers that have a task of their own.
  #
  # @param rakefile [String] the text of the gem's Rakefile
  # @return [Array<String>] globs, or the whole test folder
  def test_globs(rakefile)
    globs = rakefile[/t\.test_globs = \[(.*?)\]/m, 1].to_s.scan(/"([^"]+)"/).flatten
    globs.empty? ? ["test"] : globs
  end

  # Runs mutineer inside the gem's own bundle, with the caller's bundle
  # settings dropped, holding the slots of its workers (workers.rb).
  #
  # @param dir [String] the gem's directory
  # @param request [Request]
  # @param settings [Settings::Gem]
  # @param report [String] where the report goes
  # @param judges [Array<String>, nil] flags naming the tests, in the place of the gem's own (#tests)
  # @return [String, nil] the report's path, when one was written
  def mutate(dir, request, settings, report: File.join(dir, ".mutineer", "report.json"), judges: nil)
    FileUtils.mkdir_p(File.dirname(report))
    FileUtils.rm_f(report)
    sources = sources(dir, request, settings)
    env = { "RAILS_ENV" => "test", "COVERAGE" => "0", "POETRY_MUTATION_SOURCES" => files(dir, sources), **UNBUNDLED }
    Workers.start(request, env, [*command(sources, request, report), *(judges || tests(dir, request, settings))], dir)
    report if File.exist?(report)
  end

  # @param dir [String]
  # @param request [Request]
  # @param settings [Settings::Gem]
  # @return [Array<String>] the named files, the guarded ones, or the whole gem
  def sources(dir, request, settings)
    return request.sources if request.guarded && request.narrow
    return guarded(request, settings) if request.guarded

    request.sources.empty? ? whole(dir, settings) : request.sources
  end

  # The whole gem: its lib and app folders, or their files one by one where
  # the gem's generators copy some of them into an app. Those are an app's
  # code, which the gem's own process cannot load.
  #
  # @param dir [String]
  # @param settings [Settings::Gem]
  # @return [Array<String>]
  def whole(dir, settings)
    folders = %w[lib app].select { |folder| Dir.exist?(File.join(dir, folder)) }
    copied = settings.copied.flat_map { |glob| Dir.glob(glob, base: dir) }
    return folders if copied.empty?

    folders.flat_map { |folder| Dir.glob("#{folder}/**/*.rb", base: dir) }.sort - copied
  end

  # @param request [Request]
  # @param settings [Settings::Gem]
  # @return [Array<String>] the files the gem holds at no survivors
  def guarded(request, settings)
    return settings.guarded unless settings.guarded.empty?

    exit fail_with("#{request.gem} holds no guarded files (#{Settings.path(request.gem)})")
  end

  # The tests of a run. A gem with a map of its own lets mutineer pair each
  # source with its tests, and a run of changed lines then uses only the
  # tests of the changed sources. Every other gem runs what its Rake task runs.
  #
  # @param dir [String]
  # @param request [Request]
  # @param settings [Settings::Gem]
  # @return [Array<String>] flags for mutineer
  def tests(dir, request, settings)
    return request.since ? ["--since-paired-tests"] : [] if settings.mapped

    test_globs(File.read(File.join(dir, "Rakefile"))).flat_map { |glob| ["--test", glob] }
  end

  # @param dir [String]
  # @param sources [Array<String>] files and folders
  # @return [String] every Ruby file among them, as the boot file reads them
  def files(dir, sources)
    paths = sources.map { |source| File.join(dir, source) }
    paths.flat_map { |path| Dir.exist?(path) ? Dir.glob(File.join(path, "**/*.rb")) : [path] }.join(File::PATH_SEPARATOR)
  end

  # @param sources [Array<String>]
  # @param request [Request]
  # @param report [String] where the JSON report goes
  # @return [Array<String>] mutineer's command line, but for the tests
  def command(sources, request, report)
    tool = mutineer
    since = request.since ? ["--since", `git -C #{ROOT} rev-parse #{request.since}`.strip] : []
    ["bundle", "exec", "ruby", "-I#{File.join(tool, "lib")}", File.join(tool, "bin", "mutineer"), "run", *sources,
     "--boot", BOOT, "--strategy", "redefine", "--timeout", TIMEOUT.to_s, "--capture-timeout", CAPTURE.to_s,
     "--operators", OPERATORS.join(","), "--no-fail-fast", "--format", "json", "--output", report, *since,
     *request.cache_flags, *request.extra]
  end

  # @return [String] where the pinned mutineer is installed
  def mutineer
    Gem::Specification.find_by_name("mutineer", "= #{VERSION}").full_gem_path
  rescue Gem::MissingSpecError
    abort "mutineer #{VERSION} is not installed: gem install mutineer -v #{VERSION} " \
          "(and run bin/mutation without bundle exec)"
  end

  # @param message [String]
  # @return [Integer]
  def fail_with(message)
    warn message
    2
  end
end
