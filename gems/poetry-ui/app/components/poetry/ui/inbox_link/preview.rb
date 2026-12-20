# frozen_string_literal: true

module Poetry
  module Ui
    module InboxLink
      # The InboxLink preview: a Gmail address in a card, the text it
      # follows, the inline link of a banner, and an address no inbox can
      # be named for. None reads a domain's mail servers, so a preview never
      # waits on DNS.
      class Preview < Poetry::Core::Preview::Base
        def default
          render_component(email: "jane@gmail.com", from: "hello@example.com", class: "w-80")
        end

        def with_text
          render_component(email: "jane@outlook.com", from: "hello@example.com", class: "w-80") do
            "We sent a confirmation link to jane@outlook.com. It expires in 15 minutes."
          end
        end

        def inline
          render_component(email: "jane@proton.me", from: "hello@example.com", variant: :inline,
                           class: "text-sm") do
            "Check your email to finish signing up."
          end
        end

        def unknown_provider
          render_component(email: "jane@example.org", from: "hello@example.com", class: "w-80")
        end
      end
    end
  end
end
