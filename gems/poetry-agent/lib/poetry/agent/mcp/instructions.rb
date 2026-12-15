# frozen_string_literal: true

module Poetry
  module Agent
    module MCP
      # What the server says about itself when a client connects: the
      # guidance `poetry:install` writes into an app's AGENTS.md, sent as
      # the server's `instructions`. An agent that reaches Poetry only
      # through MCP (no AGENTS.md read, or a hosted server with no app in
      # reach) is told the same first move and last move as one working in
      # an installed app. It is the same text from the same source, so the
      # two cannot drift.
      #
      # A local server whose app already holds the section sends one line
      # pointing at it instead, since the client has it in reach. A hosted
      # server adds a line naming the tools it leaves out.
      module Instructions
        # The line sent when the app's own agent file already carries the section.
        POINTER = "This app's AGENTS.md carries Poetry's section for agents: compose first, write views with " \
                  "the poetry_* helpers, check last. Read it before writing a view."
        # The line a hosted server adds after the section, which names
        # screenshot among the tools: what it leaves out ({Server#hosted}).
        HOSTED = "This server is hosted: it leaves out `screenshot` and any tool another gem adds. The local " \
                 "server an editor starts (`bin/poetry mcp`) serves them."
        # The files an agent reads for instructions, from the app's root.
        AGENT_FILES = %w[AGENTS.md CLAUDE.md].freeze
        # What marks Poetry's section in one of them.
        MARKER = "<!-- poetry:agents:begin -->"

        class << self
          # The instructions for a server over that app.
          #
          # @param app_root [String, nil] the app the server runs in
          # @param local [Boolean] whether the client can read that app's
          #   files (the stdio server) or not (a hosted mount)
          # @return [String, nil] nil when poetry-ui is not in the bundle
          def for(app_root:, local: true)
            text = section(app_root)
            return nil if text.nil?
            return "#{text}\n\n#{HOSTED}" unless local

            held?(app_root) ? POINTER : text
          end

          private

          # The agents section without its markers, or nil when it cannot
          # be produced: instructions never stop a server from starting.
          def section(app_root)
            require "generators/poetry/agents_section"
            builder = Object.new.extend(Poetry::Generators::AgentsSection)
            builder.define_singleton_method(:agents_app_root) { (app_root || Dir.pwd).to_s }
            builder.agents_section.lines.reject { |line| line.include?("poetry:agents:") }.join.strip
          rescue LoadError, StandardError
            nil
          end

          # Whether one of the app's agent files already holds the section.
          def held?(app_root)
            return false unless app_root

            AGENT_FILES.any? do |name|
              path = File.join(app_root.to_s, name)
              File.file?(path) && File.read(path).include?(MARKER)
            end
          end
        end
      end
    end
  end
end
