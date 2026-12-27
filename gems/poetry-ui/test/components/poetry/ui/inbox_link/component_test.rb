# frozen_string_literal: true

require "test_helper"

module Poetry
  module Ui
    module InboxLink
      class ComponentTest < ViewComponent::TestCase
        FROM = "hello@example.com"

        def setup
          Inboxes.clear_cache
          @lookups = []
          Inboxes.mail_host_lookup = lambda do |domain|
            @lookups << domain
            domain == "acme.test" ? ["aspmx.l.google.com"] : []
          end
        end

        def teardown
          Inboxes.mail_host_lookup = nil
          Inboxes.clear_cache
        end

        def render_link(email: "jane@gmail.com", from: FROM, **, &)
          render_inline(Component.new(email: email, from: from, **), &)
          Nokogiri::HTML5.fragment(rendered_content).at_css('[data-slot="inbox-link"]')
        end

        def test_a_known_address_renders_a_button_to_its_inbox
          root = render_link
          link = root.at_css("a")

          assert_equal %w[button gmail], [link["data-slot"], root["data-provider"]]
          assert_equal "https://mail.google.com/", link["href"]
          assert_equal "Open Gmail (opens in a new tab)", link.text.squish
          assert_equal "(opens in a new tab)", link.at_css(".sr-only").text.strip
        end

        # Both links are flex rows and their hidden words are out of flow. A
        # label that ends in no space makes the line break after the words an
        # item of the row, which draws nothing and takes a gap, and the label
        # sits half of it off centre: the space stands before the words.
        def test_a_space_parts_the_label_from_the_hidden_words_in_either_link
          %i[button inline].each do |variant|
            hidden = render_link(variant: variant).at_css("a .sr-only")

            assert_equal "(opens in a new tab)", hidden.text
            assert_match(/Open Gmail \z/, hidden.previous_sibling.text, "#{variant}: the space is the label's")
          end
        end

        def test_the_line_under_the_link_names_the_sender
          root = render_link(from: "Example <hello@example.com>")

          assert_equal "It comes from hello@example.com. If it isn't in your inbox, look in spam.",
                       root.at_css('[data-slot="inbox-link-hint"]').text
        end

        def test_without_a_sender_there_is_no_line_under_the_link
          root = render_link(from: nil)

          assert root.at_css("a")
          assert_nil root.at_css('[data-slot="inbox-link-hint"]')
        end

        def test_the_link_opens_a_new_tab_safely
          link = render_link.at_css("a")

          assert_equal ["_blank", "noopener noreferrer"], [link["target"], link["rel"]]
        end

        def test_the_icon_is_hidden_from_assistive_technology
          icon = render_link.at_css("a svg")

          assert icon, "the active icon set has a mail icon"
          assert_equal "true", icon["aria-hidden"]
        end

        def test_inline_renders_a_link_after_the_text
          root = render_link(email: "jane@outlook.com", variant: :inline) { "Check your email." }

          assert_equal "inline", root["data-variant"]
          assert_equal "link", root.at_css("a")["data-slot"]
          assert_nil root.at_css("a svg"), "the inline link carries no icon"
          assert_match(/\ACheck your email\.\s+Open Outlook/, root.text.squish)
        end

        def test_label_names_the_link
          assert_equal "Open your inbox (opens in a new tab)",
                       render_link(label: "Open your inbox").at_css("a").text.squish
        end

        def test_provider_names_one_whatever_the_domain
          root = render_link(email: "jane@acme.test", provider: :outlook)

          assert_equal "outlook", root["data-provider"]
          assert_empty @lookups
        end

        def test_auto_reads_the_mail_servers_of_a_company_domain
          root = render_link(email: "jane@acme.test", provider: :auto)

          assert_equal "gmail", root["data-provider"]
          assert_equal "https://mail.google.com/a/acme.test", root.at_css("a")["href"]
          assert_equal ["acme.test"], @lookups
        end

        def test_without_auto_a_company_domain_gets_the_fallback
          root = render_link(email: "jane@acme.test")

          assert_nil root.at_css("a")
          assert_nil root["data-provider"]
          assert_empty @lookups
        end

        def test_the_fallback_names_the_sender_and_offers_its_address_to_copy
          root = render_link(email: "jane@example.org", from: "Example <hello@example.com>")

          assert_equal "Look in your inbox for an email from hello@example.com, and in spam if it isn't there.",
                       root.at_css('[data-slot="inbox-link-fallback"]').text
          input = root.at_css('[data-slot="clipboard-text"] input')

          assert_equal ["hello@example.com", "The sender's address"], [input["value"], input["aria-label"]]
        end

        def test_the_fallback_without_a_sender_offers_nothing_to_copy
          root = render_link(email: "jane@example.org", from: nil)

          assert_equal "Look in your inbox for our email, and in spam if it isn't there.",
                       root.at_css('[data-slot="inbox-link-fallback"]').text
          assert_nil root.at_css('[data-slot="clipboard-text"]')
        end

        def test_fallback_replaces_the_line
          root = render_link(email: "jane@example.org", fallback: "The email comes from Example.")

          assert_equal "The email comes from Example.", root.at_css('[data-slot="inbox-link-fallback"]').text
        end

        def test_content_renders_before_the_link
          root = render_link { "We sent a link to jane@gmail.com." }

          assert_match(/\AWe sent a link to jane@gmail\.com\.\s+Open Gmail/, root.text.squish)
        end

        def test_an_unknown_provider_raises
          error = assert_raises(ArgumentError) { render_link(provider: :pigeon) }

          assert_match(/provider/, error.message)
        end
      end
    end
  end
end
