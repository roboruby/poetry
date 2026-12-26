# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require_relative "../tools/mutation/parents"

# The order the boot file of a mutation run loads its sources in. A run
# that named one of poetry-ui's testers alone stopped before its first
# mutant on a constant the file above it loads, and so did the second
# judgement of a tester's survivors, which then all stood.
class MutationParentsTest < Minitest::Test
  UI = File.expand_path("../gems/poetry-ui/lib/poetry/ui", __dir__)

  def test_a_tester_is_loaded_after_the_file_that_loads_what_it_is_built_on
    order = Mutation::Parents.before(["#{UI}/testing/tree.rb", "#{UI}/testing/select.rb"])

    ours = order.select { |file| file.start_with?(UI) }

    assert_equal ["#{UI}.rb", "#{UI}/testing.rb", "#{UI}/testing/tree.rb", "#{UI}/testing/select.rb"], ours
  end

  def test_a_file_is_loaded_after_every_file_named_for_a_folder_it_stands_in_the_outermost_first
    Dir.mktmpdir do |dir|
      dir = File.realpath(dir)
      FileUtils.mkdir_p("#{dir}/a/b/c")
      %w[a.rb a/b/c.rb a/b/c/d.rb].each { |file| File.write("#{dir}/#{file}", "") }

      assert_equal ["#{dir}/a.rb", "#{dir}/a/b/c.rb"], Mutation::Parents.of("#{dir}/a/b/c/d.rb")
      assert_equal %w[a.rb a/b/c.rb a/b/c/d.rb].map { |file| "#{dir}/#{file}" },
                   Mutation::Parents.before(["#{dir}/a/b/c.rb", "#{dir}/a/b/c/d.rb"])
    end
  end

  def test_a_file_that_stands_alone_is_loaded_as_it_is
    Dir.mktmpdir do |dir|
      file = File.join(File.realpath(dir), "alone.rb")

      assert_equal [file], Mutation::Parents.before([file])
    end
  end
end
