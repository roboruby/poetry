# frozen_string_literal: true

# installed by the poetry `screen-workspace-ruby-llm` recipe - this file is
# yours. What a chat's open pages are told when its screens change: a new
# screen goes at the end of the canvas, a changed one is redrawn where it
# is, a removed one is taken out. A redraw is a morph, so what the person
# has typed into another field, or the tab they are on, stays.
class WorkspaceStream < ChatStream
  # Shows what a change did. (ChatStream's show draws a message.)
  def show_change(change, workspace)
    change.removed.each { |id| take_down("tile-#{id}") }
    change.changed.each { |id| redraw(workspace.tile(id)) }
    change.added.each { |id| add(workspace.tile(id)) }
  end

  private

  def add(tile)
    spaced(tile.dom_id) do
      Turbo::StreamsChannel.broadcast_append_to(@chat, target: "workspace-surfaces", **drawing(tile))
    end
  end

  def redraw(tile)
    spaced(tile.dom_id) do
      Turbo::StreamsChannel.broadcast_replace_to(@chat, target: tile.dom_id, attributes: { method: :morph },
                                                        **drawing(tile))
    end
  end

  def take_down(element)
    spaced(element) { Turbo::StreamsChannel.broadcast_remove_to(@chat, target: element) }
  end

  def drawing(tile)
    { partial: "workspace_surfaces/tile", locals: { tile: tile, chat: @chat } }
  end
end
