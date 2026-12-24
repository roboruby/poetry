# frozen_string_literal: true

require "test_helper"
require "open3"
require "rbconfig"
require "timeout"
require "tmpdir"
require_relative "../tools/gate/heavy"

# bin/heavy as a script in another repository would start it: the command
# runs holding slots, reads the count it was granted, and its exit status
# is the answer.
class GateHeavyTest < Minitest::Test
  HEAVY = File.expand_path("../bin/heavy", __dir__)
  GRANTED = ["--", RbConfig.ruby, "-e", "print ARGV.first", "{slots}"].freeze
  HELD = ["--", RbConfig.ruby, "-e", "print ENV.fetch('HEAVY_SLOTS_HELD', 'none')"].freeze

  def test_the_command_is_given_the_count_it_was_granted_in_the_place_of_the_marker
    in_pool("3") do
      assert_equal ["1", 0], heavy(*GRANTED).values_at(0, 2), "one slot unless it asks for more"
      assert_equal ["2", 0], heavy("--want", "2", *GRANTED).values_at(0, 2)
      assert_equal ["3", 0], heavy("--want", "8", *GRANTED).values_at(0, 2), "never more than the pool has"
    end
  end

  def test_it_ends_with_the_command_s_own_exit_status
    in_pool("2") do
      assert_equal 7, heavy("--", "sh", "-c", "exit 7").last
      assert_equal 143, heavy("--", "sh", "-c", "kill -TERM $$").last, "128 and the signal's number"
    end
  end

  def test_a_command_line_it_does_not_know_is_a_usage_error_and_a_command_that_cannot_start_is_not_found
    in_pool("2") do
      assert_equal [2, 2], [heavy.last, heavy("--wants", "2", "--", "true").last]
      assert_includes heavy[1], "usage: bin/heavy"
      assert_equal 127, heavy("--", "/nowhere/command").last
    end
  end

  # The inner one would wait for ever on the two slots the outer one holds.
  def test_a_heavy_command_inside_another_is_counted_once
    in_pool("2") do
      inner = [RbConfig.ruby, HEAVY, "--want", "2", *HELD]

      assert_equal ["2", 0], heavy_in_time(20, "--want", "2", "--", *inner)
    end
  end

  # Jobs that fit in the free slots could pass it for ever.
  def test_a_command_that_has_waited_out_the_pool_s_patience_is_given_the_slots_that_are_free
    in_pool("3") do
      @env["HEAVY_SLOTS_PATIENCE"] = "0.3"

      holding_two { assert_equal ["1", 0], heavy_in_time(30, "--want", "3", "--at-least", "2", *GRANTED) }
    end
  end

  def test_switched_off_the_command_is_told_nothing_and_given_what_it_asked_for
    in_pool("off") do |dir|
      assert_equal ["none", 0], heavy(*HELD).values_at(0, 2)
      assert_equal "64", heavy("--want", "64", *GRANTED).first
      assert_empty Dir.children(dir)
    end
  end

  def test_status_says_how_much_of_the_pool_is_held
    in_pool("4") do |dir|
      assert_equal ["0 of 4 slots held, in #{dir}/slots\n", 0], heavy("--status").values_at(0, 2)
    end
  end

  private

  # A pool of that size in a folder of its own, for the block. bin/heavy
  # needs no bundle, so the one the tests run in is not handed down.
  def in_pool(size)
    Dir.mktmpdir do |dir|
      @env = { "HEAVY_SLOTS" => size, "HEAVY_SLOTS_DIR" => File.join(dir, "slots"), "HEAVY_SLOTS_HELD" => nil,
               "HEAVY_SLOTS_PATIENCE" => nil, "RUBYOPT" => nil }
      yield dir
    end
  end

  # Runs the block while another command holds two slots of the pool.
  def holding_two
    held = [RbConfig.ruby, "-e", "$stdout.sync = true\nputs :held\nsleep"]
    holder = IO.popen(@env, [RbConfig.ruby, HEAVY, "--want", "2", "--", *held])
    holder.gets
    yield
  ensure
    Process.kill("TERM", holder.pid)
    holder.close
  end

  # bin/heavy given that long: one that has not ended by then is ended with what it started, so a
  # command that would wait for ever fails its test and does not hold the tests up.
  #
  # @return [Array(String, Integer), nil] what it printed and its exit status, or nil when it was ended
  def heavy_in_time(seconds, *)
    run = IO.popen(@env, [RbConfig.ruby, HEAVY, *], err: File::NULL, pgroup: true)
    printed = Timeout.timeout(seconds) { run.read }
    run.close
    [printed, $CHILD_STATUS.exitstatus]
  rescue Timeout::Error
    Process.kill("KILL", -run.pid)
    run.close
  end

  # @return [Array(String, String, Integer)] what bin/heavy printed, what it said, and its exit status
  def heavy(*)
    out, err, status = Open3.capture3(@env, RbConfig.ruby, HEAVY, *)
    [out, err, status.exitstatus]
  end
end
