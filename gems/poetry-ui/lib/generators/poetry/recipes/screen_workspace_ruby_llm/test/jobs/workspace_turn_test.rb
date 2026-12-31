# frozen_string_literal: true

require "test_helper"
require "turbo/broadcastable/test_helper"

# installed by the poetry `screen-workspace-ruby-llm` recipe. A whole turn
# with no network: a scripted model looks orders up, puts them on a screen
# by naming the tool's rows, and says what it did.
class WorkspaceTurnTest < ActiveJob::TestCase
  include Turbo::Broadcastable::TestHelper

  # The provider: each step is one answer, a tool call or the closing
  # words. If a RubyLLM upgrade changes the two methods a chat calls on
  # its provider, this double is what to fix.
  class ScriptedModel < RubyLLM::Provider
    class << self
      attr_accessor :steps, :heard

      def configuration_requirements = []
      def local? = true
      def assume_models_exist? = true
    end

    protocol :scripted, RubyLLM::Protocols::ChatCompletions

    def api_base = "http://scripted.invalid"
    def preprocess_message(message, **) = message

    def complete(messages, **options, &block)
      told = messages.select { |message| message.role == :system }
      self.class.heard = { system: told.map { |message| message.content.to_s },
                           tools: options[:tools].to_h.keys.map(&:to_s) }
      step = self.class.steps.shift
      calls = { step.id => step } if step.is_a?(RubyLLM::ToolCall)
      block&.call(RubyLLM::Chunk.new(role: :assistant, content: step)) unless calls
      RubyLLM::Message.new(role: :assistant, content: calls ? "" : step, tool_calls: calls)
    end
  end
  RubyLLM::Provider.register :scripted_workspace, ScriptedModel

  setup do
    # The catalog in memory first, then one stored model: with none stored,
    # RubyLLM writes the whole catalog into the table for each test.
    RubyLLM.models.all
    RubyLLM::ActiveRecord::Model.find_or_create_by!(model_id: "scripted-1", provider: "scripted_workspace") do |model|
      model.name = "Scripted"
    end
    @chat = Chat.create!(model: "scripted-1", provider: "scripted_workspace", assume_model_exists: true)
    @chat.add_message(role: :user, content: "Which orders are late?")
    @chat.begin_turn!
  end

  test "a turn looks records up, puts them on a screen and says so" do
    streams = run_turn(call("orders", status: "Late"),
                       call("render_surface", surface_id: "late-orders", title: "Late orders", components: table,
                                              data: { rows: { fromTool: "orders", key: "rows" } }),
                       "Two orders are late.")
    screen = streams.find { |stream| stream["target"] == "workspace-surfaces" }

    assert_equal "append", screen["action"]
    assert_includes screen.to_s, "ORD-1030"
    assert_equal 2, @chat.workspace.tile("late-orders").surface.data["rows"].size
    assert_equal "Two orders are late.", @chat.messages.where(role: "assistant").order(:id).last.content
    refute_predicate @chat.reload, :responding?
  end

  test "a mistake is the model's to fix, and nothing is shown until it has" do
    run_turn(call("render_surface", surface_id: "late", title: "Late", components: table,
                                    data: { rows: { fromTool: "orders", key: "rows" } }), "I could not.")

    assert_includes @chat.messages.where(role: "tool").sole.content.to_s, "no result of orders"
    assert_empty @chat.workspace.tiles
  end

  test "the model is given its tools, how to compose, and what is on the workspace now" do
    @chat.change_workspace do |workspace|
      workspace.render(surface_id: "note", title: "Terms",
                       components: [{ id: "root", component: "Text", text: "30 days" }])
    end
    run_turn("Hello.")

    assert_equal %w[orders remove_surface render_surface update_surface], ScriptedModel.heard[:tools].sort
    assert_includes ScriptedModel.heard[:system].join, "On the workspace now: note (Terms)."
    assert_equal 0, @chat.messages.where(role: "system").count
  end

  private

  def table
    [{ id: "root", component: "Table", rows: { "@path": "/rows" },
       columns: [{ key: "number", label: "Order" }, { key: "total", label: "Total", format: "currency" }] }]
  end

  def call(name, **arguments)
    RubyLLM::ToolCall.new(id: "call_#{SecureRandom.hex(4)}", name: name, arguments: arguments.deep_stringify_keys)
  end

  def run_turn(*steps)
    ScriptedModel.steps = steps
    capture_turbo_stream_broadcasts(@chat) { ChatResponseJob.perform_now(@chat.id) }
  end
end
