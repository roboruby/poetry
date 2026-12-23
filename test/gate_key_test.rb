# frozen_string_literal: true

require "test_helper"
require_relative "support/gate_tree"
require_relative "../tools/gate/runner"

# What a pass is remembered for (key.rb): a key stands while the unit, its
# versions, its locked gems and the content it reads stand, and moves with
# any of them.
class GateKeyTest < Minitest::Test
  include GateTree

  # The versions of a machine, as the key asks for them.
  Machine = Struct.new(:ruby_version, :node_version, :browser) do
    def ruby(_dir) = ruby_version
    def node(_dir) = node_version
  end
  MACHINE = Machine.new("ruby 4.0.9", "v26", "159")
  EVERY = %w[poetry-core poetry-docs poetry-ui root npm-poetry-core].freeze
  LOCK = <<~LOCK
    PATH
      remote: .
      specs:
        poetry-ui (0.2.0)

    PATH
      remote: /here/gems/poetry-core
      specs:
        poetry-core (0.2.0)

    GEM
      remote: https://rubygems.org/
      specs:
        rake (13.4.1)

    CHECKSUMS
      poetry-core (0.2.0)
      rake (13.4.1) sha256=aa
  LOCK

  def test_a_key_moves_with_the_unit_s_own_gem_and_with_a_gem_in_its_bundle_and_with_no_other
    in_tree do |root|
      before = keys(root)
      write(root, "gems/poetry-ui/lib/ui.rb", "UI = 2\n")

      assert_equal %w[poetry-docs poetry-ui root], moved(before, keys(root))
    end
  end

  def test_only_the_root_s_key_moves_with_a_file_only_the_root_reads
    in_tree do |root|
      before = keys(root)
      write(root, "lib/poetry.rb", "module Poetry; VERSION = 1; end\n")

      assert_equal %w[root], moved(before, keys(root))
    end
  end

  def test_every_key_moves_with_a_file_that_reaches_every_unit
    in_tree do |root|
      before = keys(root)
      write(root, ".tool-versions", "ruby 4.0.10\n")

      assert_equal EVERY, moved(before, keys(root))
    end
  end

  def test_a_key_moves_with_the_ruby_and_only_a_unit_that_starts_node_or_a_browser_with_theirs
    in_tree do |root|
      before = keys(root)

      assert_equal EVERY, moved(before, keys(root, Machine.new("ruby 4.0.10", "v26", "159")))
      assert_equal %w[npm-poetry-core], moved(before, keys(root, Machine.new("ruby 4.0.9", "v27", "159")))
      assert_equal %w[poetry-core], moved(before, keys(root, Machine.new("ruby 4.0.9", "v26", "160")))
    end
  end

  def test_a_key_moves_with_the_gems_the_unit_s_bundle_has_locked
    in_tree do |root|
      before = keys(root)
      write(root, "gems/poetry-ui/Gemfile.lock", LOCK)
      locked = keys(root)
      write(root, "gems/poetry-ui/Gemfile.lock", LOCK.gsub("13.4.1", "13.4.2"))

      assert_equal [%w[poetry-ui]] * 2, [moved(before, locked), moved(locked, keys(root))]
    end
  end

  # Another checkout's lock names its own paths, and the family's gems at
  # whatever version they had when it was written.
  def test_a_lock_is_the_same_wherever_the_family_s_own_gems_are_and_whatever_their_version
    elsewhere = LOCK.sub("/here/", "/there/").gsub("0.2.0", "0.1.13")

    assert_equal Gate::Key.locked(LOCK), Gate::Key.locked(elsewhere)
    refute_equal Gate::Key.locked(LOCK), Gate::Key.locked(LOCK.sub("sha256=aa", "sha256=bb"))
  end

  def test_a_key_moves_with_a_variable_that_changes_what_a_chain_runs_and_with_no_other
    in_tree do |root|
      before = with_env("POETRY_RAILS" => nil) { keys(root) }

      assert_equal EVERY, moved(before, with_env("POETRY_RAILS" => "main") { keys(root) })
      assert_equal before, with_env("POETRY_RAILS" => nil, "EDITOR" => "another") { keys(root) }
    end
  end

  def test_a_key_is_of_the_unit_s_name_and_commands
    in_tree do |root|
      family = Gate::Family.new(root)
      unit = Gate::Units.all(family).first
      other = unit.dup.tap { |renamed| renamed.steps = [%w[bundle exec rake test]] }

      assert_equal 2, [unit, other].map { |each| key(family, each) }.uniq.size
      assert_match(/\A\h{64}\z/, key(family, unit))
    end
  end

  private

  # @return [Hash{String => String}] each unit's key, as the tree stands
  def keys(root, machine = MACHINE)
    family = Gate::Family.new(root)
    digests = Gate::Content.read(root).digests(family)
    key = Gate::Key.new(family, machine)
    Gate::Units.all(family).to_h { |unit| [unit.name, key.of(unit, digests)] }
  end

  def key(family, unit)
    Gate::Key.new(family, MACHINE).of(unit, Gate::Content.read(family.root).digests(family))
  end

  def moved(before, after) = before.keys.reject { |name| before.fetch(name) == after.fetch(name) }
end
