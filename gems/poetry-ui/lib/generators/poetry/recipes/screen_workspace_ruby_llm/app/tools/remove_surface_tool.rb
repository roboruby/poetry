# frozen_string_literal: true

# installed by the poetry `screen-workspace-ruby-llm` recipe - this file is
# yours. The model takes a screen off the workspace.
class RemoveSurfaceTool < RubyLLM::Tool
  description "Takes a screen off the workspace."
  parameter :surface_id, description: "The screen's surface_id"

  def initialize(chat)
    super()
    @chat = chat
  end

  def execute(surface_id:)
    @chat.change_workspace { |workspace| workspace.remove(surface_id) }.to_h
  end
end
