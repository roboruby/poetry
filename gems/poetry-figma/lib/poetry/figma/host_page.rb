# frozen_string_literal: true

module Poetry
  module Figma
    # The page an app's library is read from, in place of the preview layout
    # poetry-ui's test host renders: the stylesheet the capture serves at
    # /assets/poetry.css (HostStylesheet), and Poetry's controllers started
    # from the app's own importmap, as the test host starts them. The app's
    # stylesheet carries Poetry's base layer itself (`poetry:install` writes
    # it), so the page adds no rules of its own. The capture waits for
    # `data-poetry-ready` on the root.
    module HostPage
      # Starts Poetry's controllers, then says the page is ready.
      START = <<~JS
        import { Application } from "@hotwired/stimulus"
        import { registerPoetryControllers } from "@poetry/controllers"

        const application = new Application()
        window.Stimulus = application
        registerPoetryControllers(application)
        await application.start()
        document.documentElement.dataset.poetryReady = "true"
      JS
      # An app with no importmap: the page is read as drawn, with no controllers.
      READY = %(document.documentElement.dataset.poetryReady = "true"\n)

      module_function

      # The whole page around a body.
      #
      # @param body [String] the page's content
      # @param importmap [String, nil] the app's importmap as JSON, nil where it has none
      # @return [String]
      def render(body, importmap: importmap_json)
        scripts = if importmap
                    %(<script type="importmap">#{importmap}</script>\n    <script type="module">#{START}</script>)
                  else
                    %(<script type="module">#{READY}</script>)
                  end
        <<~HTML
          <!DOCTYPE html>
          <html lang="en">
            <head>
              <meta charset="utf-8">
              <link rel="stylesheet" href="/assets/poetry.css">
              #{scripts}
            </head>
            <body>
          #{body}
            </body>
          </html>
        HTML
      end

      # The app's importmap (importmap-rails), or nil.
      #
      # @return [String, nil]
      def importmap_json
        return nil unless Rails.application.respond_to?(:importmap)

        Rails.application.importmap.to_json(resolver: ApplicationController.helpers)
      end
    end
  end
end
