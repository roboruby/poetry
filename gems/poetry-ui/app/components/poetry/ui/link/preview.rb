# frozen_string_literal: true

module Poetry
  module Ui
    module Link
      # The Link preview: the default hover underline, the aria-current
      # nav item, an external link, both underline extremes, and a link
      # switched off.
      class Preview < Poetry::Core::Preview::Base
        def default
          render_component(href: "#") { "Documentation" }
        end

        def current_nav_item
          render_component(href: "#", current: true) { "Dashboard" }
        end

        def external
          render_component(href: "https://example.com", external: true) { "API reference" }
        end

        def always_underlined
          render_component(href: "#", underline: :always) { "Terms of service" }
        end

        def never_underlined
          render_component(href: "#", underline: :none) { "Settings" }
        end

        def disabled
          render_component(href: "#", disabled: true) { "Billing" }
        end
      end
    end
  end
end
