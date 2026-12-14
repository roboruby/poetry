# frozen_string_literal: true

require "test_helper"
require "poetry/figma/cli"
require_relative "cli_fake_figma"

# `bin/poetry figma push` in an app of its own (Matt's "status, bridge, push", 2026-12-11): the capture it runs in
# the app, what a dry run names against the last push, the file it refuses to push to, a first push's setup, and
# what a push answers and leaves (the record and the library) once the file took it.
class CliPushTest < Minitest::Test
  include CliFakeFigma

  CLI = Poetry::Figma::CLI
  DIFF = Poetry::Figma::PlanDiff
  STOPPED = "the capture stopped (bin/rails runner #{Poetry::Figma.root}/script/library/capture.rb --host ...):".freeze

  def plan(components, variables = {})
    { "theme" => "shop", "mode" => "light", "textStyles" => [], "icons" => [],
      "collections" => [{ "name" => "Poetry size",
                          "variables" => variables.map { |id, px| { "id" => id, "values" => { "default" => px } } } }],
      "components" => components.map do |id, hashes|
        { "id" => id, "name" => id.split("/").last, "variants" => hashes.map do |key, hash|
          { "key" => key, "hash" => hash }
        end }
      end }
  end

  def captured_line(text) = text.lines.first.chomp

  def test_a_dry_run_before_any_push_captures_in_the_app_and_would_add_everything
    in_app do |app, _bridge|
      components = { "poetry/ui/badge" => { "a" => "1", "b" => "2" }, "poetry/ui/card" => { "c" => "3" } }
      app.captures("plan.json" => plan(components, "size/spacing/1" => 4))
      result = CLI.run("action" => "push", "dry-run" => true, "name" => "shop", "port" => 1)
      lines = result.text.lines(chomp: true)

      assert_match(/\ACaptured 2 components \(3 variants\) in \d s\.\z/, lines.first)
      assert_equal ["Dry run: Figma was not touched. A push to shop·light, into a file with no library yet, would:",
                    "  add     poetry/ui/badge (2 variants)", "  add     poetry/ui/card (1 variants)",
                    "  leave   0 components as they are", "  set 1 variable(s): size/spacing/1"], lines.drop(1)
      assert_equal [true, "shop·light", 0, ["size/spacing/1"]],
                   result.data.values_at("dry_run", "library", "unchanged", "variables")
      assert_equal(%w[add add], result.data["changes"].map { it["action"] })
      assert_equal ["[test] runner #{Poetry::Figma.root}/script/library/capture.rb --host --name shop --mode light " \
                    "--out #{app.home("shop-light")}"], app.rails_calls
    end
  end

  def test_a_dry_run_names_what_changed_since_the_last_push_of_the_mode_it_captures
    in_app do |app, _bridge|
      last = { "poetry/ui/badge" => { "a" => "1", "b" => "2", "g" => "7" }, "poetry/ui/card" => { "c" => "3" } }
      before = DIFF.record(plan(last, "size/spacing/1" => 4, "size/radius-md" => 6), at: Time.utc(2026, 12, 13, 8))
      app.write("tmp/poetry-figma/shop-dark.pushed.json", JSON.generate(before))
      app.captures("plan.json" => plan({ "poetry/ui/badge" => { "a" => "1", "b" => "9", "d" => "4" },
                                         "poetry/ui/card" => { "c" => "3" }, "poetry/ui/button" => { "e" => "5" } },
                                       "size/spacing/1" => 4, "size/radius-md" => 10))
      result = CLI.run("action" => "push", "dry-run" => true, "name" => "shop", "mode" => "dark", "port" => 1,
                       "names" => %w[badge button])

      assert_equal ["Dry run: Figma was not touched. A push to shop·dark, against the last push " \
                    "(2026-12-13T08:00:00Z), would:", "  update  poetry/ui/badge (1 changed, 1 added, 1 gone)",
                    "  add     poetry/ui/button (1 variants)", "  leave   1 components as they are",
                    "  set 1 variable(s): size/radius-md"], result.text.lines(chomp: true).drop(1)
      assert_includes app.rails_calls.first, "--mode dark --out #{app.home("shop-dark")} badge button"
    end
  end

  def test_the_variables_a_push_would_set_are_named_five_at_most
    six = (1..6).to_h { ["size/spacing/#{it}", it * 4] }
    before = DIFF.record(plan({}, six.transform_values { 0 }))
    line = ->(now) { CLI.variables_line(DIFF.new(before, plan({}, now))) }

    assert_equal "leave the variables as they are", line.call(six.transform_values { 0 })
    assert_equal "set 5 variable(s): size/spacing/1, size/spacing/2, size/spacing/3, size/spacing/4, size/spacing/5",
                 line.call(six.first(5).to_h)
    assert_equal "set 6 variable(s): size/spacing/1, size/spacing/2, size/spacing/3, size/spacing/4, " \
                 "size/spacing/5, ...",
                 line.call(six)
    # A record from before variables were kept one by one: the push sets them, though it can name none.
    assert_equal "set the variables", CLI.variables_line(DIFF.new(before.merge("variables" => "0123abcd"), plan({})))
  end

  def test_a_push_with_no_bridge_says_how_to_start_one_and_captures_nothing
    in_app do |app, _bridge|
      error = assert_raises(Poetry::Core::CLI::Failure) { CLI.run("action" => "push", "name" => "shop", "port" => 1) }

      assert_equal ["no bridge answers on port 1", "ERR_COMMAND_FAILED", [["bin/poetry figma bridge", "start it"]]],
                   [error.message, error.code, suggested(error)]
      assert_empty app.rails_calls
    end
  end

  def test_a_push_with_no_file_free_for_the_library_names_the_open_ones
    in_app(files: [open_file("blog·dark"), open_file("shop·light").merge("open" => false),
                   open_file("x·light")]) do |app, bridge|
      error = assert_raises(Poetry::Core::CLI::Failure) do
        CLI.run("action" => "push", "name" => "shop", "port" => bridge.port)
      end

      assert_equal "the plugin is open in no file that holds shop·light or no library (open: blog·dark, shop·light, " \
                   "x·light)", error.message
      assert_equal([["bin/poetry figma status", "the files the plugin is open in"]],
                   suggested(error))
      assert_empty app.rails_calls
    end
  end

  def test_a_capture_that_fails_in_the_app_stops_the_push_with_its_last_lines
    in_app do |app, _bridge|
      app.rails_fails("one\ntwo\nthree\nfour\nfive\n")
      error = assert_raises(Poetry::Core::CLI::Failure) do
        CLI.run("action" => "push", "dry-run" => true, "name" => "shop", "port" => 1)
      end

      assert_equal "#{STOPPED} " \
                   "two\nthree\nfour\nfive", error.message
      assert_equal "ERR_COMMAND_FAILED", error.code
    end
  end

  # The capture wrote its plan, then failed: it is not taken.
  def test_a_capture_that_fails_after_writing_its_plan_stops_the_push
    in_app do |app, _bridge|
      app.captures("plan.json" => plan("poetry/ui/badge" => { "a" => "1" }))
      app.rails_fails_late("one\ntwo\n")
      error = assert_raises(Poetry::Core::CLI::Failure) do
        CLI.run("action" => "push", "dry-run" => true, "name" => "shop", "port" => 1)
      end

      assert_equal "#{STOPPED} one\ntwo", error.message
    end
  end

  # In the environment the app runs in, when it names one; a capture that wrote no plan stopped too.
  def test_a_capture_that_writes_no_plan_stops_the_push
    in_app do |app, _bridge|
      saved = ENV.fetch("RAILS_ENV", nil)
      ENV["RAILS_ENV"] = "development"
      error = assert_raises(Poetry::Core::CLI::Failure) do
        CLI.run("action" => "push", "dry-run" => true, "name" => "shop", "port" => 1)
      end

      assert_equal "#{STOPPED} ",
                   error.message
      assert app.rails_calls.first.start_with?("[development] runner ")
    ensure
      ENV["RAILS_ENV"] = saved
    end
  end

  # The file refused it (the fake plugin answers every command with an error, and a checkout with no built plugin
  # cannot send one): the push stops there, and the last push's record stays as it was.
  def test_a_push_the_file_did_not_take_leaves_no_record
    in_app(files: [open_file("shop·light")]) do |app, bridge|
      app.captures("plan.json" => plan("poetry/ui/badge" => { "a" => "1" }))
      error = assert_raises(Poetry::Core::CLI::Failure) do
        CLI.run("action" => "push", "name" => "shop", "port" => bridge.port)
      end

      assert_match(/\Athe apply stopped: \S/, error.message)
      assert_equal "ERR_COMMAND_FAILED", error.code
      assert_equal 1, app.rails_calls.size
      refute app.exist?("tmp/poetry-figma/shop-light.pushed.json")
      # The library's own file is not set up as a new one.
      refute app.exist?("tmp/poetry-figma/shop-light/setup.json")
    end
  end

  # A first push sets up a new file before its components: the variables, text styles and icons alone.
  def test_a_first_push_sets_up_the_new_file_with_no_components_first
    in_app(files: [open_file(""), open_file("blog·dark")]) do |app, bridge|
      full = plan({ "poetry/ui/badge" => { "a" => "1" } }, "size/spacing/1" => 4).merge("screens" => [{ "id" => "s" }])
      app.captures("plan.json" => full)
      error = assert_raises(Poetry::Core::CLI::Failure) do
        CLI.run("action" => "push", "name" => "shop", "port" => bridge.port)
      end

      # The setup's apply is the one that stopped: the file was never waited on.
      assert_match(/\Athe apply stopped: \S/, error.message)
      assert_equal full.merge("components" => [], "screens" => []),
                   JSON.parse(app.read("tmp/poetry-figma/shop-light/setup.json"))
      refute app.exist?("tmp/poetry-figma/shop-light.pushed.json")
    end
  end

  def report(pending: [], conflicts: [])
    { "created" => 3, "updated" => 1, "unchanged" => 0, "removed" => 0, "restored" => 0, "warnings" => ["w"],
      "pending" => pending, "conflicts" => conflicts }
  end

  def test_a_push_answers_with_what_the_file_did_and_what_waits_in_it
    result = CLI.push_answer("Captured.", report(pending: %w[a b], conflicts: %w[c]), "", "shop·light")

    assert_equal ["Captured.",
                  "Applied to a new file, now marked shop·light: 3 created, 1 updated, 0 unchanged, 0 removed.",
                  "2 edit(s) in the file wait to be pulled.", "1 changed in code and in the file; the file's kept."],
                 result.text.lines(chomp: true)
    assert_equal({ "dry_run" => false, "library" => "shop·light", "file" => "",
                   "report" => { "created" => 3, "updated" => 1, "unchanged" => 0, "removed" => 0 },
                   "pending" => %w[a b], "conflicts" => %w[c] }, result.data)
    assert_equal "figma push", result.type
  end

  def test_a_push_to_the_librarys_own_file_with_nothing_waiting_says_only_what_it_did
    result = CLI.push_answer("Captured.", report, "shop·light", "shop·light")

    assert_equal ["Captured.", "Applied to shop·light: 3 created, 1 updated, 0 unchanged, 0 removed."],
                 result.text.lines(chomp: true)
  end

  # What a push leaves: the record, merged over the last, and the library with its sources, merged the same way
  # (a push of named components replaces only theirs, and one that captured no sources keeps the last).
  def test_a_push_leaves_its_record_and_the_library_merged_over_the_last
    in_app do |app, _bridge|
      badge = plan("poetry/ui/badge" => { "a" => "1" })
      button = plan("poetry/ui/button" => { "b" => "2" })
      app.write("out/sources.json", JSON.generate("poetry/ui/badge" => { "a" => {} }))
      CLI.record_push("shop·light", badge, app.path("out"))

      assert_equal badge, JSON.parse(app.read("tmp/poetry-figma/shop-light.plan.json"))
      CLI.record_push("shop·light", button, app.path("none"))

      assert_equal({ "poetry/ui/badge" => { "a" => "1" }, "poetry/ui/button" => { "b" => "2" } },
                   JSON.parse(app.read("tmp/poetry-figma/shop-light.pushed.json"))["components"])
      assert_equal DIFF.merge(badge, button), JSON.parse(app.read("tmp/poetry-figma/shop-light.plan.json"))
      assert_equal({ "poetry/ui/badge" => { "a" => {} } },
                   JSON.parse(app.read("tmp/poetry-figma/shop-light.sources.json")))
      app.write("out/sources.json", JSON.generate("poetry/ui/button" => { "b" => {} }))
      CLI.record_push("shop·light", button, app.path("out"))

      assert_equal({ "poetry/ui/badge" => { "a" => {} }, "poetry/ui/button" => { "b" => {} } },
                   JSON.parse(app.read("tmp/poetry-figma/shop-light.sources.json")))
    end
  end
end
