# frozen_string_literal: true

require "test_helper"
require "turbo/broadcastable/test_helper"

# installed by the poetry `screen-workspace-ruby-llm` recipe. The server
# half of a workspace, short of the model: its page, a reload, a button's
# press and closing a screen. The job is only enqueued.
class WorkspacesControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include Turbo::Broadcastable::TestHelper

  FILTER = [
    { "id" => "root", "component" => "Column", "children" => %w[customer show] },
    { "id" => "customer", "component" => "TextField", "label" => "Customer", "value" => { "@path" => "/customer" },
      "@checks" => [{ "condition" => { "@call" => "required", "args" => { "value" => { "@path" => "/customer" } } },
                      "message" => "Name a customer" }] },
    { "id" => "show", "component" => "Button", "child" => "show_text",
      "action" => { "event" => { "name" => "show_orders",
                                 "context" => { "customer" => { "@path" => "/customer" } } } } },
    { "id" => "show_text", "component" => "Text", "text" => "Show orders" }
  ].freeze

  setup do
    # The catalog in memory first, then one stored model: with none stored,
    # RubyLLM writes the whole catalog into the table for each test.
    RubyLLM.models.all
    RubyLLM::ActiveRecord::Model.find_or_create_by!(model_id: "stand-in", provider: "none") { |model| model.name = "Stand-in" }
    @chat = Chat.create!
    @chat.messages.create!(role: "user", content: "Let me look a customer up")
  end

  test "a new workspace has an empty canvas and a chat posting to create" do
    get new_workspace_path

    assert_response :success
    assert_select "#workspace-surfaces:empty", 1
    assert_select "form#chat-form[action='#{workspaces_path}']", 1
  end

  test "a first message starts a conversation and leads to its workspace" do
    assert_enqueued_with(job: ChatResponseJob) { post workspaces_path, params: { message: "Which orders are late?" } }

    assert_redirected_to workspace_path(Chat.order(:id).last)
    assert_no_difference("Chat.count") { post workspaces_path, params: { message: " " } }
    assert_response 422
  end

  test "a reload draws the screens from what was stored" do
    put_up_filter
    get workspace_path(@chat)

    assert_response :success
    assert_select "article#tile-find h2", text: "Find a customer"
    assert_select "article#tile-find form[action='#{workspace_surfaces_path(@chat)}'] input[value='Lumen']", 1
    assert_select "form#chat-form[action='#{chat_messages_path(@chat)}']", 1
  end

  test "a press keeps what was entered and becomes the person's message" do
    put_up_filter
    assert_enqueued_with(job: ChatResponseJob) { press("Gable") }

    assert_response :success
    assert_equal %(Pressed "Show orders" in Find a customer (show_orders {"customer":"Gable"})),
                 @chat.messages.where(role: "user").order(:id).last.content
    assert_predicate @chat.reload, :responding?
    assert_equal "Gable", @chat.workspace.tile("find").surface.data["customer"]
  end

  test "a press that fails a check says so at the field and starts nothing" do
    put_up_filter
    assert_no_enqueued_jobs { press("") }

    assert_response 422
    assert_includes response.body, "Name a customer"
    assert_equal 1, @chat.messages.count
    assert_equal "Lumen", @chat.workspace.tile("find").surface.data["customer"]
  end

  test "a press is refused while a reply runs, and so is one on a button that is gone" do
    put_up_filter
    @chat.begin_turn!
    press("Gable")

    assert_response :conflict

    @chat.end_turn!
    @chat.change_workspace { |workspace| workspace.remove("find") }
    press("Gable")

    assert_response 422
    assert_equal 1, @chat.messages.count
  end

  test "closing a screen takes it off every open page and off a reload" do
    put_up_filter
    streams = capture_turbo_stream_broadcasts(@chat) do
      delete workspace_surface_path(@chat, "find"), as: :turbo_stream
    end

    assert_response :success
    assert_equal([%w[remove tile-find]], streams.map { |stream| [stream["action"], stream["target"]] })
    assert_empty @chat.workspace.tiles
  end

  private

  def put_up_filter
    change = @chat.change_workspace do |workspace|
      workspace.render(surface_id: "find", title: "Find a customer", components: FILTER,
                       data: { "customer" => "Lumen" })
    end

    assert_predicate change, :ok?, change.errors.inspect
  end

  def press(customer)
    post workspace_surfaces_path(@chat),
         params: { a2ui: { surface: "find", action: "show", values: { "/customer" => customer } } }, as: :turbo_stream
  end
end
