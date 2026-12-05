# frozen_string_literal: true

require "test_helper"
require "rendering_helper"

module Poetry
  module Agent
    module WebMCP
      # The middleware every host app runs: it adds the origin-trial tokens
      # to an HTML response and hands every other response on as it came.
      class OriginTrialTest < Minitest::Test
        HTML = { "content-type" => "text/html; charset=utf-8" }.freeze

        # The response of an app that answers with these headers, through the middleware.
        def through(headers, **)
          app = ->(_env) { [203, headers.dup, ["the body"]] }
          OriginTrial.new(app, **).call({})
        end

        # Runs the block with these tokens in the gem's configuration.
        def configured(tokens)
          config = Poetry::Agent.config
          original = config.origin_trial_tokens
          config.origin_trial_tokens = tokens
          yield
        ensure
          config.origin_trial_tokens = original
        end

        def test_an_html_response_carries_every_token_and_is_otherwise_as_it_came
          status, headers, body = through(HTML.merge("x-other" => "kept"), tokens: %w[chrome-token edge-token])

          assert_equal [203, ["the body"]], [status, body]
          assert_equal({ "content-type" => "text/html; charset=utf-8", "x-other" => "kept",
                         "origin-trial" => "chrome-token, edge-token" }, headers)
        end

        def test_a_response_that_is_not_html_is_handed_on_untouched
          json = { "content-type" => "application/json" }

          assert_equal [203, json, ["the body"]], through(json, tokens: %w[chrome-token])
          assert_equal [203, {}, ["the body"]], through({}, tokens: %w[chrome-token]), "no content type at all"
        end

        def test_with_no_token_an_html_response_is_handed_on_untouched
          assert_equal HTML, through(HTML, tokens: [])[1]
          assert_equal HTML, through(HTML, tokens: [nil, ""])[1], "a token that is blank is no token"
          assert_equal HTML, through(HTML)[1], "the configuration holds none by default"
        end

        def test_a_blank_token_among_real_ones_is_left_out
          assert_equal "chrome-token", through(HTML, tokens: [nil, "", "chrome-token"])[1]["origin-trial"]
        end

        def test_one_token_may_be_given_as_a_string
          assert_equal "chrome-token", through(HTML, tokens: "chrome-token")[1]["origin-trial"]
        end

        def test_a_token_the_app_already_sent_stays_first
          sent = through(HTML.merge("origin-trial" => "the-apps-own"), tokens: %w[chrome-token])[1]

          assert_equal "the-apps-own, chrome-token", sent["origin-trial"]
        end

        # Rack 2 wrote header names with capitals; an app's own middleware may still.
        def test_header_names_written_with_capitals_are_read_too
          capitals = { "Content-Type" => "text/html", "Origin-Trial" => "the-apps-own" }
          sent = through(capitals, tokens: %w[chrome-token])[1]

          assert_equal "the-apps-own, chrome-token", sent["origin-trial"]
        end

        # The tokens are read at each request, so an initializer that runs
        # after the middleware is built still decides them.
        def test_with_no_tokens_of_its_own_it_reads_the_configuration_at_each_request
          app = ->(_env) { [200, HTML.dup, []] }
          middleware = OriginTrial.new(app)
          during = configured(%w[configured-token]) { middleware.call({})[1]["origin-trial"] }

          assert_equal "configured-token", during
          refute middleware.call({})[1].key?("origin-trial")
        end

        def test_tokens_of_its_own_are_used_whatever_the_configuration_holds
          configured(%w[configured-token]) do
            assert_equal "chrome-token", through(HTML, tokens: %w[chrome-token])[1]["origin-trial"]
          end
        end

        # Loading the gem is the whole integration: the engine puts the
        # middleware in the host's stack.
        def test_the_engine_puts_it_in_the_hosts_stack
          assert_includes Rails.application.middleware.map(&:klass), OriginTrial
        end
      end
    end
  end
end
