# frozen_string_literal: true

# poetry-agent's MCP server takes poetry-figma's tools when the bundle holds both: its extension list names this
# file (Poetry::Agent::MCP::EXTENSIONS), and each tool answers through Poetry::Figma::Tools (a refusal raises, and
# the server answers it as a tool error).
require "poetry/agent/mcp/tools"
require_relative "tools"

Poetry::Figma::Tools::DEFINITIONS.each do |definition|
  Poetry::Agent::MCP.add_tool(definition) { |arguments| Poetry::Figma::Tools.call(definition["name"], arguments) }
end
