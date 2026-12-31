# frozen_string_literal: true

# installed by the poetry `screen-workspace-ruby-llm` recipe - this file is
# yours. What a person does to a screen: press one of its buttons, or close
# it.
#
# A button's press posts the screen's form. The checks the model wrote for
# it run here again, and a press that passes becomes the person's next
# message, which the model answers. Nothing else happens on a press: what
# it leads to is up to the tools you give the model.
class WorkspaceSurfacesController < ApplicationController
  before_action :set_chat

  def create
    form = params.require(:a2ui).permit(:surface, :action, values: {}).to_h
    # One turn at a time, as for a typed message.
    return head(:conflict) if @chat.responding?

    press = @chat.press_workspace(surface_id: form["surface"].to_s, source: form["action"].to_s,
                                  values: form["values"] || {})
    return head(422) unless press

    answer(press.text) if press.ok?
    render turbo_stream: turbo_stream.replace(Poetry::Agent::A2UI::Renderer.element_id(press.surface),
                                              partial: "workspace_surfaces/surface", method: :morph,
                                              locals: { surface: press.surface, chat: @chat, errors: press.errors }),
           status: press.ok? ? :ok : 422
  end

  # Closing a screen needs no answer from the model.
  def destroy
    @chat.change_workspace { |workspace| workspace.remove(params[:id]) }
    respond_to do |format|
      format.turbo_stream { render turbo_stream: turbo_stream.remove("tile-#{params[:id]}") }
      format.html { redirect_to workspace_path(@chat), status: :see_other }
    end
  end

  private

  def set_chat
    @chat = Chat.find(params[:workspace_id])
  end

  # Starts the turn that answers a press.
  def answer(text)
    @chat.messages.create!(role: "user", content: text)
    @chat.begin_turn!
    stream = ChatStream.new(@chat)
    stream.show(@chat.messages.order(:id).last)
    stream.action
    ChatResponseJob.perform_later(@chat.id)
  end
end
