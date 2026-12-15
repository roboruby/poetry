require "test_helper"

# The MCP App demo's server side (Poetry::Docs::McpAppShowcase): the two
# tools it defines, the plan it recommends, and what each tool answers.
class McpAppShowcaseTest < ActiveSupport::TestCase
  Showcase = Poetry::Docs::McpAppShowcase

  # An MCP server that keeps what it is asked to define.
  class Recorder
    attr_reader :tools

    def initialize = @tools = {}

    def define_tool(name:, **definition, &block) = @tools[name] = definition.merge(call: block)
  end

  test "the model's tool shows the plans for a team, and the app's records the plan picked" do
    tools = Recorder.new.tap { |mcp| Showcase.define_tools(mcp) }.tools
    shown = tools.fetch("show_plans")[:call].call(team_size: 10)
    picked = tools.fetch("choose_plan")[:call].call(plan: "team")

    assert_equal %w[show_plans choose_plan], tools.keys
    assert_equal %w[starter pro team], tools.dig("choose_plan", :input_schema, :properties, :plan, :enum)
    assert_instance_of MCP::Tool::Response, shown
    assert_equal "pro", shown.to_h.dig(:structuredContent, "recommended")
    assert_equal({ "chosen" => "team", "billing" => "monthly" }, picked.to_h[:structuredContent])
    assert_equal "starter", tools.fetch("show_plans")[:call].call.to_h.dig(:structuredContent, "recommended")
  end

  # The site's /mcp is a hosted server: its clients run elsewhere, so it
  # serves the catalog tools and the app's (never screenshot, which drives
  # this machine's browser), and its handshake carries the guidance whole
  # rather than a pointer to an AGENTS.md they cannot read.
  test "the site's server is a hosted one: the catalog tools, the app's two, and the guidance whole" do
    server = Showcase.server(app_root: Poetry::Docs.root.to_s)
    names = server.handle("jsonrpc" => "2.0", "id" => 1, "method" => "tools/list").dig("result", "tools").map { |tool| tool["name"] }
    catalog = Poetry::Agent::MCP::TOOLS.map { |tool| tool["name"] } - [ "screenshot" ]

    assert_equal catalog + %w[show_plans choose_plan], names
    assert server.instructions.end_with?("\n\n#{Poetry::Agent::MCP::Instructions::HOSTED}")
  end

  test "a team takes the smallest plan with room for it, and the largest when none has" do
    assert_equal %w[starter pro team team], [ nil, 4, 50, 51 ].map { |size| Showcase.recommended(size)["id"] }
  end

  test "the recommendation names the team size only when one was given" do
    assert Showcase.plans_result(team_size: nil).to_response.to_h.dig(:content, 0, :text).end_with?("\nRecommended: Starter.")
    assert Showcase.plans_result(team_size: 4).to_response.to_h.dig(:content, 0, :text).end_with?("\nRecommended for 4: Pro.")
  end

  test "a chosen plan is confirmed with its billing, and a plan it does not know is the first" do
    assert_equal "The user chose Team (yearly).", text(Showcase.chosen_result(plan: "team", billing: "yearly"))
    assert_equal({ "chosen" => "starter", "billing" => "monthly" },
                 Showcase.chosen_result(plan: "gold", billing: "monthly").to_response.to_h[:structuredContent])
  end

  private

  def text(result) = result.to_response.to_h.dig(:content, 0, :text)
end
