# frozen_string_literal: true

require "test_helper"
require "poetry/figma/cli"
require_relative "cli_fake_figma"
require_relative "cli_designer_edits"

# `bin/poetry figma diff` and `pull` in an app of its own (Matt's "pull, capture, diff" and "Take a pull into the
# app", 2026-12-12): the designer's review the plugin sends back, the proposals a pull writes, and what `--apply`
# takes into the app (the importer, the overrides file wired into the Tailwind entry, their declarations), what it
# refuses, and what `--force` and `--dry-run` change.
class CliPullTest < Minitest::Test
  include CliFakeFigma
  include CliDesignerEdits

  CLI = Poetry::Figma::CLI
  OVERRIDES = "app/assets/tailwind/figma-overrides.css"
  DESIGN = "app/assets/tailwind/poetry/design-overrides.css"

  def pull(bridge, **options)
    CLI.run({ "action" => "pull", "name" => "shop", "port" => bridge.port }.merge(options.transform_keys(&:to_s)))
  end

  def test_diff_lists_the_designers_edits_and_where_the_review_is
    in_app(files: library_open, plugin: plugin) do |app, bridge|
      result = CLI.run("action" => "diff", "name" => "shop", "port" => bridge.port)

      assert_equal [*review_lines, "The review: tmp/poetry-figma/shop-light.review.json"],
                   result.text.lines(chomp: true)
      assert_equal({ "library" => MARK, "review" => "tmp/poetry-figma/shop-light.review.json", "summary" => summary },
                   result.data)
      assert_equal [{ "op" => "review", "payload" => {}, "wait" => 300, "file" => MARK }], bridge.commands
      assert app.exist?("tmp/poetry-figma/shop-light.review.summary.json")
    end
  end

  def test_a_review_the_plugin_refused_stops_with_its_last_lines_and_leaves_no_old_review
    refusing = ->(_command) { { "ok" => false, "error" => "one\ntwo\nthree\nfour" } }
    in_app(files: library_open, plugin: refusing) do |app, bridge|
      app.write("tmp/poetry-figma/shop-light.review.json", "{}")
      app.write("tmp/poetry-figma/shop-light.review.summary.json", "{}")
      error = assert_raises(Poetry::Core::CLI::Failure) do
        CLI.run("action" => "diff", "name" => "shop", "port" => bridge.port)
      end

      assert_equal ["the review stopped: two\nthree\nfour", "ERR_COMMAND_FAILED"], [error.message, error.code]
      refute app.exist?("tmp/poetry-figma/shop-light.review.json")
      refute app.exist?("tmp/poetry-figma/shop-light.review.summary.json")
    end
  end

  # The plugin answered with a summary the command line could not read: it wrote the summary, then stopped.
  def test_a_review_that_stopped_after_writing_its_summary_stops_too
    broken = ->(_command) { { "ok" => true, "summary" => {}, "file" => {} } }
    in_app(files: library_open, plugin: broken) do |app, bridge|
      error = assert_raises(Poetry::Core::CLI::Failure) do
        CLI.run("action" => "diff", "name" => "shop", "port" => bridge.port)
      end

      assert_match(/\Athe review stopped: \S/, error.message)
      assert_equal "{}", app.read("tmp/poetry-figma/shop-light.review.summary.json")
    end
  end

  # A free file would take a push, but diff, pull and capture work on the file a push filled.
  def test_diff_needs_the_file_that_holds_the_library
    in_app(files: [open_file("")], plugin: plugin) do |_app, bridge|
      error = assert_raises(Poetry::Core::CLI::Failure) do
        CLI.run("action" => "diff", "name" => "shop", "port" => bridge.port)
      end

      assert_equal "no open file holds shop·light yet", error.message
      assert_equal([["bin/poetry figma push", "put the library in a file"]], suggested(error))
      assert_empty bridge.commands
    end
  end

  def test_pull_needs_a_push_from_this_app_before_it_asks_for_a_review
    in_app(files: library_open, plugin: plugin) do |_app, bridge|
      error = assert_raises(Poetry::Core::CLI::Failure) { pull(bridge) }

      assert_equal "shop·light was never pushed from this app", error.message
      assert_equal([["bin/poetry figma push", "push it"]], suggested(error))
      assert_empty bridge.commands
    end
  end

  def test_pull_writes_the_proposals_and_changes_nothing_in_the_app
    in_app(files: library_open, plugin: plugin) do |app, bridge|
      pushed(app)
      app.write("tmp/poetry-figma/shop-light-pull/stale.md", "old")
      result = pull(bridge)
      lines = result.text.lines(chomp: true)

      assert_equal [*review_lines, "", "Review of shop·light sent 2026-12-12T10:00:00Z.", ""], lines.first(7)
      assert_equal "Nothing in the app changed: the proposals are in tmp/poetry-figma/shop-light-pull/. Take them: " \
                   "bin/poetry figma pull --apply", lines.last
      proposals = %w[figma-overrides.css figma-tokens.json overrides.yml]

      assert_equal(proposals.map { "tmp/poetry-figma/shop-light-pull/#{it}" }, result.data["files"].sort)
      assert_equal [MARK, "tmp/poetry-figma/shop-light.review.json", summary, nil],
                   result.data.values_at("library", "review", "summary", "applied")
      assert_includes app.read("tmp/poetry-figma/shop-light-pull/figma-overrides.css"), ".cn-badge {"
      refute app.exist?(OVERRIDES)
      assert_empty app.rails_calls
      refute_includes result.text, "Carried over from the host's design-overrides.css"
    end
  end

  # With no sources kept, the badge's padding has no rule to go back to: a change request.
  def test_a_library_pushed_with_no_sources_turns_value_edits_into_change_requests
    in_app(files: library_open, plugin: plugin) do |app, bridge|
      pushed(app, sources: false)
      result = pull(bridge)

      assert_includes result.data["files"], "tmp/poetry-figma/shop-light-pull/change-requests.md"
      refute_includes app.read("tmp/poetry-figma/shop-light-pull/figma-overrides.css"), ".cn-badge {"
    end
  end

  # The app's design overrides changed primary too: the pull keeps the app's value, unless forced.
  def test_pull_keeps_the_apps_token_where_both_changed_it_unless_forced
    in_app(files: library_open, plugin: plugin) do |app, bridge|
      pushed(app)
      app.write("app/assets/tailwind/poetry/design-overrides.css", ":root {\n  --primary: oklch(0.5 0.2 260);\n}\n")

      text = pull(bridge).text

      assert_includes text, "From shop·light: 0 edits to import."
      assert_includes text, "Carried over from the host's design-overrides.css: 1 values."
      assert_includes pull(bridge, force: true).text, "From shop·light: 1 edit to import."
    end
  end

  def test_pull_apply_dry_run_names_the_files_and_writes_none
    in_app(files: library_open, plugin: plugin) do |app, bridge|
      pushed(app)
      result = pull(bridge, apply: true, "dry-run": true)

      assert_equal ["Dry run: nothing was written. It would:", "  create  #{DESIGN}",
                    "  create  #{OVERRIDES}", "  update  app/assets/tailwind/application.css",
                    "  create  config/poetry_components.yml"], result.text.lines(chomp: true).last(5)
      assert_equal [["create", DESIGN], ["create", OVERRIDES],
                    ["update", "app/assets/tailwind/application.css"], ["create", "config/poetry_components.yml"]],
                   result.data["applied"]
      refute app.exist?(OVERRIDES)
      refute app.exist?("config/poetry_components.yml")
      assert_empty app.rails_calls
    end
  end

  def test_pull_apply_takes_the_tokens_through_the_importer_and_wires_the_overrides_in
    in_app(files: library_open, plugin: plugin) do |app, bridge|
      pushed(app)
      result = pull(bridge, apply: true)
      wanted = app.read("tmp/poetry-figma/shop-light-pull/figma-overrides.css")

      assert_equal ["Taken into the app:", "  create  #{DESIGN}",
                    "  create  #{OVERRIDES}", "  update  app/assets/tailwind/application.css",
                    "  create  config/poetry_components.yml", "Imported the token edits."],
                   result.text.lines(chomp: true).last(6)
      # The importer runs in whatever environment the app runs in.
      assert_equal(["poetry:figma:import[#{app.home("shop-light-pull/figma-tokens.json")}]"],
                   app.rails_calls.map { it.sub(/\A\[\w*\] /, "") })
      assert_equal wanted, app.read(OVERRIDES)
      assert_equal ['@import "tailwindcss";', '@import "./poetry/design-overrides.css";',
                    '@import "./figma-overrides.css";'],
                   app.read("app/assets/tailwind/application.css").lines(chomp: true)
      assert_equal Poetry::Figma::Declarations.write("", Poetry::Figma::Declarations.parse(
                                                           app.read("tmp/poetry-figma/shop-light-pull/overrides.yml")
                                                         ), file: OVERRIDES), app.read("config/poetry_components.yml")
      assert_equal({ "css" => Digest::SHA256.hexdigest(wanted) },
                   JSON.parse(app.read("tmp/poetry-figma/shop-light.applied.json")))
    end
  end

  # The second time, the overrides file, its import and its declarations are already there: only the tokens go to
  # the importer again, the design overrides it now updates.
  def test_pull_apply_again_changes_only_what_differs
    in_app(files: library_open, plugin: plugin) do |app, bridge|
      pushed(app)
      pull(bridge, apply: true)
      result = pull(bridge, apply: true)

      assert_equal [["update", DESIGN]], result.data["applied"]
      assert_equal 1, app.read("app/assets/tailwind/application.css").scan("figma-overrides.css").size
    end
  end

  def test_a_pull_with_only_component_edits_writes_no_tokens_and_then_has_nothing_to_take
    in_app(files: library_open, plugin: plugin(tokens_edited: false)) do |app, bridge|
      pushed(app)

      assert_equal [["create", OVERRIDES], ["update", "app/assets/tailwind/application.css"],
                    ["create", "config/poetry_components.yml"]], pull(bridge, apply: true).data["applied"]
      result = pull(bridge, apply: true)

      assert_equal "Nothing to take into the app.", result.text.lines(chomp: true).last
      assert_equal [], result.data["applied"]
      assert_empty app.rails_calls
    end
  end

  # Token edits alone: the importer takes them, and no overrides file is written or wired in.
  def test_a_pull_with_only_token_edits_takes_them_and_writes_no_overrides
    in_app(files: library_open, plugin: plugin(edited: false, tokens_edited: true)) do |app, bridge|
      pushed(app)

      assert_equal [["create", DESIGN]], pull(bridge, apply: true).data["applied"]
      refute app.exist?(OVERRIDES)
      refute app.exist?("config/poetry_components.yml")
    end
  end

  # The app's overrides file already says what the file proposes, with no pull on record: nothing to refuse.
  def test_pull_apply_leaves_an_overrides_file_that_already_says_the_same
    in_app(files: library_open, plugin: plugin) do |app, bridge|
      pushed(app)
      pull(bridge)
      app.write(OVERRIDES, app.read("tmp/poetry-figma/shop-light-pull/figma-overrides.css"))
      applied = pull(bridge, apply: true).data["applied"]

      assert_equal [["create", DESIGN], ["update", "app/assets/tailwind/application.css"],
                    ["create", "config/poetry_components.yml"]], applied
    end
  end

  # The app changed the overrides file since a pull last wrote it: refused, nothing written, unless forced.
  def test_pull_apply_refuses_an_overrides_file_the_app_changed_unless_forced
    in_app(files: library_open, plugin: plugin) do |app, bridge|
      pushed(app)
      app.write(OVERRIDES, ".cn-badge { color: red; }\n")
      error = assert_raises(Poetry::Core::CLI::Failure) { pull(bridge, apply: true) }

      assert_equal ["#{OVERRIDES} changed in the app since a pull last wrote it; nothing was written", "ERR_CONFLICT",
                    [["bin/poetry figma pull --apply --force", "overwrite it"],
                     ["bin/poetry figma pull", "the proposals alone"]]],
                   [error.message, error.code, suggested(error)]
      assert_equal ".cn-badge { color: red; }\n", app.read(OVERRIDES)
      assert_empty app.rails_calls
      result = pull(bridge, apply: true, force: true)

      assert_equal "Imported the token edits, forced.", result.text.lines(chomp: true).last
      assert_includes result.data["applied"], ["update", OVERRIDES]
      assert_equal app.read("tmp/poetry-figma/shop-light-pull/figma-overrides.css"), app.read(OVERRIDES)
    end
  end

  # The overrides file is what the last pull wrote: the next pull rewrites it without asking.
  def test_pull_apply_updates_an_overrides_file_the_last_pull_wrote
    in_app(files: library_open, plugin: plugin) do |app, bridge|
      pushed(app)
      app.write(OVERRIDES, "/* the last pull's */\n")
      app.write("tmp/poetry-figma/shop-light.applied.json",
                JSON.generate("css" => Digest::SHA256.hexdigest("/* the last pull's */\n")))
      app.write("config/poetry_components.yml", "theme: shop\n")
      app.write("app/assets/tailwind/application.css", %(@import "./figma-overrides.css";\n))

      assert_equal [["create", DESIGN], ["update", OVERRIDES],
                    ["update", "config/poetry_components.yml"]], pull(bridge, apply: true).data["applied"]
      assert app.read("config/poetry_components.yml").start_with?("theme: shop\noverrides:\n")
    end
  end

  def test_an_importer_that_fails_stops_the_pull_with_its_last_lines
    in_app(files: library_open, plugin: plugin) do |app, bridge|
      pushed(app)
      app.rails_fails("one\ntwo\nthree\nfour\n")
      error = assert_raises(Poetry::Core::CLI::Failure) { pull(bridge, apply: true) }

      assert_equal ["poetry:figma:import stopped: two\nthree\nfour", "ERR_COMMAND_FAILED"], [error.message, error.code]
      refute app.exist?(OVERRIDES)
    end
  end
end
