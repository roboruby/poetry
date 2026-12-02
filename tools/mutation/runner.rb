# frozen_string_literal: true

require "fileutils"
require "json"
require "tmpdir"
require_relative "reading"
require_relative "tree"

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
#
# A run happens in a tree of its own, a clone of this repository at HEAD:
# mutineer writes a hidden file beside each source while a mutant runs, and
# the linters of another session at work in this tree would read it.
# `--here` runs in place, for CI or a tree nobody else is working in.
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
  ROOT = File.expand_path("../..", __dir__)
  BOOT = File.expand_path("boot.rb", __dir__)
  USAGE = "usage: bin/mutation <gem> [source...] [--since REF] [--here] [-- flags for mutineer]"

  # What one command line asks for.
  Request = Struct.new(:gem, :sources, :since, :here, :extra)

  module_function

  # Runs one request from the command line.
  #
  # @param argv [Array<String>]
  # @return [Integer] the exit status
  def run(argv)
    request = parse(argv)
    return fail_with(USAGE) if request.gem.nil?

    dir = File.join(request.here ? ROOT : Tree.prepare(request.gem), "gems", request.gem)
    return fail_with("no such gem: #{request.gem}") unless File.directory?(dir)

    report = mutate(dir, request)
    report ? conclude(request, report) : fail_with("#{request.gem}: mutineer wrote no report (it says why above)")
  end

  # @param request [Request]
  # @param report [String] the report's path
  # @return [Integer] the exit status
  def conclude(request, report)
    verdict = Reading.judge(JSON.parse(File.read(report)), since: !request.since.nil?)
    puts "#{request.gem}: #{verdict.lines.join("\n")}", "report: #{report}"
    verdict.status
  end

  # @param argv [Array<String>]
  # @return [Request]
  def parse(argv)
    split = argv.index("--") || argv.size
    words = argv.first(split)
    since = words.index("--since")
    ref = words.slice!(since, 2).last if since
    here = !words.delete("--here").nil?
    Request.new(words.first, words.drop(1), ref, here, argv.drop(split + 1))
  end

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
  # settings dropped.
  #
  # @param dir [String] the gem's directory
  # @param request [Request]
  # @return [String, nil] the report's path, when one was written
  def mutate(dir, request)
    report = File.join(dir, ".mutineer", "report.json")
    FileUtils.mkdir_p(File.dirname(report))
    FileUtils.rm_f(report)
    sources = request.sources
    sources = %w[lib app].select { |folder| Dir.exist?(File.join(dir, folder)) } if sources.empty?
    env = { "RAILS_ENV" => "test", "COVERAGE" => "0", "POETRY_MUTATION_SOURCES" => files(dir, sources),
            "BUNDLE_GEMFILE" => nil, "BUNDLE_LOCKFILE" => nil, "RUBYOPT" => nil, "RUBYLIB" => nil }
    system(env, *command(dir, sources, request, report), chdir: dir)
    report if File.exist?(report)
  end

  # @param dir [String]
  # @param sources [Array<String>] files and folders
  # @return [String] every Ruby file among them, as the boot file reads them
  def files(dir, sources)
    paths = sources.map { |source| File.join(dir, source) }
    paths.flat_map { |path| Dir.exist?(path) ? Dir.glob(File.join(path, "**/*.rb")) : [path] }.join(File::PATH_SEPARATOR)
  end

  # @param dir [String]
  # @param sources [Array<String>]
  # @param request [Request]
  # @param report [String] where the JSON report goes
  # @return [Array<String>] mutineer's command line
  def command(dir, sources, request, report)
    tool = mutineer
    tests = test_globs(File.read(File.join(dir, "Rakefile"))).flat_map { |glob| ["--test", glob] }
    since = request.since ? ["--since", `git -C #{ROOT} rev-parse #{request.since}`.strip] : []
    ["bundle", "exec", "ruby", "-I#{File.join(tool, "lib")}", File.join(tool, "bin", "mutineer"), "run", *sources,
     "--boot", BOOT, *tests, "--strategy", "redefine", "--timeout", TIMEOUT.to_s, "--operators", OPERATORS.join(","),
     "--no-fail-fast", "--format", "json", "--output", report, *since, *request.extra]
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
