# frozen_string_literal: true

require "test_helper"
require_relative "support/gate_tree"
require_relative "../tools/gate/runner"

# What a change reaches (reach.rb), on the tree's own family: the gem a
# changed file is in, the gems whose bundle holds it, the root whenever
# anything changed, and everything for a file of a kind nobody has read.
# gate_change_test.rb has what counts as the change.
class GateReachTest < Minitest::Test
  FAMILY = Gate::Family.new(File.expand_path("..", __dir__))
  UNITS = Gate::Units.all(FAMILY)
  EVERY = UNITS.map(&:name)
  ANYTHING = Gate::Reach::ANYTHING
  # What only the root's chain reads.
  UMBRELLA = %w[lib/poetry.rb test/test_poetry.rb bin/gate tools/gate/reach.rb tools/mutation/gems/poetry-ui.yml
                rakelib/yard.rake Rakefile Gemfile poetry.gemspec README.md AGENTS.md .rubocop-umbrella.yml
                .yard_coverage .githooks/pre-commit .github/workflows/mutation.yml].freeze
  # What every gem runs under, and files of a kind nobody has read.
  UNKNOWN = %w[.tool-versions .ruby-version VERSION .gitignore docker-compose.yml gems/README.md].freeze

  # The change of 7f69538a..add3d745: 1,253 seconds of every chain, and
  # poetry-ui's ten minutes among them, for what these four units hold.
  def test_a_change_to_poetry_motion_reaches_it_its_package_the_one_bundle_that_has_it_and_the_root
    reached = reasons(%w[gems/poetry-motion/app/javascript/poetry/motion/dock_controller.js
                         gems/poetry-motion/test/components/poetry/motion/dock_test.rb])

    assert_equal %w[poetry-docs poetry-motion root npm-poetry-motion], reached.keys
    assert_equal ["its bundle has poetry-motion", "poetry-motion changed", ANYTHING, "poetry-motion changed"],
                 reached.values
  end

  def test_a_change_to_poetry_core_reaches_every_unit
    reached = reasons(%w[gems/poetry-core/lib/poetry/core/icons.rb])

    assert_equal EVERY, reached.keys
    assert_equal ["its bundle has poetry-core"], reached.except("poetry-core", "npm-poetry-core", "root").values.uniq
  end

  def test_a_change_to_poetry_ui_reaches_the_bundles_that_have_it_and_no_icon_set
    reached = reasons(%w[gems/poetry-ui/app/components/poetry/ui/button/component.rb]).keys

    assert_equal %w[poetry-agent poetry-docs poetry-jumpstart_pro poetry-simple_form poetry-ui root npm-poetry-agent],
                 reached
  end

  def test_a_gem_that_changed_and_whose_bundle_has_one_that_changed_gives_both_reasons
    reached = reasons(%w[gems/poetry-motion/lib/a.rb gems/poetry-docs/app/b.rb plugins/poetry/skills/poetry/SKILL.md])

    assert_equal "poetry-docs changed, and its bundle has poetry-motion", reached.fetch("poetry-docs")
    assert_equal %w[poetry-docs poetry-motion root npm-poetry-motion], reached.keys
  end

  def test_a_change_to_two_gems_names_both_in_the_bundle_that_has_them
    reached = reasons(%w[gems/poetry-motion/lib/a.rb gems/poetry-lucide/lib/b.rb])

    assert_equal "its bundle has poetry-lucide and poetry-motion", reached.fetch("poetry-docs")
    assert_equal "its bundle has poetry-lucide", reached.fetch("poetry-ui")
  end

  def test_what_only_the_root_s_chain_reads_reaches_only_the_root
    assert_equal([%w[root]] * UMBRELLA.size, UMBRELLA.map { |path| reasons([path]).keys })
  end

  # A package is a unit because the workflow lists it, and may be new there.
  def test_the_workflow_that_lists_the_packages_reaches_each_of_them
    reached = reasons(%w[.github/workflows/ci.yml])

    assert_equal ["root", *EVERY.grep(/\Anpm-/)], reached.keys
    assert_equal ".github/workflows/ci.yml lists it, and changed", reached.fetch("npm-poetry-figma")
  end

  def test_what_every_gem_runs_under_and_a_file_of_a_kind_nobody_has_read_reach_everything
    assert_equal([EVERY] * UNKNOWN.size, UNKNOWN.map { |path| reasons([path]).keys })
    assert_equal ["VERSION reaches every unit"], reasons(%w[lib/poetry.rb VERSION gems/poetry-ui/a.rb]).values.uniq
  end

  def test_a_gem_s_folder_that_is_gone_reaches_everything
    reached = reasons(%w[gems/poetry-gone/lib/gone.rb])

    assert_equal ["gems/poetry-gone/lib/gone.rb reaches every unit"], reached.values.uniq
  end

  def test_a_changelog_reaches_the_gem_it_is_in_and_the_docs_that_read_it
    reached = reasons(%w[gems/poetry-extract/CHANGELOG.md])

    assert_equal({ "poetry-docs" => "it reads gems/poetry-extract/CHANGELOG.md",
                   "poetry-extract" => "poetry-extract changed", "root" => ANYTHING }, reached)
  end

  def test_a_file_a_gem_reads_from_outside_its_folder_reaches_that_gem_and_the_bundles_that_have_it
    reached = reasons(%w[.github/ISSUE_TEMPLATE/feedback.yml])

    assert_equal "it reads .github/ISSUE_TEMPLATE/feedback.yml", reached.fetch("poetry-agent")
    assert_equal %w[poetry-agent poetry-docs poetry-figma root npm-poetry-agent npm-poetry-figma], reached.keys
  end

  def test_nothing_changed_reaches_nothing_and_every_unit_can_be_asked_for
    everything = Gate::Reach.everything(FAMILY, "--all")

    assert_empty reasons([])
    assert_equal ["--all"], UNITS.map { |unit| everything.why(unit) }.uniq
  end

  private

  # @return [Hash{String => String}] each unit the paths reach, with why
  def reasons(paths)
    reach = Gate::Reach.new(FAMILY, paths)
    UNITS.to_h { |unit| [unit.name, reach.why(unit)] }.compact
  end
end
