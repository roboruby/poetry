# frozen_string_literal: true

module Poetry
  module Generators
    # The app's launcher for the command line, `bin/poetry`, for the
    # generators that write it: `poetry:install`, and `poetry:editor`,
    # whose paste blocks name it. It runs the `poetry` executable of the
    # version the app's bundle holds, from any folder (the Gemfile is found
    # from the launcher's own place, which is how a tool configured for the
    # whole user can start `bin/poetry mcp` by its full path). The file is
    # the app's once written: a re-run never rewrites it.
    module Launcher
      # Where the launcher goes in the app.
      LAUNCHER_PATH = "bin/poetry"
      # The launcher: Bundler's own binstub shape, for the `poetry`
      # executable poetry-core ships.
      LAUNCHER = <<~RUBY
        #!/usr/bin/env ruby
        # frozen_string_literal: true

        # Poetry from the command line (written by `rails g poetry:install`).
        #   bin/poetry                every command, one line each
        #   bin/poetry show button    one component's contract
        ENV["BUNDLE_GEMFILE"] ||= File.expand_path("../Gemfile", __dir__)

        require "bundler/setup"

        load Gem.bin_path("poetry-core", "poetry")
      RUBY

      private

      # Writes the launcher where the app has none, and makes it runnable.
      def seed_launcher
        if File.exist?(File.join(destination_root, LAUNCHER_PATH))
          say_status :exists, LAUNCHER_PATH, :blue
        else
          create_file LAUNCHER_PATH, LAUNCHER
        end
        chmod LAUNCHER_PATH, 0o755, verbose: false
      end
    end
  end
end
