# frozen_string_literal: true

# The Animated List page's live example: the server half of a list that
# changes by Turbo Stream. Add answers with one more event prepended to
# the list, and an event's own button with its removal. Each stream
# targets the list or an item inside it, which is what the list on the
# page animates.
#
# Nothing is stored: a new event's id is made for the answer and comes
# back in the address of that event's Remove button.
module Poetry
  module Docs
    class AnimatedListDemoController < ApplicationController
      # The list the example renders (poetry_animated_list's id:).
      LIST = "activity"
      # What a new event can say; its id picks one.
      EVENTS = [
        "Tests passed on main", "Opened by Grace", "Approved by Linus", "Released to staging",
        "Rolled back by Margaret", "Tagged for the next release"
      ].freeze

      # POST: one more event, at the top of the list.
      def create
        token = SecureRandom.hex(4)
        event = { id: "event-#{token}", text: EVENTS[token.hex % EVENTS.size] }
        render turbo_stream: turbo_stream.prepend(LIST, partial: "poetry/docs/animated_list_demo/event", locals: event)
      end

      # DELETE: the event leaves the list.
      def destroy
        render turbo_stream: turbo_stream.remove(params[:id])
      end
    end
  end
end
