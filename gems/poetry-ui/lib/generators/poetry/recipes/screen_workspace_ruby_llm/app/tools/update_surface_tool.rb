# frozen_string_literal: true

# installed by the poetry `screen-workspace-ruby-llm` recipe - this file is
# yours. The model changes part of a screen and leaves the rest of it.
class UpdateSurfaceTool < RubyLLM::Tool
  description "Changes a screen on the workspace: send only the components that differ (by id), only the top-level " \
              "data keys that differ, or a new title. The rest stays."
  parameters Poetry::Agent::Workspace.update_schema

  def initialize(chat)
    super()
    @chat = chat
  end

  def execute(surface_id: nil, components: nil, data: nil, title: nil)
    @chat.change_workspace do |workspace|
      workspace.update(surface_id: surface_id, components: components, data: data, title: title)
    end.to_h
  end
end
