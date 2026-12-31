# frozen_string_literal: true

# installed by the poetry `screen-workspace-ruby-llm` recipe - this file is
# yours. A conversation with a model that answers with screens as well as
# words. It builds on the screen-chat-ruby-llm recipe (installed with it):
# messages, Stop and the job are that recipe's, and this adds the canvas.
#
#   # config/routes.rb, beside resources :chats
#   resources :workspaces, only: %i[new create show] do
#     resources :surfaces, only: %i[create destroy], controller: "workspace_surfaces"
#   end
#
#   # app/models/chat.rb, after include ChatTurn
#   include ChatWorkspace
#
#   # a table for the screens
#   bin/rails g migration CreateWorkspaceEvents chat:references title:string payload:json
#   bin/rails db:migrate
#
# A chat has no owner here. In an app with accounts, find it through the
# signed-in person in both controllers.
class WorkspacesController < ApplicationController
  # A new conversation: an empty canvas beside the chat's welcome.
  def new; end

  # POST: the first message of a new conversation.
  def create
    content = params[:message].to_s.strip
    return head(422) if content.empty?

    chat = Chat.create!
    chat.messages.create!(role: "user", content: content)
    chat.begin_turn!
    ChatResponseJob.perform_later(chat.id)
    redirect_to workspace_path(chat), status: :see_other
  end

  def show
    @chat = Chat.find(params[:id])
    @messages = @chat.messages.where(role: %w[user assistant]).includes(ruby_llm_tool_calls: :result).order(:id)
    @tiles = @chat.workspace.tiles
  end
end
