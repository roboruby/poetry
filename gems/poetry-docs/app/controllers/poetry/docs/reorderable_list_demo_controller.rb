# frozen_string_literal: true

# The Reorderable List page's live examples: the server half of a list a
# person puts in order. A move is answered with a Turbo Stream that
# replaces the list in its new order; a form sent with no JavaScript is
# answered with a redirect back to the page, its order in the address.
# A move it cannot make is refused with 422, and the list puts the row
# back.
#
# Nothing is stored: each row's address carries the list's order, so the
# list a move renders carries the next one. In an app the address is the
# record's own update route and the order is in the database.
module Poetry
  module Docs
    class ReorderableListDemoController < ApplicationController
      # The page's two live lists, each by its name: its rows, by key, in
      # the order a first visit shows them.
      LISTS = {
        "checklist" => {
          "announce" => "Write the announcement", "demo" => "Record the demo", "docs" => "Update the docs",
          "newsletter" => "Tell the newsletter", "release" => "Tag the release"
        },
        "tasks" => {
          "copy" => [ "Write the pricing copy", "Grace" ], "screens" => [ "Take the screenshots", "Linus" ],
          "review" => [ "Review the changelog", "Margaret" ], "launch" => [ "Schedule the launch", "Ada" ]
        }
      }.freeze

      # The order an address carries, when it is the list's own rows each
      # once; else the order of a first visit.
      #
      # @param list [String] the list's name
      # @param value [String, nil] the keys, joined by dots
      # @return [Array<String>]
      def self.order(list, value)
        keys = LISTS.fetch(list).keys
        given = value.to_s.split(".")
        given.sort == keys.sort ? given : keys
      end

      # The order after one move, read as the positioning gem reads it:
      # "first", "last", or JSON naming the row it goes before or after.
      #
      # @param order [Array<String>]
      # @param key [String] the row that moves
      # @param position [String] the move
      # @return [Array<String>, nil] nil for a move that cannot be made
      def self.move(order, key, position)
        rest = order - [ key ]
        return if rest.size == order.size

        case position
        when "first" then [ key, *rest ]
        when "last" then [ *rest, key ]
        else
          side, other = relative(position)
          index = rest.index(other)
          return unless index

          rest.insert(side == "before" ? index : index + 1, key)
        end
      end

      # A relative move's side and row, or nil.
      #
      # @param position [String]
      # @return [Array(String, String), nil]
      def self.relative(position)
        move = JSON.parse(position.to_s)
        return unless move.is_a?(Hash) && move.size == 1

        side, other = move.first
        [ side, other.to_s ] if %w[before after].include?(side)
      rescue JSON::ParserError
        nil
      end

      # PATCH: one row moves.
      def update
        list = params[:list]
        order = self.class.move(self.class.order(list, params[:order]), params[:id], params[:position])
        return head(:unprocessable_content) unless order

        respond_to do |format|
          format.turbo_stream do
            render turbo_stream: turbo_stream.replace("reorderable-list-#{list}",
                                                      partial: "poetry/docs/reorderable_list_demo/list",
                                                      locals: { list: list, order: order })
          end
          format.html do
            redirect_to "#{component_path("reorderable-list", list => order.join("."))}#reorderable-list-#{list}",
                        status: :see_other
          end
        end
      end
    end
  end
end
