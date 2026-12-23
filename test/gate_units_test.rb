# frozen_string_literal: true

require "test_helper"
require "json"
require_relative "support/gate_tree"
require_relative "../tools/gate/runner"

# The units of the tree (units.rb), and its table held to what the gems'
# chains do: one that forks workers or starts Node says so there.
class GateUnitsTest < Minitest::Test
  include GateTree

  ROOT = File.expand_path("..", __dir__)
  FAMILY = Gate::Family.new(ROOT)
  UNITS = Gate::Units.all(FAMILY)
  PACKAGES = UNITS.select { |unit| unit.name.start_with?("npm-") }
  WORKERS = { "VITEST_MAX_WORKERS" => "{slots}" }.freeze

  def test_the_units_are_every_gem_s_chain_the_root_s_and_the_packages_ci_tests
    in_tree do |root|
      units = Gate::Units.all(Gate::Family.new(root))

      assert_equal %w[poetry-core poetry-docs poetry-ui root npm-poetry-core], units.map(&:name)
      assert_equal ["gems/poetry-core", ".", "gems/poetry-core"], units.values_at(0, 3, 4).map(&:dir)
      assert_equal ["poetry-core", nil, "poetry-core"], units.values_at(0, 3, 4).map(&:gem)
    end
  end

  def test_a_gem_with_no_rakefile_has_no_chain_and_a_workflow_with_no_javascript_job_stops_the_gate
    in_tree do |root|
      FileUtils.rm(File.join(root, "gems/poetry-ui/Rakefile"))
      write(root, Gate::Units::CI, "jobs: {}\n")

      assert_equal %w[poetry-core poetry-docs], Gate::Units.chains(Gate::Family.new(root)).map(&:name)
      assert_raises(Gate::Failure) { Gate::Units.packages(root) }
    end
  end

  def test_a_chain_is_one_rake_in_the_gem_s_bundle_holding_one_slot
    chain = unit("poetry-tabler")

    assert_equal [[%w[bundle exec rake]], 1, {}], [chain.steps, chain.slots, chain.env]
    assert_equal [true, false, false], [chain.bundle, chain.node, chain.browser]
  end

  def test_a_package_s_tests_start_node_ask_for_slots_and_are_told_their_workers
    package = unit("npm-poetry-core")

    assert_equal [[%w[npm test]], WORKERS], [package.steps, package.env]
    assert_equal [false, true], [package.bundle, package.node]
    assert_operator package.slots, :>, 1
  end

  def test_the_packages_are_the_ones_ci_s_javascript_job_lists_and_the_figma_plugin_is_typechecked_first
    figma = unit("npm-poetry-figma")

    assert_equal %w[core charts motion island agent figma].map { |name| "npm-poetry-#{name}" }, PACKAGES.map(&:name)
    assert_equal ["gems/poetry-figma/plugin", "poetry-figma"], [figma.dir, figma.gem]
    assert_equal [%w[npm run typecheck], %w[npm test]], figma.steps
  end

  def test_every_gem_has_a_chain_and_the_root_has_its_own
    assert_equal FAMILY.gems + ["root"], (UNITS - PACKAGES).map(&:name)
    assert_empty Gate::Units::CHAINS.keys - FAMILY.gems
  end

  # Rails forks a worker for every processor unless PARALLEL_WORKERS names a count.
  def test_a_chain_whose_tests_fork_workers_asks_for_slots_and_tells_the_tests_how_many
    forking = FAMILY.gems.select { |gem| read(gem, "test/test_helper.rb").include?("parallelize(") }

    assert_equal %w[poetry-docs], forking
    assert_equal({ "PARALLEL_WORKERS" => "{slots}" }, unit("poetry-docs").env)
    assert_operator unit("poetry-docs").slots, :>, 1
  end

  def test_a_chain_that_ends_with_the_package_s_tests_starts_node_and_tells_them_their_workers
    with_packages = FAMILY.gems.select { |gem| read(gem, "Rakefile").include?('sh "npm ') }

    assert_equal %w[poetry-island poetry-motion], with_packages
    assert_equal([WORKERS] * 2, with_packages.map { |gem| unit(gem).env })
    assert_equal with_packages, UNITS.select { |unit| unit.bundle && unit.node }.map(&:name)
  end

  # VITEST_MAX_WORKERS is how vitest 5 is told a count. Another major is
  # read again before this number moves.
  def test_every_package_locks_the_vitest_that_reads_its_workers_from_the_environment
    told = UNITS.select { |unit| unit.env == WORKERS }.map(&:dir).uniq

    assert_equal ["5"], told.map { |dir| vitest(dir) }.uniq
  end

  def test_a_chain_with_a_test_that_drives_a_browser_says_so
    assert_equal FAMILY.gems.select { |gem| drives_browser?(gem) }, UNITS.select(&:browser).map(&:name)
  end

  private

  def unit(name) = UNITS.find { |unit| unit.name == name }

  def read(gem, path)
    file = File.join(ROOT, "gems", gem, path)
    File.exist?(file) ? File.read(file) : ""
  end

  # @return [String] the major version of vitest the folder's package-lock.json holds
  def vitest(dir)
    lock = JSON.parse(File.read(File.join(ROOT, dir, "package-lock.json")))
    lock.dig("packages", "node_modules/vitest", "version").to_s[/\A\d+/]
  end

  # A test that starts the browser poetry-core finds, where the machine has one.
  def drives_browser?(gem)
    tests = Dir.glob("test/**/*_test.rb", base: File.join(ROOT, "gems", gem))
    tests.any? { |test| read(gem, test).include?("no browser on this machine") }
  end
end
