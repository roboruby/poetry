# frozen_string_literal: true

require_relative "boot"

require "rails"
require "active_model/railtie"
require "action_controller/railtie"
require "action_view/railtie"

require "view_component"
require "lookbook" # the preview browser (mounted at /lookbook; engines feed it their preview paths)
require "poetry/core"
require "poetry/ui"
require "poetry/lucide"

# The ReActionView legs (rake test:reactionview) boot this host with
# ReActionView configured; every other run is a plain Rails host.
require_relative "reactionview" if ENV["POETRY_REACTIONVIEW"]

module Dummy
  # Minimal Rails host for exercising poetry-ui's components in tests.
  class Application < Rails::Application
    config.root = File.expand_path("..", __dir__)
    config.eager_load = false
    # A suite never reloads its classes. Left on (Rails' default where no environment file says
    # otherwise), reloading swaps every class out as soon as a watched file changes while the tests
    # run, and a test class written inside a component's namespace can no longer find its component.
    config.enable_reloading = false if Rails.env.test?
    config.logger = Logger.new(nil) # Suppress logs in tests
    config.active_support.test_order = :random

    # A framework loaded before initialization completes is a boot fault in
    # this host, not a line in a log: the Rails main leg has the setting.
    config.action_on_early_load_hook = :raise if config.respond_to?(:action_on_early_load_hook)

    # The real-browser preview rig (rake test:accessibility / test:visual):
    # every preview example is a page at /previews/<preview_name>/<example>,
    # rendered by PreviewsController inside the component_preview layout
    # (compiled Tailwind + poetry's Stimulus controllers via importmap).
    config.view_component.previews.enabled = true
    config.view_component.previews.route = "/previews"
    config.view_component.previews.controller = "PreviewsController"
    config.view_component.previews.default_layout = "component_preview"

    # The Rails main leg (rake test:rails_main) compiles HTML templates
    # through Herb, the way an app on the next framework defaults does.
    config.action_view.erb_implementation = :herb if ENV["POETRY_RAILS"] == "main"

    # Serve the generated static assets (rake browser:assets) from public/.
    config.public_file_server.enabled = true

    # The Lookbook browser over the same preview corpus (mounted at
    # /lookbook in routes.rb) - the engines feed it their preview paths.
    config.lookbook.project_name = "poetry" if defined?(Lookbook)
  end
end

# The Content Security Policy walk (rake test:content_security_policy) boots
# this host with the policy the docs tell an app to set; every other run
# sends none.
require_relative "content_security_policy" if ENV["POETRY_CONTENT_SECURITY_POLICY"]
