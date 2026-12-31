# frozen_string_literal: true

# installed by the poetry `screen-workspace-ruby-llm` recipe - this file is
# yours. One accepted change to a chat's screens, as the A2UI message that
# made it. A screen is stored nowhere else: the chat's events, replayed in
# order, are its workspace.
#
#   bin/rails g migration CreateWorkspaceEvents chat:references title:string payload:json
class WorkspaceEvent < ApplicationRecord
  belongs_to :chat

  validates :payload, presence: true
end
