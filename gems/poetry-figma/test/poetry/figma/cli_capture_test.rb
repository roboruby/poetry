# frozen_string_literal: true

require "test_helper"
require "poetry/figma/cli"
require_relative "cli_fake_figma"

# `bin/poetry figma capture <path>` in an app of its own (Matt's "pull, capture, diff", 2026-12-12): the page it
# takes, the app's own process it is captured in (the library pushed last, the fonts, the width, the color mode,
# the user signed in), where the screen is written, and a capture the app could not make.
class CliCaptureTest < Minitest::Test
  include CliFakeFigma

  CLI = Poetry::Figma::CLI

  def capture(bridge, *pages, **options)
    CLI.run({ "action" => "capture", "name" => "shop", "port" => bridge.port, "names" => pages }
              .merge(options.transform_keys(&:to_s)))
  end

  def screen(app)
    app.captures("plan.json" => { "screens" => [{ "id" => "screen/orders@1440" }] },
                 "report.json" => { "placed" => { "Badge" => 3 }, "layers" => { "div" => 2 } })
  end

  def words(app) = app.rails_calls.map { it.sub(/\A\[\w*\] /, "") }

  # The page is placed on the library's file once the app captured it: here the file refuses it (the fake plugin, or
  # a checkout with no built plugin).
  def test_a_page_is_captured_in_the_app_against_the_library_pushed_last
    in_app(files: [open_file("shop·dark")]) do |app, bridge|
      app.write("tmp/poetry-figma/shop-dark.plan.json", "{}")
      screen(app)
      error = assert_raises(Poetry::Core::CLI::Failure) do
        capture(bridge, "/admin/orders", "/ignored", mode: "dark", width: 1024, user: "ada@example.com")
      end

      assert_match(/\Athe apply stopped: \S/, error.message)
      assert_equal ["runner #{Poetry::Figma.root}/script/screens/capture_page.rb /admin/orders --library " \
                    "#{app.home("shop-dark.plan.json")} --out #{app.home("screens/admin_orders-1024")} --fonts " \
                    "#{app.home("fonts")} --width 1024 --scheme dark --user ada@example.com"], words(app)
      assert app.exist?("tmp/poetry-figma/screens/admin_orders-1024/report.json")
    end
  end

  def test_the_root_page_is_the_home_screen_at_1440_in_light_with_no_one_signed_in
    in_app(files: [open_file("shop·light")]) do |app, bridge|
      app.write("tmp/poetry-figma/shop-light.plan.json", "{}")
      screen(app)
      assert_raises(Poetry::Core::CLI::Failure) { capture(bridge, "/") }

      assert_equal ["runner #{Poetry::Figma.root}/script/screens/capture_page.rb / --library " \
                    "#{app.home("shop-light.plan.json")} --out #{app.home("screens/home-1440")} --fonts " \
                    "#{app.home("fonts")} --width 1440 --scheme light"], words(app)
    end
  end

  def test_a_capture_the_app_could_not_make_stops_with_its_last_lines
    in_app(files: [open_file("shop·light")]) do |app, bridge|
      app.write("tmp/poetry-figma/shop-light.plan.json", "{}")
      app.rails_fails("one\ntwo\nthree\nfour\nfive\n")
      error = assert_raises(Poetry::Core::CLI::Failure) { capture(bridge, "/orders") }

      assert_equal ["the capture of /orders stopped: two\nthree\nfour\nfive", "ERR_COMMAND_FAILED"],
                   [error.message, error.code]
    end
  end

  def test_a_capture_that_failed_after_writing_its_screen_stops_too
    in_app(files: [open_file("shop·light")]) do |app, bridge|
      app.write("tmp/poetry-figma/shop-light.plan.json", "{}")
      screen(app)
      app.rails_fails_late("one\n")
      error = assert_raises(Poetry::Core::CLI::Failure) { capture(bridge, "/orders") }

      assert_equal "the capture of /orders stopped: one", error.message
    end
  end

  def test_a_capture_that_wrote_no_screen_stops_too
    in_app(files: [open_file("shop·light")]) do |app, bridge|
      app.write("tmp/poetry-figma/shop-light.plan.json", "{}")
      error = assert_raises(Poetry::Core::CLI::Failure) { capture(bridge, "/orders") }

      assert_equal "the capture of /orders stopped: ", error.message
    end
  end

  def test_a_page_needs_the_librarys_file_open_and_a_push_before_it_is_captured
    in_app(files: [open_file("")]) do |app, bridge|
      error = assert_raises(Poetry::Core::CLI::Failure) { capture(bridge, "/orders") }

      assert_equal "no open file holds shop·light yet", error.message
      bridge.files = [open_file("shop·light")]
      error = assert_raises(Poetry::Core::CLI::Failure) { capture(bridge, "/orders") }

      assert_equal "shop·light was never pushed from this app", error.message
      assert_empty app.rails_calls
    end
  end

  def test_capture_names_the_page_it_wants_before_anything_else
    in_app do |app, bridge|
      error = assert_raises(Poetry::Core::CLI::Failure) { capture(bridge) }

      assert_equal ["capture takes the page's path (/orders)", "ERR_MISSING_ARGUMENT"], [error.message, error.code]
      assert_empty app.rails_calls
    end
  end
end
