# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require_relative "support/gate_tree"
require_relative "../tools/gate/runner"

# The passes the gate remembers (store.rb).
class GateStoreTest < Minitest::Test
  include GateTree

  KEY = "a" * 64
  OTHER = "b" * 64
  PASS = { "unit" => "poetry-ui", "at" => "2026-12-23T06:27:47Z", "seconds" => 625, "checkout" => "/a/checkout",
           "commit" => "3ea00d0730ec327ae549e7a33f9e86ee039679b0", "uncommitted" => false }.freeze
  NOW = Time.utc(2026, 12, 23, 12)

  def test_a_pass_is_remembered_for_its_key_and_for_no_other
    in_store do |store|
      store.record(KEY, PASS)

      assert_equal PASS.merge("key" => KEY), store.pass(KEY)
      assert_nil store.pass(OTHER)
      assert_equal ["#{KEY}.json"], Dir.children(File.join(store.dir, "passes")), "one file, and nothing left beside it"
    end
  end

  def test_the_store_keeps_how_long_each_unit_last_took
    in_store do |store|
      store.record(KEY, PASS)
      store.record(OTHER, PASS.merge("unit" => "root", "seconds" => 11))
      store.record("c" * 64, PASS.merge("seconds" => 600))

      assert_equal({ "poetry-ui" => 600, "root" => 11 }, store.seconds)
    end
  end

  def test_an_empty_store_remembers_nothing
    in_store do |store|
      store.prune(NOW)

      assert_nil store.pass(KEY)
      assert_empty store.seconds
    end
  end

  def test_a_file_that_is_no_pass_is_no_pass
    in_store do |store|
      write(store.dir, "passes/#{KEY}.json", "{\"unit\": \"poetry-")
      write(store.dir, "seconds.json", "")

      assert_nil store.pass(KEY)
      assert_empty store.seconds
    end
  end

  def test_a_pass_older_than_the_days_kept_is_removed
    in_store do |store|
      aged(store, KEY, 61)
      aged(store, OTHER, 59)
      store.prune(NOW)

      assert_nil store.pass(KEY)
      assert_equal "poetry-ui", store.pass(OTHER).fetch("unit")
    end
  end

  def test_the_store_is_where_the_environment_says
    with_env("POETRY_GATE_CACHE" => "/elsewhere/gate") { assert_equal "/elsewhere/gate", Gate::Store.new.dir }
  end

  def test_the_store_is_among_the_user_s_caches_unless_the_environment_says
    caches = RUBY_PLATFORM.include?("darwin") ? File.join(Dir.home, "Library/Caches") : "/caches"

    with_env("POETRY_GATE_CACHE" => nil, "XDG_CACHE_HOME" => "/caches") do
      assert_equal File.join(caches, "poetry-gate"), Gate::Store.new.dir
    end
  end

  private

  def in_store
    Dir.mktmpdir { |dir| yield Gate::Store.new(File.join(dir, "store")) }
  end

  # Remembers a pass as if that many days ago.
  def aged(store, key, days)
    store.record(key, PASS)
    at = NOW - (days * 86_400)
    File.utime(at, at, File.join(store.dir, "passes", "#{key}.json"))
  end
end
