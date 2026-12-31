# frozen_string_literal: true

# installed by the poetry `screen-workspace-ruby-llm` recipe - this file is
# yours. The model puts a screen on the workspace. What it sends is a list
# of named components and their data, never markup or Ruby; one the gem
# refuses is not shown, and the model is told why so it can try again.
class RenderSurfaceTool < RubyLLM::Tool
  description "Puts a new screen on the workspace, or replaces the one with the same surface_id. Answers ok, with " \
              "warnings for a part that was not drawn as asked, or the errors to fix before trying again."
  parameters Poetry::Agent::Workspace.render_schema

  def initialize(chat)
    super()
    @chat = chat
  end

  def execute(surface_id: nil, title: nil, components: nil, data: nil)
    @chat.change_workspace do |workspace|
      workspace.render(surface_id: surface_id, title: title, components: components, data: data)
    end.to_h
  end
end
