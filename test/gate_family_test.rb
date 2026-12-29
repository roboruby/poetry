# frozen_string_literal: true

require "test_helper"
require_relative "support/gate_tree"
require_relative "../tools/gate/runner"

# What each gem's chain reads of the tree (family.rb): the gems in its
# bundle, read from its gemspec, its Gemfile and its lock, and the files it
# reads outside both. The small family first, then the tree's own.
class GateFamilyTest < Minitest::Test
  include GateTree

  ROOT = File.expand_path("..", __dir__)
  FAMILY = Gate::Family.new(ROOT)
  # A sibling named by its path from inside a gem: ../poetry-core, or "..", "poetry-core".
  SIBLING = '(\.\./|"\.\.", ?")poetry-[a-z_]+'
  # Where that is not looked for: prose, locks, and data no chain reads a path from.
  UNSEARCHED = %w[:!*.md :!*.lock :!*package-lock.json :!gems/*/icons :!gems/poetry-docs/data].freeze
  # The files that name a sibling outside their gem's bundle and are no
  # part of its chain: scripts a person runs by hand, in another gem's bundle.
  BY_HAND = %r{\Agems/(poetry-figma/script/|poetry-ui/script/theme_port/detector\.rb\z)}
  LOCK = <<~LOCK
    PATH
      remote: .
      specs:
        poetry-core (1)

    PATH
      remote: /a/checkout/gems/poetry-lucide
      specs:
        poetry-lucide (1)

    GEM
      remote: https://rubygems.org/
      specs:
        poetry-ui (1)
        rake (13)
  LOCK

  def test_a_bundle_is_the_siblings_the_gemspec_depends_on_and_the_ones_the_gemfile_names
    in_tree do |root|
      family = Gate::Family.new(root)

      assert_equal %w[poetry-core poetry-docs poetry-ui], family.gems
      assert_equal [[], %w[poetry-core]], [family.bundle("poetry-core"), family.bundle("poetry-ui")]
      assert_equal %w[poetry-core poetry-ui], family.bundle("poetry-docs"), "poetry-ui brings poetry-core with it"
    end
  end

  # poetry-ui's tests may bundle a sibling its gemspec does not name: that
  # sibling is in poetry-ui's bundle, and in nobody's who only depends on
  # poetry-ui.
  def test_a_sibling_only_a_gemfile_names_goes_no_further_than_that_bundle
    in_tree do |root|
      write(root, "gems/poetry-lucide/lib/lucide.rb", "")
      write(root, "gems/poetry-ui/Gemfile", "gem \"poetry-lucide\"\n# gem \"poetry-docs\"\n")
      family = Gate::Family.new(root)

      assert_equal %w[poetry-core poetry-lucide], family.bundle("poetry-ui")
      assert_equal %w[poetry-core poetry-ui], family.bundle("poetry-docs")
    end
  end

  def test_the_path_gems_a_lock_lists_are_in_the_bundle
    in_tree do |root|
      write(root, "gems/poetry-lucide/lib/lucide.rb", "")
      write(root, "gems/poetry-core/Gemfile.lock", LOCK)

      assert_equal %w[poetry-lucide], Gate::Family.new(root).bundle("poetry-core"), "poetry-ui is a released gem there"
    end
  end

  def test_a_path_is_read_by_the_gem_it_is_inside_and_by_each_gem_that_reads_it_from_outside
    assert_equal %w[poetry-core], FAMILY.owners("gems/poetry-core/lib/poetry/core.rb")
    assert_equal [%w[poetry-extract poetry-docs], %w[poetry-docs]],
                 [FAMILY.owners("gems/poetry-extract/CHANGELOG.md"), FAMILY.owners("CHANGELOG.md")]
    assert_equal %w[poetry-agent], FAMILY.owners(".github/ISSUE_TEMPLATE/feedback.yml")
  end

  def test_a_script_of_the_docs_is_read_by_the_package_whose_tests_hold_it
    assert_equal %w[poetry-docs poetry-agent],
                 FAMILY.owners("gems/poetry-docs/app/javascript/poetry_docs/controllers/reveal_controller.js")
  end

  def test_a_path_no_gem_reads_has_no_owner
    assert_equal [[], []], [FAMILY.owners("lib/poetry.rb"), FAMILY.owners("gems/README.md")]
  end

  def test_only_poetry_docs_bundle_has_poetry_motion_and_every_other_gem_s_has_poetry_core
    assert_equal(%w[poetry-docs], FAMILY.gems.select { |gem| FAMILY.bundle(gem).include?("poetry-motion") })
    assert_equal(FAMILY.gems - %w[poetry-core], FAMILY.gems.select { |gem| FAMILY.bundle(gem).include?("poetry-core") })
    assert_equal %w[poetry-agent poetry-core], FAMILY.bundle("poetry-figma"), "not what poetry-agent's own tests bundle"
  end

  def test_every_gem_that_reads_files_from_outside_is_a_gem_of_the_tree
    assert_empty Gate::Family::READS.keys - FAMILY.gems
  end

  # As far as a search goes: a chain that reads a sibling some other way
  # (from the repository's root, say) is found by reading it.
  def test_a_sibling_a_gem_names_by_path_is_in_its_bundle_or_among_the_files_it_reads
    unread = named_by_path.reject { |file, sibling| read?(file[Gate::Family::INSIDE, 1], sibling) || file.match?(BY_HAND) }

    assert_empty unread, "a chain reads a sibling outside its bundle: add what it reads to Gate::Family::READS, " \
                         "or the file to BY_HAND here when no chain runs it"
  end

  private

  # @return [Array<Array(String, String)>] each file of a gem that names a sibling by path, and the sibling
  def named_by_path
    found = Gate::Git.read(ROOT, "grep", "-I", "-o", "-E", SIBLING, "--", "gems", *UNSEARCHED)
    named = found.lines.map { |line| [line[/\A[^:]+/], line[/poetry-[a-z_]+\s*\z/].strip] }.uniq
    named.select { |_file, sibling| FAMILY.gems.include?(sibling) }
  end

  # @return [Boolean] whether the gem's chain is known to read the sibling: its bundle has it, or READS names it
  def read?(gem, sibling)
    return true if [gem, *FAMILY.bundle(gem)].include?(sibling)

    Gate::Family::READS.fetch(gem, []).any? { |pattern| pattern.source.include?("gems/#{sibling}/") }
  end
end
