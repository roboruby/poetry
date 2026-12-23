# frozen_string_literal: true

require "test_helper"
require_relative "support/gate_tree"
require_relative "../tools/gate/runner"

# What the working tree holds, as a pass is remembered for it (content.rb):
# the index, with what differs from it read from disk.
class GateContentTest < Minitest::Test
  include GateTree

  CORE = "gems/poetry-core/lib/core.rb"
  MORE = "gems/poetry-core/lib/more.rb"

  def test_the_content_is_every_file_git_tracks_and_every_one_it_does_not_ignore
    in_tree do |root|
      write(root, "gems/poetry-ui/lib/new.rb", "NEW = 1\n")
      write(root, "tmp/gate/run.log", "ignored")
      write(root, "gems/poetry-ui/Gemfile.lock", "ignored")

      assert_equal (FILES.keys + %w[gems/poetry-ui/lib/new.rb]).sort, Gate::Content.read(root).paths
    end
  end

  def test_a_gem_s_digest_moves_with_a_file_of_it_changed_added_or_removed_and_no_other_gem_s_does
    in_tree do |root|
      seen = [digests(root), *after_each(root, [CORE, "CORE = 2\n"], [MORE, ""], [CORE, nil])]

      assert_equal 4, seen.map { |digest| digest.gems.fetch("poetry-core") }.uniq.size
      assert_equal 1, seen.map { |digest| [digest.gems.fetch("poetry-ui"), digest.shared] }.uniq.size
    end
  end

  # A gate run before the commit and one after it are of the same content.
  def test_the_same_content_has_the_same_digest_before_a_commit_and_after_it
    in_tree do |root|
      FileUtils.chmod(0o755, File.join(root, "gems/poetry-ui/lib/ui.rb"))
      pending = after_each(root, [CORE, "CORE = 2\n"], [MORE, "MORE = 1\n"], ["Rakefile", nil]).last
      commit(root, "a change")

      assert_equal pending, digests(root)
    end
  end

  def test_a_file_put_back_as_it_was_is_the_content_it_was
    in_tree do |root|
      before = digests(root)
      changed, back = after_each(root, [CORE, "CORE = 2\n"], [CORE, FILES.fetch(CORE)])

      refute_equal before, changed
      assert_equal before, back
    end
  end

  def test_a_link_is_read_as_where_it_points_and_a_file_made_executable_is_another_file
    in_tree do |root|
      seen = [digests(root)]
      File.symlink("core.rb", File.join(root, "gems/poetry-core/lib/link.rb"))
      seen << digests(root)
      FileUtils.chmod(0o755, File.join(root, CORE))

      assert_equal 3, [*seen, digests(root)].map(&:whole).uniq.size
    end
  end

  def test_a_file_a_gem_reads_from_outside_its_folder_is_part_of_that_gem_s_digest
    in_tree do |root|
      before = digests(root)
      after = after_each(root, ["CHANGELOG.md", "# Changelog\n\n## [1]\n"]).last

      refute_equal before.gems.fetch("poetry-docs"), after.gems.fetch("poetry-docs")
      assert_equal [before.gems.fetch("poetry-core"), before.shared], [after.gems.fetch("poetry-core"), after.shared]
    end
  end

  def test_a_file_only_the_root_reads_moves_the_whole_tree_s_digest_and_no_other
    in_tree do |root|
      before = digests(root)
      after = after_each(root, ["lib/poetry.rb", "module Poetry; VERSION = 1; end\n"]).last

      assert_equal [before.shared, before.gems], [after.shared, after.gems]
      refute_equal before.whole, after.whole
    end
  end

  def test_a_file_that_reaches_every_unit_moves_the_digest_every_unit_shares
    in_tree do |root|
      before = digests(root)
      after = after_each(root, [".tool-versions", "ruby 4.0.10\n"]).last

      refute_equal before.shared, after.shared
      assert_equal before.gems, after.gems
    end
  end

  private

  def digests(root) = Gate::Content.read(root).digests(Gate::Family.new(root))

  # Makes each change, a path and its new text or nil to remove it.
  #
  # @return [Array<Gate::Content::Digests>] the digests after each
  def after_each(root, *changes)
    changes.map do |path, text|
      text ? write(root, path, text) : FileUtils.rm(File.join(root, path))
      digests(root)
    end
  end
end
