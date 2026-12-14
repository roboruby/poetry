# frozen_string_literal: true

require "test_helper"
require "poetry/figma/mcp"

# poetry-agent's MCP server and poetry-figma's tools: poetry/figma/mcp registers each tool there, and the server
# answers it through Poetry::Figma::Tools.
class MCPTest < Minitest::Test
  TOOLS = Poetry::Figma::Tools

  def test_the_server_takes_every_figma_tool_as_poetry_figma_defines_it
    added = Poetry::Agent::MCP.added_tools

    TOOLS::DEFINITIONS.each do |definition|
      assert_equal definition, added.fetch(definition["name"])["definition"]
    end
  end

  def test_the_server_answers_a_figma_tool_with_poetry_figmas_answer
    answer = Poetry::Agent::MCP.added_tools.fetch("figma_diff")["answer"]
    error = assert_raises(TOOLS::Error) { answer.call("port" => 1) }

    assert_includes error.message, "no bridge answers on port 1"
  end
end
