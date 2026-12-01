# frozen_string_literal: true

# The MCP server and its assembly on their own: what `poetry/agent` loads
# first, and all that a reading command of `bin/poetry` loads
# (poetry/agent/cli). The rest of `poetry/agent` is the HTTP mount, the
# sign-in and the agent protocols; the server uses none of them until a
# host hands it an MCP App's documents, and a command that answers once
# and exits should not pay to load them.

require "pathname"
require "poetry/core"
require_relative "version"
require_relative "config"
require_relative "feedback_report"
require_relative "mcp/server"
require_relative "mcp/sources"
require_relative "mcp/instructions"
require_relative "mcp/bundled"
