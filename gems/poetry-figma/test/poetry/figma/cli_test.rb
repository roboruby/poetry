# frozen_string_literal: true

require "test_helper"
require "poetry/figma/cli"

# `bin/poetry figma` (Matt's "status, bridge, push", 2026-12-11): which file a
# push goes to, what a dry run names, the stylesheet and page an app's
# library is captured with, and status with no bridge.
class CliTest < Minitest::Test
  CLI = Poetry::Figma::CLI

  def file(name, open: true)
    { "file" => name, "open" => open }
  end

  def test_a_push_goes_to_the_file_that_holds_the_library_first
    files = [file(""), file("robosite·light"), file("default·light")]

    assert_equal "robosite·light", CLI.target(files, "robosite·light")
  end

  def test_a_first_push_goes_to_the_one_open_file_with_no_library
    assert_equal "", CLI.target([file(""), file("default·light")], "robosite·light")
  end

  def test_no_file_takes_a_push_when_none_is_free_or_the_librarys_is_closed
    assert_nil CLI.target([file("default·light")], "robosite·light")
    assert_nil CLI.target([file("robosite·light", open: false), file("default·light")], "robosite·light")
  end

  def plan(variants, collections = [{ "name" => "color" }])
    { "theme" => "robosite", "mode" => "light", "collections" => collections,
      "components" => variants.map do |id, hashes|
        { "id" => id, "name" => id.split("/").last.capitalize,
          "variants" => hashes.map { |key, hash| { "key" => key, "hash" => hash } } }
      end }
  end

  def test_a_dry_run_names_the_components_added_and_changed
    before = Poetry::Figma::PlanDiff.record(plan("poetry/ui/badge" => { "a" => "1", "b" => "2" },
                                                 "poetry/ui/card" => { "c" => "3" }))
    after = plan("poetry/ui/badge" => { "a" => "1", "b" => "9", "d" => "4" }, "poetry/ui/card" => { "c" => "3" },
                 "poetry/ui/button" => { "e" => "5" })
    diff = Poetry::Figma::PlanDiff.new(before, after)

    assert_equal([["poetry/ui/badge", "update", 1, 1, 0], ["poetry/ui/button", "add"]],
                 diff.changes.map { |change| change.values_at("id", "action", "changed", "added", "gone").compact })
    assert_equal 1, diff.unchanged
    refute_predicate diff, :variables_changed?
  end

  def test_before_the_first_push_everything_is_added_and_the_variables_set
    diff = Poetry::Figma::PlanDiff.new(nil, plan("poetry/ui/badge" => { "a" => "1" }))

    assert_equal(["add"], diff.changes.map { |change| change["action"] })
    assert_predicate diff, :variables_changed?
  end

  def test_a_push_of_named_components_keeps_the_others_in_the_record
    before = Poetry::Figma::PlanDiff.record(plan("poetry/ui/badge" => { "a" => "1" },
                                                 "poetry/ui/card" => { "c" => "3" }))
    record = Poetry::Figma::PlanDiff.record(plan("poetry/ui/badge" => { "a" => "2" }), before)

    assert_equal({ "poetry/ui/badge" => { "a" => "2" }, "poetry/ui/card" => { "c" => "3" } }, record["components"])
  end

  # What pull maps a designer's edits through after a push of some components: theirs replaced in place, the
  # others kept, the new ones after.
  def test_the_library_after_a_push_of_some_components
    before = plan("poetry/ui/badge" => { "a" => "1" }, "poetry/ui/card" => { "c" => "3" })
    merged = Poetry::Figma::PlanDiff.merge(before, plan("poetry/ui/badge" => { "a" => "2" },
                                                        "poetry/ui/button" => { "b" => "4" }))

    assert_equal(%w[poetry/ui/badge poetry/ui/card poetry/ui/button], merged["components"].map { it["id"] })
    assert_equal "2", merged["components"].first.dig("variants", 0, "hash")
  end

  def test_capture_takes_a_page
    error = assert_raises(Poetry::Core::CLI::Failure) { CLI.run("action" => "capture", "port" => 1) }

    assert_equal "ERR_MISSING_ARGUMENT", error.code
  end

  def test_diff_and_pull_need_the_bridge_and_a_push
    %w[diff pull].each do |action|
      error = assert_raises(Poetry::Core::CLI::Failure) { CLI.run("action" => action, "port" => 1, "name" => "x") }

      assert_match(/no bridge answers on port 1|was never pushed/, error.message)
    end
  end

  # A sync stops on a variant the designer edited that code has changed since the last push (its hash when built is
  # not its hash now); one code left alone, or a component the run did not capture, goes through (Matt's "--sync").
  def test_a_sync_stops_on_a_variant_both_sides_changed
    plan = plan("poetry/ui/badge" => { "default" => "new", "outline" => "same" })
    review = { "tokens" => { "variables" => [] },
               "components" => [{ "id" => "poetry/ui/badge", "edited" => [{ "key" => "default", "hash" => "old" },
                                                                          { "key" => "outline", "hash" => "same" }] },
                                { "id" => "poetry/ui/card", "edited" => [{ "key" => "default", "hash" => "x" }] }] }

    assert_equal ["poetry/ui/badge · default: edited in the file, and changed in code since the last push"],
                 CLI.conflicts(review, plan, nil)
  end

  def test_sync_needs_the_bridge
    error = assert_raises(Poetry::Core::CLI::Failure) { CLI.run("action" => "sync", "port" => 1, "name" => "x") }

    assert_match(/no bridge answers on port 1/, error.message)
  end

  def sized(values)
    { "theme" => "robosite", "mode" => "light", "components" => [],
      "collections" => [{ "name" => "Poetry size",
                          "variables" => values.map { |id, px| { "id" => id, "values" => { "default" => px } } } }] }
  end

  # A push of named components carries only the sizes they use: the variables it lacks are not changes, and the
  # ones it carries are compared one by one (Matt's "Fix the partial-push variables", 2026-12-13).
  def test_a_push_of_some_components_sets_only_the_variables_that_changed
    full = Poetry::Figma::PlanDiff.record(sized("size/spacing/1" => 4, "size/spacing/2" => 8, "size/radius-md" => 6))

    refute_predicate Poetry::Figma::PlanDiff.new(full, sized("size/spacing/2" => 8)), :variables_changed?
    changed = Poetry::Figma::PlanDiff.new(full, sized("size/spacing/2" => 8, "size/radius-md" => 10))

    assert_equal ["size/radius-md"], changed.changed_variables
    record = Poetry::Figma::PlanDiff.record(sized("size/radius-md" => 10), full)

    assert_equal %w[size/spacing/1 size/spacing/2 size/radius-md], record["variables"].keys
    assert_predicate Poetry::Figma::PlanDiff.new(full.merge("variables" => "0123abcd"), sized({})), :variables_changed?
  end

  def test_the_library_keeps_the_variables_a_push_of_some_components_left_out
    library = Poetry::Figma::PlanDiff.merge(sized("size/spacing/1" => 4, "size/radius-md" => 6),
                                            sized("size/radius-md" => 10, "size/spacing/3" => 12))
    variables = library["collections"].first["variables"]

    assert_equal(%w[size/spacing/1 size/radius-md size/spacing/3], variables.map { it["id"] })
    assert_equal 10, variables[1].dig("values", "default")
  end

  def test_the_apps_entry_is_compiled_with_each_preview_as_a_source
    css = Poetry::Figma::HostStylesheet.entry_css("/app/app/assets/tailwind/application.css",
                                                  ["/gems/ui/button/preview.rb"])

    assert_equal %(@import "/app/app/assets/tailwind/application.css";\n@source "/gems/ui/button/preview.rb";\n), css
  end

  def test_the_page_starts_poetrys_controllers_from_the_apps_importmap
    page = Poetry::Figma::HostPage.render("<p>x</p>", importmap: '{"imports":{}}')

    assert_includes page, %(<script type="importmap">{"imports":{}}</script>)
    assert_includes page, "registerPoetryControllers(application)"
    assert_includes page, %(<link rel="stylesheet" href="/assets/poetry.css">)
  end

  def test_an_app_with_no_importmap_is_read_as_drawn
    page = Poetry::Figma::HostPage.render("<p>x</p>", importmap: nil)

    refute_includes page, "importmap"
    assert_includes page, %(document.documentElement.dataset.poetryReady = "true")
  end

  # The library is the app's folder unless named: the app is where the bundle's Gemfile is.
  def test_status_with_no_bridge_says_how_to_start_one
    result = CLI.run("action" => "status", "port" => 1, "mode" => "dark")

    assert_includes result.text, "No bridge answers on port 1. Start it: bin/poetry figma bridge"
    assert_includes result.text, "No push yet."
    assert_equal "#{File.basename(Poetry::Core::CLI.app_root)}·dark", result.data["library"]
    assert_equal "robosite·dark", CLI.run("action" => "status", "port" => 1, "mode" => "dark",
                                          "name" => "robosite").data["library"]
  end
end
