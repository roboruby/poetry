# frozen_string_literal: true

# installed by the poetry `screen-workspace-ruby-llm` recipe - this file is
# yours. Include it in Chat, on a line of its own after ChatTurn:
#
#   include ChatTurn
#   include ChatWorkspace
#
# The screens a chat's model has put up. Poetry::Agent::Workspace (in the
# poetry-agent gem) checks each change and says what is wrong with one it
# refuses; this module stores the accepted ones, shows them to the chat's
# open pages, and gives the model its instructions and tools.
module ChatWorkspace
  extend ActiveSupport::Concern

  # What the model is here for. The words on how to compose a screen are
  # the gem's and follow it in the instructions.
  ROLE = <<~TEXT
    You help the orders team. Look records up with your tools and never make a figure up.
    When an answer is easier to read as numbers, a table or a chart, put it on the workspace
    and say in a sentence what it shows. Answer a small question in words alone.
  TEXT

  included do
    has_many :workspace_events, dependent: :destroy
  end

  # The screens as the stored events leave them.
  def workspace
    Poetry::Agent::Workspace.new(workspace_events.order(:id), results: method(:tool_result))
  end

  # Changes the screens: the block is given the workspace and returns what
  # its render, update or remove answered. An accepted change is stored and
  # then shown; a refused one leaves everything as it was.
  def change_workspace
    current = nil
    change = exclusively_on_workspace do
      current = workspace
      yield(current).tap { |made| store_workspace(made.messages, made.title) if made.ok? }
    end
    workspace_stream.show_change(change, current) if change.ok?
    change
  end

  # A pressed button on a screen: checks the form, and keeps what the
  # person entered when it passes. Nil when there is no such button.
  def press_workspace(surface_id:, source:, values:)
    exclusively_on_workspace do
      workspace.press(surface_id: surface_id, source: source, values: values)
               &.tap { |press| store_workspace(press.messages) if press.ok? }
    end
  end

  # What the model is given for a turn (see ChatTurn). Neither is stored
  # with the chat, so a change here reaches the conversations you have.
  def prepare_turn
    super
    current = workspace
    with_instructions([ROLE, current.instructions, on_screen(current)].join("\n\n"), persist: false)
    with_tools(OrdersTool, RenderSurfaceTool.new(self), UpdateSurfaceTool.new(self), RemoveSurfaceTool.new(self))
  end

  private

  def workspace_stream
    @workspace_stream ||= WorkspaceStream.new(self)
  end

  # One change at a time, whichever process makes it. The lock is taken on
  # a copy of the record: reloading this one in the middle of a turn would
  # disturb the messages RubyLLM is holding.
  def exclusively_on_workspace
    self.class.transaction do
      self.class.lock.find(id)
      yield
    end
  end

  def store_workspace(messages, title = nil)
    messages.each { |payload| workspace_events.create!(payload: payload, title: title) }
  end

  # A person closes screens too, which the conversation does not say.
  def on_screen(current)
    names = current.tiles.map { |tile| "#{tile.id} (#{tile.heading})" }
    "On the workspace now: #{names.any? ? names.join(", ") : "nothing"}."
  end

  # The latest result of a tool in this chat, for data the model points at
  # with { fromTool, key } where it would otherwise copy the rows out.
  def tool_result(name)
    message = messages.joins(:ruby_llm_parent_tool_call)
                      .where(role: "tool", ruby_llm_tool_calls: { name: name }).order(:id).last
    result = JSON.parse(message.content.to_s) if message
    result if result.is_a?(Hash)
  rescue JSON::ParserError
    nil
  end
end
