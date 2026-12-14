# frozen_string_literal: true

require "test_helper"
require "poetry/figma/cli"
require_relative "cli_fake_figma"
require_relative "cli_designer_edits"

# `bin/poetry figma sync` in an app of its own (Matt's "--sync", 2026-12-13): a value both sides changed stops it
# before anything is written, named; a dry run says what it would take and push; a sync takes the designer's edits
# into the app and captures the library again before it pushes.
class CliSyncTest < Minitest::Test
  include CliFakeFigma
  include CliDesignerEdits

  CLI = Poetry::Figma::CLI

  # The library as captured now: the badge as built (hash "h", the hash the designer's edit was made on), or
  # changed in code since ("new").
  def captured(app, badge: "h", button: false)
    components = [{ "id" => "poetry/ui/badge", "name" => "Badge",
                    "variants" => [{ "id" => "poetry/ui/badge#default", "key" => "default", "hash" => badge }] }]
    if button
      components << { "id" => "poetry/ui/button", "name" => "Button",
                      "variants" => [{ "key" => "default", "hash" => "b" }] }
    end
    app.captures("plan.json" => { "theme" => "shop", "mode" => "light", "collections" => [], "textStyles" => [],
                                  "components" => components })
  end

  def sync(bridge, **options)
    CLI.run({ "action" => "sync", "name" => "shop", "port" => bridge.port }.merge(options.transform_keys(&:to_s)))
  end

  def test_sync_needs_a_push_from_this_app_and_captures_nothing_before_it
    in_app(files: library_open, plugin: plugin) do |app, bridge|
      error = assert_raises(Poetry::Core::CLI::Failure) { sync(bridge) }

      assert_equal "shop·light was never pushed from this app", error.message
      assert_empty app.rails_calls
    end
  end

  def test_sync_stops_on_values_both_sides_changed_and_writes_nothing
    in_app(files: library_open, plugin: plugin) do |app, bridge|
      pushed(app)
      captured(app, badge: "new")
      app.write("app/assets/tailwind/poetry/design-overrides.css", ":root {\n  --primary: oklch(0.5 0.2 260);\n}\n")
      error = assert_raises(Poetry::Core::CLI::Failure) { sync(bridge) }

      assert_equal "2 value(s) changed in code and in shop·light since the last push; nothing was written:\n  " \
                   "poetry/ui/badge · default: edited in the file, and changed in code since the last push\n  " \
                   "token primary (light): #c2410c in the file, the host has oklch(0.5 0.2 260)", error.message
      assert_equal "ERR_CONFLICT", error.code
      assert_equal([["bin/poetry figma pull", "the designer's edits as proposals"],
                    ["bin/poetry figma push", "the code's, the edits kept in the file"]],
                   suggested(error))
      refute app.exist?("app/assets/tailwind/figma-overrides.css")
      refute app.exist?("tmp/poetry-figma/shop-light-pull")
    end
  end

  def test_a_dry_run_says_what_a_sync_would_take_and_change_against_the_last_push
    in_app(files: library_open, plugin: plugin) do |app, bridge|
      pushed(app)
      captured(app, button: true)
      record = { "pushed" => "2026-12-13T08:00:00Z", "components" => { "poetry/ui/badge" => { "default" => "old" } } }
      app.write("tmp/poetry-figma/shop-light.pushed.json", JSON.generate(record))
      result = sync(bridge, "dry-run": true)

      assert_equal [*review_lines,
                    "Dry run: nothing was written. No value changed on both sides. A sync would take 2 edit(s) into " \
                    "the app, then push, changing in code:", "  update  poetry/ui/badge", "  add     poetry/ui/button"],
                   result.text.lines(chomp: true)
      assert_equal({ "library" => MARK, "dry_run" => true, "edits" => 2 }, result.data)
      assert_equal 1, app.rails_calls.size
      refute app.exist?("app/assets/tailwind/figma-overrides.css")
    end
  end

  # A library pushed before pushes were recorded: every component it captures is new to the record.
  def test_a_dry_run_with_no_record_of_the_last_push_would_add_what_it_captures
    in_app(files: library_open, plugin: plugin(edited: false)) do |app, bridge|
      pushed(app)
      captured(app)

      assert_equal "  add     poetry/ui/badge", sync(bridge, "dry-run": true).text.lines(chomp: true).last
      refute app.exist?("tmp/poetry-figma/shop-light.pushed.json")
    end
  end

  def test_a_dry_run_with_nothing_changed_in_code_says_so
    in_app(files: library_open, plugin: plugin(edited: false)) do |app, bridge|
      pushed(app)
      captured(app)
      app.write("tmp/poetry-figma/shop-light.pushed.json",
                JSON.generate("components" => { "poetry/ui/badge" => { "default" => "h" } }))
      result = sync(bridge, "dry-run": true)

      assert_equal(["A sync would take 0 edit(s) into the app, then push, changing in code:", "  nothing"],
                   result.text.lines(chomp: true).last(2).map { it.sub(/\A.* No value changed on both sides\. /, "") })
    end
  end

  # The edits go into the app first (a fresh pull folder, the importer, the overrides), the library is captured again
  # with them, then pushed: here the file refuses the push (the fake plugin, or a checkout with no built plugin).
  def test_a_sync_takes_the_edits_into_the_app_and_captures_again_before_it_pushes
    in_app(files: library_open, plugin: plugin) do |app, bridge|
      pushed(app)
      captured(app)
      app.write("tmp/poetry-figma/shop-light-pull/stale.md", "old")
      error = assert_raises(Poetry::Core::CLI::Failure) { sync(bridge) }

      assert_match(/\Athe apply stopped: \S/, error.message)
      calls = app.rails_calls.map { it.sub(/\A\[\w*\] /, "").split.first }

      assert_equal ["runner", "poetry:figma:import[#{app.home("shop-light-pull/figma-tokens.json")}]", "runner"], calls
      refute app.exist?("tmp/poetry-figma/shop-light-pull/stale.md")
      assert_equal app.read("tmp/poetry-figma/shop-light-pull/figma-overrides.css"),
                   app.read("app/assets/tailwind/figma-overrides.css")
      refute app.exist?("tmp/poetry-figma/shop-light.pushed.json")
    end
  end

  def test_a_sync_with_no_edits_pushes_the_capture_it_has
    in_app(files: library_open, plugin: plugin(edited: false)) do |app, bridge|
      pushed(app)
      captured(app)

      assert_raises(Poetry::Core::CLI::Failure) { sync(bridge) }
      assert_equal 1, app.rails_calls.size
      refute app.exist?("tmp/poetry-figma/shop-light-pull")
    end
  end
end
